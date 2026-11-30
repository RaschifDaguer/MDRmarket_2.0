import 'package:flutter/material.dart';

import '../../../core/formato/formato.dart';

/// "Vence el 12/11/2026".
String textoVence(DateTime fecha) => 'Vence el ${Formato.fecha(fecha)}';

/// Etiqueta de color: roja "Vencido" o ámbar "Vence pronto". Si no aplica, no dibuja nada.
class InsigniaVencimiento extends StatelessWidget {
  const InsigniaVencimiento({super.key, required this.vencido, required this.vencePronto});

  final bool vencido;
  final bool vencePronto;

  @override
  Widget build(BuildContext context) {
    if (!vencido && !vencePronto) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final ambar = oscuro ? Colors.amber.shade300 : Colors.amber.shade900;
    final letra = vencido ? c.onErrorContainer : ambar;
    final fondo = vencido ? c.errorContainer : ambar.withValues(alpha: 0.16);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(8)),
      // Texto con el ícono dentro: si falta lugar, baja de línea en vez de cortarse.
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(vencido ? Icons.event_busy_outlined : Icons.schedule, size: 14, color: letra),
            ),
            TextSpan(text: vencido ? ' Vencido' : ' Vence pronto'),
          ],
        ),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: letra, fontWeight: FontWeight.w700),
      ),
    );
  }
}
