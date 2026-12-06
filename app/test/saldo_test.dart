import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/app.dart';
import 'package:mdrmarket/core/formato/formato.dart';
import 'package:mdrmarket/core/router/app_router.dart';
import 'package:mdrmarket/features/carrito/presentation/carrito_controller.dart';
import 'package:mdrmarket/features/comerciante/presentation/pedido_negocio_screen.dart';
import 'package:mdrmarket/features/cuenta/presentation/cuenta_view.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/pedidos/presentation/pedido_screen.dart';
import 'package:mdrmarket/features/repartidor/presentation/pedido_actual_screen.dart' show abrirEnlaceProvider;
import 'package:mdrmarket/features/saldo/domain/saldo.dart';
import 'package:mdrmarket/features/saldo/presentation/saldo_screen.dart';

import 'falsos.dart';

/// Cupones y saldo MDR: la pantalla "Saldo MDR" (invitar a un amigo, poner el
/// código de quien te invitó, movimientos), el cupón y el saldo al confirmar
/// el pedido, y cómo se ven en el pedido del cliente y de la tienda.
void main() {
  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Baja por [lista] hasta que [buscado] quede en la pantalla (no solo construido).
  Future<void> verEn(WidgetTester tester, Finder buscado, {Finder? lista}) async {
    await tester.scrollUntilVisible(
      buscado,
      200,
      scrollable: lista == null
          ? find.byType(Scrollable).first
          : find.descendant(of: lista, matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(buscado);
    await tester.pump();
  }

  /// La app completa (con su navegación) y lo que haga falta en el contenedor.
  Future<ProviderContainer> abrirApp(WidgetTester tester, List overrides) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(retry: (_, _) => null, overrides: overrides.cast(), child: const MdrMarketApp()),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return ProviderScope.containerOf(tester.element(find.byType(MdrMarketApp)));
  }

  /// Checkout con un pollo (Bs 28) en el carrito.
  Future<void> abrirCheckout(WidgetTester tester, {required PedidosFalso pedidos, SaldoFalso? saldo}) async {
    final contenedor = await abrirApp(tester, overridesFalsos(usuario: cliente, pedidos: pedidos, saldo: saldo));
    contenedor.read(carritoProvider.notifier).agregar(pollo, 1);
    contenedor.read(routerProvider).push('/checkout');
    await esperar(tester);
  }

  group('Saldo MDR', () {
    testWidgets('muestra el saldo, el código para invitar, lo comparte por WhatsApp y lo copia', (tester) async {
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (llamada) async {
        if (llamada.method == 'Clipboard.setData') copiado = (llamada.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final abiertos = <Uri>[];
      await abrirConFalsos(
        tester,
        const SaldoScreen(),
        overrides: [
          ...overridesFalsos(usuario: cliente, saldo: SaldoFalso()),
          abrirEnlaceProvider.overrideWithValue((uri) async {
            abiertos.add(uri);
            return true;
          }),
        ],
      );
      await esperar(tester);

      expect(
        find.descendant(of: find.byKey(const Key('saldo-actual')), matching: find.text('Bs 12,50')),
        findsOneWidget,
      );
      expect(find.text('Vuelto del 2 %'), findsOneWidget);
      expect(tester.widget<SelectableText>(find.byKey(const Key('codigo-invitacion'))).data, 'EMMA7KQ');
      // "Bs" y el número no se separan al pasar de línea (espacio que no corta).
      expect(find.textContaining('ganan Bs\u00A010,00 cada uno'), findsOneWidget);
      expect(find.textContaining('primer pedido de Bs\u00A030,00 o más'), findsWidgets);

      // WhatsApp: el mensaje lleva el código, el mínimo, el bono y el link de la app.
      await tester.ensureVisible(find.byKey(const Key('invitar-whatsapp')));
      await tester.tap(find.byKey(const Key('invitar-whatsapp')));
      await tester.pump();
      expect(abiertos.single.host, 'wa.me');
      final mensaje = abiertos.single.queryParameters['text']!;
      expect(mensaje, contains('mi código EMMA7KQ'));
      expect(mensaje, contains('ganamos Bs 10,00 cada uno'));
      expect(mensaje, contains('de Bs 30,00 o más'));
      expect(mensaje, endsWith('https://mdr.test/app/'));

      await tester.ensureVisible(find.byKey(const Key('copiar-codigo')));
      await tester.tap(find.byKey(const Key('copiar-codigo')));
      await tester.pump();
      expect(copiado, 'EMMA7KQ');
      expect(find.text('Código copiado'), findsOneWidget);

      expect(find.text('Invitaste a 2 amigos · ganaste Bs 20,00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('lista los movimientos: lo que entra con "+" y lo que sale con "−"', (tester) async {
      await abrirConFalsos(
        tester,
        const SaldoScreen(),
        overrides: overridesFalsos(usuario: cliente, saldo: SaldoFalso()),
      );
      await esperar(tester);

      final lista = find.byKey(const Key('lista-saldo'));
      await verEn(tester, find.byKey(const Key('movimiento-2')), lista: lista);
      final pago = find.byKey(const Key('movimiento-3'));
      expect(find.descendant(of: pago, matching: find.text('Pagaste un pedido')), findsOneWidget);
      expect(find.descendant(of: pago, matching: find.text('−Bs 7,50')), findsOneWidget);
      expect(
        find.descendant(of: pago, matching: find.textContaining('Usaste tu saldo en el pedido #40')),
        findsOneWidget,
      );
      final invitacion = find.byKey(const Key('movimiento-2'));
      expect(find.descendant(of: invitacion, matching: find.text('Invitación')), findsOneWidget);
      expect(find.descendant(of: invitacion, matching: find.text('+Bs 10,00')), findsOneWidget);

      await verEn(tester, find.byKey(const Key('aviso-saldo')), lista: lista);
      expect(find.textContaining('no se retira, no se transfiere'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('el código de quien lo invitó: si no existe lo dice; si sirve queda "Te invitó Ana"', (tester) async {
      final saldo = SaldoFalso();
      await abrirConFalsos(
        tester,
        const SaldoScreen(),
        overrides: overridesFalsos(usuario: cliente, saldo: saldo),
      );
      await esperar(tester);

      final lista = find.byKey(const Key('lista-saldo'));
      final campo = find.byKey(const Key('campo-codigo-invitacion'));
      final guardar = find.byKey(const Key('guardar-codigo-invitacion'));
      await verEn(tester, guardar, lista: lista);
      expect(tester.widget<FilledButton>(guardar).onPressed, isNull); // sin escribir nada

      await tester.enterText(campo, 'NOEXISTE');
      await esperar(tester); // la lista se mueve para mostrar el campo; mientras se mueve no recibe toques
      await tester.tap(guardar);
      await esperar(tester);
      expect(find.text('Ese código no existe. Revisa que esté bien escrito.'), findsOneWidget);
      expect(saldo.invitaciones, isEmpty);

      await tester.enterText(campo, 'ana7kq');
      await esperar(tester); // la lista se mueve para mostrar el campo; mientras se mueve no recibe toques
      await tester.tap(guardar);
      await esperar(tester);
      expect(saldo.invitaciones, ['ana7kq']);
      expect(find.text('Listo: te invitó Ana'), findsOneWidget);
      expect(find.byKey(const Key('poner-codigo-invitacion')), findsNothing);
      expect(find.text('Te invitó Ana'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('cuenta nueva sin saldo: sin movimientos y, si ya no puede, sin pedir el código', (tester) async {
      await abrirConFalsos(
        tester,
        const SaldoScreen(),
        overrides: overridesFalsos(
          usuario: cliente,
          saldo: SaldoFalso(datos: sinSaldo),
        ),
      );
      await esperar(tester);

      expect(
        find.descendant(of: find.byKey(const Key('saldo-actual')), matching: find.text('Bs 0,00')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('como-gana-vuelto')), findsNothing); // vuelto apagado (0 %)
      expect(find.byKey(const Key('poner-codigo-invitacion')), findsNothing);
      expect(find.byKey(const Key('resumen-invitados')), findsNothing);
      await verEn(tester, find.byKey(const Key('sin-movimientos')), lista: find.byKey(const Key('lista-saldo')));
      expect(find.byKey(const Key('sin-movimientos')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('con las invitaciones pausadas (bono 0) no se ofrece invitar', (tester) async {
      await abrirConFalsos(
        tester,
        const SaldoScreen(),
        overrides: overridesFalsos(
          usuario: cliente,
          saldo: SaldoFalso(datos: const SaldoMdr(saldo: 3, codigo: 'EMMA7KQ', puedePonerCodigo: true)),
        ),
      );
      await esperar(tester);

      expect(find.byKey(const Key('invitar-amigo')), findsNothing);
      expect(find.byKey(const Key('poner-codigo-invitacion')), findsNothing);
      expect(find.text('Bs 3,00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('en "Cuenta" aparece "Saldo MDR" con lo que tiene; la ruta /saldo abre la pantalla', (tester) async {
      await abrirConFalsos(
        tester,
        CuentaView(usuario: cliente),
        overrides: overridesFalsos(usuario: cliente, saldo: SaldoFalso()),
      );
      await esperar(tester);
      expect(find.byKey(const Key('cuenta-saldo')), findsOneWidget);
      expect(find.text('Saldo MDR'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('cuenta-saldo-monto'))).data, 'Bs 12,50');
      await cerrar(tester);

      final contenedor = await abrirApp(tester, overridesFalsos(usuario: cliente, saldo: SaldoFalso()));
      contenedor.read(routerProvider).push('/saldo');
      await esperar(tester);
      expect(find.byType(SaldoScreen), findsOneWidget);
      expect(find.byKey(const Key('codigo-invitacion')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('sin saldo, "Cuenta" no muestra monto', (tester) async {
      await abrirConFalsos(
        tester,
        CuentaView(usuario: cliente),
        overrides: overridesFalsos(usuario: cliente),
      );
      await esperar(tester);
      expect(find.byKey(const Key('cuenta-saldo')), findsOneWidget);
      expect(find.byKey(const Key('cuenta-saldo-monto')), findsNothing);
      await cerrar(tester);
    });
  });

  group('Cupón y saldo al pedir', () {
    testWidgets('un cupón que no existe muestra el motivo; uno que sirve descuenta del total', (tester) async {
      final pedidos = PedidosFalso();
      final saldo = SaldoFalso(datos: sinSaldo);
      await abrirCheckout(tester, pedidos: pedidos, saldo: saldo);

      // Sin saldo no se ofrece "Usar mi saldo".
      expect(find.byKey(const Key('usar-saldo')), findsNothing);

      final campo = find.byKey(const Key('campo-cupon'));
      await verEn(tester, campo);
      await tester.enterText(campo, 'NOEXISTE');
      await tester.tap(find.byKey(const Key('aplicar-cupon')));
      await esperar(tester);
      expect(find.text('Ese cupón no existe. Revisa que esté bien escrito.'), findsOneWidget);
      expect(find.byKey(const Key('cupon-aplicado')), findsNothing);

      await tester.enterText(campo, 'bienvenido10');
      await tester.pump();
      expect(find.text('Ese cupón no existe. Revisa que esté bien escrito.'), findsNothing); // al escribir se borra
      await tester.tap(find.byKey(const Key('aplicar-cupon')));
      await esperar(tester);
      expect(saldo.cuponesRevisados.last, ('bienvenido10', pollo.negocio.id, 28.0));
      expect(find.byKey(const Key('cupon-aplicado')), findsOneWidget);
      expect(find.text('Cupón BIENVENIDO10 · −Bs 2,80'), findsOneWidget);

      final fila = find.byKey(const Key('cupon-checkout'));
      await verEn(tester, fila);
      expect(find.descendant(of: fila, matching: find.text('−Bs 2,80')), findsOneWidget);

      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);
      expect(pedidos.creado!.cupon, 'BIENVENIDO10');
      expect(pedidos.creado!.usarSaldo, isFalse);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('quitar el cupón vuelve al total sin descuento y no lo manda', (tester) async {
      final pedidos = PedidosFalso();
      await abrirCheckout(
        tester,
        pedidos: pedidos,
        saldo: SaldoFalso(datos: sinSaldo),
      );

      final campo = find.byKey(const Key('campo-cupon'));
      await verEn(tester, campo);
      await tester.enterText(campo, 'BIENVENIDO10');
      await tester.tap(find.byKey(const Key('aplicar-cupon')));
      await esperar(tester);
      await tester.tap(find.byKey(const Key('quitar-cupon')));
      await tester.pump();
      expect(find.byKey(const Key('cupon-aplicado')), findsNothing);
      expect(find.byKey(const Key('cupon-checkout')), findsNothing);

      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);
      expect(pedidos.creado!.cupon, isNull);
      await cerrar(tester);
    });

    testWidgets('"Usar mi saldo" paga productos hasta donde alcance (nunca el envío)', (tester) async {
      final pedidos = PedidosFalso();
      // Más saldo que los productos: solo se usan los Bs 28 del pollo.
      await abrirCheckout(
        tester,
        pedidos: pedidos,
        saldo: SaldoFalso(datos: const SaldoMdr(saldo: 50, codigo: 'EMMA7KQ')),
      );

      final interruptor = find.byKey(const Key('usar-saldo'));
      await verEn(tester, interruptor);
      expect(find.text('Tienes Bs 50,00 para tus productos'), findsOneWidget);
      await tester.tap(interruptor);
      await tester.pump();
      expect(find.text('Usas Bs 28,00 de tus Bs 50,00'), findsOneWidget);

      final fila = find.byKey(const Key('saldo-checkout'));
      await verEn(tester, fila);
      expect(find.descendant(of: fila, matching: find.text('−Bs 28,00')), findsOneWidget);

      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);
      expect(pedidos.creado!.usarSaldo, isTrue);
      expect(pedidos.creado!.cupon, isNull);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('cupón y saldo juntos: el saldo cubre lo que queda después del cupón', (tester) async {
      final pedidos = PedidosFalso();
      await abrirCheckout(
        tester,
        pedidos: pedidos,
        saldo: SaldoFalso(datos: const SaldoMdr(saldo: 50, codigo: 'X')),
      );

      final campo = find.byKey(const Key('campo-cupon'));
      await verEn(tester, campo);
      await tester.enterText(campo, 'BIENVENIDO10');
      await tester.tap(find.byKey(const Key('aplicar-cupon')));
      await esperar(tester);
      await verEn(tester, find.byKey(const Key('usar-saldo')));
      await tester.tap(find.byKey(const Key('usar-saldo')));
      await tester.pump();
      expect(find.text('Usas Bs 25,20 de tus Bs 50,00'), findsOneWidget); // 28 − 2,80

      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);
      expect(pedidos.creado!.cupon, 'BIENVENIDO10');
      expect(pedidos.creado!.usarSaldo, isTrue);
      await cerrar(tester);
    });

    testWidgets('si al pedir el cupón ya se terminó, se quita y se dice por qué', (tester) async {
      final pedidos = PedidosFalso()..cuponAgotadoAlPedir = true;
      await abrirCheckout(
        tester,
        pedidos: pedidos,
        saldo: SaldoFalso(datos: sinSaldo),
      );

      final campo = find.byKey(const Key('campo-cupon'));
      await verEn(tester, campo);
      await tester.enterText(campo, 'BIENVENIDO10');
      await tester.tap(find.byKey(const Key('aplicar-cupon')));
      await esperar(tester);
      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);

      expect(pedidos.creado, isNull);
      expect(find.byKey(const Key('cupon-aplicado')), findsNothing);
      expect(find.text('Este cupón ya se terminó.'), findsWidgets);

      // Sin el cupón, el pedido sale normal.
      pedidos.cuponAgotadoAlPedir = false;
      await tester.tap(find.textContaining('Hacer pedido'));
      await esperar(tester);
      expect(pedidos.creado!.cupon, isNull);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });
  });

  group('En el pedido', () {
    testWidgets('el cliente ve el cupón y el saldo restados', (tester) async {
      final pedidos = PedidosFalso(
        pedidoActual: pedidoDeEjemplo(cupon: 'BIENVENIDO10', descuentoCupon: 6.8, saldoUsado: 5),
      );
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );
      await esperar(tester);

      final cupon = find.byKey(const Key('monto-cupon'));
      await verEn(tester, cupon);
      expect(find.descendant(of: cupon, matching: find.text('Cupón BIENVENIDO10')), findsOneWidget);
      expect(find.descendant(of: cupon, matching: find.text('−Bs 6,80')), findsOneWidget);
      final saldo = find.byKey(const Key('monto-saldo'));
      expect(find.descendant(of: saldo, matching: find.text('−Bs 5,00')), findsOneWidget);
      expect(find.text(Formato.bs(73 - 6.8 - 5)), findsWidgets); // el total ya descontado
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('sin cupón ni saldo no aparecen esas líneas', (tester) async {
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(
          usuario: cliente,
          pedidos: PedidosFalso(pedidoActual: pedidoDeEjemplo()),
        ),
      );
      await esperar(tester);
      expect(find.byKey(const Key('monto-cupon'), skipOffstage: false), findsNothing);
      expect(find.byKey(const Key('monto-saldo'), skipOffstage: false), findsNothing);
      await cerrar(tester);
    });

    testWidgets('la tienda ve que ese descuento lo paga MDR Market', (tester) async {
      final negocio = MiNegocioFalso()
        ..pedidoMostrado = pedidoDeEjemplo(
          paraNegocio: true,
          estado: EstadoPedido.confirmado,
          cupon: 'BIENVENIDO10',
          descuentoCupon: 6.8,
          saldoUsado: 5,
          pagadoPorMdr: 11.8,
        );
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioAprobado]),
      );
      await esperar(tester);

      final aviso = find.byKey(const Key('pagado-por-mdr'));
      await verEn(tester, aviso);
      expect(find.descendant(of: aviso, matching: find.text('MDR Market te paga Bs 11,80')), findsOneWidget);
      expect(
        find.descendant(of: aviso, matching: find.textContaining('(cupón BIENVENIDO10 y saldo MDR)')),
        findsOneWidget,
      );
      expect(find.descendant(of: aviso, matching: find.textContaining('se resta de la comisión')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('sin descuento, la tienda no ve el aviso', (tester) async {
      final negocio = MiNegocioFalso()
        ..pedidoMostrado = pedidoDeEjemplo(paraNegocio: true, estado: EstadoPedido.confirmado);
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioAprobado]),
      );
      await esperar(tester);
      expect(find.byKey(const Key('pagado-por-mdr'), skipOffstage: false), findsNothing);
      await cerrar(tester);
    });
  });

  test('SaldoMdr, CuponValidado y Pedido leen la respuesta de la API', () {
    const pedidoJsonMinimo = {'id': 1, 'estado': 'pendiente'};
    final saldo = SaldoMdr.fromJson({
      'saldo': '12.50',
      'codigo_invitacion': 'EMMA7KQ',
      'url_app': 'https://mdr.test/app/',
      'bono_invitacion': 10,
      'compra_minima_invitacion': '30.00',
      'cashback_pct': 2.5,
      'invitado_por': 'Ana',
      'puede_poner_codigo': false,
      'invitados': 1,
      'ganado_invitando': '10.00',
      'movimientos': [
        {
          'id': 7,
          'tipo': 'cashback',
          'monto': '0.56',
          'saldo_despues': '12.50',
          'descripcion': 'Vuelto del 2 % de tu pedido #40',
          'pedido_id': 40,
          'fecha': '2026-12-06T14:00:00Z',
        },
      ],
    });
    expect(saldo.saldo, 12.5);
    expect(saldo.codigo, 'EMMA7KQ');
    expect(saldo.compraMinimaInvitacion, 30);
    expect(saldo.cashbackPct, 2.5);
    expect(saldo.invitadoPor, 'Ana');
    expect(saldo.invitacionesActivas, isTrue);
    expect(saldo.movimientos.single.titulo, 'Vuelto de tu pedido');
    expect(saldo.movimientos.single.entra, isTrue);
    expect(saldo.movimientos.single.pedidoId, 40);

    final cupon = CuponValidado.fromJson({
      'codigo': 'BIENVENIDO10',
      'texto': '10 % de descuento (hasta Bs 15.00)',
      'descripcion': null,
      'descuento': '2.80',
    });
    expect(cupon.descuento, 2.8);
    expect(cupon.descripcion, isNull);

    final pedido = Pedido.fromJson({
      ...pedidoJsonMinimo,
      'cupon': 'BIENVENIDO10',
      'descuento_cupon': '2.80',
      'saldo_usado': '5.00',
      'pagado_por_mdr': '7.80',
    });
    expect(pedido.cupon, 'BIENVENIDO10');
    expect(pedido.descuentoCupon, 2.8);
    expect(pedido.saldoUsado, 5);
    expect(pedido.pagadoPorMdr, 7.8);
    expect(Pedido.fromJson(pedidoJsonMinimo).pagadoPorMdr, isNull);
  });
}
