import 'dart:typed_data';

import 'package:gal/gal.dart';

import 'guardar_imagen.dart';

/// Celular: la guarda en la galería (paquete gal). Pide permiso si hace falta
/// (solo Android 10 o anterior, y iOS la primera vez).
Future<String> guardarImagen(Uint8List bytes, String nombre) async {
  const sinPermiso = ImagenNoGuardada('Da permiso a MDR Market para guardar fotos y vuelve a intentarlo.');
  try {
    if (!await Gal.hasPermission() && !await Gal.requestPermission()) throw sinPermiso;
    await Gal.putImageBytes(bytes, name: nombre);
    return 'QR guardado en tu galería';
  } on GalException catch (e) {
    throw switch (e.type) {
      GalExceptionType.permissionDenied => sinPermiso,
      GalExceptionType.notEnoughSpace => const ImagenNoGuardada('Tu celular no tiene espacio para guardar la imagen.'),
      _ => const ImagenNoGuardada('No pudimos guardar el QR. Intenta otra vez o toma una captura de pantalla.'),
    };
  }
}
