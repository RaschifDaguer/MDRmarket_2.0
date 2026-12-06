<?php

namespace App\Http\Controllers\Api\Comerciante;

use App\Http\Controllers\Controller;
use App\Models\Negocio;
use App\Support\LinkTienda;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * "Tu link" de la tienda (solo su dueño): la dirección para compartir, el
 * afiche con QR, la comisión de los pedidos que llegan por ahí y lo que le
 * trajo este mes.
 */
class LinkController extends Controller
{
    /** GET /api/negocios/{negocio}/link — la primera vez arma el link con el nombre de la tienda. */
    public function show(Negocio $negocio): JsonResponse
    {
        return response()->json($this->datos($negocio));
    }

    /** PUT /api/negocios/{negocio}/link — cambiar el nombre del link (el anterior deja de funcionar). */
    public function update(Request $request, Negocio $negocio): JsonResponse
    {
        $datos = $request->validate(['slug' => ['required', 'string', 'max:60']], [
            'slug.required' => 'Escribe cómo quieres que termine tu link.',
        ]);
        LinkTienda::cambiarSlug($negocio, $datos['slug']);

        return response()->json($this->datos($negocio->refresh()));
    }

    private function datos(Negocio $negocio): array
    {
        $url = LinkTienda::url($negocio);

        return [
            'slug' => LinkTienda::slug($negocio),
            'url' => $url,
            'url_afiche' => $url.'/afiche',
            // Solo funciona con la tienda aprobada (y sin sanción), como en el catálogo.
            'disponible' => LinkTienda::tiendaDe($negocio->slug) !== null,
            'comision_pct' => LinkTienda::comisionNormalPct(),
            'comision_link_pct' => LinkTienda::comisionLinkPct(),
            'dias' => LinkTienda::diasCliente(),
            'este_mes' => LinkTienda::resumenDelMes($negocio),
        ];
    }
}
