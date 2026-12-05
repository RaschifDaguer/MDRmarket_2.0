import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_espacios.dart';

/// Imagen privada del pago con QR (el QR de la tienda o un comprobante), ya
/// pedida con la sesión. Tocarla la abre en grande, con zoom.
class ImagenPago extends StatelessWidget {
  const ImagenPago({
    super.key,
    required this.imagen,
    required this.descripcion,
    this.alto = 220,
    this.alReintentar,
    this.fondoBlanco = false,
  });

  final AsyncValue<Uint8List> imagen;

  /// Para el lector de pantalla y el título al verla en grande.
  final String descripcion;
  final double alto;
  final VoidCallback? alReintentar;

  /// Un QR: fondo blanco siempre (también en modo oscuro) para que se lea bien.
  final bool fondoBlanco;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return SizedBox(
      height: alto,
      child: imagen.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton.icon(
            onPressed: alReintentar,
            icon: const Icon(Icons.refresh),
            label: const Text('No se pudo cargar la imagen. Reintentar'),
          ),
        ),
        data: (bytes) => Center(
          child: Semantics(
            button: true,
            image: true,
            label: '$descripcion. Toca para verla en grande',
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => verImagenCompleta(context, bytes, descripcion),
              child: Container(
                padding: EdgeInsets.all(fondoBlanco ? AppEspacios.s : 0),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: fondoBlanco ? Colors.white : c.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.outlineVariant),
                ),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => Padding(
                    padding: const EdgeInsets.all(AppEspacios.m),
                    child: Icon(Icons.broken_image_outlined, color: c.onSurfaceVariant),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La imagen a pantalla completa, con zoom (pellizcar o rueda del mouse).
Future<void> verImagenCompleta(BuildContext context, Uint8List bytes, String titulo) => showDialog<void>(
  context: context,
  builder: (contexto) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        leading: IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(contexto)),
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.memory(bytes, semanticLabel: titulo)),
      ),
    ),
  ),
);
