<?php

namespace App\Support;

use App\Models\Configuracion;
use App\Models\Negocio;
use App\Models\Notificacion;
use App\Models\Pedido;
use App\Models\Usuario;
use chillerlan\QRCode\Common\GDLuminanceSource;
use chillerlan\QRCode\QRCode;
use chillerlan\QRCode\QROptions;
use GdImage;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;
use Throwable;

/**
 * Pago con QR (MDR-24). El dinero va directo de la cuenta del cliente a la
 * cuenta de la tienda: MDR Market no lo recibe ni lo guarda.
 *
 * 1. La tienda sube el QR de cobro que le da su banco (guardarQr). Se comprueba
 *    que la imagen tenga un QR que se pueda leer.
 * 2. El cliente paga el total con la app de su banco (escanea ese QR o lo guarda
 *    y lo sube ahí) y envía la captura del comprobante (enviarComprobante). El
 *    pago queda "en_revision".
 * 3. La tienda mira en su banco si llegó el dinero (revisar): si llegó, el pago
 *    queda "pagado" y el pedido aceptado; si no, lo rechaza con un motivo y el
 *    cliente puede enviar otro comprobante (hasta MAX_COMPROBANTES veces).
 * 4. Si el pedido se cancela o se rechaza con el pago enviado o confirmado,
 *    queda "por_devolver" (ver FlujoPedido) y la tienda marca si lo devolvió o
 *    si el pago nunca le llegó (devolucion).
 *
 * Las fotos (QR y comprobantes) se guardan en el disco privado y se vuelven a
 * dibujar al subirlas: así no llevan datos escondidos (como la ubicación GPS de
 * la foto) ni nada que no sea una imagen. Solo las ven el cliente y la tienda
 * de ese pedido y los administradores en el panel.
 */
class PagoQr
{
    /** Veces que el cliente puede enviar el comprobante de un pedido. */
    public const MAX_COMPROBANTES = 3;

    /** Formatos de foto que se aceptan (los que se pueden volver a dibujar). */
    public const FORMATOS = 'jpg,jpeg,png,webp';

    /** Días que se guardan los comprobantes si falta `dias_guardar_comprobantes` en `configuracion`. */
    public const DIAS_COMPROBANTES = 30;

    /** Lado más largo con el que se guardan las fotos, en píxeles. */
    private const LADO_GUARDADO = 1600;

    /** Lado más largo con el que se busca el QR (más chico = más rápido). */
    private const LADO_LECTURA = 1200;

    /** Más de esto (ej. 8000 × 5000) no se abre: gastaría demasiada memoria. */
    private const PIXELES_MAXIMOS = 30_000_000;

    /** Pedido con QR que la tienda todavía no puede aceptar: falta el pago o revisarlo. */
    public static function esperandoPago(Pedido $pedido): bool
    {
        return $pedido->metodo_pago === 'qr' && in_array($pedido->estado_pago, ['pendiente', 'en_revision'], true);
    }

    /** El negocio tiene su QR de cobro (si no, no se le puede pagar con QR). */
    public static function aceptaQr(Negocio $negocio): bool
    {
        return filled($negocio->qr_cobro_url);
    }

    // ------------------------------------------------------------------
    // La tienda y su QR de cobro
    // ------------------------------------------------------------------

    /**
     * Guarda (o cambia) el QR de cobro del negocio. Falla con 422 en "imagen"
     * si la imagen no tiene un QR que se pueda leer.
     */
    public static function guardarQr(Negocio $negocio, UploadedFile $imagen, ?string $banco, string $titular): Negocio
    {
        $foto = self::abrir($imagen, 'imagen');
        if (! self::tieneQr($foto)) {
            throw ValidationException::withMessages([
                'imagen' => 'No encontramos un código QR en esa imagen. Sube la captura del QR que te da la app de tu '
                    .'banco, completa y sin recortar.',
            ]);
        }

        $ruta = self::guardarFoto($foto, "cobros/negocio-{$negocio->id}", 'png');
        $anterior = $negocio->qr_cobro_url;
        $negocio->forceFill([
            'qr_cobro_url' => $ruta,
            'qr_cobro_banco' => $banco,
            'qr_cobro_titular' => $titular,
            'qr_cobro_actualizado_en' => now(),
        ])->save();
        Archivos::borrarPrivado($anterior);

        return $negocio;
    }

    /** Quita el QR de cobro: el negocio deja de recibir pagos con QR. */
    public static function quitarQr(Negocio $negocio): void
    {
        $esperando = Pedido::where('negocio_id', $negocio->id)->where('estado', 'pendiente')
            ->where('metodo_pago', 'qr')->whereIn('estado_pago', ['pendiente', 'en_revision'])->exists();
        if ($esperando) {
            throw ValidationException::withMessages([
                'imagen' => 'Tienes pedidos esperando un pago con QR. Atiéndelos antes de quitar tu QR.',
            ]);
        }

        $anterior = $negocio->qr_cobro_url;
        $negocio->forceFill([
            'qr_cobro_url' => null,
            'qr_cobro_banco' => null,
            'qr_cobro_titular' => null,
            'qr_cobro_actualizado_en' => now(),
        ])->save();
        Archivos::borrarPrivado($anterior);
    }

    // ------------------------------------------------------------------
    // El cliente envía el comprobante
    // ------------------------------------------------------------------

    /**
     * El cliente envía la captura del comprobante (y, si quiere, el número de
     * operación). Falla con 422 en "comprobante" si ya no se puede enviar o si
     * ese comprobante ya se usó en otro pedido.
     */
    public static function enviarComprobante(Pedido $pedido, UploadedFile $imagen, ?string $numeroOperacion): Pedido
    {
        $hash = hash_file('sha256', $imagen->getRealPath());
        $foto = self::abrir($imagen, 'comprobante');

        $resultado = DB::transaction(function () use ($pedido, $foto, $hash, $numeroOperacion) {
            $pedido = Pedido::lockForUpdate()->findOrFail($pedido->id);
            self::verificarQuePuedeEnviar($pedido);

            // El mismo comprobante (o el mismo número de operación en la misma
            // tienda) no sirve para pagar dos pedidos.
            $usado = Pedido::where('id', '!=', $pedido->id)
                ->where(fn ($q) => $q->where('comprobante_hash', $hash)
                    ->when($numeroOperacion !== null, fn ($q) => $q->orWhere(fn ($q) => $q
                        ->where('negocio_id', $pedido->negocio_id)->where('referencia_pago', $numeroOperacion))))
                ->exists();
            if ($usado) {
                throw ValidationException::withMessages([
                    'comprobante' => 'Ese comprobante ya se usó para pagar otro pedido. Envía el de este pago.',
                ]);
            }

            $anterior = $pedido->comprobante_url;
            $pedido->forceFill([
                'estado_pago' => 'en_revision',
                'comprobante_url' => self::guardarFoto($foto, "comprobantes/{$pedido->negocio_id}", 'jpg'),
                'comprobante_hash' => $hash,
                'comprobante_subido_en' => now(),
                'comprobantes_enviados' => $pedido->comprobantes_enviados + 1,
                'referencia_pago' => $numeroOperacion,
                'pago_motivo_rechazo' => null,
            ])->save();

            return [$pedido, $anterior];
        });
        [$pedido, $anterior] = $resultado;
        Archivos::borrarPrivado($anterior);

        $pedido->loadMissing('negocio');
        Notificacion::avisar($pedido->negocio->usuario_id, 'pago_por_revisar', "Revisa el pago del pedido #{$pedido->id}",
            'El cliente envió el comprobante de '.self::bs($pedido->total).'. Mira en tu banco que el dinero haya '
            .'llegado antes de confirmarlo.', $pedido->id);

        return $pedido;
    }

    /** 422 en "comprobante" si el pedido ya no espera un comprobante. */
    private static function verificarQuePuedeEnviar(Pedido $pedido): void
    {
        $error = match (true) {
            $pedido->metodo_pago !== 'qr' => 'Este pedido no se paga con QR.',
            in_array($pedido->estado, ['cancelado', 'rechazado'], true) => 'Este pedido ya fue cancelado: no se puede pagar.',
            $pedido->estado_pago === 'en_revision' => 'La tienda está revisando tu comprobante. Espera su respuesta.',
            $pedido->estado_pago !== 'pendiente' || $pedido->estado !== 'pendiente' => 'Este pedido ya está pagado.',
            $pedido->comprobantes_enviados >= self::MAX_COMPROBANTES => 'Ya enviaste el comprobante '.self::MAX_COMPROBANTES
                .' veces. Si pagaste, escríbele a la tienda por el chat del pedido o cancélalo.',
            ! self::aceptaQr($pedido->negocio) => 'La tienda ya no recibe pagos con QR. Cancela el pedido y vuelve a pedirlo en efectivo.',
            default => null,
        };
        if ($error !== null) {
            throw ValidationException::withMessages(['comprobante' => $error]);
        }
    }

    // ------------------------------------------------------------------
    // La tienda revisa el comprobante y devuelve pagos
    // ------------------------------------------------------------------

    /**
     * La tienda revisó en su banco: si el dinero llegó ($llego), el pago queda
     * confirmado y el pedido aceptado; si no, se rechaza el comprobante con un
     * motivo y el cliente puede enviar otro (si le quedan intentos).
     */
    public static function revisar(Pedido $pedido, Usuario $tienda, bool $llego, ?string $motivo = null): Pedido
    {
        $pedido = DB::transaction(function () use ($pedido, $tienda, $llego, $motivo) {
            $pedido = Pedido::lockForUpdate()->findOrFail($pedido->id);
            if ($pedido->metodo_pago !== 'qr' || $pedido->estado !== 'pendiente' || $pedido->estado_pago !== 'en_revision') {
                throw ValidationException::withMessages([
                    'pago' => $pedido->estado === 'pendiente' && $pedido->metodo_pago === 'qr' && $pedido->estado_pago === 'pendiente'
                        ? 'El cliente todavía no envió el comprobante.'
                        : 'Este pago ya no está esperando revisión.',
                ]);
            }

            if (! $llego) {
                $pedido->forceFill([
                    'estado_pago' => 'pendiente',
                    'pago_revisado_en' => now(),
                    'pago_motivo_rechazo' => $motivo,
                ])->save();

                return $pedido;
            }

            $pedido->forceFill(['estado_pago' => 'pagado', 'pagado_en' => now(), 'pago_revisado_en' => now()])->save();

            // El dinero llegó: el pedido queda aceptado (avisa al cliente FlujoPedido).
            return FlujoPedido::cambiar($pedido, 'confirmado', $tienda, 'comerciante');
        });

        if (! $llego) {
            $quedan = self::MAX_COMPROBANTES - $pedido->comprobantes_enviados;
            Notificacion::avisar($pedido->comprador_id, 'pago_rechazado', 'La tienda no recibió tu pago',
                $motivo.($quedan > 0 ? ' Revisa y envía el comprobante correcto.' : ' Escríbele a la tienda por el chat del pedido.'),
                $pedido->id);
        }

        return $pedido;
    }

    /**
     * Pedido cancelado o rechazado que la tienda debía devolver: marca que ya
     * lo devolvió ($devuelto) o que el pago nunca le llegó.
     */
    public static function devolucion(Pedido $pedido, bool $devuelto): Pedido
    {
        $pedido = DB::transaction(function () use ($pedido, $devuelto) {
            $pedido = Pedido::lockForUpdate()->findOrFail($pedido->id);
            if ($pedido->estado_pago !== 'por_devolver') {
                throw ValidationException::withMessages(['pago' => 'Este pedido no tiene un pago por devolver.']);
            }
            // Si la tienda ya confirmó que le llegó, no puede decir después que no llegó.
            if (! $devuelto && $pedido->pagado_en !== null) {
                throw ValidationException::withMessages(['pago' => 'Ya confirmaste que este pago llegó: devuélvelo al cliente.']);
            }
            $pedido->forceFill(['estado_pago' => $devuelto ? 'reembolsado' : 'fallido', 'devuelto_en' => now()])->save();

            return $pedido;
        });

        $monto = self::bs($pedido->total);
        $devuelto
            ? Notificacion::avisar($pedido->comprador_id, 'pago_devuelto', 'Te devolvieron tu pago',
                "La tienda dice que te devolvió {$monto} del pedido #{$pedido->id}. Revisa tu banco; si no te llegó, "
                .'repórtalo desde el pedido.', $pedido->id)
            : Notificacion::avisar($pedido->comprador_id, 'pago_no_recibido', 'La tienda dice que tu pago no llegó',
                "Pedido #{$pedido->id}: si pagaste {$monto}, repórtalo desde el pedido con tu comprobante.", $pedido->id);

        return $pedido;
    }

    /**
     * Lo llama FlujoPedido al cancelar o rechazar un pedido con el pago enviado
     * o confirmado: la tienda tiene que devolverlo. Avisa a los dos.
     */
    public static function avisarDevolucion(Pedido $pedido): void
    {
        $monto = self::bs($pedido->total);
        $revisado = $pedido->pagado_en !== null;
        Notificacion::avisar($pedido->comprador_id, 'pago_por_devolver', 'La tienda debe devolverte tu pago',
            "{$monto} del pedido #{$pedido->id}. Te avisaremos cuando lo marque como devuelto.", $pedido->id);
        Notificacion::avisar($pedido->negocio->usuario_id, 'pago_por_devolver', "Devuelve el pago del pedido #{$pedido->id}",
            $revisado
                ? "El pedido se canceló y ya estaba pagado: devuelve {$monto} al cliente y márcalo en la app."
                : "El pedido se canceló con el comprobante sin revisar. Si {$monto} llegaron a tu cuenta, devuélvelos al "
                    .'cliente; márcalo en la app.',
            $pedido->id);
    }

    /**
     * Borra las fotos de los comprobantes de los pedidos que terminaron hace
     * más de `dias_guardar_comprobantes` días. Los que tienen un pago por
     * devolver se guardan hasta que se resuelva (sirven si hay un reclamo).
     * Lo corre la tarea diaria `pagos:comprobantes`. Devuelve cuántas borró.
     */
    public static function limpiarComprobantes(): int
    {
        $limite = now()->subDays(max(1, (int) Configuracion::valor('dias_guardar_comprobantes', self::DIAS_COMPROBANTES)));
        $borrados = 0;

        Pedido::query()
            ->whereNotNull('comprobante_url')
            ->whereIn('estado', ['entregado', 'cancelado', 'rechazado'])
            ->where('estado_pago', '!=', 'por_devolver')
            ->where(fn ($q) => $q->where('entregado_en', '<=', $limite)->orWhere('cancelado_en', '<=', $limite))
            ->select(['id', 'comprobante_url'])
            ->chunkById(200, function ($pedidos) use (&$borrados) {
                foreach ($pedidos as $pedido) {
                    Archivos::borrarPrivado($pedido->comprobante_url);
                    // Sin tocar updated_at: el pedido no cambió.
                    DB::table('pedido')->where('id', $pedido->id)->update(['comprobante_url' => null]);
                    $borrados++;
                }
            });

        return $borrados;
    }

    // ------------------------------------------------------------------
    // Fotos
    // ------------------------------------------------------------------

    /** ¿Está guardada esa foto (QR o comprobante) en el disco privado? */
    public static function existe(?string $ruta): bool
    {
        return filled($ruta) && Storage::disk(config('filesystems.privado_disk'))->exists($ruta);
    }

    /** Abre la foto subida, la endereza (fotos del celular) y la achica si es muy grande. */
    private static function abrir(UploadedFile $archivo, string $campo): GdImage
    {
        $error = fn (string $mensaje) => ValidationException::withMessages([$campo => $mensaje]);
        $medidas = @getimagesize($archivo->getRealPath());
        if (! $medidas) {
            throw $error('No pudimos abrir esa imagen. Sube una foto JPG, PNG o WEBP.');
        }
        if ($medidas[0] * $medidas[1] > self::PIXELES_MAXIMOS) {
            throw $error('La imagen es demasiado grande. Sube una captura de pantalla.');
        }

        $foto = @imagecreatefromstring((string) file_get_contents($archivo->getRealPath()));
        if (! $foto) {
            throw $error('No pudimos abrir esa imagen. Sube una foto JPG, PNG o WEBP.');
        }

        // Fotos sacadas con el celular: vienen "acostadas" con un dato que dice
        // cómo girarlas. Ese dato se borra al guardar, así que se giran antes.
        if ($medidas[2] === IMAGETYPE_JPEG && function_exists('exif_read_data')) {
            $giro = match ((int) (@exif_read_data($archivo->getRealPath())['Orientation'] ?? 1)) {
                3 => 180,
                6 => -90,
                8 => 90,
                default => 0,
            };
            if ($giro !== 0) {
                $foto = imagerotate($foto, $giro, 0) ?: $foto;
            }
        }

        return self::achicar($foto, self::LADO_GUARDADO);
    }

    private static function achicar(GdImage $foto, int $lado): GdImage
    {
        $ancho = imagesx($foto);
        $alto = imagesy($foto);
        if (max($ancho, $alto) <= $lado) {
            return $foto;
        }
        $escala = $lado / max($ancho, $alto);

        return imagescale($foto, max(1, (int) round($ancho * $escala)), max(1, (int) round($alto * $escala))) ?: $foto;
    }

    /** ¿Hay un código QR que se pueda leer? Prueba tal cual y, si no, con más contraste. */
    private static function tieneQr(GdImage $foto): bool
    {
        foreach ([false, true] as $contraste) {
            // El lector cambia la imagen que recibe (gris, contraste): se le da una copia.
            $copia = self::achicar(self::copiar($foto), self::LADO_LECTURA);
            $opciones = new QROptions(['readerUseImagickIfAvailable' => false, 'readerIncreaseContrast' => $contraste]);
            try {
                $texto = (string) (new QRCode($opciones))->readFromSource(new GDLuminanceSource($copia, $opciones));
                if (trim($texto) !== '') {
                    return true;
                }
            } catch (Throwable) {
                // No lo encontró: sigue con el próximo intento.
            }
        }

        return false;
    }

    private static function copiar(GdImage $foto): GdImage
    {
        $copia = imagecreatetruecolor(imagesx($foto), imagesy($foto));
        // Fondo blanco: un PNG transparente no debe quedar con fondo negro.
        imagefill($copia, 0, 0, imagecolorallocate($copia, 255, 255, 255));
        imagecopy($copia, $foto, 0, 0, 0, 0, imagesx($foto), imagesy($foto));

        return $copia;
    }

    /** Guarda la foto vuelta a dibujar (PNG para el QR, nítido; JPG para el comprobante). Devuelve la ruta. */
    private static function guardarFoto(GdImage $foto, string $carpeta, string $formato): string
    {
        $foto = self::copiar($foto);
        ob_start();
        $formato === 'png' ? imagepng($foto, null, 6) : imagejpeg($foto, null, 85);
        $bytes = (string) ob_get_clean();

        $ruta = $carpeta.'/'.Str::random(40).'.'.$formato;
        Storage::disk(config('filesystems.privado_disk'))->put($ruta, $bytes);

        return $ruta;
    }

    private static function bs(mixed $monto): string
    {
        return 'Bs '.number_format((float) $monto, 2);
    }
}
