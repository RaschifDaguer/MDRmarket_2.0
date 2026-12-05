import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/archivos/archivo_elegido.dart';
import '../../../core/archivos/guardar_imagen.dart';
import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../comerciante/presentation/widgets/cuenta_regresiva.dart';
import '../data/pedidos_repository.dart';
import '../domain/pedido.dart';
import 'widgets/imagen_pago.dart';

/// Pagar un pedido con el QR de la tienda (dinero real, directo a su cuenta).
///
/// 1. Muestra el QR de cobro de la tienda, el total exacto y a nombre de quién
///    sale. Se puede guardar en la galería para abrirlo desde la app del banco.
/// 2. El cliente paga en su banco y envía la captura del comprobante (y, si
///    quiere, el número de operación).
/// 3. La tienda revisa en su banco que el dinero llegó y confirma: el pedido
///    queda aceptado. Si no llegó, el cliente ve el motivo y puede enviar otro.
///
/// Mientras la tienda revisa, la pantalla se actualiza sola.
class PagoQrScreen extends ConsumerStatefulWidget {
  const PagoQrScreen({super.key, required this.pedidoId});

  final int pedidoId;

  @override
  ConsumerState<PagoQrScreen> createState() => _PagoQrScreenState();
}

class _PagoQrScreenState extends ConsumerState<PagoQrScreen> {
  final _numero = TextEditingController();
  Timer? _reloj;
  ArchivoElegido? _comprobante;
  bool _enviando = false;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Mientras la tienda revisa el pago: cada 5 segundos, ¿ya respondió?
    _reloj = Timer.periodic(const Duration(seconds: 5), (_) {
      if (ref.read(pedidoProvider(widget.pedidoId)).value?.pagoEnRevision ?? false) {
        ref.invalidate(pedidoProvider(widget.pedidoId));
      }
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _numero.dispose();
    super.dispose();
  }

  void _volverAlPedido() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/pedido/${widget.pedidoId}');
    }
  }

  Future<void> _guardarQr(Pedido p) async {
    final bytes = ref.read(qrCobroPedidoProvider(p.id)).value;
    if (bytes == null) return;
    setState(() => _guardando = true);
    final mensajes = ScaffoldMessenger.of(context);
    try {
      final aviso = await ref.read(guardarImagenProvider)(bytes, 'qr-pedido-${p.id}');
      mensajes.showSnackBar(SnackBar(content: Text(aviso)));
    } on ImagenNoGuardada catch (e) {
      mensajes.showSnackBar(SnackBar(content: Text(e.mensaje)));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _elegirComprobante() async {
    final foto = await ref.read(elegirCapturaProvider)();
    if (foto != null && mounted) {
      setState(() {
        _comprobante = foto;
        _error = null;
      });
    }
  }

  Future<void> _enviar() async {
    final foto = _comprobante;
    if (foto == null) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref.read(pedidosRepositoryProvider).enviarComprobante(widget.pedidoId, foto, numeroOperacion: _numero.text);
      ref.invalidate(pedidoProvider(widget.pedidoId));
      ref.invalidate(misPedidosProvider);
      if (!mounted) return;
      setState(() {
        _comprobante = null;
        _numero.clear();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Comprobante enviado. La tienda revisará que el pago llegó.')));
    } on ApiException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.errorDe('imagen') ?? e.errorDe('comprobante') ?? e.errorDe('numero_operacion') ?? e.mensaje,
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pedido = ref.watch(pedidoProvider(widget.pedidoId));

    return Pantalla(
      titulo: 'Pagar con QR',
      child: pedido.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(pedidoProvider(widget.pedidoId))),
        data: (p) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.all(AppEspacios.m), children: _contenido(p)),
          ),
        ),
      ),
    );
  }

  List<Widget> _contenido(Pedido p) {
    final pago = p.pagoQr;
    if (p.metodoPago != 'qr' || pago == null) {
      return const [EstadoVacio(icono: Icons.block, titulo: 'Este pedido no se paga con QR')];
    }
    if (p.estadoPago == 'pagado') return [_Confirmado(pedido: p, alContinuar: _volverAlPedido)];
    if (p.estado.fallido) return [_Cancelado(pedido: p, alContinuar: _volverAlPedido)];
    if (p.pagoEnRevision) return [_EnRevision(pedido: p, alContinuar: _volverAlPedido)];
    return _porPagar(p, pago);
  }

  List<Widget> _porPagar(Pedido p, PagoQr pago) {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final qr = ref.watch(qrCobroPedidoProvider(p.id));
    final titular = [?pago.titular, ?pago.banco].join(' · ');
    final siguePaso = pago.sinIntentos
        ? 'Ya no puedes enviar otro comprobante: escríbele a la tienda por el chat del pedido o cancélalo.'
        : 'Revisa tu banco y envía el comprobante correcto (te quedan ${pago.intentosQuedan}).';

    return [
      if (pago.motivoRechazo != null) ...[
        Card(
          key: const Key('pago-rechazado'),
          color: c.errorContainer,
          child: ListTile(
            leading: Icon(Icons.error_outline, color: c.onErrorContainer),
            title: Text(
              'La tienda no confirmó tu pago',
              style: TextStyle(color: c.onErrorContainer, fontWeight: FontWeight.w600),
            ),
            subtitle: Text('${pago.motivoRechazo}\n$siguePaso', style: TextStyle(color: c.onErrorContainer)),
          ),
        ),
        const SizedBox(height: AppEspacios.m),
      ],
      Text('Paga ${Formato.bs(p.total)}', textAlign: TextAlign.center, style: textos.headlineSmall),
      Text('a ${p.negocioNombre} · Pedido #${p.id}', textAlign: TextAlign.center, style: textos.bodyMedium),
      if (pago.pagarAntes != null) ...[
        const SizedBox(height: AppEspacios.s),
        Center(
          child: CuentaRegresiva(
            hasta: pago.pagarAntes!,
            antes: 'Tienes',
            despues: ' para pagar y enviar el comprobante',
            alVencer: 'Se acabó el tiempo: el pedido se cancelará',
          ),
        ),
      ],
      const SizedBox(height: AppEspacios.m),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppEspacios.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('1. Paga con el QR de la tienda', style: textos.titleMedium),
              const SizedBox(height: AppEspacios.s),
              ImagenPago(
                key: const Key('qr-pago'),
                imagen: qr,
                alto: 260,
                fondoBlanco: true,
                descripcion: 'QR para pagarle a ${p.negocioNombre}',
                alReintentar: () => ref.invalidate(qrCobroPedidoProvider(p.id)),
              ),
              const SizedBox(height: AppEspacios.s),
              if (titular.isNotEmpty)
                Text(
                  'A nombre de $titular',
                  key: const Key('titular-qr'),
                  textAlign: TextAlign.center,
                  style: textos.titleSmall,
                ),
              Text(
                'Revisa que tu banco muestre ese nombre y paga exactamente ${Formato.bs(p.total)}.',
                textAlign: TextAlign.center,
                style: textos.bodySmall,
              ),
              const SizedBox(height: AppEspacios.s),
              OutlinedButton.icon(
                key: const Key('guardar-qr'),
                onPressed: qr.hasValue && !_guardando ? () => _guardarQr(p) : null,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Guardar QR'),
              ),
              const SizedBox(height: AppEspacios.xs),
              Text(
                'En la app de tu banco elige «Pagar con QR» y sube la imagen guardada, '
                'o escanéalo desde otro celular.',
                textAlign: TextAlign.center,
                style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppEspacios.m),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppEspacios.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('2. Envía el comprobante', style: textos.titleMedium),
              const SizedBox(height: AppEspacios.xs),
              if (pago.sinIntentos)
                Text(
                  'Ya enviaste el comprobante ${pago.maximo} veces. Si pagaste, escríbele a la tienda por el chat '
                  'del pedido o cancélalo.',
                  key: const Key('sin-intentos'),
                  style: textos.bodyMedium,
                )
              else ...[
                Text(
                  'Cuando pagues, sube la captura que te da tu banco. La tienda confirmará que el dinero llegó '
                  'y aceptará tu pedido.',
                  style: textos.bodySmall,
                ),
                const SizedBox(height: AppEspacios.s),
                if (_comprobante case final foto?) ...[
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        foto.bytes,
                        key: const Key('vista-comprobante'),
                        height: 200,
                        fit: BoxFit.contain,
                        semanticLabel: 'Captura del comprobante elegida',
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _enviando ? null : _elegirComprobante,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Cambiar captura'),
                  ),
                ] else
                  OutlinedButton.icon(
                    key: const Key('elegir-comprobante'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    onPressed: _elegirComprobante,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Elegir la captura del comprobante'),
                  ),
                const SizedBox(height: AppEspacios.s),
                TextField(
                  key: const Key('campo-numero-operacion'),
                  controller: _numero,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
                  decoration: const InputDecoration(
                    labelText: 'Nro. de operación (opcional)',
                    helperText: 'Está en el comprobante. Ayuda a la tienda a encontrar tu pago.',
                    helperMaxLines: 2,
                    prefixIcon: Icon(Icons.tag),
                  ),
                ),
                if (_error != null) ...[const SizedBox(height: AppEspacios.s), AvisoError(_error!)],
                const SizedBox(height: AppEspacios.s),
                BotonPrincipal(
                  key: const Key('enviar-comprobante'),
                  texto: 'Enviar comprobante',
                  icono: Icons.send_outlined,
                  cargando: _enviando,
                  onPressed: _comprobante == null ? null : _enviar,
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: AppEspacios.s),
      TextButton(onPressed: _volverAlPedido, child: const Text('Pagar después')),
    ];
  }
}

/// Ya envió el comprobante: la tienda está revisando que el dinero llegó.
class _EnRevision extends ConsumerWidget {
  const _EnRevision({required this.pedido, required this.alContinuar});

  final Pedido pedido;
  final VoidCallback alContinuar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final pago = pedido.pagoQr!;
    final clave = (pedidoId: pedido.id, subido: pago.comprobanteSubido);
    return Column(
      key: const Key('pago-en-revision'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppEspacios.m),
        Icon(Icons.hourglass_top_rounded, size: 64, color: c.primary),
        const SizedBox(height: AppEspacios.s),
        Text('Comprobante enviado', textAlign: TextAlign.center, style: textos.headlineSmall),
        const SizedBox(height: AppEspacios.xs),
        Text(
          '${pedido.negocioNombre} está revisando que ${Formato.bs(pedido.total)} llegaron a su cuenta. '
          'Te avisaremos cuando lo confirme.',
          textAlign: TextAlign.center,
          style: textos.bodyMedium,
        ),
        const SizedBox(height: AppEspacios.m),
        ImagenPago(
          imagen: ref.watch(comprobantePedidoProvider(clave)),
          alto: 240,
          descripcion: 'Tu comprobante del pedido ${pedido.id}',
          alReintentar: () => ref.invalidate(comprobantePedidoProvider(clave)),
        ),
        if (pago.numeroOperacion != null) ...[
          const SizedBox(height: AppEspacios.s),
          Text('Número de operación: ${pago.numeroOperacion}', textAlign: TextAlign.center, style: textos.bodySmall),
        ],
        const SizedBox(height: AppEspacios.l),
        BotonPrincipal(texto: 'Ver mi pedido', icono: Icons.receipt_long_outlined, onPressed: alContinuar),
      ],
    );
  }
}

/// La tienda confirmó el pago: el pedido quedó aceptado.
class _Confirmado extends StatelessWidget {
  const _Confirmado({required this.pedido, required this.alContinuar});

  final Pedido pedido;
  final VoidCallback alContinuar;

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Column(
      key: const Key('cobro-realizado'),
      children: [
        const SizedBox(height: AppEspacios.xl),
        Icon(
          Icons.check_circle_rounded,
          size: 96,
          color: c.primary,
        ).animate().scale(duration: 400.ms, curve: Curves.easeOutBack),
        const SizedBox(height: AppEspacios.m),
        Text('Pago confirmado', style: textos.headlineSmall),
        const SizedBox(height: AppEspacios.xs),
        Text('${Formato.bs(pedido.total)} a ${pedido.negocioNombre}', style: textos.bodyLarge),
        const SizedBox(height: AppEspacios.s),
        Text(
          'La tienda confirmó que le llegó tu pago y ya aceptó tu pedido.',
          textAlign: TextAlign.center,
          style: textos.bodyMedium,
        ),
        const SizedBox(height: AppEspacios.l),
        BotonPrincipal(texto: 'Ver mi pedido', icono: Icons.receipt_long_outlined, onPressed: alContinuar),
      ],
    );
  }
}

/// El pedido se canceló: si ya había pagado, cómo va la devolución.
class _Cancelado extends StatelessWidget {
  const _Cancelado({required this.pedido, required this.alContinuar});

  final Pedido pedido;
  final VoidCallback alContinuar;

  @override
  Widget build(BuildContext context) {
    final monto = Formato.bs(pedido.total);
    final (titulo, detalle) = switch (pedido.estadoPago) {
      'por_devolver' => (
        'La tienda debe devolverte $monto',
        'Te avisaremos cuando la tienda lo marque como devuelto. Puedes escribirle por el chat del pedido.',
      ),
      'reembolsado' => ('Te devolvieron tu pago', 'La tienda dice que te devolvió $monto. Si no te llegó, repórtalo.'),
      'fallido' => (
        'La tienda dice que tu pago no llegó',
        'Si pagaste $monto, repórtalo desde el pedido con tu comprobante.',
      ),
      _ => ('Este pedido fue cancelado', 'Ya no hace falta pagarlo.'),
    };
    return EstadoVacio(
      key: const Key('pago-cancelado'),
      icono: Icons.block,
      titulo: titulo,
      texto: detalle,
      accion: FilledButton.icon(
        onPressed: alContinuar,
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Ver mi pedido'),
      ),
    );
  }
}
