<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\ProductoCatalogoResource;
use App\Http\Resources\TiendaResource;
use App\Support\Catalogo;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Favoritos: tiendas y productos que el usuario guarda con el corazón para
 * encontrarlos rápido. Solo se muestran los que el catálogo deja ver: una
 * tienda sancionada o un producto que dejó de venderse no salen en la lista,
 * pero vuelven solos cuando se habilitan otra vez.
 */
class FavoritoController extends Controller
{
    /** Cuántas tiendas (y cuántos productos) puede guardar cada usuario. */
    public const MAXIMO = 100;

    /** GET /api/favoritos — tiendas y productos, el último que guardó primero. */
    public function index(Request $request): JsonResponse
    {
        $idsTiendas = $this->ids($request, 'negocio_id');
        $tiendas = Catalogo::tiendasVisibles()
            ->with('categoria')
            ->withCount(['productos' => fn ($q) => $q->where('disponible', true)])
            ->whereIn('negocio.id', $idsTiendas)
            ->get()
            ->sortBy(fn ($tienda) => $idsTiendas->search($tienda->id))
            ->values();

        $idsProductos = $this->ids($request, 'producto_id');
        $productos = Catalogo::productosVisibles()
            ->whereIn('id', $idsProductos)
            ->get()
            ->sortBy(fn ($producto) => $idsProductos->search($producto->id))
            ->values();

        return response()->json([
            'tiendas' => TiendaResource::collection($tiendas),
            'productos' => ProductoCatalogoResource::collection($productos),
        ]);
    }

    /** PUT /api/favoritos/tiendas/{id} — si ya estaba guardada, no pasa nada. */
    public function guardarTienda(Request $request, int $id): JsonResponse
    {
        abort_unless(Catalogo::tiendasVisibles()->whereKey($id)->exists(), 404, 'Este negocio no está disponible.');

        return $this->guardar($request, 'negocio_id', $id, 'tienda');
    }

    /** PUT /api/favoritos/productos/{id} — si ya estaba guardado, no pasa nada. */
    public function guardarProducto(Request $request, int $id): JsonResponse
    {
        abort_unless(Catalogo::productosVisibles()->where('id', $id)->exists(), 404, 'Este producto ya no está disponible.');

        return $this->guardar($request, 'producto_id', $id, 'producto');
    }

    /** DELETE /api/favoritos/tiendas/{id} — si no estaba, tampoco da error. */
    public function quitarTienda(Request $request, int $id): JsonResponse
    {
        return $this->quitar($request, 'negocio_id', $id, 'tienda');
    }

    /** DELETE /api/favoritos/productos/{id} — si no estaba, tampoco da error. */
    public function quitarProducto(Request $request, int $id): JsonResponse
    {
        return $this->quitar($request, 'producto_id', $id, 'producto');
    }

    /** Los ids que guardó el usuario en esa columna, el más nuevo primero. */
    private function ids(Request $request, string $columna): Collection
    {
        return DB::table('favorito')
            ->where('usuario_id', $request->user()->id)
            ->whereNotNull($columna)
            ->orderByDesc('created_at')
            ->orderByDesc('id')
            ->pluck($columna);
    }

    private function guardar(Request $request, string $columna, int $id, string $tipo): JsonResponse
    {
        $usuarioId = $request->user()->id;
        $suyos = DB::table('favorito')->where('usuario_id', $usuarioId)->whereNotNull($columna);

        if (! (clone $suyos)->where($columna, $id)->exists() && $suyos->count() >= self::MAXIMO) {
            $plural = $tipo === 'tienda' ? 'tiendas' : 'productos';
            throw ValidationException::withMessages([
                $tipo => 'Ya tienes '.self::MAXIMO." {$plural} en favoritos. Quita alguno para guardar otro.",
            ]);
        }

        // La base no deja repetir (usuario, tienda) ni (usuario, producto).
        DB::table('favorito')->insertOrIgnore(['usuario_id' => $usuarioId, $columna => $id, 'created_at' => now()]);

        return response()->json(['tipo' => $tipo, 'id' => $id, 'favorito' => true]);
    }

    private function quitar(Request $request, string $columna, int $id, string $tipo): JsonResponse
    {
        DB::table('favorito')->where('usuario_id', $request->user()->id)->where($columna, $id)->delete();

        return response()->json(['tipo' => $tipo, 'id' => $id, 'favorito' => false]);
    }
}
