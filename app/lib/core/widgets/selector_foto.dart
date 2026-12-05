import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../archivos/archivo_elegido.dart';
import '../theme/app_espacios.dart';
import '../theme/app_movimiento.dart';
import 'imagen_red.dart';

/// Cómo se elige la foto (galería o cámara). Es un provider para cambiarlo en las pruebas.
final elegirArchivoProvider = Provider<Future<ArchivoElegido?> Function({bool camara, bool frontal})>(
  (ref) =>
      ({bool camara = false, bool frontal = false}) => elegirFoto(camara: camara, frontal: frontal),
);

/// Elegir una captura que tiene que leerse bien (un comprobante, un código QR):
/// casi sin achicarla. Es un provider para cambiarlo en las pruebas.
final elegirCapturaProvider = Provider<Future<ArchivoElegido?> Function()>(
  (ref) =>
      () => elegirFoto(nitida: true),
);

/// Recuadro para elegir una foto. Vacío muestra un ícono y [texto]; con foto
/// muestra la vista previa y un botón para cambiarla. [error] se ve en rojo debajo.
/// Con [selfie] abre la cámara delantera en vez de la galería (así la foto de
/// la cara se toma en el momento y no se elige una guardada).
class SelectorFoto extends ConsumerWidget {
  const SelectorFoto({
    super.key,
    required this.valor,
    required this.alElegir,
    required this.texto,
    this.icono = Icons.add_a_photo_outlined,
    this.error,
    this.alto = 168,
    this.urlActual,
    this.selfie = false,
  });

  final ArchivoElegido? valor;

  /// Foto que ya tiene (al editar): se muestra hasta que elija otra.
  final String? urlActual;
  final ValueChanged<ArchivoElegido> alElegir;
  final String texto;
  final IconData icono;
  final String? error;
  final double alto;
  final bool selfie;

  Future<void> _elegir(WidgetRef ref) async {
    final foto = await ref.read(elegirArchivoProvider)(camara: selfie, frontal: selfie);
    if (foto != null) alElegir(foto);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final colorBorde = error != null ? c.error : c.outlineVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: valor == null ? texto : '$texto: cambiar foto',
          child: Material(
            color: c.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(AppRadios.campo),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _elegir(ref),
              child: AnimatedContainer(
                duration: AppMovimiento.activo(context) ? AppMovimiento.normal : Duration.zero,
                height: alto,
                decoration: BoxDecoration(
                  border: Border.all(color: colorBorde, width: 1.5),
                  borderRadius: BorderRadius.circular(AppRadios.campo),
                ),
                child: valor == null && urlActual == null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icono, size: 36, color: c.primary),
                          const SizedBox(height: AppEspacios.s),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: AppEspacios.m),
                            child: Text(texto, textAlign: TextAlign.center, style: textos.bodyMedium),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: AppEspacios.s),
                            child: Text(
                              selfie ? 'Toca para tomarte la foto' : 'Toca para elegir una foto',
                              textAlign: TextAlign.center,
                              style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant),
                            ),
                          ),
                        ],
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          if (valor != null)
                            Image.memory(valor!.bytes, fit: BoxFit.cover)
                          else
                            ImagenRed(urlActual, radio: 0),
                          Positioned(
                            right: AppEspacios.s,
                            bottom: AppEspacios.s,
                            child: Chip(
                              avatar: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Cambiar'),
                              backgroundColor: c.surface.withValues(alpha: 0.92),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppEspacios.xs + 2, left: AppEspacios.m - 4),
            child: Text(error!, style: textos.bodySmall?.copyWith(color: c.error)),
          ),
      ],
    );
  }
}
