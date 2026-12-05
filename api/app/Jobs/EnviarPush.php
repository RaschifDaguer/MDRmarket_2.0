<?php

namespace App\Jobs;

use App\Models\Notificacion;
use App\Support\PushWeb;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;

/**
 * Manda como notificación push un aviso que se acaba de crear (ver
 * Notificacion::booted). Va en la cola para que la API responda sin esperar a
 * Google, Apple o Mozilla; la cola la atiende `php artisan queue:work`, que en
 * el servidor arranca solo (ver api/docker/entrypoint.sh).
 */
class EnviarPush implements ShouldQueue
{
    use Queueable;

    /** Si algo falla en el servidor (ej. la base), se intenta una vez más. Si falla un
     * servicio de push, no: se anota y listo (reintentar repetiría el aviso en los demás). */
    public int $tries = 2;

    public int $backoff = 5;

    public int $timeout = 30;

    /** Un aviso más viejo que esto ya no se manda (ej. si la cola estuvo parada): solo confundiría. */
    private const MINUTOS_MAXIMOS = 10;

    public function __construct(public int $notificacionId) {}

    public function handle(): void
    {
        $notificacion = Notificacion::find($this->notificacionId);
        if (! $notificacion || $notificacion->leida_en !== null) {
            return;
        }
        if ($notificacion->created_at?->lt(now()->subMinutes(self::MINUTOS_MAXIMOS))) {
            return;
        }

        PushWeb::enviar($notificacion);
    }
}
