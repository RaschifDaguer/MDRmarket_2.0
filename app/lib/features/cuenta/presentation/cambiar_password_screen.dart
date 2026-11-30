import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/presentation/widgets/campos_password_nueva.dart';
import '../data/cuenta_repository.dart';

/// Cambiar la contraseña con la sesión abierta: la actual y la nueva dos veces.
/// Las otras sesiones (otros teléfonos) se cierran; esta sigue abierta.
class CambiarPasswordScreen extends ConsumerStatefulWidget {
  const CambiarPasswordScreen({super.key});

  @override
  ConsumerState<CambiarPasswordScreen> createState() => _CambiarPasswordScreenState();
}

class _CambiarPasswordScreenState extends ConsumerState<CambiarPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _actual = TextEditingController();
  final _password = TextEditingController();
  final _repetir = TextEditingController();

  bool _verActual = false;
  bool _enviando = false;
  String? _errorGeneral;
  Map<String, String> _errores = {};

  @override
  void dispose() {
    for (final c in [_actual, _password, _repetir]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cambiar() async {
    setState(() {
      _errorGeneral = null;
      _errores = {};
    });
    // Espera a que desaparezcan los errores viejos de la API antes de validar.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      await ref
          .read(cuentaRepositoryProvider)
          .cambiarPassword(passwordActual: _actual.text, password: _password.text, passwordConfirmacion: _repetir.text);
      if (!mounted) return;
      final mensajes = ScaffoldMessenger.of(context);
      if (context.canPop()) context.pop();
      mensajes.showSnackBar(const SnackBar(content: Text('Listo, cambiaste tu contraseña.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errores = {
          for (final campo in e.errores.keys)
            if (e.errorDe(campo) != null) campo: e.errorDe(campo)!,
        };
        if (_errores.isEmpty) _errorGeneral = e.mensaje;
      });
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Pantalla(
      titulo: 'Cambiar contraseña',
      anchoMaximo: 480,
      child: ListView(
        padding: const EdgeInsets.all(AppEspacios.m + 4),
        children: [
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Escribe tu contraseña de ahora y la nueva. Cerraremos tu sesión en otros teléfonos.'),
                const SizedBox(height: AppEspacios.l),
                TextFormField(
                  key: const Key('campo-password-actual'),
                  controller: _actual,
                  enabled: !_enviando,
                  obscureText: !_verActual,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Contraseña actual',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _verActual ? 'Ocultar' : 'Mostrar',
                      icon: Icon(_verActual ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _verActual = !_verActual),
                    ),
                  ),
                  forceErrorText: _errores['password_actual'],
                  validator: (v) => (v == null || v.isEmpty) ? 'Escribe tu contraseña actual' : null,
                ),
                const SizedBox(height: AppEspacios.m),
                CamposPasswordNueva(
                  password: _password,
                  repetir: _repetir,
                  errorPassword: _errores['password'],
                  habilitado: !_enviando,
                ),
                if (_errorGeneral != null) ...[const SizedBox(height: AppEspacios.m), AvisoError(_errorGeneral!)],
                const SizedBox(height: AppEspacios.l),
                BotonPrincipal(
                  key: const Key('cambiar-password-guardar'),
                  texto: 'Cambiar contraseña',
                  cargando: _enviando,
                  onPressed: _cambiar,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
