import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../carrito/domain/carrito.dart';
import '../../carrito/presentation/carrito_controller.dart';
import '../../catalogo/data/catalogo_repository.dart';
import '../../catalogo/domain/tienda.dart';
import '../../catalogo/presentation/widgets/tarjetas_catalogo.dart';
import '../../saldo/data/saldo_repository.dart';
import '../../saldo/domain/saldo.dart';
import '../data/pedidos_repository.dart';
import '../domain/direccion.dart';
import 'direccion_sheet.dart';

/// Último paso: dónde entregar, cómo pagar (en efectivo, con cuánto, para el
/// cambio), un cupón o el saldo MDR, cuándo llega y confirmar el pedido.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _notas = TextEditingController();
  final _pagaCon = TextEditingController();
  final _cupon = TextEditingController();
  Direccion? _direccion;

  /// Cupón que sirve para este pedido (la API lo vuelve a revisar al pedir).
  CuponValidado? _cuponAplicado;
  String? _errorCupon;
  bool _validandoCupon = false;

  /// Pagar parte de los productos con el saldo MDR.
  bool _usarSaldo = false;

  /// Tiempo estimado hasta la dirección elegida (la API lo calcula).
  EnvioTienda? _llegada;
  String _metodoPago = 'efectivo';
  Cotizacion? _cotizacion;
  String? _errorEnvio;
  bool _cotizando = false;
  bool _enviando = false;
  String? _errorGeneral;

  @override
  void initState() {
    super.initState();
    // Al llegar las direcciones guardadas, se elige la predeterminada.
    ref.listenManual(direccionesProvider, (_, siguiente) {
      final lista = siguiente.value;
      if (_direccion == null && lista != null && lista.isNotEmpty) {
        _elegir(lista.firstWhere((d) => d.predeterminada, orElse: () => lista.first));
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _notas.dispose();
    _pagaCon.dispose();
    _cupon.dispose();
    super.dispose();
  }

  Future<void> _elegir(Direccion direccion) async {
    final carrito = ref.read(carritoProvider);
    if (carrito == null) return;
    setState(() {
      _direccion = direccion;
      _cotizacion = null;
      _llegada = null;
      _errorEnvio = null;
      _cotizando = true;
    });
    // El tiempo de llegada no es imprescindible: si falla, no se muestra.
    ref.read(catalogoRepositoryProvider).tienda(carrito.negocio.id, ubicacion: direccion.ubicacion).then((t) {
      if (mounted && _direccion == direccion) setState(() => _llegada = t.tienda.envio);
    }, onError: (_) {});
    try {
      final cotizacion = await ref
          .read(pedidosRepositoryProvider)
          .cotizar(carrito.negocio.id, direccion.ubicacion, carrito.items.map((i) => i.producto.id).toList());
      if (mounted && _direccion == direccion) {
        setState(() {
          _cotizacion = cotizacion;
          // La tienda no recibe QR (o lo quitó): vuelve a efectivo.
          if (!cotizacion.aceptaQr && _metodoPago == 'qr') _metodoPago = 'efectivo';
        });
      }
    } on ApiException catch (e) {
      if (mounted && _direccion == direccion) {
        setState(() => _errorEnvio = e.errorDe('latitud') ?? e.errorDe('negocio_id') ?? e.mensaje);
      }
    } finally {
      if (mounted && _direccion == direccion) setState(() => _cotizando = false);
    }
  }

  Future<void> _aplicarCupon(Carrito carrito) async {
    final codigo = _cupon.text.trim();
    if (codigo.isEmpty) return;
    setState(() {
      _validandoCupon = true;
      _errorCupon = null;
    });
    try {
      final cupon = await ref
          .read(saldoRepositoryProvider)
          .validarCupon(codigo, negocioId: carrito.negocio.id, subtotal: carrito.subtotal);
      if (mounted) setState(() => _cuponAplicado = cupon);
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorCupon = e.errorDe('cupon') ?? e.errorDe('codigo') ?? e.mensaje);
    } finally {
      if (mounted) setState(() => _validandoCupon = false);
    }
  }

  /// Bebidas alcohólicas o tabaco: antes de pedir, dos mensajes. 1) ¿Es mayor
  /// de edad? 2) Acepta comprarlos bajo su responsabilidad (la API exige los dos).
  Future<bool> _confirmarMayorDeEdad() => confirmarEnDosPasos(
    context,
    icono: Icons.no_drinks_outlined,
    pregunta: '¿Usted es mayor de edad?',
    explicacion:
        'Su pedido tiene productos solo para mayores de 18 años (bebidas alcohólicas o tabaco). '
        'VENTA PROHIBIDA A MENORES DE 18 AÑOS.\n\n¿Es usted mayor de 18 años?',
    textoSi: 'Sí, soy mayor de 18',
    textoNo: 'No',
    siDiceNo:
        'No puede pedir bebidas alcohólicas ni tabaco: la venta a menores de 18 años está prohibida. '
        'Quítelos del carrito para hacer su pedido.',
    tituloDeclaracion: 'Confirme su compra',
    resumen:
        'Usted está de acuerdo en realizar la compra de estos productos, consciente de que marcó '
        '«Sí, soy mayor de 18». El repartidor le pedirá su carnet al entregar: si no lo muestra o es menor '
        'de edad, no entregará el pedido.',
    declaracion:
        'Declaro bajo mi responsabilidad que soy mayor de 18 años, que la información que di es verdadera '
        'y que la compra es para un adulto.',
    textoConfirmar: 'Confirmar compra',
  );

  Future<void> _confirmar(Carrito carrito, {required bool usarSaldo, bool edadYaConfirmada = false}) async {
    var mayorDeEdad = edadYaConfirmada;
    if (carrito.soloMayores && !mayorDeEdad) {
      if (!await _confirmarMayorDeEdad()) return;
      mayorDeEdad = true;
    }
    if (!mounted) return;
    setState(() {
      _enviando = true;
      _errorGeneral = null;
    });
    final router = GoRouter.of(context);
    try {
      final pedido = await ref
          .read(pedidosRepositoryProvider)
          .crear(
            carrito,
            (direccionId: _direccion!.id, direccion: null, referencia: null, ubicacion: null),
            metodoPago: _metodoPago,
            notas: _notas.text,
            pagaCon: _metodoPago == 'efectivo' ? _pagaConValor : null,
            confirmaMayorEdad: mayorDeEdad,
            cupon: _cuponAplicado?.codigo,
            usarSaldo: usarSaldo,
          );
      ref.read(carritoProvider.notifier).vaciar();
      ref.invalidate(misPedidosProvider);
      if (usarSaldo) ref.invalidate(saldoProvider);
      router.go('/inicio');
      if (_metodoPago == 'qr') {
        // Con QR se paga ahora (al QR de la tienda): la tienda lo acepta al confirmar el pago.
        router.push('/pedido/${pedido.id}');
        router.push('/pedido/${pedido.id}/pagar-qr');
      } else {
        router.push('/pedido/${pedido.id}/enviado');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      // La API pide confirmar la edad aunque la app no sabía que había productos +18 (ej. un
      // producto que pasaron a Bebidas alcohólicas después de agregarlo al carrito): se muestran
      // los dos mensajes y, si confirma, se vuelve a enviar.
      final pideEdad = e.errorDe('confirma_mayor_edad') != null || e.errorDe('acepta_declaracion') != null;
      if (pideEdad && !mayorDeEdad) {
        setState(() => _enviando = false);
        if (await _confirmarMayorDeEdad() && mounted) {
          await _confirmar(carrito, usarSaldo: usarSaldo, edadYaConfirmada: true);
        }
        return;
      }
      setState(() {
        _enviando = false;
        // El cupón ya no sirve (ej. alguien usó el último): se quita y se dice por qué.
        if (e.errorDe('cupon') case final motivo?) {
          _cuponAplicado = null;
          _errorCupon = motivo;
        }
        // El primer error que mande la API (stock, mínimo, cobertura…) o el mensaje general.
        _errorGeneral = e.errores.values.firstOrNull?.firstOrNull ?? e.mensaje;
      });
    }
  }

  /// Lo que escribió en "¿Con cuánto pagas?" (null si nada o no es un número).
  double? get _pagaConValor => double.tryParse(_pagaCon.text.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final carrito = ref.watch(carritoProvider);
    if (carrito == null || carrito.vacio) {
      return const Pantalla(
        titulo: 'Confirmar pedido',
        child: EstadoVacio(icono: Icons.shopping_cart_outlined, titulo: 'Tu carrito está vacío'),
      );
    }
    final direcciones = ref.watch(direccionesProvider);
    final textos = Theme.of(context).textTheme;
    // Cupón y saldo MDR: solo sobre los productos (el envío se paga completo).
    final saldo = ref.watch(saldoProvider).value;
    final descuentoCupon = (_cuponAplicado?.descuento ?? 0).clamp(0, carrito.subtotal).toDouble();
    final saldoUsado = _usarSaldo ? (saldo?.saldo ?? 0).clamp(0, carrito.subtotal - descuentoCupon).toDouble() : 0.0;
    final total =
        carrito.subtotal +
        (_cotizacion?.costoEnvio ?? 0) +
        (_cotizacion?.tarifaServicio ?? 0) -
        descuentoCupon -
        saldoUsado;
    final pagaCon = _pagaConValor;
    final faltaParaElTotal = _metodoPago == 'efectivo' && pagaCon != null && pagaCon < total;
    final listo = _direccion != null && _cotizacion != null && !_cotizando && !faltaParaElTotal;
    final ahorro = carrito.items.fold<double>(
      0,
      (t, i) => t + (i.producto.precio - i.producto.precioFinal) * i.cantidad,
    );

    return Pantalla(
      titulo: 'Confirmar pedido',
      abajo: Padding(
        padding: const EdgeInsets.all(AppEspacios.m),
        child: BotonPrincipal(
          texto: listo ? 'Hacer pedido · ${Formato.bs(total)}' : 'Hacer pedido',
          icono: Icons.check_circle_outline,
          cargando: _enviando,
          onPressed: listo ? () => _confirmar(carrito, usarSaldo: saldoUsado > 0) : null,
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(AppEspacios.m),
        children: [
          if (carrito.soloMayores) ...[const AvisoSoloMayores(), const SizedBox(height: AppEspacios.m)],
          const TituloSeccion('¿Dónde lo recibes?', Icons.place_outlined),
          direcciones.when(
            loading: () => const Center(
              child: Padding(padding: EdgeInsets.all(AppEspacios.m), child: CircularProgressIndicator()),
            ),
            error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(direccionesProvider)),
            data: (lista) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (lista.isEmpty)
                  Text('Agrega la dirección donde quieres recibir tu pedido.', style: textos.bodyMedium),
                RadioGroup<int>(
                  groupValue: _direccion?.id,
                  onChanged: (id) => _elegir(lista.firstWhere((d) => d.id == id)),
                  child: Column(
                    children: [
                      for (final d in lista)
                        Card(
                          child: RadioListTile<int>(
                            key: Key('direccion-${d.id}'),
                            value: d.id,
                            title: Text(d.titulo),
                            subtitle: Text([d.direccion, ?d.referencia].join(' · ')),
                          ),
                        ),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('agregar-direccion'),
                    onPressed: () async {
                      final nueva = await mostrarNuevaDireccion(context);
                      if (nueva != null) _elegir(nueva);
                    },
                    icon: const Icon(Icons.add_location_alt_outlined),
                    label: const Text('Agregar dirección'),
                  ),
                ),
              ],
            ),
          ),
          if (_cotizando) const LinearProgressIndicator(),
          if (_errorEnvio != null) AvisoError(_errorEnvio!),
          const SizedBox(height: AppEspacios.m),
          const TituloSeccion('¿Cómo pagas?', Icons.payments_outlined),
          RadioGroup<String>(
            groupValue: _metodoPago,
            onChanged: (v) => setState(() => _metodoPago = v ?? 'efectivo'),
            // Solo efectivo o QR. Con QR se paga directo a la cuenta de la tienda:
            // solo si la tienda subió su QR de cobro.
            child: Column(
              children: [
                const RadioListTile(
                  key: Key('pago-efectivo'),
                  value: 'efectivo',
                  title: Text('Efectivo al recibir'),
                  secondary: Icon(Icons.money),
                ),
                RadioListTile(
                  key: const Key('pago-qr'),
                  value: 'qr',
                  enabled: _cotizacion?.aceptaQr ?? false,
                  title: const Text('Pago con QR'),
                  subtitle: Text(
                    _cotizacion == null || _cotizacion!.aceptaQr
                        ? 'Pagas con el QR de la tienda y envías el comprobante'
                        : 'Esta tienda todavía no recibe pagos con QR',
                  ),
                  secondary: const Icon(Icons.qr_code_2),
                ),
              ],
            ),
          ),
          // Efectivo: con cuánto paga, para que el repartidor lleve cambio (opcional).
          if (_metodoPago == 'efectivo') ...[
            TextField(
              key: const Key('campo-paga-con'),
              controller: _pagaCon,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '¿Con cuánto pagas?',
                helperText: 'Para que el repartidor lleve tu cambio',
                prefixText: 'Bs ',
                errorText: faltaParaElTotal && _cotizacion != null
                    ? 'Tiene que ser al menos ${Formato.bs(total)}'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (pagaCon != null && !faltaParaElTotal && _cotizacion != null)
              Padding(
                padding: const EdgeInsets.only(top: AppEspacios.xs, left: AppEspacios.s),
                child: Text(
                  pagaCon == total
                      ? 'Pagas justo, sin cambio.'
                      : 'El repartidor te dará ${Formato.bs(pagaCon - total)} de cambio.',
                  key: const Key('texto-cambio'),
                  style: textos.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: AppEspacios.m),
          ],
          const SizedBox(height: AppEspacios.s),
          TextField(
            controller: _notas,
            maxLength: 500,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Nota para el negocio (opcional)',
              hintText: 'Ej. tocar el timbre, llamar al llegar…',
              prefixIcon: Icon(Icons.chat_bubble_outline),
            ),
          ),
          const TituloSeccion('Cupón y saldo MDR', Icons.local_offer_outlined),
          if (_cuponAplicado case final cupon?)
            Card(
              key: const Key('cupon-aplicado'),
              child: ListTile(
                leading: Icon(Icons.local_offer, color: Theme.of(context).colorScheme.primary),
                title: Text('Cupón ${cupon.codigo} · −${Formato.bs(descuentoCupon)}'),
                subtitle: Text(cupon.descripcion ?? cupon.texto),
                trailing: IconButton(
                  key: const Key('quitar-cupon'),
                  tooltip: 'Quitar cupón',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _cuponAplicado = null),
                ),
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('campo-cupon'),
                    controller: _cupon,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _aplicarCupon(carrito),
                    onChanged: (_) => setState(() => _errorCupon = null),
                    decoration: InputDecoration(
                      labelText: '¿Tienes un cupón?',
                      prefixIcon: const Icon(Icons.local_offer_outlined),
                      errorText: _errorCupon,
                      errorMaxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(width: AppEspacios.s),
                Padding(
                  padding: const EdgeInsets.only(top: AppEspacios.xs),
                  child: FilledButton.tonal(
                    key: const Key('aplicar-cupon'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: _validandoCupon ? null : () => _aplicarCupon(carrito),
                    child: Text(_validandoCupon ? '…' : 'Aplicar'),
                  ),
                ),
              ],
            ),
          if ((saldo?.saldo ?? 0) > 0)
            SwitchListTile(
              key: const Key('usar-saldo'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.savings_outlined),
              title: const Text('Usar mi saldo MDR'),
              subtitle: Text(
                _usarSaldo
                    ? 'Usas ${Formato.bs(saldoUsado)} de tus ${Formato.bs(saldo!.saldo)}'
                    : 'Tienes ${Formato.bs(saldo!.saldo)} para tus productos',
              ),
              value: _usarSaldo,
              onChanged: (v) => setState(() => _usarSaldo = v),
            ),
          const SizedBox(height: AppEspacios.m),
          const TituloSeccion('Resumen', Icons.receipt_long_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppEspacios.m),
              child: Column(
                children: [
                  _Fila(
                    '${carrito.negocio.nombre} · ${carrito.unidades} producto${carrito.unidades == 1 ? '' : 's'}',
                    Formato.bs(carrito.subtotal),
                  ),
                  _Fila(
                    _cotizacion == null ? 'Envío' : 'Envío (${_cotizacion!.distanciaKm.toStringAsFixed(1)} km)',
                    _cotizacion == null ? '—' : Formato.bs(_cotizacion!.costoEnvio),
                  ),
                  if ((_cotizacion?.tarifaServicio ?? 0) > 0)
                    _Fila('Servicio', Formato.bs(_cotizacion!.tarifaServicio)),
                  if (ahorro > 0) _Fila('Ahorras con ofertas', '−${Formato.bs(ahorro)}', clave: 'ahorro-checkout'),
                  if (descuentoCupon > 0)
                    _Fila(
                      'Cupón ${_cuponAplicado?.codigo ?? ''}'.trim(),
                      '−${Formato.bs(descuentoCupon)}',
                      clave: 'cupon-checkout',
                    ),
                  if (saldoUsado > 0) _Fila('Saldo MDR', '−${Formato.bs(saldoUsado)}', clave: 'saldo-checkout'),
                  const Divider(height: AppEspacios.l),
                  _Fila('Total', _cotizacion != null ? Formato.bs(total) : '—', fuerte: true),
                  if (_llegada?.tiempoMin case final minimo?)
                    Padding(
                      padding: const EdgeInsets.only(top: AppEspacios.s),
                      child: Row(
                        children: [
                          Icon(Icons.schedule, size: 18, color: Theme.of(context).colorScheme.primary),
                          const SizedBox(width: AppEspacios.xs),
                          Flexible(
                            child: Text(
                              'Llega entre ${_hora(minimo)} y ${_hora(_llegada!.tiempoMax ?? minimo)}',
                              key: const Key('llega-entre'),
                              style: textos.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_errorGeneral != null) ...[const SizedBox(height: AppEspacios.m), AvisoError(_errorGeneral!)],
          const SizedBox(height: AppEspacios.xl),
        ],
      ),
    );
  }
}

/// "14:20": la hora dentro de [minutos].
String _hora(int minutos) {
  final h = DateTime.now().add(Duration(minutes: minutos));
  return '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';
}

class _Fila extends StatelessWidget {
  const _Fila(this.texto, this.valor, {this.fuerte = false, this.clave});

  final String texto;
  final String valor;
  final bool fuerte;
  final String? clave;

  @override
  Widget build(BuildContext context) {
    final estilo = fuerte ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      key: clave == null ? null : Key(clave!),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(texto, style: estilo)),
          Text(valor, style: estilo),
        ],
      ),
    );
  }
}
