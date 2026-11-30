import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/cuenta_repository.dart';

/// Eliminar la cuenta para siempre. Pide la contraseña, una casilla
/// "Entiendo que no se puede deshacer" y una última confirmación.
///
/// Si sale bien, la API ya anuló el token: se cierra la sesión solo en el
/// teléfono y el router lleva al inicio de sesión con un mensaje.
class EliminarCuentaScreen extends ConsumerStatefulWidget {
  const EliminarCuentaScreen({super.key});

  @override
  ConsumerState<EliminarCuentaScreen> createState() => _EliminarCuentaScreenState();
}

class _EliminarCuentaScreenState extends ConsumerState<EliminarCuentaScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

  bool _ver = false;
  bool _entiende = false;
  bool _enviando = false;
  String? _errorGeneral;

  /// Lo que no deja eliminar (pedidos en curso, sanción vigente).
  String? _errorCuenta;
  String? _errorPassword;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<bool> _confirmar() async {
    final c = Theme.of(context).colorScheme;
    final si = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        icon: Icon(Icons.delete_forever_outlined, color: c.error),
        title: const Text('¿Eliminar tu cuenta?'),
        content: const Text('Se borrarán tus datos y no podrás recuperarla. ¿Seguro que quieres seguir?'),
        actions: [
          TextButton(
            key: const Key('eliminar-cancelar'),
            onPressed: () => Navigator.pop(contexto, false),
            child: const Text('No, cancelar'),
          ),
          FilledButton(
            key: const Key('eliminar-confirmar'),
            style: FilledButton.styleFrom(backgroundColor: c.error, foregroundColor: c.onError),
            onPressed: () => Navigator.pop(contexto, true),
            child: const Text('Sí, eliminar'),
          ),
        ],
      ),
    );
    return si ?? false;
  }

  Future<void> _eliminar() async {
    setState(() {
      _errorGeneral = null;
      _errorCuenta = null;
      _errorPassword = null;
    });
    // Espera a que desaparezcan los errores viejos de la API antes de validar.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_form.currentState!.validate() || !_entiende) return;
    if (!await _confirmar() || !mounted) return;

    setState(() => _enviando = true);
    try {
      await ref.read(cuentaRepositoryProvider).eliminarCuenta(_password.text);
      // El servidor ya anuló el token: se cierra solo aquí (sin /auth/logout).
      // El router lleva solo al inicio de sesión.
      await ref.read(authControllerProvider.notifier).cerrarSesionLocal(aviso: 'Tu cuenta fue eliminada.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorPassword = e.errorDe('password');
        _errorCuenta = e.errorDe('cuenta');
        if (_errorPassword == null && _errorCuenta == null) _errorGeneral = e.mensaje;
      });
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;

    Widget punto(String texto) => Padding(
      padding: const EdgeInsets.only(bottom: AppEspacios.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  '),
          Expanded(child: Text(texto)),
        ],
      ),
    );

    return Pantalla(
      titulo: 'Eliminar mi cuenta',
      anchoMaximo: 480,
      child: ListView(
        padding: const EdgeInsets.all(AppEspacios.m + 4),
        children: [
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  key: const Key('eliminar-explicacion'),
                  padding: const EdgeInsets.all(AppEspacios.m),
                  decoration: BoxDecoration(
                    color: c.errorContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(AppRadios.campo),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Esto no se puede deshacer', style: textos.titleMedium),
                      const SizedBox(height: AppEspacios.s),
                      Text('Se borra:', style: textos.labelLarge),
                      punto('tus datos personales'),
                      punto('tus documentos y sus fotos'),
                      punto('tus direcciones'),
                      punto('tus fotos y archivos'),
                      const SizedBox(height: AppEspacios.s),
                      Text('Se mantiene:', style: textos.labelLarge),
                      punto('tus pedidos, sin tus datos personales, para el historial de los negocios'),
                      const SizedBox(height: AppEspacios.s),
                      Text(
                        'Si tienes un negocio, sale del catálogo. No podrás eliminar tu cuenta si tienes pedidos '
                        'en curso.',
                        style: textos.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppEspacios.l),
                TextFormField(
                  key: const Key('eliminar-password'),
                  controller: _password,
                  enabled: !_enviando,
                  obscureText: !_ver,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Tu contraseña',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _ver ? 'Ocultar' : 'Mostrar',
                      icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _ver = !_ver),
                    ),
                  ),
                  forceErrorText: _errorPassword,
                  validator: (v) => (v == null || v.isEmpty) ? 'Escribe tu contraseña' : null,
                ),
                const SizedBox(height: AppEspacios.s),
                CheckboxListTile(
                  key: const Key('eliminar-casilla'),
                  value: _entiende,
                  onChanged: _enviando ? null : (v) => setState(() => _entiende = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Entiendo que no se puede deshacer'),
                ),
                if (_errorCuenta != null) ...[
                  const SizedBox(height: AppEspacios.s),
                  Container(key: const Key('eliminar-error-cuenta'), child: AvisoError(_errorCuenta!)),
                ],
                if (_errorGeneral != null) ...[const SizedBox(height: AppEspacios.s), AvisoError(_errorGeneral!)],
                const SizedBox(height: AppEspacios.l),
                BotonPrincipal(
                  key: const Key('eliminar-boton'),
                  texto: 'Eliminar mi cuenta',
                  icono: Icons.delete_forever_outlined,
                  cargando: _enviando,
                  onPressed: _entiende ? _eliminar : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
