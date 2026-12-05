<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Jobs\EnviarAvisoChat;
use App\Models\Dispositivo;
use App\Models\MensajePedido;
use App\Models\Pedido;
use App\Support\ChatPedido;
use App\Support\PushWeb;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Chat del pedido entre el cliente, la tienda y el repartidor (ver
 * ChatPedido). La app lo consulta cada pocos segundos mientras está abierto;
 * con la app cerrada, cada mensaje llega como notificación push.
 */
class ChatController extends Controller
{
    /** Espera antes de mandar la notificación: si la otra persona tiene el chat abierto, ya lo leyó y no hace falta. */
    public const SEGUNDOS_ANTES_DEL_AVISO = 5;

    /**
     * GET /api/pedidos/{pedido}/mensajes?despues={id} — los últimos mensajes
     * (o solo los nuevos, después de ese id). Los marca como leídos.
     */
    public function index(Request $request, Pedido $pedido): JsonResponse
    {
        $yo = (int) $request->user()->id;
        abort_unless(ChatPedido::rol($pedido, $yo), 404);
        $despues = (int) ($request->validate(['despues' => ['nullable', 'integer', 'min:0']])['despues'] ?? 0);

        $mensajes = MensajePedido::where('pedido_id', $pedido->id)
            ->when(
                $despues > 0,
                fn ($q) => $q->where('id', '>', $despues)->oldest('id'),
                fn ($q) => $q->latest('id'),
            )
            ->limit(ChatPedido::MAXIMO_MENSAJES)
            ->get()
            ->sortBy('id')
            ->values();

        if ($mensajes->isNotEmpty()) {
            ChatPedido::marcarLeido($pedido->id, $yo, (int) $mensajes->last()->id);
        }

        return response()->json($this->chat($pedido, $yo, $mensajes));
    }

    /** POST /api/pedidos/{pedido}/mensajes — escribe en el chat (mientras el pedido está en curso). */
    public function store(Request $request, Pedido $pedido): JsonResponse
    {
        $yo = (int) $request->user()->id;
        $rol = ChatPedido::rol($pedido, $yo);
        abort_unless($rol, 404);

        $datos = $request->validate(['texto' => ['required', 'string', 'max:500']], [
            'texto.required' => 'Escribe un mensaje.',
            'texto.max' => 'El mensaje es muy largo (hasta 500 letras).',
        ]);
        // Sin más de una línea en blanco seguida.
        $texto = preg_replace("/\n{3,}/", "\n\n", str_replace("\r\n", "\n", $datos['texto']));

        $mensaje = DB::transaction(function () use ($pedido, $yo, $rol, $texto) {
            // Se bloquea el pedido: si justo lo entregan o lo cancelan, el mensaje ya no entra.
            $pedido = Pedido::lockForUpdate()->findOrFail($pedido->id);
            if (! ChatPedido::abierto($pedido)) {
                throw ValidationException::withMessages([
                    'texto' => 'Este pedido ya terminó: el chat queda solo para leer.',
                ]);
            }

            $mensaje = MensajePedido::create(['pedido_id' => $pedido->id, 'usuario_id' => $yo, 'rol' => $rol, 'texto' => $texto]);
            ChatPedido::marcarLeido($pedido->id, $yo, $mensaje->id);

            return $mensaje;
        });

        $this->avisar($pedido, $mensaje, $yo);

        $pedido->refresh();

        return response()->json(
            ChatPedido::formato($mensaje->refresh(), $pedido, ChatPedido::nombres($pedido), $yo),
            201
        );
    }

    /** A los demás participantes, como notificación push (desde la cola, unos segundos después). */
    private function avisar(Pedido $pedido, MensajePedido $mensaje, int $yo): void
    {
        if (! PushWeb::activo()) {
            return;
        }
        $otros = array_values(array_unique(array_diff(ChatPedido::participantes($pedido), [$yo])));
        $conAvisos = Dispositivo::whereIn('usuario_id', $otros)->distinct()->pluck('usuario_id');

        foreach ($conAvisos as $usuarioId) {
            EnviarAvisoChat::dispatch($mensaje->id, (int) $usuarioId)
                ->delay(now()->addSeconds(self::SEGUNDOS_ANTES_DEL_AVISO));
        }
    }

    private function chat(Pedido $pedido, int $yo, $mensajes): array
    {
        $nombres = ChatPedido::nombres($pedido);

        return [
            'pedido_id' => $pedido->id,
            'estado' => $pedido->estado,
            'mi_rol' => ChatPedido::rol($pedido, $yo),
            'abierto' => ChatPedido::abierto($pedido),
            'participantes' => $nombres,
            // Mis mensajes con id hasta este ya los vio alguien más ("Visto").
            'visto_hasta' => ChatPedido::vistoPorOtros($pedido, $yo),
            'mensajes' => $mensajes->map(fn (MensajePedido $m) => ChatPedido::formato($m, $pedido, $nombres, $yo))->all(),
        ];
    }
}
