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

  @override
  void initState() {
    super.initState();
    // Redibuja los requisitos mientras se escribe.
    widget.password.addListener(_redibujar);
  }

  @override
  void dispose() {
    widget.password.removeListener(_redibujar);
    super.dispose();
  }

  void _redibujar() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const Key('campo-password-nueva'),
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
          validator: (v) => ReglasPassword.cumple(v ?? '') ? null : 'La contraseña no cumple los requisitos',
        ),
        const SizedBox(height: AppEspacios.m - 4),
        RequisitosPassword(password: widget.password.text),
        const SizedBox(height: AppEspacios.m),
        TextFormField(
          key: const Key('campo-password-repetir'),
          controller: widget.repetir,
          enabled: widget.habilitado,
          obscureText: !_ver,
          decoration: const InputDecoration(
            labelText: 'Repetir contraseña nueva',
            prefixIcon: Icon(Icons.key_outlined),
          ),
          validator: (v) {
            if (v == null || v.isEmpty) return 'Vuelve a escribir la contraseña';
            return v == widget.password.text ? null : 'Las contraseñas no coinciden';
          },
        ),
      ],
    );
  }
}
