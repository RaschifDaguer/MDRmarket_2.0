import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Web: descarga la imagen como archivo PNG (en el celular queda en
/// "Descargas", y la app del banco la encuentra al elegir de la galería).
Future<String> guardarImagen(Uint8List bytes, String nombre) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'image/png'));
  final url = web.URL.createObjectURL(blob);
  final enlace = web.HTMLAnchorElement()
    ..href = url
    ..download = '$nombre.png';
  web.document.body?.append(enlace);
  enlace.click();
  enlace.remove();
  // Se libera después: la descarga ya empezó.
  Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
  return 'QR descargado: lo encuentras en tus descargas';
}
