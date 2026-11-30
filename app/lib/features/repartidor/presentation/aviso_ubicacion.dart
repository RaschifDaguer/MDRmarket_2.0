import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_espacios.dart';
import '../data/envio_ubicacion.dart';

/// Mantiene encendido el GPS mientras lleva un pedido y avisa claro cuando el
/// cliente no lo puede ver bien:
/// - GPS apagado o sin permiso (con un botón que abre los ajustes del teléfono);
/// - permiso solo de ubicación aproximada (el cliente lo ve corrido);
/// - sin internet (su ubicación no llega);
/// - sin señal del GPS (bajo techo).
class AvisoUbicacion extends ConsumerWidget {
  const AvisoUbicacion({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(envioUbicacionProvider);
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final envio = ref.read(envioUbicacionProvider.notifier);
    switch (estado) {
      case EstadoGps.sinSenal:
        return _sinSenal(ref, c, textos);
      case EstadoGps.sinInternet:
        return const _Aviso(
          key: Key('aviso-internet'),
          icono: Icons.wifi_off,
          titulo: 'Sin internet: el cliente no ve dónde estás',
          texto: 'Revisa tus datos móviles. Tu ubicación se envía sola apenas vuelva la conexión.',
        );
      case EstadoGps.aproximada:
        return _Aviso(
          key: const Key('aviso-precisa'),
          icono: Icons.location_searching,
          titulo: 'Tu ubicación es aproximada',
          texto:
              'Así el cliente te ve a cientos de metros de donde estás. Activa «Usar ubicación precisa» '
              'en los permisos de ubicación de MDR Market.',
          boton: FilledButton.icon(
            key: const Key('activar-precisa'),
            style: _estiloBoton(c),
            onPressed: envio.activarUbicacion,
            icon: const Icon(Icons.my_location, size: 18),
            label: const Text('Activar ubicación precisa'),
          ),
        );
      case EstadoGps.sinPermiso || EstadoGps.gpsApagado:
        final apagado = estado == EstadoGps.gpsApagado;
        return _Aviso(
          key: const Key('aviso-ubicacion'),
          icono: Icons.location_off_outlined,
          titulo: apagado ? 'Enciende tu GPS para repartir' : 'Necesitamos tu ubicación para repartir',
          texto: kIsWeb
              ? 'Permite la ubicación en el navegador (el candado junto a la dirección): así trazamos tu '
                    'ruta y el cliente ve por dónde vas con su pedido.'
              : apagado
              ? 'Tu GPS está apagado. Enciéndelo para trazar tu ruta y que el cliente vea por dónde vas con su pedido.'
              : 'Permite que MDR Market use tu ubicación para trazar tu ruta y que el cliente vea por dónde vas.',
          boton: FilledButton.icon(
            key: const Key('activar-ubicacion'),
            style: _estiloBoton(c),
            onPressed: () => kIsWeb ? envio.reintentar() : envio.activarUbicacion(),
            icon: const Icon(Icons.my_location, size: 18),
            label: Text(kIsWeb ? 'Reintentar' : (apagado ? 'Encender GPS' : 'Dar permiso')),
          ),
        );
      case EstadoGps.inactivo || EstadoGps.buscando || EstadoGps.enviando:
        return const SizedBox.shrink();
    }
  }

  static ButtonStyle _estiloBoton(ColorScheme c) => FilledButton.styleFrom(
    backgroundColor: c.onErrorContainer,
    foregroundColor: c.errorContainer,
    minimumSize: const Size(0, 44),
  );

  /// El GPS está encendido y con permiso, pero no da ninguna posición (bajo techo).
  Widget _sinSenal(WidgetRef ref, ColorScheme c, TextTheme textos) => Padding(
    padding: const EdgeInsets.only(bottom: AppEspacios.m),
    child: Card(
      key: const Key('aviso-senal'),
      color: c.tertiaryContainer,
      child: ListTile(
        leading: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onTertiaryContainer),
        ),
        title: Text('Buscando la señal del GPS…', style: textos.titleSmall?.copyWith(color: c.onTertiaryContainer)),
        subtitle: Text(
          'Todavía no tenemos tu ubicación. Si estás bajo techo, acércate a una ventana o sal a un lugar abierto.',
          style: textos.bodySmall?.copyWith(color: c.onTertiaryContainer),
        ),
        trailing: IconButton(
          tooltip: 'Reintentar',
          icon: Icon(Icons.refresh, color: c.onTertiaryContainer),
          onPressed: () => ref.read(envioUbicacionProvider.notifier).reintentar(),
        ),
      ),
    ),
  );
}

/// Tarjeta roja con un título, la explicación y, si hace falta, un botón.
class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.icono, required this.titulo, required this.texto, this.boton});

  final IconData icono;
  final String titulo;
  final String texto;
  final Widget? boton;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppEspacios.m),
      child: Card(
        color: c.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppEspacios.m - 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icono, color: c.onErrorContainer),
                  const SizedBox(width: AppEspacios.s + 2),
                  Expanded(
                    child: Text(titulo, style: textos.titleSmall?.copyWith(color: c.onErrorContainer)),
                  ),
                ],
              ),
              const SizedBox(height: AppEspacios.xs),
              Text(texto, style: textos.bodySmall?.copyWith(color: c.onErrorContainer)),
              if (boton != null) ...[
                const SizedBox(height: AppEspacios.s),
                Align(alignment: Alignment.centerRight, child: boton),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
