<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Negocio;
use App\Models\Pedido;
use App\Support\PagoQr;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * Fotos privadas del pago con QR para el panel: el comprobante de un pedido y
 * el QR de cobro de un negocio. Solo las ve un administrador con sesión
 * abierta en el panel (para revisar reportes de pagos).
 */
class PagoQrArchivoController extends Controller
{
    /** GET /panel/pedidos/{pedido}/comprobante */
    public function comprobante(Request $request, Pedido $pedido): StreamedResponse
    {
        return $this->imagen($request, $pedido->comprobante_url);
    }

    /** GET /panel/negocios/{negocio}/qr-cobro */
    public function qrCobro(Request $request, Negocio $negocio): StreamedResponse
    {
        return $this->imagen($request, $negocio->qr_cobro_url);
    }

    private function imagen(Request $request, ?string $ruta): StreamedResponse
    {
        abort_unless($request->user()?->es_admin, 403);
        abort_unless(PagoQr::existe($ruta), 404);

        return Storage::disk(config('filesystems.privado_disk'))->response($ruta, null, ['Cache-Control' => 'private, max-age=600']);
    }
}
