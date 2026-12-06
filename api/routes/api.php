<?php

use App\Http\Controllers\Api\ArchivoController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\CatalogoController;
use App\Http\Controllers\Api\ChatController;
use App\Http\Controllers\Api\Comerciante;
use App\Http\Controllers\Api\CuentaController;
use App\Http\Controllers\Api\DireccionController;
use App\Http\Controllers\Api\DocumentoController;
use App\Http\Controllers\Api\FavoritoController;
use App\Http\Controllers\Api\LlegadaLinkController;
use App\Http\Controllers\Api\MapaController;
use App\Http\Controllers\Api\MultimediaController;
use App\Http\Controllers\Api\NegocioController;
use App\Http\Controllers\Api\NotificacionController;
use App\Http\Controllers\Api\PagoQrController;
use App\Http\Controllers\Api\PedidoController;
use App\Http\Controllers\Api\PerfilController;
use App\Http\Controllers\Api\PushController;
use App\Http\Controllers\Api\RastreoController;
use App\Http\Controllers\Api\Repartidor;
use App\Http\Controllers\Api\RepartidorController;
use App\Http\Controllers\Api\ReporteProblemaController;
use App\Http\Controllers\Api\ResenaController;
use App\Http\Controllers\Api\SaldoController;
use App\Support\Privacidad;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;

// Límites de solicitudes por minuto (ver AppServiceProvider::limitesDeSolicitudes):
// toda la API tiene el general ("api"); además, login, registro, pedidos,
// cambios de datos ("escritura") y subida de fotos ("subidas") tienen el suyo.
// Ver fotos ("archivos") tiene uno propio, más alto, en vez del general.

// ---------- Estado del servidor (GET /api) ----------
// Para comprobar de un vistazo que la API y la base de datos funcionan.
Route::get('/', function () {
    try {
        DB::connection()->getPdo();
        $base = 'conectada';
    } catch (Throwable) {
        $base = 'sin conexión (la base de datos está apagada o no responde)';
    }

    // ¿storage/app es otro disco (el volumen `archivos` de docker-compose)? Si
    // es el mismo que el resto del contenedor, las fotos se pierden al actualizar.
    $disco = @stat(storage_path('app'));
    $contenedor = @stat(storage_path());
    $permanente = $disco && $contenedor && $disco['dev'] !== $contenedor['dev'];

    return response()->json([
        'nombre' => 'API de MDR Market',
        'estado' => 'en línea',
        'base_de_datos' => $base,
        'fotos' => match (true) {
            $permanente => 'disco permanente',
            app()->environment('production') => 'disco temporal (se borran al desplegar)',
            default => 'disco local',
        },
        'documentacion' => url('/docs/api'),
        'panel_admin' => url('/admin'),
    ]);
});

// ---------- Cuenta ----------
Route::prefix('auth')->group(function () {
    Route::post('registro', [AuthController::class, 'registro'])->middleware('throttle:registro');
    Route::post('login', [AuthController::class, 'login'])->middleware('throttle:login');
    // Recuperar la contraseña con un código de 6 dígitos que llega al correo.
    Route::post('recuperar', [CuentaController::class, 'recuperar'])->middleware('throttle:recuperar');
    Route::post('restablecer', [CuentaController::class, 'restablecer'])->middleware('throttle:restablecer');
    Route::post('logout', [AuthController::class, 'logout'])->middleware('auth:sanctum');
});

// ---------- Públicas: términos, privacidad y catálogo ----------
Route::get('terminos', [AuthController::class, 'terminos']);
Route::get('privacidad', fn () => response()->json(Privacidad::datos()));
Route::get('categorias', [CatalogoController::class, 'categorias']);
Route::get('productos', [CatalogoController::class, 'productos']);
Route::get('productos/{id}', [CatalogoController::class, 'producto'])->whereNumber('id');
Route::get('tiendas', [CatalogoController::class, 'tiendas']);
Route::get('tiendas/{id}', [CatalogoController::class, 'tienda'])->whereNumber('id');
// Fotos: un catálogo carga muchas a la vez, así que tienen su propio límite
// (más alto) y no gastan el general de la API.
Route::get('archivos/{ruta}', [ArchivoController::class, 'ver'])
    ->where('ruta', '.*')
    ->withoutMiddleware('throttle:api')
    ->middleware('throttle:archivos')
    ->name('archivos.ver');

// ---------- Rutas que requieren sesión ----------
Route::middleware('auth:sanctum')->group(function () {
    Route::get('me', [AuthController::class, 'me']);
    Route::get('me/faltantes/{rol}', [PerfilController::class, 'faltantes']);
    Route::get('documentos', [DocumentoController::class, 'index']);
    Route::get('direcciones', [DireccionController::class, 'index']);
    // Tiendas y productos guardados con el corazón.
    Route::get('favoritos', [FavoritoController::class, 'index']);
    // Saldo MDR: lo que tiene, su código para invitar y sus movimientos.
    Route::get('saldo', [SaldoController::class, 'show']);
    Route::get('pedidos', [PedidoController::class, 'index']);
    Route::get('pedidos/{pedido}', [PedidoController::class, 'show']);
    Route::get('negocios', [NegocioController::class, 'index']);
    Route::get('tipos-vehiculo', [RepartidorController::class, 'tiposVehiculo']);
    Route::get('repartidor', [RepartidorController::class, 'show']);
    Route::get('repartidor/pedidos-disponibles', [Repartidor\PedidoController::class, 'disponibles']);
    Route::get('repartidor/pedido-actual', [Repartidor\PedidoController::class, 'actual']);
    Route::get('repartidor/entregas', [Repartidor\PedidoController::class, 'entregas']);
    Route::get('repartidor/ganancias', [Repartidor\GananciaController::class, 'index']);
    Route::get('notificaciones', [NotificacionController::class, 'index']);
    // Notificaciones push en el navegador: clave del servidor para activarlas.
    Route::get('push/clave', [PushController::class, 'clave']);
    Route::get('motivos-reporte', [ReporteProblemaController::class, 'motivos']);
    Route::get('multimedia', [MultimediaController::class, 'index']);
    // Rastreo en el mapa: la app lo consulta cada pocos segundos (límite general).
    Route::get('pedidos/{pedido}/seguimiento', [RastreoController::class, 'seguimiento']);
    // Pago con QR: el QR de la tienda para pagar y el comprobante (ver PagoQrController).
    Route::get('pedidos/{pedido}/qr-cobro', [PagoQrController::class, 'verQrPedido']);
    Route::get('pedidos/{pedido}/comprobante', [PagoQrController::class, 'verComprobante']);
    // Chat del pedido (cliente, tienda y repartidor). Escribir tiene su propio límite.
    Route::get('pedidos/{pedido}/mensajes', [ChatController::class, 'index']);
    Route::post('pedidos/{pedido}/mensajes', [ChatController::class, 'store'])->middleware('throttle:chat');
    // Ruta por las calles (modo GPS y seguimiento) y dirección del punto marcado: límite propio.
    Route::middleware('throttle:mapas')->group(function () {
        Route::get('mapas/ruta', [MapaController::class, 'ruta']);
        Route::get('mapas/direccion', [MapaController::class, 'direccion']);
    });

    // Hacer un pedido: límite propio (evita pedidos falsos en masa).
    Route::post('pedidos', [PedidoController::class, 'store'])->middleware('throttle:pedidos');

    // Subir fotos y archivos multimedia (videos, audios, PDF).
    Route::middleware('throttle:subidas')->group(function () {
        Route::post('documentos', [DocumentoController::class, 'store']);
        Route::post('negocios', [NegocioController::class, 'store']);
        Route::post('multimedia', [MultimediaController::class, 'store']);
        Route::post('pedidos/{pedido}/comprobante', [PagoQrController::class, 'enviarComprobante']);
    });

    // Guardar o cambiar datos.
    Route::middleware('throttle:escritura')->group(function () {
        Route::put('me', [PerfilController::class, 'actualizar']);
        Route::put('me/password', [CuentaController::class, 'cambiarPassword']);
        Route::delete('me', [CuentaController::class, 'eliminar']);
        Route::put('me/vista', [AuthController::class, 'cambiarVista']);
        Route::post('me/terminos', [AuthController::class, 'aceptarTerminos']);
        Route::post('direcciones', [DireccionController::class, 'store']);
        Route::match(['put', 'patch'], 'direcciones/{direccion}', [DireccionController::class, 'update']);
        Route::delete('direcciones/{direccion}', [DireccionController::class, 'destroy']);
        Route::put('favoritos/tiendas/{id}', [FavoritoController::class, 'guardarTienda'])->whereNumber('id');
        Route::delete('favoritos/tiendas/{id}', [FavoritoController::class, 'quitarTienda'])->whereNumber('id');
        Route::put('favoritos/productos/{id}', [FavoritoController::class, 'guardarProducto'])->whereNumber('id');
        Route::delete('favoritos/productos/{id}', [FavoritoController::class, 'quitarProducto'])->whereNumber('id');
        // Entró por el link (o el afiche) de una tienda: sus pedidos ahí pagan la comisión del link.
        Route::post('tiendas/{id}/llegada-link', LlegadaLinkController::class)->whereNumber('id');
        // Cupones y saldo MDR (los paga MDR Market).
        Route::post('cupones/validar', [SaldoController::class, 'validarCupon']);
        Route::post('saldo/invitacion', [SaldoController::class, 'invitacion']);
        Route::post('envio/cotizar', [PedidoController::class, 'cotizar']);
        Route::post('pedidos/{pedido}/cancelar', [PedidoController::class, 'cancelar']);
        Route::put('resenas', [ResenaController::class, 'guardar']);
        Route::post('repartidor', [RepartidorController::class, 'store']);
        Route::post('vehiculos', [RepartidorController::class, 'vehiculo']);
        Route::delete('multimedia/{nombre}', [MultimediaController::class, 'destroy']);

        // Repartidor: en línea, aceptar, soltar, recoger y entregar.
        Route::put('repartidor/disponible', [Repartidor\PedidoController::class, 'disponible']);
        Route::post('pedidos/{pedido}/aceptar', [Repartidor\PedidoController::class, 'aceptar']);
        Route::post('pedidos/{pedido}/soltar', [Repartidor\PedidoController::class, 'soltar']);
        Route::put('repartidor/pedidos/{pedido}/estado', [Repartidor\PedidoController::class, 'estado']);
        // GPS del repartidor mientras lleva un pedido (además, una cada 3 s como máximo).
        Route::post('repartidor/ubicacion', [RastreoController::class, 'ubicacion']);
        Route::put('repartidor/meta', [Repartidor\GananciaController::class, 'meta']);
        Route::post('notificaciones/leidas', [NotificacionController::class, 'todasLeidas']);
        Route::post('notificaciones/{id}/leida', [NotificacionController::class, 'leida'])->whereNumber('id');
        // Activar o desactivar las notificaciones push en este navegador.
        Route::post('push/dispositivos', [PushController::class, 'guardar']);
        Route::delete('push/dispositivos', [PushController::class, 'borrar']);
        Route::post('pedidos/{pedido}/reportes', [ReporteProblemaController::class, 'store']);
    });

    // ----- Todo lo de un negocio: solo su dueño (si no, 404) -----
    Route::prefix('negocios/{negocio}')->middleware('dueno.negocio')->scopeBindings()->group(function () {
        Route::get('resumen', [Comerciante\ReporteController::class, 'resumen']);
        Route::get('reporte', [Comerciante\ReporteController::class, 'reporte']);
        Route::get('reporte-productos', [Comerciante\ReporteController::class, 'productos']);
        Route::get('productos', [Comerciante\ProductoController::class, 'index']);
        Route::get('pedidos', [Comerciante\PedidoController::class, 'index']);
        Route::get('pedidos/{pedido}', [Comerciante\PedidoController::class, 'show']);
        Route::get('registros', [Comerciante\RegistroController::class, 'index']);
        Route::get('resenas', [Comerciante\ResenaController::class, 'index']);
        Route::get('qr-cobro', [PagoQrController::class, 'verQrNegocio']);
        // Su link propio (/t/slug) y el afiche con QR.
        Route::get('link', [Comerciante\LinkController::class, 'show']);

        // Con foto (multipart). POST también para editar.
        Route::middleware('throttle:subidas')->group(function () {
            Route::post('/', [NegocioController::class, 'update']);
            Route::post('productos', [Comerciante\ProductoController::class, 'store']);
            Route::post('productos/{producto}', [Comerciante\ProductoController::class, 'update']);
            Route::post('qr-cobro', [PagoQrController::class, 'guardarQr']);
        });

        Route::middleware('throttle:escritura')->group(function () {
            Route::patch('abierto', [NegocioController::class, 'abierto']);
            Route::put('horario', [NegocioController::class, 'horario']);
            Route::patch('productos/{producto}/disponible', [Comerciante\ProductoController::class, 'disponible']);
            Route::patch('productos/{producto}/stock', [Comerciante\ProductoController::class, 'stock']);
            Route::delete('productos/{producto}', [Comerciante\ProductoController::class, 'destroy']);
            Route::delete('productos/{producto}/fotos/{imagen}', [Comerciante\ProductoController::class, 'borrarFoto'])->whereNumber('imagen');
            Route::post('productos/{producto}/fotos/{imagen}/portada', [Comerciante\ProductoController::class, 'portada'])->whereNumber('imagen');
            Route::put('pedidos/{pedido}/estado', [Comerciante\PedidoController::class, 'estado']);
            // Pago con QR: confirmar o rechazar el comprobante y marcar devoluciones.
            Route::post('pedidos/{pedido}/pago', [PagoQrController::class, 'revisar']);
            Route::post('pedidos/{pedido}/devolucion', [PagoQrController::class, 'devolucion']);
            Route::delete('qr-cobro', [PagoQrController::class, 'quitarQr']);
            Route::put('link', [Comerciante\LinkController::class, 'update']);
            Route::patch('pedidos/{pedido}/items/{item}/alistado', [Comerciante\PedidoController::class, 'alistado'])->whereNumber('item');
            Route::post('registros', [Comerciante\RegistroController::class, 'store']);
            Route::delete('registros/{registro}', [Comerciante\RegistroController::class, 'destroy']);
            Route::put('resenas/{resena}/respuesta', [Comerciante\ResenaController::class, 'responder'])->withoutScopedBindings();
        });
    });
});
