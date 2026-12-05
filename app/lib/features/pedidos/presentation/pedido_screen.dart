import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../chat/presentation/boton_chat.dart';
import '../data/pedidos_repository.dart';
import '../domain/pedido.dart';
import 'calificar_sheet.dart';
import 'reportar_sheet.dart';
import 'volver_a_pedir.dart';
import 'widgets/calificar_repartidor.dart';
import 'widgets/piezas_pedido.dart';
import 'widgets/seguimiento_pedido.dart';

/// Detalle de un pedido para el cliente: avance, PIN de entrega, rastreo,
/// productos, cancelar (mientras está pendiente) y, cuando ya llegó, calificar
/// a la tienda y al repartidor, reportar un problema o volver a pedir.
class PedidoScreen extends ConsumerStatefulWidget {
  const PedidoScreen({super.key, required this.pedidoId});

  final int pedidoId;

  @override
  ConsumerState<PedidoScreen> createState() => _PedidoScreenState();
}

class _PedidoScreenState extends ConsumerState<PedidoScreen> {
  Timer? _reloj;
  bool _cancelando = false;

  @override
  void initState() {
    super.initState();
    // Mientras el pedido está en curso, se actualiza solo cada 8 segundos.
    _reloj = Timer.periodic(const Duration(seconds: 8), (_) {
      final estado = ref.read(pedidoProvider(widget.pedidoId)).value?.estado;
      if (estado != null && !estado.terminado) ref.invalidate(pedidoProvider(widget.pedidoId));
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  /// Cómo va el pago con QR (nada si ya está pagado y el pedido sigue su curso).
  List<Widget> _pagoQr(BuildContext context, Pedido p) {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final pago = p.pagoQr!;
    final monto = Formato.bs(p.total);
    final (clave, titulo, detalle, boton) = switch (p) {
      _ when p.faltaPagarQr => (
        'falta-pagar-qr',
        pago.motivoRechazo == null ? 'Falta pagar $monto con QR' : 'La tienda no confirmó tu pago',
        pago.motivoRechazo ?? 'Paga con el QR de la tienda y envía el comprobante: la tienda aceptará tu pedido.',
        'Pagar con QR',
      ),
      _ when p.pagoEnRevision => (
        'pago-revisando',
        'La tienda está revisando tu pago',
        'Te avisaremos cuando confirme que le llegaron $monto.',
        'Ver mi comprobante',
      ),
      _ when p.pagoPorDevolver => (
        'pago-por-devolver',
        'La tienda debe devolverte $monto',
        'El pedido se canceló con tu pago enviado. Te avisaremos cuando lo marque como devuelto.',
        null,
      ),
      _ when p.estadoPago == 'reembolsado' => (
        'pago-devuelto',
        'Te devolvieron tu pago',
        'La tienda dice que te devolvió $monto. Si no te llegó, usa «Hubo un problema».',
        null,
      ),
      _ when p.estadoPago == 'fallido' => (
        'pago-no-llego',
        'La tienda dice que tu pago no llegó',
        'Si pagaste $monto, repórtalo con tu comprobante.',
        null,
      ),
      _ => (null, '', '', null),
    };
    if (clave == null) return const [];
    return [
      const SizedBox(height: AppEspacios.m),
      Card(
        key: Key(clave),
        color: c.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppEspacios.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(titulo, style: textos.titleSmall?.copyWith(color: c.onTertiaryContainer)),
              Text(detalle, style: textos.bodySmall?.copyWith(color: c.onTertiaryContainer)),
              if (boton != null) ...[
                const SizedBox(height: AppEspacios.s),
                FilledButton.icon(
                  key: const Key('pagar-qr'),
                  onPressed: () => context.push('/pedido/${p.id}/pagar-qr'),
                  icon: const Icon(Icons.qr_code_2),
                  label: Text(boton),
                ),
              ],
              // Cancelado con el pago: puede reportarlo aunque no se haya entregado.
              if (p.estadoPago == 'fallido' || p.estadoPago == 'reembolsado') ...[
                const SizedBox(height: AppEspacios.s),
                OutlinedButton.icon(
                  key: const Key('reportar-pago'),
                  onPressed: () => mostrarReportar(context, p),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Hubo un problema'),
                ),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  Future<void> _cancelar() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('¿Cancelar el pedido?'),
        content: const Text('Puedes cancelarlo mientras el negocio todavía no lo aceptó.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(contexto, false), child: const Text('No')),
          TextButton(onPressed: () => Navigator.pop(contexto, true), child: const Text('Sí, cancelar')),
        ],
      ),
    );
    if (confirmar != true) return;

    setState(() => _cancelando = true);
    try {
      await ref.read(pedidosRepositoryProvider).cancelar(widget.pedidoId);
      ref.invalidate(pedidoProvider(widget.pedidoId));
      ref.invalidate(misPedidosProvider);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.errorDe('estado') ?? e.mensaje)));
      }
      ref.invalidate(pedidoProvider(widget.pedidoId));
    } finally {
      if (mounted) setState(() => _cancelando = false);
    }
  }

  Future<void> _calificar(Future<bool> calificacion) async {
    if (await calificacion) {
      ref.invalidate(pedidoProvider(widget.pedidoId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('¡Gracias por tu calificación!')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pedido = ref.watch(pedidoProvider(widget.pedidoId));
    final titulo = 'Pedido #${widget.pedidoId}';

    return pedido.when(
      skipLoadingOnRefresh: true,
      loading: () => Pantalla(
        titulo: titulo,
        child: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Pantalla(
        titulo: titulo,
        child: VistaError(error: e, alReintentar: () => ref.invalidate(pedidoProvider(widget.pedidoId))),
      ),
      data: (p) {
        final textos = Theme.of(context).textTheme;
        final c = Theme.of(context).colorScheme;
        final puedeCancelar = p.acciones.contains(EstadoPedido.cancelado);

        return Pantalla(
          titulo: titulo,
          acciones: [
            BotonChat(
              pedido: p,
              alVolver: () {
                ref.invalidate(pedidoProvider(widget.pedidoId));
                ref.invalidate(misPedidosProvider);
              },
            ),
          ],
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(pedidoProvider(widget.pedidoId).future),
            child: ListView(
              padding: const EdgeInsets.all(AppEspacios.m),
              children: [
                if (p.estado == EstadoPedido.entregado) ...[
                  Aparecer(
                    child: Container(
                      key: const Key('ya-tienes-tu-pedido'),
                      padding: const EdgeInsets.all(AppEspacios.m),
                      decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(20)),
                      child: Row(
                        children: [
                          Icon(Icons.check_circle_rounded, size: 40, color: c.onPrimary),
                          const SizedBox(width: AppEspacios.m - 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '¡Listo! Ya tienes tu pedido',
                                  style: textos.titleMedium?.copyWith(color: c.onPrimary, fontWeight: FontWeight.w800),
                                ),
                                if (p.entregado != null)
                                  Text(
                                    'Entregado ${Formato.fechaHora(p.entregado)}',
                                    style: textos.bodySmall?.copyWith(color: c.onPrimary),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppEspacios.m),
                ],
                Tarjeta3D(
                  inclinacionMax: 3,
                  padding: const EdgeInsets.all(AppEspacios.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ImagenRed(p.negocioLogo, ancho: 48, alto: 48, radio: 12, icono: Icons.storefront),
                          const SizedBox(width: AppEspacios.m - 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: () => context.push('/tienda/${p.negocioId}'),
                                  child: Text(p.negocioNombre, style: textos.titleMedium),
                                ),
                                Text(Formato.fechaHora(p.creado), style: textos.bodySmall),
                                const SizedBox(height: AppEspacios.xs),
                                // Debajo del nombre: al lado no cabe en celulares angostos.
                                EtiquetaEstado(p.estado),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!p.estado.terminado && p.codigoEntrega != null) ...[
                        const SizedBox(height: AppEspacios.m),
                        Container(
                          padding: const EdgeInsets.all(AppEspacios.m - 4),
                          decoration: BoxDecoration(
                            color: c.secondaryContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            children: [
                              Text('Tu PIN de entrega', style: textos.labelLarge),
                              Text(
                                p.codigoEntrega!,
                                key: const Key('pin-entrega'),
                                style: textos.displaySmall?.copyWith(letterSpacing: 10, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                'Dáselo a quien te entregue el pedido, solo al recibirlo.',
                                textAlign: TextAlign.center,
                                style: textos.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // Pago con QR: falta pagar, la tienda lo revisa o hay que devolverlo.
                if (p.metodoPago == 'qr' && p.pagoQr != null) ..._pagoQr(context, p),
                // Efectivo: con cuánto paga y su cambio (el repartidor lo ve igual).
                if (p.pagaCon != null && !p.estado.terminado) ...[
                  const SizedBox(height: AppEspacios.m),
                  Card(
                    child: ListTile(
                      key: const Key('paga-con'),
                      leading: const Icon(Icons.payments_outlined),
                      title: Text('Pagas con ${Formato.bs(p.pagaCon)}'),
                      subtitle: Text(
                        (p.cambio ?? 0) > 0 ? 'Te darán ${Formato.bs(p.cambio)} de cambio' : 'Pagas justo, sin cambio',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppEspacios.m),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppEspacios.m),
                    child: LineaAvance(pedido: p),
                  ),
                ),
                // Rastreo en el mapa mientras el repartidor lo lleva (se actualiza solo).
                if (p.tieneRepartidor && (p.estado == EstadoPedido.listo || p.estado == EstadoPedido.enCamino)) ...[
                  const SizedBox(height: AppEspacios.m),
                  SeguimientoPedido(
                    pedidoId: p.id,
                    estado: p.estado,
                    alCambiarEstado: () {
                      ref.invalidate(pedidoProvider(widget.pedidoId));
                      ref.invalidate(misPedidosProvider);
                    },
                  ),
                ],
                // Quién lleva el pedido (si lo tomó un repartidor de la app).
                if (p.tieneRepartidor && !p.estado.fallido) ...[
                  const SizedBox(height: AppEspacios.m),
                  Card(
                    key: const Key('tu-repartidor'),
                    child: ListTile(
                      leading: const Icon(Icons.delivery_dining_outlined),
                      title: Text(p.repartidorNombre!),
                      subtitle: Text(['Tu repartidor', if (p.vehiculoTexto.isNotEmpty) p.vehiculoTexto].join(' · ')),
                      trailing: p.repartidorTelefono == null
                          ? null
                          : Text(p.repartidorTelefono!, style: textos.bodySmall),
                    ),
                  ),
                ],
                // Calificar al repartidor que lo entregó (con etiquetas).
                if (p.estado == EstadoPedido.entregado && p.repartidorId != null) ...[
                  const SizedBox(height: AppEspacios.m),
                  CalificarRepartidor(pedido: p, alGuardar: () => ref.invalidate(pedidoProvider(widget.pedidoId))),
                ],
                if (p.estado == EstadoPedido.entregado) ...[
                  const SizedBox(height: AppEspacios.m),
                  Card(
                    key: const Key('todo-bien'),
                    child: Padding(
                      padding: const EdgeInsets.all(AppEspacios.m),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '¿Todo llegó como esperabas?',
                            style: textos.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: AppEspacios.s),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonal(
                                  key: const Key('si-todo-bien'),
                                  onPressed: () => _calificar(
                                    mostrarCalificar(
                                      context,
                                      titulo: 'Califica a ${p.negocioNombre}',
                                      negocioId: p.negocioId,
                                      estrellas: p.resenaNegocio?.estrellas ?? 5,
                                      comentario: p.resenaNegocio?.comentario,
                                    ),
                                  ),
                                  child: const Text('Sí, todo bien'),
                                ),
                              ),
                              const SizedBox(width: AppEspacios.s),
                              Expanded(
                                child: OutlinedButton(
                                  key: const Key('hubo-un-problema'),
                                  onPressed: () => mostrarReportar(context, p),
                                  child: const Text('Hubo un problema'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppEspacios.m),
                  Card(
                    color: c.primaryContainer.withValues(alpha: 0.35),
                    child: ListTile(
                      key: const Key('calificar-negocio'),
                      leading: const Icon(Icons.star_rounded, color: Color(0xFFF5A524)),
                      title: Text(
                        p.resenaNegocio == null ? '¿Qué tal ${p.negocioNombre}?' : 'Tu calificación del negocio',
                      ),
                      subtitle: p.resenaNegocio == null
                          ? const Text('Toca para calificar')
                          : EstrellasFijas(p.resenaNegocio!.estrellas),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _calificar(
                        mostrarCalificar(
                          context,
                          titulo: 'Califica a ${p.negocioNombre}',
                          negocioId: p.negocioId,
                          estrellas: p.resenaNegocio?.estrellas,
                          comentario: p.resenaNegocio?.comentario,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppEspacios.m),
                const TituloSeccion('Productos', Icons.shopping_bag_outlined),
                DetalleMontos(
                  pedido: p,
                  alCalificarProducto: p.estado == EstadoPedido.entregado
                      ? (item) => _calificar(
                          mostrarCalificar(
                            context,
                            titulo: 'Califica «${item.nombre}»',
                            productoId: item.productoId,
                            estrellas: p.resenaDe(item.productoId)?.estrellas,
                            comentario: p.resenaDe(item.productoId)?.comentario,
                          ),
                        )
                      : null,
                ),
                if (p.ahorro > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AppEspacios.s),
                    child: Text(
                      'Ahorraste ${Formato.bs(p.ahorro)} con ofertas',
                      key: const Key('ahorro-pedido'),
                      style: textos.bodyMedium?.copyWith(color: c.primary, fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(height: AppEspacios.m),
                const TituloSeccion('Entrega', Icons.place_outlined),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: Text(p.direccionEntrega),
                    subtitle: p.referenciaEntrega == null ? null : Text(p.referenciaEntrega!),
                  ),
                ),
                if (p.notas != null) ...[
                  const SizedBox(height: AppEspacios.s),
                  Card(
                    child: ListTile(leading: const Icon(Icons.chat_bubble_outline), title: Text(p.notas!)),
                  ),
                ],
                if (p.estado.terminado) ...[
                  const SizedBox(height: AppEspacios.l),
                  FilledButton.icon(
                    key: const Key('volver-a-pedir'),
                    onPressed: () => volverAPedir(context, ref, p),
                    icon: const Icon(Icons.replay),
                    label: const Text('Volver a pedir'),
                  ),
                ],
                if (puedeCancelar) ...[
                  const SizedBox(height: AppEspacios.l),
                  OutlinedButton.icon(
                    key: const Key('cancelar-pedido'),
                    style: OutlinedButton.styleFrom(foregroundColor: c.error),
                    onPressed: _cancelando ? null : _cancelar,
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancelar pedido'),
                  ),
                ],
                const SizedBox(height: AppEspacios.xl),
              ],
            ),
          ),
        );
      },
    );
  }
}
