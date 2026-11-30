import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/core/network/pagina.dart';
import 'package:mdrmarket/features/pedidos/data/pedidos_repository.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/pedidos/presentation/mis_pedidos_view.dart';

import 'falsos.dart';

/// Las etapas del pedido (Aceptado · Recogido · En camino · Entregado) no se
/// parten a mitad de palabra en un celular angosto ("Entrega/do").
void main() {
  Future<void> abrir(WidgetTester tester, double ancho) async {
    await abrirConFalsos(
      tester,
      const Scaffold(body: MisPedidosView()),
      overrides: [
        ...overridesFalsos(usuario: cliente),
        misPedidosProvider.overrideWith(
          (ref) async => Pagina(items: [pedidoDeEjemplo(estado: EstadoPedido.enCamino)], pagina: 1, ultimaPagina: 1),
        ),
      ],
      tamano: Size(ancho, 800),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Alto de una sola línea del texto de la etapa, con su mismo estilo.
  double unaLinea(WidgetTester tester, Finder etapa) {
    final texto = tester.widget<Text>(etapa);
    final pintor = TextPainter(
      text: TextSpan(text: texto.data, style: DefaultTextStyle.of(tester.element(etapa)).style.merge(texto.style)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return pintor.height;
  }

  for (final ancho in [320.0, 375.0, 430.0]) {
    testWidgets('a $ancho px cada etapa queda en una sola línea', (tester) async {
      await abrir(tester, ancho);

      // Por su llave: "En camino" también es la etiqueta del estado de la tarjeta.
      for (final (i, nombre) in ['Aceptado', 'Recogido', 'En camino', 'Entregado'].indexed) {
        final etapa = find.byKey(Key('paso-$i'));
        expect(tester.widget<Text>(etapa).data, nombre);
        final alto = tester.getSize(etapa).height;
        expect(alto, closeTo(unaLinea(tester, etapa), 0.5), reason: '"$nombre" se partió en dos líneas');
      }
      // Y ninguna se sale de su lugar.
      expect(tester.takeException(), isNull);
    });
  }
}
