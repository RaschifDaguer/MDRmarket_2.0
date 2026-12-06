<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Support\Catalogo;
use App\Support\LinkTienda;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * POST /api/tiendas/{id}/llegada-link — la app avisa que el cliente entró por
 * el link (o el afiche) de esa tienda. Sus pedidos a esa tienda pagan la
 * comisión del link durante unos días (ver LinkTienda). 404 si la tienda no
 * está en el catálogo.
 */
class LlegadaLinkController extends Controller
{
    public function __invoke(Request $request, int $id): JsonResponse
    {
        $negocio = Catalogo::tiendasVisibles()->findOrFail($id);
        LinkTienda::registrarLlegada($request->user(), $negocio);

        return response()->json(['tienda_id' => $negocio->id, 'dias' => LinkTienda::diasCliente()]);
    }
}
