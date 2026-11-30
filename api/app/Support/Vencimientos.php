<?php

namespace App\Support;

use App\Models\Configuracion;
use App\Models\Documento;
use App\Models\Notificacion;
use App\Models\Repartidor;
use App\Models\TipoDocumento;
use App\Models\Usuario;
use App\Models\Vehiculo;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Log;

/**
 * Vencimiento de documentos (licencia de conducir, SOAT, permisos de licorerías
 * y farmacias). Los tipos que lo piden tienen tipo_documento.pide_vencimiento.
 *
 * - Un documento aprobado y vencido es como si no estuviera: la persona tiene
 *   que subir uno nuevo (aparece otra vez en "faltantes").
 * - Un repartidor con un documento vencido no puede ponerse en línea ni aceptar
 *   pedidos (ver exigirRepartidorAlDia).
 * - Lo corre cada día `php artisan documentos:vencimientos` (routes/console.php):
 *   avisa a quien le vence pronto o ya venció y desconecta a los repartidores
 *   que siguen en línea con un documento vencido.
 *
 * Las fechas son del día en Bolivia, no de la hora del servidor.
 */
class Vencimientos
{
    public const ZONA = 'America/La_Paz';

    /** Si falta en `configuracion`, se usa este (días antes para avisar). */
    public const DIAS_AVISO = 15;

    /** Hoy en Bolivia, a las 00:00. */
    public static function hoy(): CarbonImmutable
    {
        return CarbonImmutable::now(self::ZONA)->startOfDay();
    }

    /** Hoy como "aaaa-mm-dd" (para comparar con la columna vence_en). */
    public static function hoyTexto(): string
    {
        return self::hoy()->toDateString();
    }

    /** Hasta qué día se avisa que "vence pronto", como "aaaa-mm-dd". */
    public static function limiteAvisoTexto(): string
    {
        $dias = max(0, (int) Configuracion::valor('dias_aviso_vencimiento', self::DIAS_AVISO));

        return self::hoy()->addDays($dias)->toDateString();
    }

    // ---------- Qué documentos con vencimiento le toca a cada rol ----------

    /**
     * Documentos que pide el rol y que tienen vencimiento: los mismos que arma
     * sp_datos_faltantes (persona, cada vehículo en uso y cada negocio).
     *
     * @return list<array{tipo: TipoDocumento, vehiculo_id: int|null, negocio_id: int|null}>
     */
    public static function requisitos(Usuario $usuario, string $rol): array
    {
        $tipos = TipoDocumento::query()
            ->where('activo', true)
            ->where('pide_vencimiento', true)
            ->whereIn('id', fn ($q) => $q->select('tipo_documento_id')->from('requisito_rol')
                ->where('rol', $rol)->where('obligatorio', 1))
            ->orderBy('id')
            ->get();
        if ($tipos->isEmpty()) {
            return [];
        }

        $vehiculos = Vehiculo::where('repartidor_id', $usuario->id)->where('en_uso', true)->with('tipo')->get();
        $negocios = $usuario->negocios()->get();
        $pide = fn (Vehiculo $v, ?string $condicion) => $condicion === null || (bool) $v->tipo->{$condicion};

        $requisitos = [];
        foreach ($tipos as $tipo) {
            if ($tipo->ambito === 'persona') {
                if ($tipo->condicion_vehiculo === null || $vehiculos->contains(fn (Vehiculo $v) => $pide($v, $tipo->condicion_vehiculo))) {
                    $requisitos[] = ['tipo' => $tipo, 'vehiculo_id' => null, 'negocio_id' => null];
                }
            } elseif ($tipo->ambito === 'vehiculo') {
                foreach ($vehiculos->filter(fn (Vehiculo $v) => $pide($v, $tipo->condicion_vehiculo)) as $v) {
                    $requisitos[] = ['tipo' => $tipo, 'vehiculo_id' => (int) $v->id, 'negocio_id' => null];
                }
            } elseif ($tipo->ambito === 'negocio') {
                $permisos = $tipo->condicion_negocio === null ? [] : explode(',', $tipo->condicion_negocio);
                foreach ($negocios as $n) {
                    $aplica = $tipo->condicion_negocio === null
                        || ($n->vende_alcohol && in_array('alcohol', $permisos, true))
                        || ($n->es_farmacia && in_array('farmacia', $permisos, true));
                    if ($aplica) {
                        $requisitos[] = ['tipo' => $tipo, 'vehiculo_id' => null, 'negocio_id' => (int) $n->id];
                    }
                }
            }
        }

        return $requisitos;
    }

    /**
     * Documentos que el rol necesita y que están aprobados pero vencidos (sin
     * otro aprobado que todavía valga). `en_revision` = ya subió uno nuevo y
     * está esperando que lo aprueben.
     *
     * @return list<array{tipo: TipoDocumento, vehiculo_id: int|null, negocio_id: int|null, documento: Documento, en_revision: bool}>
     */
    public static function vencidos(Usuario $usuario, string $rol): array
    {
        $vencidos = [];
        foreach (self::requisitos($usuario, $rol) as $requisito) {
            $documentos = Documento::query()
                ->where('tipo_documento_id', $requisito['tipo']->id)
                ->where('estado', '<>', 'rechazado')
                ->when($requisito['vehiculo_id'], fn ($q, $id) => $q->where('vehiculo_id', $id))
                ->when($requisito['negocio_id'], fn ($q, $id) => $q->where('negocio_id', $id))
                ->when(! $requisito['vehiculo_id'] && ! $requisito['negocio_id'], fn ($q) => $q->where('usuario_id', $usuario->id))
                ->get();

            $aprobados = $documentos->where('estado', 'aprobado');
            if ($aprobados->isEmpty() || $aprobados->contains(fn (Documento $d) => ! $d->vencido())) {
                continue;
            }
            $vencidos[] = [
                ...$requisito,
                'documento' => $aprobados->sortByDesc(fn (Documento $d) => $d->vence_en)->first(),
                'en_revision' => $documentos->contains(fn (Documento $d) => $d->estado === 'pendiente'),
            ];
        }

        return $vencidos;
    }

    /** "Licencia de conducir" → "licencia de conducir" (las siglas, como SOAT, quedan igual). */
    public static function nombreEnTexto(string $nombre): string
    {
        return preg_match('/^\p{Lu}{2,}/u', $nombre) ? $nombre : mb_strtolower(mb_substr($nombre, 0, 1)).mb_substr($nombre, 1);
    }

    /** 422 si el repartidor tiene un documento vencido: no puede ponerse en línea ni aceptar pedidos. */
    public static function exigirRepartidorAlDia(Usuario $usuario): void
    {
        $vencido = self::vencidos($usuario, 'repartidor')[0] ?? null;
        if ($vencido === null) {
            return;
        }

        $nombre = self::nombreEnTexto($vencido['tipo']->nombre);
        $fecha = $vencido['documento']->vence_en->format('d/m/Y');
        abort(422, $vencido['en_revision']
            ? "Tu $nombre venció el $fecha. Cuando aprobemos el documento nuevo podrás seguir repartiendo."
            : "Tu $nombre venció el $fecha. Sube la nueva para seguir repartiendo.");
    }

    // ---------- Aviso automático (documentos:vencimientos) ----------

    /** @return array{por_vencer: int, vencidos: int, desconectados: int} */
    public static function ejecutar(): array
    {
        // Primero los repartidores: así el aviso de "venció" ya puede decir que se desconectó.
        $desconectados = self::desconectarRepartidores();
        $total = count($desconectados);

        return [
            'por_vencer' => self::avisarPorVencer(),
            'vencidos' => self::avisarVencidos($desconectados),
            'desconectados' => $total,
        ];
    }

    /** Aprobados que vencen dentro del plazo de aviso y todavía no se avisó. */
    private static function avisarPorVencer(): int
    {
        $avisados = 0;
        $consulta = Documento::query()->with('tipo')
            ->where('estado', 'aprobado')
            ->whereNull('aviso_vencimiento_en')
            ->whereBetween('vence_en', [self::hoyTexto(), self::limiteAvisoTexto()])
            ->orderBy('id');

        foreach ($consulta->get() as $documento) {
            if (self::reemplazado($documento)) {
                continue;
            }
            self::intentar($documento, function () use ($documento, &$avisados) {
                $nombre = self::nombreEnTexto($documento->tipo->nombre);
                Notificacion::avisar((int) $documento->usuario_id, 'documento_por_vencer',
                    "Tu $nombre vence el {$documento->vence_en->format('d/m/Y')}",
                    'Sube la nueva antes de esa fecha desde Más → Documentos, para '.self::paraSeguir($documento).'.');
                $documento->forceFill(['aviso_vencimiento_en' => now()])->save();
                $avisados++;
            });
        }

        return $avisados;
    }

    /**
     * Aprobados que ya vencieron y todavía no se avisó.
     *
     * @param  array<int, string>  $desconectados  usuario_id => documento que lo desconectó
     */
    private static function avisarVencidos(array &$desconectados): int
    {
        $avisados = 0;
        $consulta = Documento::query()->with('tipo')
            ->where('estado', 'aprobado')
            ->whereNull('aviso_vencido_en')
            ->where('vence_en', '<', self::hoyTexto())
            ->orderBy('id');

        foreach ($consulta->get() as $documento) {
            if (self::reemplazado($documento)) {
                continue;
            }
            self::intentar($documento, function () use ($documento, &$avisados, &$desconectados) {
                $nombre = self::nombreEnTexto($documento->tipo->nombre);
                $cuerpo = 'Sube la nueva desde Más → Documentos para '.self::paraSeguir($documento).'.';
                if (isset($desconectados[$documento->usuario_id])) {
                    $cuerpo .= ' Te pusimos fuera de línea hasta que la apruebe un administrador.';
                    unset($desconectados[$documento->usuario_id]); // ya se le dijo
                }
                Notificacion::avisar((int) $documento->usuario_id, 'documento_vencido',
                    "Tu $nombre venció el {$documento->vence_en->format('d/m/Y')}", $cuerpo);
                $documento->forceFill(['aviso_vencido_en' => now()])->save();
                $avisados++;
            });
        }

        // Los que se desconectaron por un documento que ya tenía su aviso: se les dice igual.
        foreach ($desconectados as $usuarioId => $texto) {
            Notificacion::avisar($usuarioId, 'documento_vencido', "Te pusimos fuera de línea: $texto",
                'Sube el documento nuevo desde Más → Documentos para seguir repartiendo.');
        }

        return $avisados;
    }

    /**
     * Repartidores en línea con un documento vencido: se ponen fuera de línea.
     *
     * @return array<int, string> usuario_id => "Tu licencia de conducir venció el 12/11/2026"
     */
    private static function desconectarRepartidores(): array
    {
        $desconectados = [];
        $consulta = Repartidor::query()->where('disponible', true)
            ->whereIn('usuario_id', fn ($q) => $q->select('usuario_id')->from('documento')
                ->where('estado', 'aprobado')->where('vence_en', '<', self::hoyTexto()));

        foreach ($consulta->get() as $repartidor) {
            $vencido = self::vencidos($repartidor->usuario, 'repartidor')[0] ?? null;
            if ($vencido === null) {
                continue;
            }
            $repartidor->forceFill(['disponible' => false])->save();
            $desconectados[(int) $repartidor->usuario_id] = 'tu '.self::nombreEnTexto($vencido['tipo']->nombre)
                .' venció el '.$vencido['documento']->vence_en->format('d/m/Y');
        }

        return $desconectados;
    }

    /** ¿Ya subió otro igual (en revisión o aprobado) que lo reemplaza? Entonces no hay que avisar. */
    private static function reemplazado(Documento $documento): bool
    {
        return Documento::query()
            ->where('tipo_documento_id', $documento->tipo_documento_id)
            ->where('usuario_id', $documento->usuario_id)
            ->where('vehiculo_id', $documento->vehiculo_id)
            ->where('negocio_id', $documento->negocio_id)
            ->where('id', '>', $documento->id)
            ->where('estado', '<>', 'rechazado')
            ->exists();
    }

    private static function paraSeguir(Documento $documento): string
    {
        return $documento->tipo->ambito === 'negocio' ? 'seguir vendiendo' : 'seguir repartiendo';
    }

    /** Un documento con problemas no frena a los demás; queda en el registro del servidor. */
    private static function intentar(Documento $documento, callable $accion): void
    {
        try {
            $accion();
        } catch (\Throwable $e) {
            Log::error("No se pudo avisar el vencimiento del documento #{$documento->id}: {$e->getMessage()}");
        }
    }
}
