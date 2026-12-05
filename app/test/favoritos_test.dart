import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/core/network/api_exception.dart';
import 'package:mdrmarket/features/catalogo/domain/tienda.dart';
import 'package:mdrmarket/features/catalogo/presentation/producto_screen.dart';
import 'package:mdrmarket/features/catalogo/presentation/tienda_screen.dart';
import 'package:mdrmarket/features/cuenta/presentation/cuenta_view.dart';
import 'package:mdrmarket/features/favoritos/domain/favoritos.dart';
import 'package:mdrmarket/features/favoritos/presentation/favoritos_screen.dart';

import 'falsos.dart';

/// Favoritos: el corazón en el producto y en la tienda, y "Mis favoritos".
void main() {
  const pollosMarta = Tienda(id: 5, nombre: 'Pollos Marta', categoria: 'Alimentos y Bebidas', rating: 4.5);

  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('el corazón del producto lo guarda y, tocándolo otra vez, lo quita', (tester) async {
    final favoritos = FavoritosFalso();
    await abrirConFalsos(
      tester,
      const ProductoScreen(productoId: 10),
      overrides: overridesFalsos(usuario: cliente, favoritos: favoritos),
    );

    final corazon = find.byKey(const Key('favorito-producto-10'));
    expect(find.descendant(of: corazon, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    expect(find.byTooltip('Guardar en favoritos'), findsOneWidget);

    await tester.tap(corazon);
    await esperar(tester);
    expect(favoritos.cambios, ['+producto 10']);
    expect(find.descendant(of: corazon, matching: find.byIcon(Icons.favorite)), findsOneWidget);
    expect(find.text('Pollo a la broaster está en tus favoritos'), findsOneWidget);

    await tester.tap(corazon);
    await esperar(tester);
    expect(favoritos.cambios, ['+producto 10', '-producto 10']);
    expect(find.descendant(of: corazon, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    expect(find.text('Quitaste Pollo a la broaster de tus favoritos'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('el corazón de la tienda la guarda', (tester) async {
    final favoritos = FavoritosFalso();
    await abrirConFalsos(
      tester,
      const TiendaScreen(tiendaId: 5),
      overrides: overridesFalsos(usuario: cliente, favoritos: favoritos),
    );

    await tester.tap(find.byKey(const Key('favorito-tienda-5')));
    await esperar(tester);
    expect(favoritos.cambios, ['+tienda 5']);
    expect(find.text('Pollos Marta está en tus favoritos'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('si la API falla, el corazón vuelve a como estaba y avisa', (tester) async {
    final favoritos = FavoritosFalso(falla: ApiException('No se pudo conectar con el servidor.'));
    await abrirConFalsos(
      tester,
      const ProductoScreen(productoId: 10),
      overrides: overridesFalsos(usuario: cliente, favoritos: favoritos),
    );

    final corazon = find.byKey(const Key('favorito-producto-10'));
    await tester.tap(corazon);
    await esperar(tester);
    expect(find.descendant(of: corazon, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    expect(find.text('No se pudo conectar con el servidor.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('Mis favoritos: quitar uno lo saca de la lista y "Deshacer" lo devuelve', (tester) async {
    final favoritos = FavoritosFalso(
      inicial: const Favoritos(tiendas: [pollosMarta], productos: [pollo, jarabe]),
    );
    await abrirConFalsos(
      tester,
      const FavoritosScreen(),
      overrides: overridesFalsos(usuario: cliente, favoritos: favoritos),
    );

    expect(find.text('Tiendas (1)'), findsOneWidget);
    // La tarjeta de la tienda (su nombre también sale debajo del pollo).
    expect(find.byKey(const Key('tienda-5')), findsOneWidget);
    expect(find.text('Productos (2)'), findsOneWidget);
    expect(find.text('Jarabe para la tos'), findsOneWidget);

    await tester.tap(find.byKey(const Key('favorito-producto-20')));
    await esperar(tester);
    expect(favoritos.cambios, ['-producto 20']);
    expect(find.text('Jarabe para la tos'), findsNothing);
    expect(find.text('Productos (1)'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await esperar(tester);
    expect(favoritos.cambios, ['-producto 20', '+producto 20']);
    expect(find.text('Jarabe para la tos'), findsOneWidget);
    expect(find.text('Productos (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cerrar(tester);
  });

  testWidgets('Mis favoritos sin nada guardado explica cómo guardar', (tester) async {
    await abrirConFalsos(tester, const FavoritosScreen(), overrides: overridesFalsos(usuario: cliente));

    expect(find.text('Todavía no tienes favoritos'), findsOneWidget);
    expect(find.text('Toca el corazón de una tienda o de un producto para guardarlo aquí.'), findsOneWidget);
    expect(find.text('Ver tiendas'), findsOneWidget);
    await cerrar(tester);
  });

  testWidgets('la cuenta muestra cuántos favoritos tiene y el acceso a la lista', (tester) async {
    await abrirConFalsos(
      tester,
      CuentaView(usuario: cliente),
      overrides: overridesFalsos(
        usuario: cliente,
        favoritos: FavoritosFalso(
          inicial: const Favoritos(tiendas: [pollosMarta], productos: [pollo]),
        ),
      ),
    );

    expect(find.descendant(of: find.byKey(const Key('numero-favoritos')), matching: find.text('2')), findsOneWidget);
    expect(find.byKey(const Key('cuenta-favoritos')), findsOneWidget);
    expect(find.text('Mis favoritos'), findsOneWidget);
    await cerrar(tester);
  });
}
