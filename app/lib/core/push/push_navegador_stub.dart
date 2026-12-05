import 'suscripcion_push.dart';

// En Android y iOS (la app instalada) las notificaciones push del navegador no
// existen: ahí harán falta las de Firebase. Ver push_navegador.dart.

bool soportado() => false;

bool esIphoneSinInstalar() => false;

String permiso() => 'denied';

Future<String> pedirPermiso() async => 'denied';

Future<SuscripcionPush?> suscripcionActual(String clavePublica) async => null;

Future<SuscripcionPush> suscribir(String clavePublica) =>
    throw UnsupportedError('Las notificaciones push del navegador solo existen en la versión web.');

Future<String?> endpointActual() async => null;

Future<void> desuscribir() async {}

String nombreNavegador() => '';

String? rutaInicial() => null;

void escucharToques(void Function(String ruta) alTocar) {}
