import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../formato/formato.dart';

/// Abre el calendario y devuelve la fecha elegida (null si cerró sin elegir).
/// Es un provider para poder cambiarlo en las pruebas.
typedef ElegirFecha =
    Future<DateTime?> Function(
      BuildContext context, {
      required DateTime inicial,
      required DateTime primera,
      required DateTime ultima,
      String? ayuda,
    });

final elegirFechaProvider = Provider<ElegirFecha>(
  (ref) =>
      (context, {required inicial, required primera, required ultima, ayuda}) => showDatePicker(
        context: context,
        initialDate: inicial,
        firstDate: primera,
        lastDate: ultima,
        helpText: ayuda,
        cancelText: 'Cancelar',
        confirmText: 'Listo',
      ),
);

/// Solo el día (sin hora), para comparar fechas.
DateTime hoySinHora([DateTime? ahora]) {
  final h = ahora ?? DateTime.now();
  return DateTime(h.year, h.month, h.day);
}

/// Campo de formulario que se llena con un calendario (fecha de nacimiento,
/// "¿hasta cuándo vale?"…). Muestra "dd/mm/aaaa" y el error debajo.
class CampoFecha extends ConsumerWidget {
  const CampoFecha({
    super.key,
    required this.etiqueta,
    required this.valor,
    required this.alElegir,
    required this.primera,
    required this.ultima,
    required this.inicial,
    this.icono = Icons.event_outlined,
    this.ayuda,
    this.error,
    this.mensajeSiFalta,
  });

  final String etiqueta;
  final DateTime? valor;
  final ValueChanged<DateTime> alElegir;
  final DateTime primera;
  final DateTime ultima;

  /// Fecha que se ve al abrir el calendario si todavía no eligió ninguna.
  final DateTime inicial;
  final IconData icono;

  /// Texto de ayuda arriba del calendario.
  final String? ayuda;

  /// Error que mandó la API (se ve debajo del campo).
  final String? error;

  /// Si se pone, el formulario marca el campo con este texto cuando está vacío.
  final String? mensajeSiFalta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FormField<DateTime>(
      key: ValueKey('${etiqueta}_${valor?.millisecondsSinceEpoch}'),
      initialValue: valor,
      forceErrorText: error,
      validator: mensajeSiFalta == null ? null : (v) => v == null ? mensajeSiFalta : null,
      builder: (campo) {
        Future<void> abrir() async {
          final inicio = valor ?? inicial;
          final elegida = await ref.read(elegirFechaProvider)(
            context,
            inicial: inicio.isBefore(primera) ? primera : (inicio.isAfter(ultima) ? ultima : inicio),
            primera: primera,
            ultima: ultima,
            ayuda: ayuda ?? etiqueta,
          );
          if (elegida != null) alElegir(DateTime(elegida.year, elegida.month, elegida.day));
        }

        return InkWell(
          onTap: abrir,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: etiqueta,
              prefixIcon: Icon(icono),
              suffixIcon: const Icon(Icons.arrow_drop_down),
              errorText: campo.errorText,
              errorMaxLines: 3,
            ),
            isEmpty: valor == null,
            child: Text(valor == null ? '' : Formato.fecha(valor)),
          ),
        );
      },
    );
  }
}
