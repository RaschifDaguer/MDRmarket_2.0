<?php

namespace App\Http\Resources;

use App\Models\Negocio;
use App\Support\Archivos;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * Negocio tal como lo ve el cliente (sin NIT ni datos del dueño).
 *
 * @mixin Negocio
 */
class TiendaResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'nombre' => $this->nombre,
            'descripcion' => $this->descripcion,
            'categoria' => $this->whenLoaded('categoria', fn () => $this->categoria ? [
                'id' => $this->categoria->id,
                'nombre' => $this->categoria->nombre,
                'icono' => $this->categoria->icono,
            ] : null),
            'logo_url' => Archivos::url($this->logo_url),
            'telefono' => $this->telefono,
            'direccion' => $this->direccion,
            'referencia' => $this->referencia,
            'latitud' => $this->latitud,
            'longitud' => $this->longitud,
            'abierto' => (bool) $this->abierto,
            // Se le puede pagar con QR (subió el QR de cobro de su banco).
            'acepta_qr' => filled($this->qr_cobro_url),
            'rating_promedio' => $this->rating_promedio,
            'total_resenas' => (int) $this->total_resenas,
            'tiempo_preparacion_min' => $this->tiempo_preparacion_min,
            'pedido_minimo' => $this->pedido_minimo,
            'total_productos' => $this->whenCounted('productos'),
            // Solo si el cliente mandó su ubicación: envío "desde", distancia y tiempo estimado.
            'envio' => $this->when(array_key_exists('envio', $this->resource->getAttributes()), fn () => $this->resource->getAttribute('envio')),
            'horarios' => $this->whenLoaded('horarios', fn () => $this->horarios->map(fn ($h) => [
                'dia_semana' => $h->dia_semana,
                'hora_apertura' => substr($h->hora_apertura, 0, 5),
                'hora_cierre' => substr($h->hora_cierre, 0, 5),
            ])),
        ];
    }
}
