<?php

use App\Http\Controllers\Admin\DocumentoArchivoController;
use App\Http\Controllers\EliminarCuentaController;
use App\Http\Controllers\PagoQrController;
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

// El panel de administración vive en /admin (Filament, ver AdminPanelProvider).
// "login" es a donde Laravel manda a quien no tiene sesión: al ingreso del panel.
Route::redirect('login', '/admin/login')->name('login');
// Fotos privadas de documentos: solo para administradores con sesión abierta.
Route::get('panel/documentos/{documento}/archivo', DocumentoArchivoController::class)
    ->name('panel.documento.archivo');

// Pasarela de pago de PRUEBA: la abre el QR de un pedido (ver App\Support\CobroQr).
Route::middleware('throttle:escritura')->group(function () {
    Route::get('pago-qr/{referencia}', [PagoQrController::class, 'ver'])->name('pago-qr.ver');
    Route::post('pago-qr/{referencia}', [PagoQrController::class, 'pagar'])->name('pago-qr.pagar');
});
