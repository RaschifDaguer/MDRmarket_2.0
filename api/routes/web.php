<?php

use App\Http\Controllers\Admin\DocumentoArchivoController;
use App\Http\Controllers\Admin\PagoQrArchivoController;
use App\Http\Controllers\EliminarCuentaController;
use App\Http\Controllers\TiendaLinkController;
use App\Support\Privacidad;
use App\Support\Terminos;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return view('welcome');
});

// Términos y condiciones (el mismo texto que la app pide aceptar al crear la cuenta).
Route::get('terminos', fn () => view('terminos', ['terminos' => Terminos::datos()]))->name('terminos');
// Política de privacidad (Google Play pide esta dirección pública).
Route::get('privacidad', fn () => view('privacidad', ['privacidad' => Privacidad::datos()]))->name('privacidad');

// Eliminar la cuenta desde la web (lo pide Google Play): mismo proceso que DELETE /api/me.
Route::get('eliminar-cuenta', [EliminarCuentaController::class, 'formulario'])->name('cuenta.eliminar.formulario');
Route::post('eliminar-cuenta', [EliminarCuentaController::class, 'eliminar'])
    ->middleware('throttle:eliminar-cuenta')
    ->name('cuenta.eliminar');

// Link propio de cada tienda (lleva a la tienda en la app) y su afiche con QR para imprimir.
Route::get('t/{slug}', [TiendaLinkController::class, 'abrir'])->where('slug', '[A-Za-z0-9-]{1,60}')->name('tienda.link');
Route::get('t/{slug}/afiche', [TiendaLinkController::class, 'afiche'])->where('slug', '[A-Za-z0-9-]{1,60}')->name('tienda.afiche');

// El panel de administración vive en /admin (Filament, ver AdminPanelProvider).
// "login" es a donde Laravel manda a quien no tiene sesión: al ingreso del panel.
Route::redirect('login', '/admin/login')->name('login');
// Fotos privadas de documentos: solo para administradores con sesión abierta.
Route::get('panel/documentos/{documento}/archivo', DocumentoArchivoController::class)
    ->name('panel.documento.archivo');
// Pago con QR: comprobantes y QR de cobro de las tiendas (también solo administradores).
Route::get('panel/pedidos/{pedido}/comprobante', [PagoQrArchivoController::class, 'comprobante'])
    ->name('panel.pedido.comprobante');
Route::get('panel/negocios/{negocio}/qr-cobro', [PagoQrArchivoController::class, 'qrCobro'])
    ->name('panel.negocio.qr-cobro');
