<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Lo que entra y sale del saldo MDR de un usuario (ver App\Support\Saldo).
 * Solo se crean filas, nunca se cambian: es el historial del saldo.
 */
class MovimientoSaldo extends Model
{
    protected $table = 'movimiento_saldo';

    public const UPDATED_AT = null;

    /** Código del tipo => cómo se lee en el panel. */
    public const TIPOS = [
        'invitacion' => 'Invitación',
        'regalo' => 'Regalo de MDR Market',
        'cashback' => 'Vuelto de un pedido',
        'pago' => 'Pago de un pedido',
        'devolucion' => 'Devolución',
    ];

    protected $fillable = [
        'usuario_id',
        'tipo',
        'monto',
        'saldo_despues',
        'descripcion',
        'pedido_id',
        'referido_id',
        'creado_por',
    ];

    protected function casts(): array
    {
        return [
            'monto' => 'decimal:2',
            'saldo_despues' => 'decimal:2',
        ];
    }

    public function usuario(): BelongsTo
    {
        return $this->belongsTo(Usuario::class)->withTrashed();
    }
}
