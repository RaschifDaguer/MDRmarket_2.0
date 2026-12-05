import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import 'push_controller.dart';

/// "Avisos en este dispositivo": activar o desactivar las notificaciones push.
/// Va en los ajustes de las tres vistas (Cuenta del cliente, Más del comercio y
/// Cuenta del repartidor). Si en este dispositivo no se puede, no se muestra.
class ActivarNotificaciones extends ConsumerStatefulWidget {
  const ActivarNotificaciones({super.key, this.separadorArriba = false});

  /// Pone una línea arriba (para ir dentro de una tarjeta con otras opciones).
  final bool separadorArriba;

  @override
  ConsumerState<ActivarNotificaciones> createState() => _ActivarNotificacionesState();
}

class _ActivarNotificacionesState extends ConsumerState<ActivarNotificaciones> {
  bool _ocupado = false;

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(pushControllerProvider).value;

    final Widget? opcion = switch (estado) {
      EstadoPush.activado || EstadoPush.desactivado => SwitchListTile(
        key: const Key('avisos-dispositivo'),
        secondary: Icon(
          estado == EstadoPush.activado ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
        ),
        title: const Text('Avisos en este dispositivo'),
        subtitle: Text(
          estado == EstadoPush.activado
              ? 'Te avisamos de tus pedidos aunque la app esté cerrada.'
              : 'Actívalos para enterarte de tus pedidos aunque la app esté cerrada.',
        ),
        value: estado == EstadoPush.activado,
        onChanged: _ocupado ? null : (activar) => _cambiar(activar),
      ),
      EstadoPush.bloqueado => ListTile(
        key: const Key('avisos-bloqueados'),
        leading: const Icon(Icons.notifications_off_outlined),
        title: const Text('Avisos bloqueados en este navegador'),
        subtitle: const Text('Para recibirlos, permite las notificaciones de MDR Market en los ajustes del navegador.'),
        onTap: () => _comoDesbloquear(context),
      ),
      EstadoPush.instalarEnIphone => ListTile(
        key: const Key('avisos-iphone'),
        leading: const Icon(Icons.ios_share),
        title: const Text('Avisos en el iPhone'),
        subtitle: const Text('Agrega MDR Market a tu pantalla de inicio para recibirlos.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => mostrarComoInstalarEnIphone(context),
      ),
      _ => null,
    };

    if (opcion == null) return const SizedBox.shrink();
    if (!widget.separadorArriba) return opcion;
    return Column(mainAxisSize: MainAxisSize.min, children: [const Divider(height: 1), opcion]);
  }

  Future<void> _cambiar(bool activar) async {
    setState(() => _ocupado = true);
    final aviso = ScaffoldMessenger.of(context);
    try {
      final control = ref.read(pushControllerProvider.notifier);
      if (activar) {
        await control.activar();
      } else {
        await control.desactivar();
      }
      final estado = ref.read(pushControllerProvider).value;
      if (activar && estado == EstadoPush.activado) {
        aviso.showSnackBar(const SnackBar(content: Text('Listo: te avisaremos aquí aunque la app esté cerrada.')));
      } else if (activar && estado == EstadoPush.bloqueado) {
        aviso.showSnackBar(const SnackBar(content: Text('Bloqueaste los avisos en este navegador.')));
      }
    } on ApiException catch (e) {
      aviso.showSnackBar(SnackBar(content: Text(e.mensaje)));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _comoDesbloquear(BuildContext context) => showDialog<void>(
    context: context,
    builder: (contexto) => AlertDialog(
      title: const Text('Permitir los avisos'),
      content: const Text(
        'En la compu: toca el candado junto a la dirección de la página → Notificaciones → Permitir.\n\n'
        'En Android (Chrome): ⋮ → Configuración → Configuración de sitios → Notificaciones → MDR Market → Permitir.\n\n'
        'En el iPhone: Ajustes → Notificaciones → MDR Market → Permitir notificaciones.\n\n'
        'Después vuelve aquí y activa los avisos.',
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(contexto), child: const Text('Entendido'))],
    ),
  );
}

/// Pasos para agregar la app a la pantalla de inicio del iPhone (sin eso
/// Apple no deja recibir notificaciones de una página web).
Future<void> mostrarComoInstalarEnIphone(BuildContext context) => showDialog<void>(
  context: context,
  builder: (contexto) => AlertDialog(
    title: const Text('Avisos en el iPhone'),
    content: const Text(
      '1. En Safari, toca Compartir (el cuadrado con la flecha hacia arriba).\n'
      '2. Elige "Agregar a inicio" y luego "Agregar".\n'
      '3. Abre MDR Market desde ese ícono nuevo e inicia sesión.\n'
      '4. En Cuenta, activa "Avisos en este dispositivo".\n\n'
      'Hace falta iOS 16.4 o más nuevo.',
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(contexto), child: const Text('Entendido'))],
  ),
);

/// Aviso arriba de los pedidos del comercio mientras los avisos estén
/// apagados: un pedido nuevo se rechaza solo si la tienda no responde a tiempo.
class AvisoActivarNotificaciones extends ConsumerStatefulWidget {
  const AvisoActivarNotificaciones({super.key});

  @override
  ConsumerState<AvisoActivarNotificaciones> createState() => _AvisoActivarNotificacionesState();
}

class _AvisoActivarNotificacionesState extends ConsumerState<AvisoActivarNotificaciones> {
  bool _ocupado = false;
  bool _cerrado = false;

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(pushControllerProvider).value;
    if (_cerrado || (estado != EstadoPush.desactivado && estado != EstadoPush.instalarEnIphone)) {
      return const SizedBox.shrink();
    }
    final c = Theme.of(context).colorScheme;
    final enIphone = estado == EstadoPush.instalarEnIphone;

    return Card(
      key: const Key('aviso-activar-notificaciones'),
      color: c.tertiaryContainer,
      margin: const EdgeInsets.only(bottom: AppEspacios.s),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppEspacios.m, AppEspacios.s, AppEspacios.xs, AppEspacios.s),
        child: Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: c.onTertiaryContainer),
            const SizedBox(width: AppEspacios.m),
            Expanded(
              child: Text(
                'Activa los avisos para no perder pedidos: si no respondes a tiempo, el pedido se rechaza solo.',
                style: TextStyle(color: c.onTertiaryContainer),
              ),
            ),
            TextButton(
              key: const Key('aviso-activar'),
              onPressed: _ocupado ? null : () => enIphone ? mostrarComoInstalarEnIphone(context) : _activar(),
              child: Text(enIphone ? 'Cómo' : 'Activar'),
            ),
            IconButton(
              tooltip: 'Ahora no',
              icon: const Icon(Icons.close),
              color: c.onTertiaryContainer,
              onPressed: () => setState(() => _cerrado = true),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _activar() async {
    setState(() => _ocupado = true);
    final aviso = ScaffoldMessenger.of(context);
    try {
      await ref.read(pushControllerProvider.notifier).activar();
      if (ref.read(pushControllerProvider).value == EstadoPush.activado) {
        aviso.showSnackBar(const SnackBar(content: Text('Listo: te avisaremos de cada pedido nuevo.')));
      }
    } on ApiException catch (e) {
      aviso.showSnackBar(SnackBar(content: Text(e.mensaje)));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }
}
