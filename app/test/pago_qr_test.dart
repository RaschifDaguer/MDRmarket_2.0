import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/app.dart';
import 'package:mdrmarket/core/router/app_router.dart';
import 'package:mdrmarket/features/carrito/presentation/carrito_controller.dart';
import 'package:mdrmarket/features/comerciante/presentation/cobro_qr_screen.dart';
import 'package:mdrmarket/features/comerciante/presentation/pedido_negocio_screen.dart';
import 'package:mdrmarket/features/comerciante/presentation/pestanas/mas_tab.dart';
import 'package:mdrmarket/features/notificaciones/domain/notificacion.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/pedidos/presentation/pago_qr_screen.dart';
import 'package:mdrmarket/features/pedidos/presentation/pedido_screen.dart';

import 'falsos.dart';

/// Pago con QR de verdad: el cliente paga al QR de la tienda y envía el
/// comprobante; la tienda revisa en su banco y confirma (o lo devuelve).
void main() {
  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Mueve la lista de la pantalla hasta que se vea [buscado] (hacia abajo, o hacia [arriba]).
  Future<void> verEnLista(WidgetTester tester, Finder buscado, {bool arriba = false}) async {
    await tester.dragUntilVisible(buscado, find.byType(ListView).first, Offset(0, arriba ? 300 : -300));
    await tester.pump();
  }

  /// Pedido con QR que el cliente ya pagó y la tienda tiene que revisar.
  Pedido enRevision({EstadoPedido estado = EstadoPedido.pendiente, String estadoPago = 'en_revision'}) =>
      pedidoDeEjemplo(
        paraNegocio: true,
        estado: estado,
        metodoPago: 'qr',
        estadoPago: estadoPago,
        aceptarAntes: DateTime.now().add(const Duration(minutes: 15)),
        acciones: estado == EstadoPedido.pendiente ? const [EstadoPedido.rechazado] : const [],
        pagoQr: PagoQr(
          titular: 'Marta Rojas',
          tieneComprobante: true,
          comprobanteSubido: DateTime.now(),
          numeroOperacion: 'OP123',
          enviados: 1,
        ),
      );

  group('cliente', () {
    testWidgets('sin QR de la tienda, en el checkout solo se paga en efectivo', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pedidos = PedidosFalso()..aceptaQr = false;
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: overridesFalsos(usuario: cliente, pedidos: pedidos).cast(),
          child: const MdrMarketApp(),
        ),
      );
      await esperar(tester);
      final contenedor = ProviderScope.containerOf(tester.element(find.byType(MdrMarketApp)));
      contenedor.read(carritoProvider.notifier).agregar(pollo, 1);
      contenedor.read(routerProvider).push('/checkout');
      await esperar(tester);

      final qr = tester.widget<RadioListTile<String>>(find.byKey(const Key('pago-qr')));
      expect(qr.enabled, isFalse);
      expect(find.text('Esta tienda todavía no recibe pagos con QR'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('si la tienda no confirmó el pago, ve el motivo y cuántos intentos le quedan', (tester) async {
      final pedidos = PedidosFalso(
        pedidoActual: pedidoDeEjemplo(
          metodoPago: 'qr',
          acciones: const [EstadoPedido.cancelado],
          pagoQr: PagoQr(
            titular: 'Marta Rojas',
            motivoRechazo: 'No llegó a mi cuenta',
            enviados: 1,
            pagarAntes: DateTime.now().add(const Duration(minutes: 8)),
          ),
        ),
      );
      await abrirConFalsos(
        tester,
        const PagoQrScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );

      expect(find.byKey(const Key('pago-rechazado')), findsOneWidget);
      expect(find.textContaining('No llegó a mi cuenta'), findsOneWidget);
      expect(find.textContaining('te quedan 2'), findsOneWidget);
      await verEnLista(tester, find.byKey(const Key('elegir-comprobante')));
      expect(find.byKey(const Key('elegir-comprobante')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('con los 3 comprobantes enviados ya no puede enviar otro', (tester) async {
      final pedidos = PedidosFalso(
        pedidoActual: pedidoDeEjemplo(
          metodoPago: 'qr',
          pagoQr: const PagoQr(titular: 'Marta Rojas', motivoRechazo: 'El monto no es el del pedido', enviados: 3),
        ),
      );
      await abrirConFalsos(
        tester,
        const PagoQrScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );

      await verEnLista(tester, find.byKey(const Key('sin-intentos')));
      expect(find.byKey(const Key('sin-intentos')), findsOneWidget);
      expect(find.byKey(const Key('elegir-comprobante')), findsNothing);
      expect(find.byKey(const Key('enviar-comprobante')), findsNothing);
      await cerrar(tester);
    });

    testWidgets('cancelado con el pago enviado: la tienda debe devolverlo', (tester) async {
      final pedidos = PedidosFalso(
        pedidoActual: pedidoDeEjemplo(estado: EstadoPedido.cancelado, metodoPago: 'qr', estadoPago: 'por_devolver'),
      );
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );

      expect(find.byKey(const Key('pago-por-devolver')), findsOneWidget);
      expect(find.text('La tienda debe devolverte Bs 73,00'), findsOneWidget);
      expect(find.byKey(const Key('pagar-qr')), findsNothing);
      await cerrar(tester);
    });
  });

  group('tienda', () {
    testWidgets('revisa el comprobante y confirma el pago: el pedido queda aceptado', (tester) async {
      final negocio = MiNegocioFalso()..pedidoMostrado = enRevision();
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioConQr]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('revisar-pago')), findsOneWidget);
      expect(find.byKey(const Key('comprobante-cliente')), findsOneWidget);
      expect(find.text('Número de operación: OP123'), findsOneWidget);
      // No hay "Aceptar": se acepta al confirmar el pago.
      expect(find.byKey(const Key('accion-confirmado')), findsNothing);
      expect(find.text('Pedido nuevo'), findsNothing);

      await verEnLista(tester, find.byKey(const Key('pago-llego')));
      await tester.tap(find.byKey(const Key('pago-llego')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('¿Llegaron Bs 73,00 a tu cuenta?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmar-pago-llego')));
      await esperar(tester);

      expect(negocio.revisiones, [(true, null)]);
      expect(find.byKey(const Key('revisar-pago'), skipOffstage: false), findsNothing);
      // Quedó aceptado: lo que sigue es alistarlo.
      expect(find.byKey(const Key('accion-preparando')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('si el pago no llegó, lo dice con un motivo', (tester) async {
      final negocio = MiNegocioFalso()..pedidoMostrado = enRevision();
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioConQr]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await verEnLista(tester, find.byKey(const Key('pago-no-llego')));
      await tester.tap(find.byKey(const Key('pago-no-llego')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('motivo-no-llego')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirmar-motivo')));
      await esperar(tester);

      expect(negocio.revisiones, [(false, 'No llegó a mi cuenta')]);
      await verEnLista(tester, find.byKey(const Key('esperando-pago-qr')), arriba: true);
      expect(find.byKey(const Key('esperando-pago-qr')), findsOneWidget);
      expect(find.textContaining('No llegó a mi cuenta'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('pedido cancelado con el pago: marca que lo devolvió', (tester) async {
      final negocio = MiNegocioFalso()
        ..pedidoMostrado = enRevision(estado: EstadoPedido.cancelado, estadoPago: 'por_devolver');
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioConQr]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('devolver-pago')), findsOneWidget);
      // Sin confirmar el pago, también puede decir que nunca le llegó.
      expect(find.byKey(const Key('pago-nunca-llego')), findsOneWidget);

      await verEnLista(tester, find.byKey(const Key('marcar-devuelto')));
      await tester.tap(find.byKey(const Key('marcar-devuelto')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('confirmar-devolucion')));
      await esperar(tester);

      expect(negocio.devoluciones, [true]);
      expect(find.byKey(const Key('devolver-pago'), skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('si ya confirmó el pago, solo puede marcarlo como devuelto', (tester) async {
      final negocio = MiNegocioFalso()
        ..pedidoMostrado = pedidoDeEjemplo(
          paraNegocio: true,
          estado: EstadoPedido.cancelado,
          metodoPago: 'qr',
          estadoPago: 'por_devolver',
          pagoQr: PagoQr(titular: 'Marta Rojas', confirmado: DateTime.now(), enviados: 1),
        );
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioConQr]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('marcar-devuelto')), findsOneWidget);
      expect(find.byKey(const Key('pago-nunca-llego')), findsNothing);
      await cerrar(tester);
    });

    testWidgets('sube el QR de cobro de su banco', (tester) async {
      final negocio = MiNegocioFalso();
      await abrirConFalsos(
        tester,
        const CobroQrScreen(),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioAprobado]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('como-funciona-qr')), findsOneWidget);
      // Sin imagen ni titular no se guarda.
      await tester.tap(find.byKey(const Key('guardar-qr-cobro')));
      await tester.pump();
      expect(find.text('Escribe a nombre de quién sale el QR, como aparece en tu banco.'), findsOneWidget);
      expect(negocio.qrGuardados, isEmpty);

      await tester.tap(find.byKey(const Key('elegir-qr-cobro')));
      await tester.pump();
      await verEnLista(tester, find.byKey(const Key('campo-titular')));
      await tester.enterText(find.byKey(const Key('campo-titular')), 'Marta Rojas');
      await verEnLista(tester, find.byKey(const Key('campo-banco')));
      await tester.enterText(find.byKey(const Key('campo-banco')), 'Banco de prueba');
      await tester.tap(find.byKey(const Key('guardar-qr-cobro')));
      await esperar(tester);

      expect(negocio.qrGuardados, [('Marta Rojas', 'Banco de prueba')]);
      expect(find.text('Listo: tus clientes ya pueden pagarte con QR'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('con el QR subido lo ve y puede quitarlo', (tester) async {
      final negocio = MiNegocioFalso();
      await abrirConFalsos(
        tester,
        const CobroQrScreen(),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioConQr]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('mi-qr-cobro')), findsOneWidget);
      expect(find.text('A nombre de Marta Rojas'), findsOneWidget);
      await verEnLista(tester, find.byKey(const Key('quitar-qr')));
      await tester.tap(find.byKey(const Key('quitar-qr')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('confirmar-quitar-qr')));
      await esperar(tester);

      expect(negocio.qrQuitados, 1);
      await cerrar(tester);
    });

    testWidgets('en "Más" está el cobro con QR', (tester) async {
      await abrirConFalsos(
        tester,
        const MasTab(negocio: negocioConQr),
        overrides: overridesFalsos(usuario: comerciante, negocios: [negocioConQr]),
      );

      expect(find.byKey(const Key('mas-/negocio/cobro-qr')), findsOneWidget);
      expect(find.text('A nombre de Marta Rojas'), findsOneWidget);
      await cerrar(tester);
    });
  });

  test('los avisos traen la pantalla que abren', () {
    final aviso = Notificacion.fromJson(const {
      'id': 1,
      'tipo': 'pago_por_revisar',
      'titulo': 'Revisa el pago del pedido #42',
      'pedido_id': 42,
      'ruta': '/negocio/pedido/42',
    });
    expect(aviso.ruta, '/negocio/pedido/42');
    expect(aviso.leidaYa().ruta, '/negocio/pedido/42');
  });
}
