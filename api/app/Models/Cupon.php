<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

/**
 * Cupón de descuento que crea el administrador. Lo paga MDR Market, no la
 * tienda (ver App\Support\Cupones). Cuenta como usado mientras su pedido no
 * esté cancelado ni rechazado.
 */
class Cupon extends Model
{
    protected $table = 'cupon';

    protected $fillable = [
        'codigo',
        'descripcion',
        'tipo',
        'valor',
        'tope',
        'compra_minima',
        'solo_primer_pedido',
        'negocio_id',
        'usos_maximos',
        'usos_por_usuario',
        'inicia_en',
        'vence_en',
        'activo',
        'creado_por',
    ];

    protected function casts(): array
    {
        return [
            'valor' => 'decimal:2',
            'tope' => 'decimal:2',
            'compra_minima' => 'decimal:2',
            'solo_primer_pedido' => 'boolean',
            'usos_maximos' => 'integer',
            'usos_por_usuario' => 'integer',
            'inicia_en' => 'datetime',
            'vence_en' => 'datetime',
            'activo' => 'boolean',
        ];
    }

    /** Siempre en mayúsculas y sin espacios: "bienvenido 10" -> "BIENVENIDO10". */
    public function setCodigoAttribute(?string $valor): void
    {
        $this->attributes['codigo'] = $valor === null ? null : mb_strtoupper(preg_replace('/\s+/', '', $valor));
    }

    public function negocio(): BelongsTo
    {
        return $this->belongsTo(Negocio::class);
    }

    public function pedidos(): HasMany
    {
        return $this->hasMany(Pedido::class);
    }

    /** Pedidos que lo usaron y siguen en pie (sin cancelados ni rechazados). */
    public function usos(): HasMany
    {
        return $this->pedidos()->whereNotIn('estado', ['cancelado', 'rechazado']);
    }

    public function scopeConUsos(Builder $query): void
    {
        $query->withCount(['pedidos as usos_count' => fn ($q) => $q->whereNotIn('estado', ['cancelado', 'rechazado'])]);
    }
}
