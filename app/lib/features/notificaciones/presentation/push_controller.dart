import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/push/push_navegador.dart' as push;
import '../../auth/presentation/auth_controller.dart';
import '../data/push_repository.dart';

/// Cómo están las notificaciones push en este dispositivo.
enum EstadoPush {
  /// App instalada de Android/iOS, navegador sin soporte o servidor sin claves:
  /// no se muestra nada.
  noDisponible,

  /// iPhone/iPad en Safari: primero hay que agregar la app a la pantalla de inicio.
  instalarEnIphone,

  /// La persona las bloqueó en el navegador: solo se pueden permitir desde ahí.
  bloqueado,
  desactivado,
  activado,
}

/// Activar y desactivar las notificaciones push en este navegador. Al
/// activarlas, el navegador da una dirección que se guarda en el servidor;
/// desde ahí, cada aviso nuevo también llega como notificación, aunque la app
/// esté cerrada.
class PushController extends AsyncNotifier<EstadoPush> {
  String? _clave;

  PushRepository get _repo => ref.read(pushRepositoryProvider);

  @override
  Future<EstadoPush> build() async {
    final usuarioId = ref.watch(usuarioSesionProvider);
    if (!kIsWeb || usuarioId == null) return EstadoPush.noDisponible;
    if (!push.soportado()) return push.esIphoneSinInstalar() ? EstadoPush.instalarEnIphone : EstadoPush.noDisponible;

    final servidor = await _repo.clave();
    if (!servidor.activo || servidor.clavePublica == null) return EstadoPush.noDisponible;
    _clave = servidor.clavePublica;

    switch (push.permiso()) {
      case 'denied':
        return EstadoPush.bloqueado;
      case 'granted':
        break;
      default:
        return EstadoPush.desactivado;
    }

    final actual = await push.suscripcionActual(_clave!);
    if (actual == null) return EstadoPush.desactivado;
    // Ya estaban activadas: se vuelve a guardar por si el servidor la había
    // borrado (y así sabe que este navegador se sigue usando).
    try {
      await _repo.guardar(actual, push.nombreNavegador());
    } on ApiException {
      // Sin internet o servidor ocupado: en este navegador siguen activadas.
    }
    return EstadoPush.activado;
  }

  /// Llamarlo directo al tocar el botón: el permiso se pide antes que nada
  /// (Safari no deja pedirlo si antes se espera otra cosa).
  ///
  /// Lanza [ApiException] con un mensaje para mostrar si algo falla.
  Future<void> activar() async {
    final clave = _clave;
    if (clave == null) return;

    final permiso = await push.pedirPermiso();
    if (permiso != 'granted') {
      state = AsyncData(permiso == 'denied' ? EstadoPush.bloqueado : EstadoPush.desactivado);
      return;
    }

    final push.SuscripcionPush suscripcion;
    try {
      suscripcion = await push.suscribir(clave);
    } catch (_) {
      throw ApiException('Este navegador no pudo activar las notificaciones. Prueba de nuevo en un rato.');
    }
    try {
      await _repo.guardar(suscripcion, push.nombreNavegador());
    } on ApiException {
      // Si el servidor no la guardó, mejor no dejar el navegador suscrito.
      await push.desuscribir();
      rethrow;
    }
    state = const AsyncData(EstadoPush.activado);
  }

  Future<void> desactivar() async {
    final endpoint = await push.endpointActual();
    if (endpoint != null) await _repo.borrar(endpoint);
    await push.desuscribir();
    state = const AsyncData(EstadoPush.desactivado);
  }
}

final pushControllerProvider = AsyncNotifierProvider<PushController, EstadoPush>(PushController.new);

/// Al cerrar sesión: este navegador deja de recibir los avisos de esa cuenta
/// (si otra persona entra después, tiene que activarlos ella). Hay que
/// llamarlo ANTES de cerrar la sesión en el servidor (necesita el token).
Future<void> quitarPushDeEsteNavegador(PushRepository repo, {bool avisarAlServidor = true}) async {
  if (!kIsWeb || !push.soportado()) return;
  try {
    final endpoint = await push.endpointActual();
    if (endpoint != null && avisarAlServidor) await repo.borrar(endpoint);
  } on ApiException {
    // Sin internet: el servidor lo borra solo cuando el navegador rechace un aviso.
  }
  try {
    await push.desuscribir();
  } catch (_) {
    // Nada que hacer: lo importante es que la sesión se cierre.
  }
}
