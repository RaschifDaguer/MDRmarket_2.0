<?php

use App\Models\Usuario;
use App\Support\Bitacora;
use App\Support\PagoQr;
use App\Support\VencimientoPedidos;
use App\Support\Vencimientos;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schedule;
use Minishlink\WebPush\VAPID;

// Pedidos que nadie atendió a tiempo: rechaza los nuevos que la tienda no
// respondió (o cuyo pago con QR no revisó), cancela los QR que no se pagaron
// y los listos que ningún repartidor tomó (ver VencimientoPedidos). Lo corre solo el programador
// (abajo); también a mano:
//   php artisan pedidos:vencer
Artisan::command('pedidos:vencer', function () {
    $hechos = VencimientoPedidos::ejecutar();
    if (array_sum($hechos) > 0) {
        $this->info("Rechazados sin respuesta: {$hechos['rechazados']}. Cancelados sin pago QR: {$hechos['sin_pago']}. "
            ."Rechazados sin revisar el pago: {$hechos['sin_revision']}. Cancelados sin repartidor: {$hechos['cancelados']}.");
    }

    return 0;
})->purpose('Rechaza o cancela los pedidos que nadie atendió a tiempo');

// Claves para las notificaciones push en el navegador (Web Push). Se crean UNA
// sola vez y se copian al .env del servidor: si se cambian, los navegadores que
// ya las activaron dejan de recibir hasta que abran la app de nuevo.
//   php artisan push:claves
Artisan::command('push:claves', function () {
    $claves = VAPID::createVapidKeys();
    $this->line('Copia estas dos líneas al .env (en el servidor: servidor/.env) y reinicia la API:');
    $this->newLine();
    $this->line('VAPID_PUBLIC_KEY='.$claves['publicKey']);
    $this->line('VAPID_PRIVATE_KEY='.$claves['privateKey']);
    $this->newLine();
    $this->warn('La clave privada es secreta: no la subas al repositorio.');

    return 0;
})->purpose('Crea las claves para las notificaciones push en el navegador');

// Documentos con vencimiento (licencia de conducir, SOAT, permisos de licorerías
// y farmacias): avisa a quien le vencen pronto o ya vencieron y desconecta a los
// repartidores que siguen en línea con uno vencido (ver Vencimientos). Cada
// documento se avisa una sola vez. Lo corre solo el programador (abajo);
// también a mano:
//   php artisan documentos:vencimientos
Artisan::command('documentos:vencimientos', function () {
    $hechos = Vencimientos::ejecutar();
    if (array_sum($hechos) > 0) {
        $this->info("Avisos de documentos por vencer: {$hechos['por_vencer']}. Avisos de documentos vencidos: {$hechos['vencidos']}. "
            ."Repartidores desconectados: {$hechos['desconectados']}.");
    }

    return 0;
})->purpose('Avisa de los documentos por vencer o vencidos y desconecta a los repartidores con uno vencido');

// Fotos de los comprobantes de pago con QR: se borran a los días de terminar
// el pedido (configuracion.dias_guardar_comprobantes, ver PagoQr). También a mano:
//   php artisan pagos:comprobantes
Artisan::command('pagos:comprobantes', function () {
    $borrados = PagoQr::limpiarComprobantes();
    if ($borrados > 0) {
        $this->info("Comprobantes borrados: {$borrados}.");
    }

    return 0;
})->purpose('Borra las fotos de los comprobantes de pago de los pedidos que terminaron hace días');

// Tareas automáticas. Las corre `php artisan schedule:work`, que el contenedor
// de la API arranca solo (docker/entrypoint.sh, variable TAREAS_AUTOMATICAS).
// Cada 15 segundos: con un plazo de 1 minuto, el pedido se rechaza entre los
// 60 y los 75 segundos. Sin superponerse si una pasada tarda.
Schedule::command('pedidos:vencer')->everyFifteenSeconds()->withoutOverlapping(5);

// Una vez al día a las 12:00 UTC = 08:00 en Bolivia (la hora del programador es UTC).
Schedule::command('documentos:vencimientos')->dailyAt('12:00')->withoutOverlapping();
Schedule::command('pagos:comprobantes')->dailyAt('12:30')->withoutOverlapping();

// Da permiso de administrador (panel /admin) a una cuenta ya registrada en la app.
//   php artisan mdr:admin correo@ejemplo.com
//   php artisan mdr:admin correo@ejemplo.com --quitar
Artisan::command('mdr:admin {email} {--quitar : Quita el permiso en vez de darlo}', function (string $email) {
    $usuario = Usuario::where('email', $email)->first();
    if (! $usuario) {
        $this->error("No existe una cuenta con el correo {$email}. Regístrala primero desde la app.");

        return 1;
    }

    DB::transaction(function () use ($usuario) {
        $usuario->forceFill(['es_admin' => ! $this->option('quitar')])->save();
        // Queda en la bitácora sin administrador ("Tarea automática"): se hizo desde la consola del servidor.
        Bitacora::anotar(
            $usuario->es_admin ? 'admin_otorgado' : 'admin_quitado',
            'usuario',
            $usuario->id,
            "{$usuario->nombre_completo} ({$usuario->email}). Desde la consola (mdr:admin)",
        );
    });
    $this->info($usuario->es_admin
        ? "{$usuario->nombre_completo} ya es administrador. Entra en /admin con su correo y contraseña."
        : "{$usuario->nombre_completo} ya no es administrador.");

    return 0;
})->purpose('Dar o quitar permiso de administrador a una cuenta');
