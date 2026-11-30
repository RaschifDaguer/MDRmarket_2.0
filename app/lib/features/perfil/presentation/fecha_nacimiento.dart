import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/perfil_repository.dart';

/// Campo "Fecha de nacimiento" con calendario: sin fechas futuras y hasta 100 años atrás.
class CampoFechaNacimiento extends StatelessWidget {
  const CampoFechaNacimiento({super.key, required this.valor, required this.alElegir, this.error, this.validar = true});

  final DateTime? valor;
  final ValueChanged<DateTime> alElegir;
  final String? error;

  /// Si es false, el formulario no lo marca cuando está vacío (lo valida quien lo usa).
  final bool validar;

  @override
  Widget build(BuildContext context) {
    final hoy = hoySinHora();
    return CampoFecha(
      etiqueta: 'Fecha de nacimiento',
      icono: Icons.cake_outlined,
      valor: valor,
      alElegir: alElegir,
      primera: DateTime(hoy.year - 100, hoy.month, hoy.day),
      ultima: hoy,
      inicial: DateTime(hoy.year - 25, hoy.month, hoy.day),
      error: error,
      mensajeSiFalta: validar ? 'Escribe tu fecha de nacimiento' : null,
    );
  }
}

/// Diálogo para completar la fecha de nacimiento (cuentas que todavía no la
/// dieron). Guarda con `PUT /me`, actualiza el usuario y vuelve a pedir lo que
/// falta para [rol]. Devuelve `true` si se guardó.
Future<bool> pedirFechaNacimiento(BuildContext context, WidgetRef ref, {required String rol}) async {
  final guardada = await showDialog<bool>(context: context, builder: (_) => const _DialogoFechaNacimiento());
  if (guardada == true) ref.invalidate(faltantesProvider(rol));
  return guardada ?? false;
}

class _DialogoFechaNacimiento extends ConsumerStatefulWidget {
  const _DialogoFechaNacimiento();

  @override
  ConsumerState<_DialogoFechaNacimiento> createState() => _DialogoFechaNacimientoState();
}

class _DialogoFechaNacimientoState extends ConsumerState<_DialogoFechaNacimiento> {
  DateTime? _fecha;
  String? _error;
  bool _guardando = false;

  Future<void> _guardar() async {
    if (_fecha == null) {
      setState(() => _error = 'Escribe tu fecha de nacimiento.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final usuario = await ref.read(perfilRepositoryProvider).actualizar({
        'fecha_nacimiento': Formato.fechaApi(_fecha!),
      });
      ref.read(authControllerProvider.notifier).actualizarUsuario(usuario);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.errorDe('fecha_nacimiento') ?? e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tu fecha de nacimiento'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'La pedimos una sola vez, para saber que eres mayor de edad. Después no se puede cambiar.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          CampoFechaNacimiento(
            key: const Key('campo-fecha-nacimiento'),
            valor: _fecha,
            validar: false,
            error: _error,
            alElegir: (f) => setState(() {
              _fecha = f;
              _error = null;
            }),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _guardando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('guardar-fecha-nacimiento'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: _guardando ? null : _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
