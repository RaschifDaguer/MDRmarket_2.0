/// Notificaciones push del navegador (Web Push): la versión web de la app, el
/// celular con Chrome y el iPhone con la app agregada a la pantalla de inicio
/// (iOS 16.4 o más nuevo). En la app instalada de Android/iOS no hacen nada:
/// ahí harán falta las de Firebase.
///
/// La lógica (activar, desactivar, guardar en el servidor) está en
/// features/notificaciones/presentation/push_controller.dart.
library;

export 'push_navegador_stub.dart' if (dart.library.js_interop) 'push_navegador_web.dart';
export 'suscripcion_push.dart';
