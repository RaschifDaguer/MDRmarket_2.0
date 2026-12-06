<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Support\Catalogo;
use App\Support\Cupones;
use App\Support\Saldo;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Saldo MDR y cupones del cliente (los paga MDR Market, ver Saldo y Cupones):
 * ver su saldo y su código para invitar, poner el código de quien lo invitó y
 * revisar un cupón en el checkout antes de pedir.
 */
class SaldoController extends Controller
{
    /** GET /api/saldo */
    public function show(Request $request): JsonResponse
    {
        return response()->json(Saldo::datos($request->user()));
    }

    /** POST /api/saldo/invitacion { codigo } — el código de quien lo invitó. 422 en "codigo". */
    public function invitacion(Request $request): JsonResponse
    {
        $datos = $request->validate(['codigo' => ['required', 'string', 'max:12']],
            ['codigo.required' => 'Escribe el código de quien te invitó.']);
        Saldo::ponerInvitacion($request->user(), $datos['codigo']);

        return response()->json(Saldo::datos($request->user()));
    }

    /**
     * POST /api/cupones/validar { codigo, negocio_id, subtotal } — para el
     * checkout: si el cupón sirve y cuánto descuenta. Al pedir se vuelve a
     * revisar con el valor real de los productos. 422 en "cupon".
     */
    public function validarCupon(Request $request): JsonResponse
    {
        $datos = $request->validate([
            'codigo' => ['required', 'string', 'max:30'],
            'negocio_id' => ['required', 'integer'],
            'subtotal' => ['required', 'numeric', 'min:0', 'max:1000000'],
        ], ['codigo.required' => 'Escribe el código del cupón.']);

        $negocio = Catalogo::tiendasVisibles()->findOrFail($datos['negocio_id']);
        $cupon = Cupones::buscar($datos['codigo']);
        $descuento = Cupones::descuento($cupon, $request->user(), $negocio, (float) $datos['subtotal']);

        return response()->json([
            'codigo' => $cupon->codigo,
            'descripcion' => $cupon->descripcion,
            'texto' => Cupones::texto($cupon),
            'descuento' => number_format($descuento, 2, '.', ''),
        ]);
    }
}
