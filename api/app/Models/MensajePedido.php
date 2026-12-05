<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Un mensaje del chat de un pedido (ver App\Support\ChatPedido). */
class MensajePedido extends Model
{
    protected $table = 'mensaje_pedido';

    // Solo tiene created_at: un mensaje no se edita.
    public const UPDATED_AT = null;

    protected $fillable = ['pedido_id', 'usuario_id', 'rol', 'texto'];

    public function pedido(): BelongsTo
    {
        return $this->belongsTo(Pedido::class);
    }
}
