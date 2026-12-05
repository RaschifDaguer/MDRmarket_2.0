<?php

namespace App\Models;

use App\Jobs\EnviarPush;
use App\Support\PushWeb;
use Illuminate\Database\Eloquent\Model;

/** Aviso para un usuario (negocio aprobado, pedido nuevo…). */
class Notificacion extends Model
{
    protected $table = 'notificacion';

    // Solo tiene created_at.
    public const UPDATED_AT = null;

    protected $fillable = ['usuario_id', 'pedido_id', 'tipo', 'titulo', 'cuerpo', 'datos', 'leida_en'];

    protected function casts(): array
    {
        return [
            'datos' => 'array',
            'leida_en' => 'datetime',
        ];
    }

    /**
     * Cada aviso nuevo también sale como notificación push a los navegadores
     * donde el usuario la activó. Se manda después de guardar todo (si el
     * pedido falla y se deshace, no sale nada) y desde la cola (ver EnviarPush).
     */
    protected static function booted(): void
    {
        static::created(function (Notificacion $notificacion) {
            if (PushWeb::activo() && Dispositivo::where('usuario_id', $notificacion->usuario_id)->exists()) {
                EnviarPush::dispatch($notificacion->id)->afterCommit();
            }
        });
    }

    /** Atajo para avisar algo a un usuario. */
    public static function avisar(int $usuarioId, string $tipo, string $titulo, ?string $cuerpo = null, ?int $pedidoId = null): void
    {
        static::create([
            'usuario_id' => $usuarioId,
            'pedido_id' => $pedidoId,
            'tipo' => $tipo,
            'titulo' => $titulo,
            'cuerpo' => $cuerpo,
        ]);
    }
}
