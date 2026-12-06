<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\PedidoResource;
use App\Models\Categoria;
use App\Models\Negocio;
use App\Models\Notificacion;
use App\Models\Pedido;
use App\Models\Producto;
use App\Models\Usuario;
use App\Support\Cupones;
use App\Support\Envio;
use App\Support\FlujoPedido;
use App\Support\LinkTienda;
use App\Support\PagoQr;
use App\Support\PermisosNegocio;
use App\Support\Saldo;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/** Pedidos del cliente: cotizar el envío, pedir, ver y cancelar. */
class PedidoController extends Controller
{
    /** Pedidos "pendientes" (sin respuesta del negocio) que puede tener un cliente a la vez. */
    public const MAXIMO_PENDIENTES = 5;

    /**
     * POST /api/envio/cotizar — cuánto cuesta el envío desde el negocio hasta
     * la dirección. 422 en "latitud" si está fuera de cobertura.
     */
    public function cotizar(Request $request): JsonResponse
    {
        $datos = $request->validate([
            'negocio_id' => ['required', 'integer'],
            'latitud' => ['required', 'numeric', 'between:-90,90'],
            'longitud' => ['required', 'numeric', 'between:-180,180'],
            'productos' => ['sometimes', 'array', 'max:50'],
            'productos.*' => ['integer'],
        ]);
        $negocio = $this->negocioDisponible((int) $datos['negocio_id']);

        return response()->json(Envio::cotizar(
            $negocio, (float) $datos['latitud'], (float) $datos['longitud'],
            $this->categoriaVehiculo(collect($datos['productos'] ?? []))
        ) + [
            // Para el checkout: solo se ofrece pagar con QR si la tienda subió su QR de cobro.
            'acepta_qr' => PagoQr::aceptaQr($negocio),
        ]);
    }

    /**
     * POST /api/pedidos — hace el pedido a UN negocio. El precio de cada
     * producto sale del catálogo (con la oferta vigente), no de la app.
     */
    public function store(Request $request): JsonResponse
    {
        $datos = $request->validate([
            'negocio_id' => ['required', 'integer'],
            'direccion_id' => ['nullable', 'integer'],
            'direccion' => ['required_without:direccion_id', 'nullable', 'string', 'max:255'],
            'referencia' => ['nullable', 'string', 'max:255'],
            'latitud' => ['required_without:direccion_id', 'nullable', 'numeric', 'between:-90,90'],
            'longitud' => ['required_without:direccion_id', 'nullable', 'numeric', 'between:-180,180'],
            'notas' => ['nullable', 'string', 'max:500'],
            // Solo efectivo (al recibir) o QR de la tienda (ver PagoQr). Sin tarjeta ni transferencia.
            'metodo_pago' => ['required', Rule::in(['efectivo', 'qr'])],
            // Efectivo: con cuánto paga (para que el repartidor lleve cambio). Opcional.
            'paga_con' => ['nullable', 'numeric', 'min:0', 'max:100000', 'prohibited_unless:metodo_pago,efectivo'],
            'items' => ['required', 'array', 'min:1', 'max:50'],
            'items.*.producto_id' => ['required', 'integer', 'distinct'],
            'items.*.cantidad' => ['required', 'integer', 'min:1', 'max:99'],
            'items.*.notas' => ['nullable', 'string', 'max:255'],
            // Bebidas alcohólicas o tabaco: la app pregunta dos veces antes de enviar.
            // 1) "Sí, soy mayor de 18 años". 2) Acepta la declaración de compra bajo su responsabilidad.
            'confirma_mayor_edad' => ['nullable', 'boolean'],
            'acepta_declaracion' => ['nullable', 'boolean'],
            // Cupón de descuento y saldo MDR: los paga MDR Market (ver Cupones y Saldo).
            'cupon' => ['nullable', 'string', 'max:30'],
            'usar_saldo' => ['nullable', 'boolean'],
        ], [
            'items.required' => 'Tu carrito está vacío.',
            'direccion.required_without' => 'Elige o escribe la dirección de entrega.',
            'latitud.required_without' => 'Marca la dirección de entrega en el mapa.',
            'metodo_pago.in' => 'Elige pagar en efectivo o con QR.',
            'paga_con.prohibited_unless' => 'Con cuánto pagas solo se indica si pagas en efectivo.',
            'paga_con.numeric' => 'Escribe con cuánto pagas, en bolivianos.',
        ]);

        $usuario = $request->user();
        $negocio = $this->negocioDisponible((int) $datos['negocio_id']);
        if ((int) $negocio->usuario_id === (int) $usuario->id) {
            throw ValidationException::withMessages(['negocio_id' => 'No puedes hacer pedidos a tu propio negocio.']);
        }
        // Con QR se le paga directo a la tienda: tiene que haber subido su QR de cobro.
        if ($datos['metodo_pago'] === 'qr' && ! PagoQr::aceptaQr($negocio)) {
            throw ValidationException::withMessages([
                'metodo_pago' => 'Esta tienda todavía no recibe pagos con QR. Elige pagar en efectivo.',
            ]);
        }

        // Contra pedidos falsos en masa: pocos pedidos esperando respuesta a la vez.
        if ($usuario->pedidos()->where('estado', 'pendiente')->count() >= self::MAXIMO_PENDIENTES) {
            throw ValidationException::withMessages([
                'pedido' => 'Tienes '.self::MAXIMO_PENDIENTES.' pedidos esperando respuesta. Espera a que los acepten o cancela alguno.',
            ]);
        }

        // Dirección: una guardada o la que mandó la app.
        $direccion = null;
        if (! empty($datos['direccion_id'])) {
            $direccion = $usuario->direcciones()->find($datos['direccion_id'])
                ?? throw ValidationException::withMessages(['direccion_id' => 'Elige una de tus direcciones.']);
        }
        $latitud = (float) ($direccion->latitud ?? $datos['latitud']);
        $longitud = (float) ($direccion->longitud ?? $datos['longitud']);

        $items = collect($datos['items']);
        $catalogo = $this->productosDelCatalogo($negocio, $items);
        $subtotal = $items->sum(fn ($i) => (float) $catalogo[$i['producto_id']]->precio_final * $i['cantidad']);

        // Bebidas alcohólicas y tabaco: solo a mayores de 18 (Leyes 259 y 1280).
        // El cliente confirma su edad y acepta la declaración de compra; el
        // repartidor pide el carnet al entregar.
        $soloMayores = $catalogo->contains(fn ($p) => in_array((int) $p->categoria_id, Categoria::idsSoloMayores(), true));
        if ($soloMayores && $usuario->esMenorDeEdad()) {
            throw ValidationException::withMessages([
                'confirma_mayor_edad' => 'La venta de bebidas alcohólicas y tabaco a menores de 18 años está prohibida. Quítalos del carrito para continuar.',
            ]);
        }
        if ($soloMayores && ! $request->boolean('confirma_mayor_edad')) {
            throw ValidationException::withMessages([
                'confirma_mayor_edad' => 'Tu pedido tiene productos para mayores de 18 años: confirma que eres mayor de edad.',
            ]);
        }
        if ($soloMayores && ! $request->boolean('acepta_declaracion')) {
            throw ValidationException::withMessages([
                'acepta_declaracion' => 'Para comprar productos para mayores de 18 años, acepta la declaración de compra.',
            ]);
        }

        if ($subtotal < (float) $negocio->pedido_minimo) {
            throw ValidationException::withMessages([
                'items' => 'El pedido mínimo de este negocio es Bs '.number_format((float) $negocio->pedido_minimo, 2).'.',
            ]);
        }

        $categoriaVehiculo = $this->categoriaVehiculo($items->pluck('producto_id'));
        $envio = Envio::cotizar($negocio, $latitud, $longitud, $categoriaVehiculo);
        // Si entró por el link de la tienda hace poco, la tienda paga la comisión del link (ver LinkTienda).
        $origen = LinkTienda::origenPara($usuario, $negocio);
        $comisionPct = LinkTienda::comisionPct($origen);

        $pedido = DB::transaction(function () use ($request, $usuario, $negocio, $direccion, $datos, $latitud, $longitud, $items, $catalogo, $subtotal, $categoriaVehiculo, $envio, $comisionPct, $origen, $soloMayores) {
            // Cupón y saldo MDR, solo sobre los productos (el envío se paga completo).
            // Se bloquean el cupón y el usuario: dos pedidos a la vez no usan el
            // último uso del cupón ni el mismo saldo.
            $cupon = null;
            $descuentoCupon = 0.0;
            if (filled($datos['cupon'] ?? null)) {
                $cupon = Cupones::buscar($datos['cupon'], bloquear: true);
                $descuentoCupon = Cupones::descuento($cupon, $usuario, $negocio, $subtotal);
            }
            $saldoUsado = 0.0;
            if ($request->boolean('usar_saldo')) {
                $saldo = (float) Usuario::lockForUpdate()->whereKey($usuario->id)->value('saldo');
                $saldoUsado = round(max(0, min($saldo, $subtotal - $descuentoCupon)), 2);
            }

            // Con cuánto paga: al menos el total (productos + envío + servicio − descuentos).
            $total = round($subtotal + (float) $envio['costo_envio'] + (float) $envio['tarifa_servicio'] - $descuentoCupon - $saldoUsado, 2);
            if (isset($datos['paga_con']) && (float) $datos['paga_con'] < $total) {
                throw ValidationException::withMessages([
                    'paga_con' => 'Tiene que ser al menos el total del pedido: Bs '.number_format($total, 2).'.',
                ]);
            }

            $pedido = Pedido::create([
                'comprador_id' => $usuario->id,
                'negocio_id' => $negocio->id,
                'direccion_id' => $direccion?->id,
                'direccion_entrega' => $direccion->direccion ?? $datos['direccion'],
                'referencia_entrega' => $direccion->referencia ?? ($datos['referencia'] ?? null),
                'latitud_entrega' => $latitud,
                'longitud_entrega' => $longitud,
                'notas' => $datos['notas'] ?? null,
                'solo_mayores' => $soloMayores,
                'categoria_vehiculo_requerida_id' => $categoriaVehiculo,
                'subtotal' => $subtotal,
                'costo_envio' => $envio['costo_envio'],
                'tarifa_servicio' => $envio['tarifa_servicio'],
                'descuento' => round($descuentoCupon + $saldoUsado, 2),
                'cupon_id' => $cupon?->id,
                'cupon_codigo' => $cupon?->codigo,
                'descuento_cupon' => $descuentoCupon,
                'saldo_usado' => $saldoUsado,
                // Sobre el precio completo: el descuento lo pone MDR Market, no la tienda.
                'comision_plataforma' => round($subtotal * $comisionPct / 100, 2),
                'origen' => $origen,
                'metodo_pago' => $datos['metodo_pago'],
                'paga_con' => $datos['paga_con'] ?? null,
                'codigo_entrega' => str_pad((string) random_int(0, 9999), 4, '0', STR_PAD_LEFT),
                'distancia_km' => $envio['distancia_km'],
                'tiempo_estimado_min' => $negocio->tiempo_preparacion_min,
            ]);

            // Cada ítem descuenta el stock en la base (trg_pedido_item_bi). Si
            // otro cliente se llevó la última unidad, falla y no se guarda nada.
            foreach ($items as $item) {
                $pedido->items()->create([
                    'producto_id' => $item['producto_id'],
                    'producto_nombre' => $catalogo[$item['producto_id']]->nombre,
                    'precio_unitario' => $catalogo[$item['producto_id']]->precio_final,
                    'cantidad' => $item['cantidad'],
                    'notas' => $item['notas'] ?? null,
                ]);
            }

            if ($saldoUsado > 0) {
                Saldo::mover($usuario->id, -$saldoUsado, 'pago', "Usaste tu saldo en el pedido #{$pedido->id}", ['pedido_id' => $pedido->id]);
            }

            $pedido->registrarEstado(null, 'pendiente', $usuario->id, 'cliente');

            return $pedido;
        });

        Notificacion::avisar($negocio->usuario_id, 'pedido_nuevo', "¡Nuevo pedido #{$pedido->id}!",
            $items->sum('cantidad').' producto(s) · Bs '.number_format($subtotal, 2), $pedido->id);

        // Con este pedido se acabó el stock de algún producto: aviso al negocio
        // para que lo renueve (el cliente lo sigue viendo, como "Agotado").
        Producto::whereIn('id', $items->pluck('producto_id'))->where('stock', 0)->get(['id', 'nombre'])
            ->each(fn (Producto $agotado) => Notificacion::avisar($negocio->usuario_id, 'stock_agotado',
                "Stock insuficiente: «{$agotado->nombre}» se agotó",
                'Renueva el producto (sube su stock) para seguir vendiéndolo.', $pedido->id));

        return (new PedidoResource($this->conDetalle($pedido)))->response()->setStatusCode(201);
    }

    /** GET /api/pedidos — mis pedidos como comprador, del más reciente al más antiguo. */
    public function index(Request $request): AnonymousResourceCollection
    {
        return PedidoResource::collection(
            $request->user()->pedidos()->conChatSinLeer((int) $request->user()->id)->with('negocio')->withCount('items')->latest('id')->paginate(20)
        );
    }

    /** GET /api/pedidos/{pedido} — lo ven el comprador y el dueño del negocio. */
    public function show(Request $request, Pedido $pedido): PedidoResource
    {
        $usuarioId = (int) $request->user()->id;
        abort_unless(
            (int) $pedido->comprador_id === $usuarioId || (int) $pedido->negocio->usuario_id === $usuarioId,
            404
        );

        return new PedidoResource($this->conDetalle($pedido));
    }

    /** POST /api/pedidos/{pedido}/cancelar — solo mientras el negocio no lo aceptó. */
    public function cancelar(Request $request, Pedido $pedido): PedidoResource
    {
        abort_unless((int) $pedido->comprador_id === (int) $request->user()->id, 404);
        $motivo = $request->validate(['motivo' => ['nullable', 'string', 'max:255']])['motivo'] ?? null;

        $pedido = FlujoPedido::cambiar($pedido, 'cancelado', $request->user(), 'cliente', $motivo);

        return new PedidoResource($this->conDetalle($pedido));
    }

    /** refresh(): estado, total y fechas los pone la base al guardar. */
    private function conDetalle(Pedido $pedido): Pedido
    {
        return $pedido->refresh()->load(['negocio', 'comprador', 'items.producto.imagenPrincipal', 'historial', 'repartidor', 'vehiculo.tipo']);
    }

    /** Aprobado, sin sanción y abierto; si no, 422 en "negocio_id". */
    private function negocioDisponible(int $id): Negocio
    {
        $negocio = Negocio::find($id);
        if (! $negocio || ! $negocio->estaAprobado() || DB::scalar('SELECT fn_negocio_sancionado(?)', [$id])) {
            throw ValidationException::withMessages(['negocio_id' => 'Este negocio no está disponible.']);
        }
        if (! $negocio->abierto) {
            throw ValidationException::withMessages(['negocio_id' => 'El negocio está cerrado en este momento.']);
        }

        return $negocio;
    }

    /**
     * Filas del catálogo de los productos pedidos (precio final vigente).
     * Revisa que sigan disponibles y que alcance el stock.
     *
     * @return Collection<int, object>
     */
    private function productosDelCatalogo(Negocio $negocio, Collection $items): Collection
    {
        // Sin los productos de un permiso vencido (alcohol, medicamentos): ya no están disponibles.
        $catalogo = PermisosNegocio::sinPermisosVencidos(DB::table('v_catalogo_producto')
            ->where('negocio_id', $negocio->id)
            ->whereIn('id', $items->pluck('producto_id')))
            ->get()
            ->keyBy('id');

        foreach ($items->values() as $i => $item) {
            $producto = $catalogo[$item['producto_id']] ?? null;
            if (! $producto) {
                throw ValidationException::withMessages([
                    "items.$i.producto_id" => 'Un producto de tu carrito ya no está disponible. Quítalo para continuar.',
                ]);
            }
            if ($producto->stock !== null && (int) $producto->stock < $item['cantidad']) {
                throw ValidationException::withMessages([
                    "items.$i.cantidad" => (int) $producto->stock === 0
                        ? "«{$producto->nombre}» se agotó."
                        : "Solo quedan {$producto->stock} de «{$producto->nombre}».",
                ]);
            }
        }

        return $catalogo;
    }

    /** Vehículo mínimo para llevar todo (1 liviano, 2 mediano, 3 grande). */
    private function categoriaVehiculo(Collection $productoIds): int
    {
        if ($productoIds->isEmpty()) {
            return 1;
        }

        return (int) (Producto::whereIn('id', $productoIds)->max('categoria_vehiculo_id') ?? 1);
    }
}
