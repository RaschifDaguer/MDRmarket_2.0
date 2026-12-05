import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_espacios.dart';
import '../../pedidos/domain/pedido.dart';

/// Botón "Chat" de la barra de arriba del pedido (cliente, tienda y
/// repartidor), con cuántos mensajes nuevos hay. No aparece en un pedido
/// terminado que no tuvo mensajes.
class BotonChat extends StatelessWidget {
  const BotonChat({super.key, required this.pedido, this.alVolver});

  final Pedido pedido;

  /// Al volver del chat, para actualizar el pedido (los mensajes ya se leyeron).
  final VoidCallback? alVolver;

  @override
  Widget build(BuildContext context) {
    if (!pedido.conChat) return const SizedBox.shrink();
    final sinLeer = pedido.chatSinLeer;
    return Padding(
      padding: const EdgeInsets.only(right: AppEspacios.xs),
      child: Tooltip(
        message: sinLeer > 0 ? 'Chat del pedido: ${AvisoChat.texto(sinLeer)}' : 'Chat del pedido',
        child: TextButton.icon(
          key: const Key('boton-chat'),
          onPressed: () async {
            await context.push('/chat/${pedido.id}');
            alVolver?.call();
          },
          icon: Badge(
            isLabelVisible: sinLeer > 0,
            label: Text(sinLeer > 9 ? '9+' : '$sinLeer', key: const Key('chat-sin-leer')),
            child: const Icon(Icons.chat_bubble_outline),
          ),
          label: const Text('Chat'),
        ),
      ),
    );
  }
}

/// "2 mensajes nuevos" en la tarjeta de un pedido de la lista (nada si no hay).
class AvisoChat extends StatelessWidget {
  const AvisoChat(this.sinLeer, {super.key});

  final int sinLeer;

  static String texto(int n) => n == 1 ? '1 mensaje nuevo' : '$n mensajes nuevos';

  @override
  Widget build(BuildContext context) {
    if (sinLeer <= 0) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.chat_bubble, size: 16, color: c.primary),
        const SizedBox(width: AppEspacios.xs),
        Text(
          texto(sinLeer),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.primary, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
