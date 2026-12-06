import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/app.dart';
import 'package:mdrmarket/core/router/app_router.dart';
import 'package:mdrmarket/core/widgets/widgets.dart';
import 'package:mdrmarket/features/carrito/presentation/carrito_controller.dart';
import 'package:mdrmarket/features/catalogo/presentation/catalogo_view.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/pedidos/presentation/pedido_screen.dart';
import 'package:mdrmarket/features/pedidos/presentation/pago_qr_screen.dart';

import 'falsos.dart';

/// Pantallas del cliente con datos falsos (sin internet).
void main() {
  /// La app completa (con su navegación), con la sesión de un cliente.
  Future<void> abrirApp(WidgetTester tester, List overrides) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(retry: (_, _) => null, overrides: overrides.cast(), child: const MdrMarketApp()),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('el catálogo muestra productos, ofertas y filtra por categoría', (tester) async {
    final catalogo = CatalogoFalso();
    // En tablet: entran todas las categorías y la grilla tiene varias columnas.
    await abrirConFalsos(
      tester,
      const CatalogoView(),
      overrides: overridesFalsos(usuario: cliente, catalogo: catalogo),
      tamano: const Size(1024, 900),
    );

    expect(find.text('Pollo a la broaster'), findsOneWidget);
    expect(find.text('Jarabe para la tos'), findsOneWidget);
    expect(find.text('-20%'), findsOneWidget); // etiqueta de oferta
    expect(find.text('Bs 28,00'), findsOneWidget); // precio con oferta
    expect(find.text('Bs 35,00'), findsOneWidget); // precio normal tachado

    await tester.tap(find.text('Salud y Belleza'));
    await esperar(tester);
    expect(catalogo.consultas.last.categoria, 2);
    expect(find.text('Pollo a la broaster'), findsNothing);
    expect(find.text('Jarabe para la tos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comprar: producto → carrito → confirmar → ver el pedido con su PIN', (tester) async {
    final pedidos = PedidosFalso();
    await abrirApp(tester, overridesFalsos(usuario: cliente, pedidos: pedidos));

    // 1. Inicio → "Todos los productos" (debajo de categorías, tiendas y ofertas) → detalle.
    await tester.scrollUntilVisible(
      find.byKey(const Key('producto-10')),
      400,
      scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('producto-10')));
    await esperar(tester);
    expect(find.text('¡Riquísimo!'), findsOneWidget); // reseña
    await tester.tap(find.byKey(const Key('cantidad-mas')));
    await tester.pump();
    expect(find.textContaining('Agregar · Bs 56,00'), findsOneWidget); // 2 × 28

    await tester.tap(find.textContaining('Agregar · '));
    await esperar(tester);
    expect(find.text('Tienes 2 en el carrito'), findsOneWidget);

    // 2. Volver: aparece la barra del carrito (se espera a que se vaya el aviso "Agregaste…").
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(seconds: 6));
    await esperar(tester);
    expect(find.byKey(const Key('barra-carrito')), findsOneWidget);
    await tester.tap(find.byKey(const Key('barra-carrito')));
    await esperar(tester);

    // 3. Carrito → confirmar.
    expect(find.text('Tu carrito'), findsOneWidget);
    await tester.tap(find.textContaining('Continuar'));
    await esperar(tester);
    expect(find.text('Confirmar pedido'), findsOneWidget);

    // En efectivo: con cuánto paga y su cambio (total 61 = 56 + 5 de envío).
    await tester.enterText(find.byKey(const Key('campo-paga-con')), '50');
    await tester.pump();
    expect(find.text('Tiene que ser al menos Bs 61,00'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('campo-paga-con')), '100');
    await tester.pump();
    expect(find.text('El repartidor te dará Bs 39,00 de cambio.'), findsOneWidget);

    // El resumen (debajo de "Cupón y saldo MDR"): envío cotizado a la dirección "Casa".
    await tester.scrollUntilVisible(find.text('Bs 5,00'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Bs 5,00'), findsOneWidget);

    await tester.tap(find.textContaining('Hacer pedido'));
    await esperar(tester);

    expect(pedidos.creado!.destino.direccionId, 1);
    expect(pedidos.creado!.metodoPago, 'efectivo');
    expect(pedidos.creado!.pagaCon, 100);
    expect(pedidos.creado!.carrito.items.single.cantidad, 2);

    // 4. "¡Pedido enviado!" con el PIN; de ahí, a seguirlo.
    expect(find.byKey(const Key('titulo-enviado')), findsOneWidget);
    expect(find.byKey(const Key('pin-enviado')), findsOneWidget);
    await tester.tap(find.byKey(const Key('seguir-pedido')));
    await esperar(tester);
    expect(find.byKey(const Key('pin-entrega')), findsOneWidget);
    expect(find.text('4821'), findsOneWidget);
    final contenedor = ProviderScope.containerOf(tester.element(find.byType(PedidoScreen)));
    expect(contenedor.read(carritoProvider), isNull);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('pagar con QR: al QR de la tienda, se envía el comprobante y la tienda lo revisa', (tester) async {
    final pedidos = PedidosFalso();
    final guardados = <String>[];
    await abrirApp(
      tester,
      overridesFalsos(
        usuario: cliente,
        pedidos: pedidos,
        guardarImagen: (_, nombre) async {
          guardados.add(nombre);
          return 'QR guardado en tu galería';
        },
      ),
    );
    ProviderScope.containerOf(
      tester.element(find.byType(MdrMarketApp)),
    ).read(carritoProvider.notifier).agregar(pollo, 1);
    final router = ProviderScope.containerOf(tester.element(find.byType(MdrMarketApp))).read(routerProvider);
    router.push('/checkout');
    await esperar(tester);

    // Solo dos formas de pago: ni tarjeta ni transferencia.
    expect(find.byKey(const Key('pago-efectivo')), findsOneWidget);
    expect(find.byKey(const Key('pago-qr')), findsOneWidget);
    expect(find.text('Transferencia'), findsNothing);
    expect(find.textContaining('Tarjeta'), findsNothing);

    await tester.tap(find.byKey(const Key('pago-qr')));
    await tester.pump();
    await tester.tap(find.textContaining('Hacer pedido'));
    await esperar(tester);
    expect(pedidos.creado!.metodoPago, 'qr');

    // Se abre el pago: el QR de la tienda, a nombre de quién sale y el plazo.
    expect(find.byKey(const Key('qr-pago')), findsOneWidget);
    expect(find.text('A nombre de Marta Rojas · Banco de prueba'), findsOneWidget);
    expect(find.byKey(const Key('cuenta-regresiva')), findsOneWidget);

    // Lo guarda para subirlo en la app de su banco.
    await tester.ensureVisible(find.byKey(const Key('guardar-qr')));
    await tester.tap(find.byKey(const Key('guardar-qr')));
    await tester.pump();
    expect(guardados, ['qr-pedido-42']);
    expect(find.text('QR guardado en tu galería'), findsOneWidget);
    // Se va el aviso (si no, tapa el botón de abajo).
    await tester.pump(const Duration(seconds: 5));

    // Sin la captura del comprobante no se envía.
    await tester.ensureVisible(find.byKey(const Key('enviar-comprobante')));
    expect(tester.widget<BotonPrincipal>(find.byKey(const Key('enviar-comprobante'))).onPressed, isNull);
    await tester.ensureVisible(find.byKey(const Key('elegir-comprobante')));
    await tester.tap(find.byKey(const Key('elegir-comprobante')));
    await tester.pump();
    expect(find.byKey(const Key('vista-comprobante')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('campo-numero-operacion')), 'OP123');
    await tester.dragUntilVisible(
      find.byKey(const Key('enviar-comprobante')),
      find.descendant(of: find.byType(PagoQrScreen), matching: find.byType(ListView)),
      const Offset(0, -300),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('enviar-comprobante')));
    await esperar(tester);

    expect(pedidos.comprobantes, [(42, 'OP123')]);
    expect(find.byKey(const Key('pago-en-revision')), findsOneWidget);
    expect(find.text('Número de operación: OP123'), findsOneWidget);

    // Vuelve al pedido: la tienda está revisando el pago.
    await tester.ensureVisible(find.text('Ver mi pedido'));
    await tester.tap(find.text('Ver mi pedido'));
    await esperar(tester);
    expect(find.byType(PedidoScreen), findsOneWidget);
    expect(find.byKey(const Key('pago-revisando')), findsOneWidget);
    expect(find.byKey(const Key('falta-pagar-qr')), findsNothing);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('el pedido con QR sin pagar ofrece pagarlo', (tester) async {
    final pedidos = PedidosFalso(
      pedidoActual: pedidoDeEjemplo(metodoPago: 'qr', acciones: const [EstadoPedido.cancelado]),
    );
    await abrirConFalsos(
      tester,
      PedidoScreen(pedidoId: 42),
      overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
    );

    expect(find.byKey(const Key('falta-pagar-qr')), findsOneWidget);
    expect(find.byKey(const Key('pagar-qr')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('el carrito es de un solo negocio', (tester) async {
    final contenedor = ProviderContainer(overrides: overridesFalsos(usuario: cliente).cast());
    addTearDown(contenedor.dispose);
    final carrito = contenedor.read(carritoProvider.notifier);

    expect(carrito.agregar(pollo, 2), isTrue);
    expect(carrito.agregar(papas, 1), isTrue); // mismo negocio
    expect(carrito.agregar(jarabe, 1), isFalse); // otro negocio: hay que preguntar
    expect(contenedor.read(carritoProvider)!.unidades, 3);

    carrito.agregar(pollo, 50); // no pasa del stock (8)
    expect(contenedor.read(carritoProvider)!.cantidadDe(pollo.id), 8);

    carrito.reemplazarCon(jarabe, 1);
    expect(contenedor.read(carritoProvider)!.negocio.nombre, 'Farmacia Central');
    carrito.cambiarCantidad(jarabe.id, 0);
    expect(contenedor.read(carritoProvider), isNull);
  });

  testWidgets('cancelar un pedido pendiente', (tester) async {
    final pedidos = PedidosFalso(pedidoActual: pedidoDeEjemplo(acciones: const [EstadoPedido.cancelado]));
    await abrirConFalsos(
      tester,
      PedidoScreen(pedidoId: 42),
      overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
    );

    expect(find.text('4821'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cancelar-pedido')),
      300,
      scrollable: find.descendant(of: find.byType(PedidoScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.tap(find.byKey(const Key('cancelar-pedido')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Sí, cancelar'));
    await esperar(tester);

    expect(pedidos.cancelados, 1);
    expect(find.textContaining('Pedido cancelado'), findsOneWidget);
    expect(find.byKey(const Key('cancelar-pedido')), findsNothing);
    await cerrar(tester);
  });

  testWidgets('un pedido entregado se puede calificar', (tester) async {
    final pedidos = PedidosFalso(pedidoActual: pedidoDeEjemplo(estado: EstadoPedido.entregado));
    await abrirConFalsos(
      tester,
      PedidoScreen(pedidoId: 42),
      overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
    );

    expect(find.byKey(const Key('calificar-negocio')), findsOneWidget);
    // Más abajo (arriba están calificar al repartidor y "¿Todo llegó como esperabas?").
    await tester.scrollUntilVisible(find.text('Entrega'), 300);
    expect(find.text('Calificar producto'), findsNWidgets(2));
    expect(find.byKey(const Key('pin-entrega')), findsNothing); // ya no hace falta el PIN
    await cerrar(tester);
  });
}
