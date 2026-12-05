<?php

namespace App\Jobs;

use App\Models\MensajePedido;
use App\Support\ChatPedido;
use App\Support\PushWeb;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Str;

/**
 * Avisa por notificación push que llegó un mensaje al chat de un pedido. Se
 * encola unos segundos después del mensaje (ver ChatController): si la otra
 * persona tenía el chat abierto, ya lo leyó y no se le manda nada.
 */
class EnviarAvisoChat implements ShouldQueue
{
    use Queueable;

    public int $tries = 2;

    public int $backoff = 5;

    public int $timeout = 30;

    /** Un mensaje más viejo que esto ya no se avisa (ej. si la cola estuvo parada). */
    private const MINUTOS_MAXIMOS = 10;

    public function __construct(public int $mensajeId, public int $usuarioId) {}

    public function handle(): void
    {
        $mensaje = MensajePedido::with('pedido')->find($this->mensajeId);
        if (! $mensaje || ! $mensaje->pedido || $mensaje->created_at?->lt(now()->subMinutes(self::MINUTOS_MAXIMOS))) {
            return;
        }
        $pedido = $mensaje->pedido;

        // Ya no participa (ej. el repartidor soltó el pedido) o ya lo leyó.
        if (! in_array($this->usuarioId, ChatPedido::participantes($pedido), true)
            || ChatPedido::ultimoLeido($pedido->id, $this->usuarioId) >= $mensaje->id) {
            return;
        }
        // Si después escribieron otro, se avisa ese (y no uno por cada mensaje).
        $hayMasNuevo = MensajePedido::where('pedido_id', $pedido->id)
            ->where('id', '>', $mensaje->id)
            ->where('usuario_id', '<>', $this->usuarioId)
            ->exists();
        if ($hayMasNuevo) {
            return;
        }

        $nombres = ChatPedido::nombres($pedido);
        $autor = ChatPedido::formato($mensaje, $pedido, $nombres, $this->usuarioId)['autor'];
        $sinLeer = ChatPedido::sinLeer($pedido, $this->usuarioId);

        PushWeb::enviarA($this->usuarioId, [
            'id' => 'chat-'.$mensaje->id,
            'tipo' => 'chat_mensaje',
            'titulo' => trim($autor.' · Pedido #'.$pedido->id),
            'cuerpo' => ($sinLeer > 1 ? "($sinLeer mensajes) " : '').Str::limit($mensaje->texto, 140),
            'ruta' => '/chat/'.$pedido->id,
            // Los mensajes del mismo pedido se reemplazan en el celular en vez de juntarse.
            'tag' => 'chat-'.$pedido->id,
            'fecha' => $mensaje->created_at?->toIso8601String(),
        ], [
            'TTL' => 1800,
            'urgency' => 'high',
            'topic' => 'chat'.$pedido->id,
        ]);
    }
}
