import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/app.dart';
import 'package:mdrmarket/features/catalogo/presentation/tienda_screen.dart';
import 'package:mdrmarket/features/comerciante/presentation/pedido_negocio_screen.dart';
import 'package:mdrmarket/features/link_tienda/data/link_tienda_repository.dart';
import 'package:mdrmarket/features/link_tienda/domain/mi_link.dart';
import 'package:mdrmarket/features/link_tienda/presentation/mi_link_screen.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/repartidor/presentation/pedido_actual_screen.dart' show abrirEnlaceProvider;

import 'falsos.dart';

/// Link propio de cada tienda: "Tu link" del comerciante (QR, compartir,
/// afiche, cambiarlo), abrir la app desde el link y el pedido que llegó por ahí.
void main() {
  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Baja por la lista de "Tu link" hasta que se vea [buscado].
  Future<void> verEnLista(WidgetTester tester, Finder buscado) => tester.scrollUntilVisible(
    buscado,
    200,
    scrollable: find.descendant(of: find.byKey(const Key('lista-mi-link')), matching: find.byType(Scrollable)).first,
  );

  /// "Tu link" de Pollos Marta. Guarda los enlaces que se abren (WhatsApp, afiche).
  Future<List<Uri>> abrirMiLink(WidgetTester tester, LinkTiendaFalso link) async {
    final abiertos = <Uri>[];
    await abrirConFalsos(
      tester,
      const MiLinkScreen(),
      overrides: [
        ...overridesFalsos(usuario: comerciante, negocios: const [negocioAprobado], linkTienda: link),
        abrirEnlaceProvider.overrideWithValue((uri) async {
          abiertos.add(uri);
          return true;
        }),
      ],
    );
    await esperar(tester);
    return abiertos;
  }

  /// La app completa (con su navegación y la sesión de [usuario]).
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

  group('Tu link (comerciante)', () {
    testWidgets('muestra el QR y el link; se comparte por WhatsApp, se copia y se imprime el afiche', (tester) async {
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (llamada) async {
        if (llamada.method == 'Clipboard.setData') copiado = (llamada.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final abiertos = await abrirMiLink(tester, LinkTiendaFalso());

      expect(find.byKey(const Key('qr-mi-link')), findsOneWidget);
      expect(tester.widget<SelectableText>(find.byKey(const Key('url-mi-link'))).data, 'mdr.test/t/pollos-marta');
      expect(find.textContaining('no pagan comisión (la normal es 10 %) durante 30 días'), findsOneWidget);
      expect(find.byKey(const Key('link-no-disponible')), findsNothing);

      // WhatsApp: un mensaje con el nombre de la tienda y el link.
      await tester.ensureVisible(find.byKey(const Key('compartir-whatsapp')));
      await tester.tap(find.byKey(const Key('compartir-whatsapp')));
      await tester.pump();
      expect(abiertos.single.host, 'wa.me');
      expect(
        abiertos.single.queryParameters['text'],
        'Pide de Pollos Marta a domicilio en MDR Market: https://mdr.test/t/pollos-marta',
      );

      // El afiche para imprimir (se abre en el navegador).
      await tester.ensureVisible(find.byKey(const Key('imprimir-afiche')));
      await tester.tap(find.byKey(const Key('imprimir-afiche')));
      await tester.pump();
      expect(abiertos.last.toString(), 'https://mdr.test/t/pollos-marta/afiche');

      await tester.tap(find.byKey(const Key('copiar-link')));
      await tester.pump();
      expect(copiado, 'https://mdr.test/t/pollos-marta');
      expect(find.text('Link copiado'), findsOneWidget);

      final sinPedidos = find.text('Todavía no llegaron pedidos por tu link este mes. ¡Compártelo!');
      await verEnLista(tester, sinPedidos);
      expect(sinPedidos, findsOneWidget);

      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('sin aprobar avisa que el link todavía no abre la tienda; muestra lo que trajo este mes', (
      tester,
    ) async {
      await abrirMiLink(
        tester,
        LinkTiendaFalso(
          link: const MiLink(
            slug: 'pollos-marta',
            url: 'https://mdr.test/t/pollos-marta',
            urlAfiche: 'https://mdr.test/t/pollos-marta/afiche',
            disponible: false,
            comisionPct: 10,
            comisionLinkPct: 2.5,
            dias: 15,
            pedidosMes: 3,
            ventasMes: 240,
            ahorroMes: 18,
          ),
        ),
      );

      expect(find.byKey(const Key('link-no-disponible')), findsOneWidget);
      expect(find.textContaining('pagan 2,5 % de comisión (la normal es 10 %) durante 15 días'), findsOneWidget);
      await verEnLista(tester, find.byKey(const Key('resumen-link')));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Pedidos'), findsOneWidget);
      expect(find.text('Bs 240,00'), findsOneWidget);
      expect(find.text('Bs 18,00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('cambiar el link: avisa que el anterior deja de funcionar y muestra el error de la API', (
      tester,
    ) async {
      final link = LinkTiendaFalso();
      await abrirMiLink(tester, link);

      await verEnLista(tester, find.byKey(const Key('cambiar-link')));
      await tester.tap(find.byKey(const Key('cambiar-link')));
      await esperar(tester);
      expect(find.byKey(const Key('aviso-cambiar-link')), findsOneWidget);
      expect(find.text('mdr.test/t/'), findsOneWidget);

      // Reservado: la API dice por qué y el diálogo sigue abierto.
      await tester.enterText(find.byKey(const Key('campo-link')), 'admin');
      await tester.tap(find.byKey(const Key('guardar-link')));
      await esperar(tester);
      expect(find.text('Ese nombre está reservado. Elige otro.'), findsOneWidget);
      expect(link.cambios, isEmpty);

      // Solo letras sin tilde, números y guiones (los espacios no se escriben); se guarda en minúsculas.
      await tester.enterText(find.byKey(const Key('campo-link')), 'Pollo Feliz');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('campo-link'))).controller!.text, 'PolloFeliz');
      await tester.enterText(find.byKey(const Key('campo-link')), 'Pollo-Feliz');
      await tester.tap(find.byKey(const Key('guardar-link')));
      await esperar(tester);

      expect(link.cambios, ['pollo-feliz']);
      expect(find.byKey(const Key('aviso-cambiar-link')), findsNothing);
      expect(find.text('Listo: tu link ahora es mdr.test/t/pollo-feliz'), findsOneWidget);
      expect(tester.widget<SelectableText>(find.byKey(const Key('url-mi-link'))).data, 'mdr.test/t/pollo-feliz');
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('está en "Más" de la tienda', (tester) async {
      await abrirApp(tester, overridesFalsos(usuario: comerciante, negocios: const [negocioAprobado]));
      await tester.tap(find.text('Más'));
      await esperar(tester);

      final opcion = find.byKey(const Key('mas-/negocio/link'));
      await tester.scrollUntilVisible(opcion, 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Tu link para compartir'), findsOneWidget);
      await tester.tap(opcion);
      await esperar(tester);
      expect(find.byType(MiLinkScreen), findsOneWidget);
      expect(find.byKey(const Key('qr-mi-link')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });
  });

  group('Entrar por el link de una tienda', () {
    testWidgets('la app abre la tienda del link y avisa a la API que el cliente llegó por ahí', (tester) async {
      final link = LinkTiendaFalso();
      await abrirApp(tester, [
        ...overridesFalsos(usuario: cliente, linkTienda: link),
        // /t/pollos-marta lleva a /app/?tienda=5
        direccionDeEntradaProvider.overrideWithValue(Uri.parse('https://mdr.test/app/?tienda=5')),
      ]);
      await esperar(tester);

      expect(find.byType(TiendaScreen), findsOneWidget);
      expect(tester.widget<TiendaScreen>(find.byType(TiendaScreen)).porLink, isTrue);
      expect(find.text('Pollos Marta'), findsWidgets);
      expect(link.llegadas, [5]);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('abrir la tienda desde la app no cuenta como llegada por el link', (tester) async {
      final link = LinkTiendaFalso();
      await abrirConFalsos(
        tester,
        const TiendaScreen(tiendaId: 5),
        overrides: overridesFalsos(usuario: cliente, linkTienda: link),
      );
      await esperar(tester);
      expect(find.text('Pollos Marta'), findsWidgets);
      expect(link.llegadas, isEmpty);
      await cerrar(tester);
    });

    test('solo un número de tienda válido abre una tienda', () {
      expect(tiendaDelLink(Uri.parse('https://mdr.test/app/?tienda=12')), 12);
      expect(tiendaDelLink(Uri.parse('https://mdr.test/app/')), isNull);
      expect(tiendaDelLink(Uri.parse('https://mdr.test/app/?tienda=abc')), isNull);
      expect(tiendaDelLink(Uri.parse('https://mdr.test/app/?tienda=0')), isNull);
    });
  });

  group('Pedido que llegó por el link', () {
    testWidgets('la tienda ve que llegó por su link y que no paga comisión', (tester) async {
      final negocio = MiNegocioFalso()
        ..pedidoMostrado = pedidoDeEjemplo(paraNegocio: true, origen: 'link_tienda', comision: 0);
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: const [negocioAprobado]),
      );
      await esperar(tester);
      expect(find.byKey(const Key('pedido-por-link')), findsOneWidget);
      expect(find.text('Llegó por tu link · sin comisión'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('un pedido por la app no lleva la marca del link', (tester) async {
      final negocio = MiNegocioFalso()..pedidoMostrado = pedidoDeEjemplo(paraNegocio: true, comision: 6.8);
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: const [negocioAprobado]),
      );
      await esperar(tester);
      expect(find.byKey(const Key('pedido-por-link')), findsNothing);
      await cerrar(tester);
    });

    test('lee de la API por dónde llegó y la comisión', () {
      final porLink = Pedido.fromJson({'id': 1, 'estado': 'entregado', 'origen': 'link_tienda', 'comision': '4.00'});
      expect(porLink.porLinkDeTienda, isTrue);
      expect(porLink.comision, 4.0);

      final antiguo = Pedido.fromJson({'id': 2, 'estado': 'entregado'});
      expect(antiguo.origen, 'app');
      expect(antiguo.porLinkDeTienda, isFalse);
      expect(antiguo.comision, isNull);
    });

    test('"Tu link" desde la API', () {
      final link = MiLink.fromJson({
        'slug': 'pollos-marta',
        'url': 'https://mdr.test/t/pollos-marta',
        'url_afiche': 'https://mdr.test/t/pollos-marta/afiche',
        'disponible': true,
        'comision_pct': 10,
        'comision_link_pct': 0,
        'dias': 30,
        'este_mes': {'pedidos': 1, 'ventas': '80.00', 'ahorro': '8.00'},
      });
      expect(link.base, 'https://mdr.test/t/');
      expect(link.urlCorta, 'mdr.test/t/pollos-marta');
      expect(link.pedidosMes, 1);
      expect(link.ventasMes, 80);
      expect(link.ahorroMes, 8);
      expect(MiLink.pct(0), '0');
      expect(MiLink.pct(10), '10');
      expect(MiLink.pct(2.5), '2,5');
    });
  });
}
