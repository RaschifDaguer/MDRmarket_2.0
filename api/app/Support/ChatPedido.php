<?php

namespace App\Support;

use App\Models\MensajePedido;
use App\Models\Pedido;
use App\Models\Usuario;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Chat de un pedido (requisito RF12). Participan el cliente, el dueño de la
 * tienda y el repartidor que lo lleva (desde que lo acepta; si lo suelta, deja
 * de verlo). Se escribe mientras el pedido está en curso; cuando termina queda
 * solo para leer, y la base lo borra a los 90 días (evento ev_limpiar_chats).
 */
final class ChatPedido
{
    /** Mensajes que se mandan como mucho en una respuesta. */
    public const MAXIMO_MENSAJES = 100;

    /** Con qué papel participa el usuario: 'cliente', 'comerciante', 'repartidor' o null si no participa. */
    public static function rol(Pedido $pedido, int $usuarioId): ?string
    {
        $pedido->loadMissing('negocio:id,usuario_id,nombre');

        return match (true) {
            (int) $pedido->comprador_id === $usuarioId => 'cliente',
            (int) $pedido->negocio?->usuario_id === $usuarioId => 'comerciante',
            $pedido->repartidor_id !== null && (int) $pedido->repartidor_id === $usuarioId => 'repartidor',
            default => null,
        };
    }

    /**
     * Se puede escribir mientras el pedido está en curso, y también si se
     * canceló con un pago con QR por devolver (para acordar la devolución).
     */
    public static function abierto(Pedido $pedido): bool
    {
        return in_array($pedido->estado, Pedido::ESTADOS_ACTIVOS, true) || $pedido->estado_pago === 'por_devolver';
    }

    /** @return array<string, int> rol => id de usuario de quienes participan hoy. */
    public static function participantes(Pedido $pedido): array
    {
        $pedido->loadMissing('negocio:id,usuario_id,nombre');

        return array_filter([
            'cliente' => (int) $pedido->comprador_id,
            'comerciante' => (int) $pedido->negocio?->usuario_id,
            'repartidor' => $pedido->repartidor_id !== null ? (int) $pedido->repartidor_id : 0,
        ]);
    }

    /**
     * Cómo se ve cada uno en el chat. Del cliente y del repartidor, solo el
     * nombre y la inicial del apellido; de la tienda, su nombre.
     *
     * @return array{cliente: string, comerciante: string, repartidor: ?string}
     */
    public static function nombres(Pedido $pedido): array
    {
        $pedido->loadMissing(['negocio:id,usuario_id,nombre', 'comprador', 'repartidor']);

        return [
            'cliente' => self::nombreCorto($pedido->comprador),
            'comerciante' => (string) $pedido->negocio?->nombre,
            'repartidor' => $pedido->repartidor_id !== null ? self::nombreCorto($pedido->repartidor) : null,
        ];
    }

    /** Mensajes de los demás que el usuario todavía no leyó. */
    public static function sinLeer(Pedido $pedido, int $usuarioId): int
    {
        return MensajePedido::where('pedido_id', $pedido->id)
            ->where('usuario_id', '<>', $usuarioId)
            ->where('id', '>', self::ultimoLeido($pedido->id, $usuarioId))
            ->count();
    }

    public static function ultimoLeido(int $pedidoId, int $usuarioId): int
    {
        return (int) DB::table('chat_lectura')
            ->where('pedido_id', $pedidoId)
            ->where('usuario_id', $usuarioId)
            ->value('ultimo_leido_id');
    }

    /** Hasta dónde leyó alguno de los demás (para el "Visto" de los mensajes propios). */
    public static function vistoPorOtros(Pedido $pedido, int $usuarioId): int
    {
        $otros = array_values(array_diff(self::participantes($pedido), [$usuarioId]));

        return (int) DB::table('chat_lectura')
            ->where('pedido_id', $pedido->id)
            ->whereIn('usuario_id', $otros)
            ->max('ultimo_leido_id');
    }

    /** Anota que el usuario leyó hasta ese mensaje (nunca hacia atrás). */
    public static function marcarLeido(int $pedidoId, int $usuarioId, int $hasta): void
    {
        DB::statement(
            'INSERT INTO chat_lectura (pedido_id, usuario_id, ultimo_leido_id) VALUES (?, ?, ?)
             ON DUPLICATE KEY UPDATE ultimo_leido_id = GREATEST(ultimo_leido_id, VALUES(ultimo_leido_id))',
            [$pedidoId, $usuarioId, $hasta]
        );
    }

    /** Un mensaje para la app. */
    public static function formato(MensajePedido $mensaje, Pedido $pedido, array $nombres, int $usuarioId): array
    {
        // Si el pedido cambió de repartidor, los mensajes del anterior no llevan el nombre del nuevo.
        $autor = $mensaje->rol === 'repartidor' && (int) $mensaje->usuario_id !== (int) $pedido->repartidor_id
            ? 'Repartidor anterior'
            : ($nombres[$mensaje->rol] ?? '');

        return [
            'id' => $mensaje->id,
            'rol' => $mensaje->rol,
            'autor' => $autor,
            'texto' => $mensaje->texto,
            'mio' => (int) $mensaje->usuario_id === $usuarioId,
            'fecha' => $mensaje->created_at?->toIso8601String(),
        ];
    }

    private static function nombreCorto(?Usuario $usuario): string
    {
        if (! $usuario) {
            return '';
        }
        $inicial = Str::upper(Str::substr(trim((string) $usuario->apellido), 0, 1));

        return trim($usuario->nombre.($inicial !== '' ? " $inicial." : ''));
    }
}
