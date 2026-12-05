<?php

namespace App\Support;

use App\Models\Negocio;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Query\Builder as QueryBuilder;
use Illuminate\Support\Facades\DB;

/**
 * Qué tiendas y productos puede ver un cliente. La misma regla sirve para el
 * catálogo y para los favoritos, así nunca se ve algo que el catálogo oculta.
 */
final class Catalogo
{
    /** Negocios aprobados y sin sanción vigente. */
    public static function tiendasVisibles(): Builder
    {
        return Negocio::query()
            ->where('estado_verificacion', 'aprobado')
            ->whereRaw('fn_negocio_sancionado(negocio.id) = 0');
    }

    /**
     * Productos del catálogo (la vista ya deja solo los disponibles de negocios
     * visibles), sin los que necesitan un permiso que el negocio tiene vencido.
     */
    public static function productosVisibles(): QueryBuilder
    {
        return PermisosNegocio::sinPermisosVencidos(DB::table('v_catalogo_producto'));
    }
}
