/// Guardar una imagen en el aparato: en el celular va a la galería; en la web
/// se descarga. Sirve para el QR de la tienda: el cliente lo guarda y lo abre
/// desde la app de su banco ("Pagar con QR" → elegir de la galería).
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'guardar_imagen_movil.dart' if (dart.library.js_interop) 'guardar_imagen_web.dart' as plataforma;

/// Guarda [bytes] (PNG) con el nombre [nombre] (sin extensión). Devuelve el
/// texto para avisar al usuario. Lanza [ImagenNoGuardada] si no se pudo.
typedef GuardarImagen = Future<String> Function(Uint8List bytes, String nombre);

/// No se pudo guardar: [mensaje] se le muestra al usuario.
class ImagenNoGuardada implements Exception {
  const ImagenNoGuardada(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}

/// En las pruebas se reemplaza por uno falso.
final guardarImagenProvider = Provider<GuardarImagen>((_) => plataforma.guardarImagen);
