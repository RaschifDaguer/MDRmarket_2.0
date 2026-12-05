<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\NegocioResource;
use App\Http\Resources\PedidoResource;
use App\Models\Negocio;
use App\Models\Pedido;
use App\Support\PagoQr;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * Pago con QR (ver App\Support\PagoQr): el QR de cobro de la tienda, el
 * comprobante que envía el cliente y la revisión de la tienda.
 * Las fotos se devuelven solo a quien le toca verlas, nunca por una URL pública.
 */
class PagoQrController extends Controller
{
    private const MENSAJES_FOTO = [
        'imagen.required' => 'Elige la imagen.',
        'imagen.mimes' => 'Sube una imagen JPG, PNG o WEBP.',
        'imagen.max' => 'La imagen no puede pesar más de 5 MB.',
        'imagen.uploaded' => 'No se pudo subir la imagen. Prueba con otra.',
    ];

    // ---------- La tienda y su QR de cobro (solo el dueño, ver routes/api.php) ----------

    /** GET /api/negocios/{negocio}/qr-cobro — la imagen del QR que subió la tienda. */
    public function verQrNegocio(Negocio $negocio): StreamedResponse
    {
        return $this->imagen($negocio->qr_cobro_url);
    }

    /**
     * POST /api/negocios/{negocio}/qr-cobro — sube o cambia el QR de cobro
     * (multipart: imagen, titular y, si quiere, el banco). 422 si la imagen no
     * tiene un QR que se pueda leer.
     */
    public function guardarQr(Request $request, Negocio $negocio): NegocioResource
    {
        $datos = $request->validate([
            'imagen' => ['required', 'file', 'mimes:'.PagoQr::FORMATOS, 'max:5120'],
            'titular' => ['required', 'string', 'min:3', 'max:120'],
            'banco' => ['nullable', 'string', 'max:60'],
        ], self::MENSAJES_FOTO + [
            'titular.required' => 'Escribe a nombre de quién sale el QR (como lo muestra tu banco).',
            'titular.min' => 'Escribe el nombre completo, como lo muestra tu banco.',
        ]);

        $negocio = PagoQr::guardarQr($negocio, $request->file('imagen'), $this->texto($datos['banco'] ?? null), trim($datos['titular']));

        return new NegocioResource($negocio);
    }

    /** DELETE /api/negocios/{negocio}/qr-cobro — deja de recibir pagos con QR. */
    public function quitarQr(Negocio $negocio): NegocioResource
    {
        PagoQr::quitarQr($negocio);

        return new NegocioResource($negocio->refresh());
    }

    /**
     * POST /api/negocios/{negocio}/pedidos/{pedido}/pago — la tienda revisó en
     * su banco: {"llego": true} confirma el pago y acepta el pedido;
     * {"llego": false, "motivo": "..."} rechaza el comprobante.
     */
    public function revisar(Request $request, Negocio $negocio, Pedido $pedido): PedidoResource
    {
        $datos = $request->validate([
            'llego' => ['required', 'boolean'],
            'motivo' => ['nullable', 'required_if:llego,false,0', 'string', 'max:255'],
        ], ['motivo.required_if' => 'Cuéntale al cliente por qué no lo confirmas (ej. "No llegó a mi cuenta").']);

        $pedido = PagoQr::revisar($pedido, $request->user(), (bool) $datos['llego'], $this->texto($datos['motivo'] ?? null));

        return new PedidoResource($this->conDetalle($pedido));
    }

    /**
     * POST /api/negocios/{negocio}/pedidos/{pedido}/devolucion — pedido
     * cancelado con el pago enviado: {"devuelto": true} si ya le devolvió el
     * dinero al cliente, false si el pago nunca le llegó.
     */
    public function devolucion(Request $request, Negocio $negocio, Pedido $pedido): PedidoResource
    {
        $datos = $request->validate(['devuelto' => ['required', 'boolean']]);

        return new PedidoResource($this->conDetalle(PagoQr::devolucion($pedido, (bool) $datos['devuelto'])));
    }

    // ---------- El cliente paga ----------

    /**
     * GET /api/pedidos/{pedido}/qr-cobro — el QR de la tienda para pagar este
     * pedido. Solo para el cliente, mientras el pedido espera su pago.
     */
    public function verQrPedido(Request $request, Pedido $pedido): StreamedResponse
    {
        abort_unless((int) $pedido->comprador_id === (int) $request->user()->id, 404);
        abort_unless($pedido->estado === 'pendiente' && PagoQr::esperandoPago($pedido), 404);

        return $this->imagen($pedido->negocio->qr_cobro_url);
    }

    /**
     * POST /api/pedidos/{pedido}/comprobante — el cliente envía la captura del
     * comprobante (multipart: imagen y, si quiere, numero_operacion).
     */
    public function enviarComprobante(Request $request, Pedido $pedido): PedidoResource
    {
        abort_unless((int) $pedido->comprador_id === (int) $request->user()->id, 404);
        $datos = $request->validate([
            'imagen' => ['required', 'file', 'mimes:'.PagoQr::FORMATOS, 'max:5120'],
            'numero_operacion' => ['nullable', 'string', 'max:40', 'regex:/^[A-Za-z0-9\- ]+$/'],
        ], self::MENSAJES_FOTO + [
            'imagen.required' => 'Elige la captura del comprobante.',
            'numero_operacion.regex' => 'El número de operación solo lleva números y letras.',
        ]);

        // "123 456-7" y "1234567" son el mismo número.
        $numero = $this->texto($datos['numero_operacion'] ?? null);
        $numero = $numero === null ? null : strtoupper(preg_replace('/[\s\-]+/', '', $numero));

        $pedido = PagoQr::enviarComprobante($pedido, $request->file('imagen'), $numero === '' ? null : $numero);

        return new PedidoResource($this->conDetalle($pedido));
    }

    /** GET /api/pedidos/{pedido}/comprobante — lo ven el cliente y la tienda del pedido. */
    public function verComprobante(Request $request, Pedido $pedido): StreamedResponse
    {
        $usuarioId = (int) $request->user()->id;
        abort_unless(
            (int) $pedido->comprador_id === $usuarioId || (int) $pedido->negocio->usuario_id === $usuarioId,
            404
        );

        return $this->imagen($pedido->comprobante_url);
    }

    // ---------- Ayudas ----------

    private function imagen(?string $ruta): StreamedResponse
    {
        abort_unless(PagoQr::existe($ruta), 404);

        // Privada: que no quede guardada en cachés intermedias.
        return Storage::disk(config('filesystems.privado_disk'))
            ->response($ruta, null, ['Cache-Control' => 'private, no-store']);
    }

    private function texto(?string $valor): ?string
    {
        $valor = trim((string) $valor);

        return $valor === '' ? null : $valor;
    }

    private function conDetalle(Pedido $pedido): Pedido
    {
        return $pedido->refresh()->load(['negocio', 'comprador', 'items.producto.imagenPrincipal', 'historial', 'repartidor', 'vehiculo.tipo']);
    }
}
