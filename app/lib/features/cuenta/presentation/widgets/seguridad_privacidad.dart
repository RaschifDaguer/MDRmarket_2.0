import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_espacios.dart';

/// Grupo "Seguridad y privacidad": cambiar la contraseña, leer la política de
/// privacidad y los términos, y eliminar la cuenta. Es el mismo en la cuenta
/// del cliente, del repartidor y en "Más" del comercio.
class SeguridadPrivacidad extends StatelessWidget {
  const SeguridadPrivacidad({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;

    Widget opcion(String clave, IconData icono, String texto, String ruta, {Color? color}) => ListTile(
      key: Key(clave),
      leading: Icon(icono, color: color),
      title: Text(texto, style: color == null ? null : TextStyle(color: color)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(ruta),
    );

    return Column(
      key: const Key('seguridad-privacidad'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppEspacios.s, left: 4),
          child: Text(
            'Seguridad y privacidad',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              opcion('cuenta-cambiar-password', Icons.lock_reset_outlined, 'Cambiar contraseña', '/cuenta/password'),
              const Divider(height: 1),
              opcion('cuenta-privacidad', Icons.privacy_tip_outlined, 'Política de privacidad', '/privacidad'),
              const Divider(height: 1),
              opcion('cuenta-terminos', Icons.description_outlined, 'Términos y condiciones', '/terminos'),
              const Divider(height: 1),
              opcion(
                'cuenta-eliminar',
                Icons.delete_forever_outlined,
                'Eliminar mi cuenta',
                '/cuenta/eliminar',
                color: c.error,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
