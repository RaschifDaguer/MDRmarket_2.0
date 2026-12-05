import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/core/network/api_exception.dart';
import 'package:mdrmarket/core/theme/app_theme.dart';
import 'package:mdrmarket/features/chat/domain/chat.dart';
import 'package:mdrmarket/features/chat/presentation/chat_screen.dart';
import 'package:mdrmarket/features/comerciante/presentation/pedido_negocio_screen.dart';
import 'package:mdrmarket/features/pedidos/domain/pedido.dart';
import 'package:mdrmarket/features/pedidos/presentation/pedido_screen.dart';
import 'package:mdrmarket/features/repartidor/presentation/pedido_actual_screen.dart';

import 'falsos.dart';

/// Chat del pedido entre el cliente, la tienda y el repartidor, sin internet.
void main() {
  MensajeChat mensaje(int id, String texto, {bool mio = false, String rol = 'comerciante', String? autor}) =>
      MensajeChat(
        id: id,
        rol: rol,
        autor: autor ?? (mio ? 'Marta S.' : 'Pollos Marta'),
        texto: texto,
        mio: mio,
        fecha: DateTime.now(),
      );

  Future<void> abrirChat(WidgetTester tester, ChatFalso chat, {ThemeData? tema}) => abrirConFalsos(
    tester,
    const ChatScreen(pedidoId: 42),
    overrides: overridesFalsos(usuario: cliente, chat: chat),
    tema: tema,
  );

  for (final (nombre, tema) in [('claro', AppTheme.claro), ('oscuro', AppTheme.oscuro)]) {
    testWidgets('se ve la conversación con quién escribió y el "Visto" (tema $nombre)', (tester) async {
      final chat = ChatFalso(
        vistoHasta: 2,
        mensajes: [
          mensaje(1, '¿Pueden ponerle sin cebolla?', mio: true, rol: 'cliente'),
          mensaje(2, 'Sí, sin cebolla.'),
          mensaje(3, 'Voy a la tienda.', rol: 'repartidor', autor: 'Diego R.'),
          mensaje(4, 'Ya casi.', rol: 'repartidor', autor: 'Diego R.'),
        ],
        participantes: const {'cliente': 'Marta S.', 'comerciante': 'Pollos Marta', 'repartidor': 'Diego R.'},
      );
      await abrirChat(tester, chat, tema: tema);

      expect(find.text('Chat del pedido #42'), findsOneWidget);
      expect(find.text('Con Pollos Marta · Diego R.'), findsOneWidget);
      expect(find.text('¿Pueden ponerle sin cebolla?'), findsOneWidget);
      expect(find.text('Pollos Marta · Tienda'), findsOneWidget);
      // El nombre va una sola vez por seguidilla de la misma persona.
      expect(find.text('Diego R. · Repartidor'), findsOneWidget);
      // Mi último mensaje ya lo leyó la tienda.
      expect(find.byKey(const Key('estado-ultimo-mensaje')), findsOneWidget);
      expect(find.text('Visto'), findsOneWidget);
      // Los míos a la derecha, los de los demás a la izquierda.
      final ancho = tester.getSize(find.byKey(const Key('lista-mensajes'))).width;
      expect(tester.getCenter(find.byKey(const Key('mensaje-1'))).dx, greaterThan(ancho / 2));
      expect(tester.getCenter(find.byKey(const Key('mensaje-2'))).dx, lessThan(ancho / 2));
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });
  }

  testWidgets('se escribe un mensaje y queda "Enviado"', (tester) async {
    final chat = ChatFalso();
    await abrirChat(tester, chat);

    expect(find.byKey(const Key('chat-vacio')), findsOneWidget);
    expect(find.textContaining('Toquen el timbre'), findsOneWidget);
    // Sin texto no se puede enviar.
    expect(tester.widget<IconButton>(find.byKey(const Key('enviar-mensaje'))).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('campo-mensaje')), '  Toquen el timbre, por favor.  ');
    await tester.pump();
    await tester.tap(find.byKey(const Key('enviar-mensaje')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(chat.enviados, ['Toquen el timbre, por favor.']);
    expect(find.text('Toquen el timbre, por favor.'), findsOneWidget);
    expect(find.text('Enviado'), findsOneWidget);
    // El campo queda vacío para el siguiente.
    expect(tester.widget<TextField>(find.byKey(const Key('campo-mensaje'))).controller!.text, isEmpty);
    await cerrar(tester);
  });

  testWidgets('los mensajes nuevos aparecen solos, pidiendo solo lo nuevo', (tester) async {
    final chat = ChatFalso(mensajes: [mensaje(1, 'Hola', mio: true, rol: 'cliente')]);
    await abrirChat(tester, chat);

    chat.llega('Ya sale tu pedido.');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(find.text('Ya sale tu pedido.'), findsOneWidget);
    expect(chat.consultas, [null, 1]);
    await cerrar(tester);
  });

  testWidgets('cuando el pedido termina, el chat queda solo para leer', (tester) async {
    final chat = ChatFalso(abierto: false, mensajes: [mensaje(1, 'Gracias', mio: true, rol: 'cliente')]);
    await abrirChat(tester, chat);

    expect(find.text('Gracias'), findsOneWidget);
    expect(find.byKey(const Key('chat-solo-lectura')), findsOneWidget);
    expect(find.byKey(const Key('campo-mensaje')), findsNothing);
    // Cerrado no se sigue preguntando por mensajes nuevos.
    await tester.pump(const Duration(seconds: 7));
    expect(chat.consultas, [null]);
    await cerrar(tester);
  });

  testWidgets('si el pedido termina mientras escribe, se avisa y queda solo para leer', (tester) async {
    final chat = ChatFalso();
    await abrirChat(tester, chat);

    chat.abierto = false;
    await tester.enterText(find.byKey(const Key('campo-mensaje')), '¿Me olvidé algo?');
    await tester.pump();
    await tester.tap(find.byKey(const Key('enviar-mensaje')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Este pedido ya terminó: el chat queda solo para leer.'), findsOneWidget);
    expect(find.byKey(const Key('chat-solo-lectura')), findsOneWidget);
    await cerrar(tester);
  });

  testWidgets('quien no participa ve que no tiene acceso', (tester) async {
    final chat = ChatFalso(error: ApiException('No encontrado.', statusCode: 404));
    await abrirChat(tester, chat);

    expect(find.byKey(const Key('chat-sin-acceso')), findsOneWidget);
    expect(find.text('No puedes ver este chat'), findsOneWidget);
    await cerrar(tester);
  });

  testWidgets('la tienda y el repartidor ven qué escribir', (tester) async {
    await abrirConFalsos(
      tester,
      const ChatScreen(pedidoId: 42),
      overrides: overridesFalsos(
        usuario: comerciante,
        chat: ChatFalso(miRol: 'comerciante'),
      ),
    );
    expect(find.textContaining('si falta algún producto'), findsOneWidget);
    expect(find.text('Con Marta S.'), findsOneWidget);
    await cerrar(tester);
  });

  group('Botón "Chat" del pedido', () {
    testWidgets('el cliente lo ve con los mensajes nuevos', (tester) async {
      final pedidos = PedidosFalso(pedidoActual: pedidoDeEjemplo(chatSinLeer: 2));
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );

      expect(find.byKey(const Key('boton-chat')), findsOneWidget);
      expect(find.byKey(const Key('chat-sin-leer')), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('un pedido terminado sin mensajes no lo muestra; con mensajes, sí (para leer)', (tester) async {
      final pedidos = PedidosFalso(pedidoActual: pedidoDeEjemplo(estado: EstadoPedido.entregado));
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );
      expect(find.byKey(const Key('boton-chat')), findsNothing);
      await cerrar(tester);

      pedidos.pedidoActual = pedidoDeEjemplo(estado: EstadoPedido.entregado, chatMensajes: 3);
      await abrirConFalsos(
        tester,
        const PedidoScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: cliente, pedidos: pedidos),
      );
      expect(find.byKey(const Key('boton-chat')), findsOneWidget);
      expect(find.byKey(const Key('chat-sin-leer')), findsNothing);
      await cerrar(tester);
    });

    testWidgets('la tienda lo ve en el pedido', (tester) async {
      final negocio = MiNegocioFalso();
      negocio.pedidoMostrado = pedidoDeEjemplo(paraNegocio: true, estado: EstadoPedido.confirmado, chatSinLeer: 1);
      await abrirConFalsos(
        tester,
        const PedidoNegocioScreen(pedidoId: 42),
        overrides: overridesFalsos(usuario: comerciante, miNegocio: negocio, negocios: [negocioAprobado]),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('boton-chat')), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      await cerrar(tester);
    });

    testWidgets('el repartidor lo ve en su pedido en curso', (tester) async {
      final repartidor = RepartidorFalso()
        ..actual = pedidoDeEjemplo(paraNegocio: true, estado: EstadoPedido.listo, conRepartidor: true, chatSinLeer: 3);
      await abrirConFalsos(
        tester,
        const PedidoActualScreen(),
        overrides: overridesFalsos(usuario: repartidorAprobado, repartidor: repartidor),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('boton-chat')), findsOneWidget);
      expect(find.byKey(const Key('chat-sin-leer')), findsOneWidget);
      await cerrar(tester);
    });
  });
}
