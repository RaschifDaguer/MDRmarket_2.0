import 'package:flutter/material.dart';

import '../../../../core/theme/app_espacios.dart';
import 'requisitos_password.dart';

/// Contraseña nueva escrita dos veces, con los requisitos que se marcan
/// mientras se escribe. Lo usan "Recuperar contraseña" y "Cambiar contraseña".
///
/// Los controladores son de la pantalla (así ella lee lo escrito); la pantalla
/// debe estar dentro de un [Form] para que funcionen los validadores.
class CamposPasswordNueva extends StatefulWidget {
  const CamposPasswordNueva({
    super.key,
    required this.password,
    required this.repetir,
    this.errorPassword,
    this.habilitado = true,
  });

  final TextEditingController password;
  final TextEditingController repetir;

  /// Error que mandó la API para la contraseña nueva.
  final String? errorPassword;
  final bool habilitado;

  @override
  State<CamposPasswordNueva> createState() => _CamposPasswordNuevaState();
}

class _CamposPasswordNuevaState extends State<CamposPasswordNueva> {
  bool _ver = false;
  final _campoPassword = GlobalKey<FormFieldState<String>>();
  final _campoRepetir = GlobalKey<FormFieldState<String>>();

  @override
  void initState() {
    super.initState();
    widget.password.addListener(_alCambiarPassword);
    widget.repetir.addListener(_alCambiarRepetir);
  }

  @override
  void dispose() {
    widget.password.removeListener(_alCambiarPassword);
    widget.repetir.removeListener(_alCambiarRepetir);
    super.dispose();
  }

  void _alCambiarPassword() {
    setState(() {}); // los requisitos se marcan mientras escribe
    _revisarDeNuevo(_campoPassword);
    _revisarDeNuevo(_campoRepetir); // al cambiar la primera, la segunda puede pasar a coincidir
  }

  void _alCambiarRepetir() => _revisarDeNuevo(_campoRepetir);

  /// Si el campo ya muestra un error (porque tocó el botón para guardar), se
  /// vuelve a revisar mientras escribe: así el aviso se va apenas lo corrige y
  /// no queda "Las contraseñas no coinciden" cuando ya son iguales.
  void _revisarDeNuevo(GlobalKey<FormFieldState<String>> campo) {
    final estado = campo.currentState;
    if (estado != null && estado.hasError) estado.validate();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: const Key('campo-password-nueva'),
          child: TextFormField(
            key: _campoPassword,
            controller: widget.password,
            enabled: widget.habilitado,
            obscureText: !_ver,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Contraseña nueva',
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                tooltip: _ver ? 'Ocultar' : 'Mostrar',
                icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _ver = !_ver),
              ),
            ),
            forceErrorText: widget.errorPassword,
            // Se lee del controlador y no del valor del campo, que va una letra
            // atrás cuando se revisa mientras escribe.
            validator: (_) =>
                ReglasPassword.cumple(widget.password.text) ? null : 'La contraseña no cumple los requisitos',
          ),
        ),
        const SizedBox(height: AppEspacios.m - 4),
        RequisitosPassword(password: widget.password.text),
        const SizedBox(height: AppEspacios.m),
        KeyedSubtree(
          key: const Key('campo-password-repetir'),
          child: TextFormField(
            key: _campoRepetir,
            controller: widget.repetir,
            enabled: widget.habilitado,
            obscureText: !_ver,
            decoration: const InputDecoration(
              labelText: 'Repetir contraseña nueva',
              prefixIcon: Icon(Icons.key_outlined),
            ),
            validator: (_) {
              final repetida = widget.repetir.text;
              if (repetida.isEmpty) return 'Vuelve a escribir la contraseña';
              return repetida == widget.password.text ? null : 'Las contraseñas no coinciden';
            },
          ),
        ),
      ],
    );
  }
}
