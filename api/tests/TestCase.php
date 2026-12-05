<?php

namespace Tests;

use App\Models\Negocio;
use App\Models\Pedido;
use App\Models\Producto;
use App\Models\Repartidor;
use App\Models\Usuario;
use App\Support\FlujoPedido;
use App\Support\PagoQr;
use chillerlan\QRCode\Output\QROutputInterface;
use chillerlan\QRCode\QRCode;
use chillerlan\QRCode\QROptions;
use Filament\Auth\MultiFactor\App\AppAuthentication;
use Illuminate\Foundation\Testing\TestCase as BaseTestCase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Str;

/**
 * Las pruebas corren sobre la base `mdrmarket_prueba` (creada con el script
 * maestro). Las que guardan datos usan DatabaseTransactions: al terminar cada
 * prueba se deshace todo.
 */
abstract class TestCase extends BaseTestCase
{
    protected function crearUsuario(array $datos = [], bool $admin = false): Usuario
    {
        $usuario = Usuario::create([
            'nombre' => 'Prueba',
            'apellido' => 'Usuario',
            'email' => 'prueba.'.Str::random(10).'@mdrmarket.local',
            'password' => 'Secreta123',
            'ci_numero' => (string) random_int(10000000, 99999999),
            // Mayor de edad: para ser repartidor o registrar un negocio hace falta (ver Edad).
            'fecha_nacimiento' => '1990-05-20',
            ...$datos,
        ]);
        if ($admin) {
            // Admin que ya configuró la verificación en dos pasos (obligatoria en /admin).
            $usuario->forceFill([
                'es_admin' => true,
                'app_authentication_secret' => app(AppAuthentication::class)->generateSecret(),
            ])->save();
        }

        return $usuario->refresh();
    }

    /** Negocio en el centro de Santa Cruz (dentro de la cobertura). */
    protected function crearNegocio(?Usuario $dueno = null, string $estado = 'aprobado', array $datos = []): Negocio
    {
        $dueno ??= $this->crearUsuario();
        $negocio = $dueno->negocios()->create([
            'categoria_id' => 1,
            'nombre' => 'Negocio de prueba',
            'direccion' => 'Av. Busch 1234',
            'latitud' => -17.7745,
            'longitud' => -63.1935,
            'logo_url' => 'negocios/prueba.png',
            ...$datos,
        ]);
        $negocio->forceFill(['estado_verificacion' => $estado])->save();

        return $negocio->refresh();
    }

    /** Pedido de un producto, directo en la base (sin pasar por la API). */
    protected function crearPedido(Negocio $negocio, Producto $producto, int $cantidad = 1, ?Usuario $comprador = null): Pedido
    {
        $comprador ??= $this->crearUsuario();
        $pedido = Pedido::create([
            'comprador_id' => $comprador->id,
            'negocio_id' => $negocio->id,
            'direccion_entrega' => 'Calle Libertad 123',
            'latitud_entrega' => -17.79,
            'longitud_entrega' => -63.18,
            'subtotal' => $producto->precio * $cantidad,
            'costo_envio' => 5,
            'codigo_entrega' => '1234',
        ]);
        // La base descuenta el stock al insertar el ítem.
        $pedido->items()->create([
            'producto_id' => $producto->id,
            'producto_nombre' => $producto->nombre,
            'precio_unitario' => $producto->precio,
            'cantidad' => $cantidad,
        ]);

        return $pedido->refresh();
    }

    /**
     * Repartidor con su vehículo (moto, aprobado y en línea, salvo que se pida
     * otra cosa). Devuelve su usuario.
     */
    protected function crearRepartidor(int $tipo = 1, string $placa = '7777-MDR', string $estado = 'aprobado', bool $disponible = true): Usuario
    {
        $usuario = $this->crearUsuario(['nombre' => 'Diego', 'apellido' => 'Repartidor']);
        $repartidor = Repartidor::create(['usuario_id' => $usuario->id]);
        $repartidor->forceFill(['estado_verificacion' => $estado, 'disponible' => $disponible])->save();
        $vehiculo = $repartidor->vehiculos()->create(['tipo_vehiculo_id' => $tipo, 'placa' => $placa, 'ruat' => 'R-1']);
        $vehiculo->forceFill(['estado_verificacion' => $estado === 'aprobado' ? 'aprobado' : 'pendiente'])->save();

        return $usuario;
    }

    /**
     * Lleva un pedido hasta "entregado" como en la vida real (sin pasar por la
     * API): el negocio lo deja listo y un repartidor lo acepta, lo recoge y lo entrega.
     */
    protected function entregarPedido(Pedido $pedido, ?Usuario $repartidor = null): Pedido
    {
        $negocio = $pedido->negocio;
        // Los pasos que ya dio (ej. con QR queda "confirmado" al confirmar el pago) se saltan.
        $orden = ['pendiente', 'confirmado', 'preparando', 'listo'];
        foreach (['confirmado', 'preparando', 'listo'] as $estado) {
            if (array_search($estado, $orden, true) > array_search($pedido->refresh()->estado, $orden, true)) {
                $pedido = FlujoPedido::cambiar($pedido, $estado, $negocio->usuario, 'comerciante');
            }
        }
        $repartidor ??= $this->crearRepartidor(placa: 'E-'.$pedido->id);
        $perfil = Repartidor::find($repartidor->id);
        $pedido = FlujoPedido::aceptar($pedido, $perfil, $perfil->vehiculoAprobado());
        foreach (['en_camino', 'entregado'] as $estado) {
            $pedido = FlujoPedido::cambiar($pedido, $estado, $repartidor, 'repartidor');
        }

        return $pedido;
    }

    // ---------- Pago con QR (ver App\Support\PagoQr) ----------

    /** El negocio ya subió su QR de cobro (solo los datos: la imagen no se guarda). */
    protected function darQrDeCobro(Negocio $negocio): Negocio
    {
        $negocio->forceFill([
            'qr_cobro_url' => 'cobros/negocio-'.$negocio->id.'/prueba.png',
            'qr_cobro_titular' => 'Juan Pérez',
            'qr_cobro_banco' => 'Banco de prueba',
            'qr_cobro_actualizado_en' => now(),
        ])->save();

        return $negocio;
    }

    /** El cliente envió el comprobante (directo en la base, sin la foto). */
    protected function comprobanteEnviado(Pedido $pedido): Pedido
    {
        $pedido->forceFill([
            'estado_pago' => 'en_revision',
            'comprobante_subido_en' => now(),
            'comprobantes_enviados' => $pedido->comprobantes_enviados + 1,
        ])->save();

        return $pedido->refresh();
    }

    /** Pedido con QR pagado: el cliente envió el comprobante y la tienda confirmó (queda aceptado). */
    protected function pagarConQr(Pedido $pedido): Pedido
    {
        return PagoQr::revisar($this->comprobanteEnviado($pedido), $pedido->negocio->usuario, true);
    }

    /** PNG con un código QR de verdad, dentro de una "captura" como la que da la app de un banco. */
    protected function imagenConQr(string $texto = '0002010102122637BO.COM.BANCO.QR0110123456789'): UploadedFile
    {
        $opciones = new QROptions([
            'outputType' => QROutputInterface::GDIMAGE_PNG,
            'outputBase64' => false,
            'scale' => 6,
            'imageTransparent' => false,
        ]);
        $qr = imagecreatefromstring((new QRCode($opciones))->render($texto));
        $captura = imagecreatetruecolor(720, 1280);
        imagefill($captura, 0, 0, imagecolorallocate($captura, 0, 90, 160));
        imagefilledrectangle($captura, 60, 260, 660, 980, imagecolorallocate($captura, 255, 255, 255));
        imagecopyresampled($captura, $qr, 110, 310, 0, 0, 500, 500, imagesx($qr), imagesy($qr));
        imagestring($captura, 5, 200, 880, 'Juan Perez - Banco de prueba', imagecolorallocate($captura, 0, 0, 0));

        return UploadedFile::fake()->createWithContent('mi-qr.png', $this->png($captura));
    }

    /** JPG que hace de captura de un comprobante (distinto según $texto: no se repite el mismo archivo). */
    protected function imagenComprobante(string $texto = 'Transferencia exitosa'): UploadedFile
    {
        $foto = imagecreatetruecolor(540, 960);
        imagefill($foto, 0, 0, imagecolorallocate($foto, 245, 245, 245));
        imagestring($foto, 5, 40, 200, $texto, imagecolorallocate($foto, 0, 120, 60));
        imagestring($foto, 5, 40, 240, 'Bs 25.00 - '.Str::random(8), imagecolorallocate($foto, 0, 0, 0));
        ob_start();
        imagejpeg($foto, null, 90);

        return UploadedFile::fake()->createWithContent('comprobante.jpg', (string) ob_get_clean());
    }

    protected function png(\GdImage $imagen): string
    {
        ob_start();
        imagepng($imagen);

        return (string) ob_get_clean();
    }

    /** Producto en una subcategoría de Alimentos (101). */
    protected function crearProducto(Negocio $negocio, array $datos = []): Producto
    {
        return $negocio->productos()->create([
            'categoria_id' => 101,
            'nombre' => 'Producto de prueba',
            'precio' => 20,
            'costo' => 12,
            'stock' => 10,
            ...$datos,
        ])->refresh();
    }
}
