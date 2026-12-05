import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferencias.dart';
import '../../carrito/data/carrito_guardado.dart';
import '../../notificaciones/data/push_repository.dart';
import '../../notificaciones/presentation/push_controller.dart';
import '../data/auth_repository.dart';
import '../domain/usuario.dart';

/// Sesión de la app: `null` = nadie conectado.
///
/// Al abrir la app revisa si hay una sesión guardada. Los métodos lanzan
/// [ApiException] cuando la API rechaza algo, para que la pantalla muestre
/// el mensaje; la sesión solo cambia si la operación salió bien.
class AuthController extends AsyncNotifier<Usuario?> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  Future<Usuario?> build() => _repo.usuarioActual();

  Future<void> login(String email, String password) async {
    state = AsyncData(await _repo.login(email, password));
  }

  Future<void> registro(DatosRegistro datos) async {
    state = AsyncData(await _repo.registro(datos));
  }

  Future<void> cambiarVista(Vista vista) async {
    state = AsyncData(await _repo.cambiarVista(vista));
  }

  /// Vuelve a pedir los datos del usuario (ej. después de registrar un
  /// negocio, para que aparezca la vista comerciante en el selector).
  Future<void> refrescar() async {
    state = AsyncData(await _repo.usuarioActual());
  }

  /// Reemplaza el usuario por uno ya actualizado (ej. tras editar el perfil).
  void actualizarUsuario(Usuario usuario) => state = AsyncData(usuario);

  Future<void> logout() async {
    final id = state.value?.id;
    // Antes de cerrar en el servidor (hace falta el token): este navegador deja
    // de recibir las notificaciones de esta cuenta.
    await quitarPushDeEsteNavegador(ref.read(pushRepositoryProvider));
    await _repo.logout();
    state = const AsyncData(null);
    // Teléfono compartido: el carrito guardado de esta persona no se queda.
    if (id != null) await CarritoGuardado(ref.read(preferenciasProvider)).borrar(id);
  }

  /// La cuenta ya no existe (o todas las sesiones se cerraron en el servidor):
  /// borra el token y la sesión SOLO en el teléfono, sin llamar a `/auth/logout`.
  /// También borra su carrito guardado. [aviso] se muestra en el inicio de sesión.
  Future<void> cerrarSesionLocal({String? aviso}) async {
    final id = state.value?.id;
    // El token ya no sirve: solo se anula la suscripción de este navegador.
    await quitarPushDeEsteNavegador(ref.read(pushRepositoryProvider), avisarAlServidor: false);
    await _repo.cerrarSesionLocal();
    if (aviso != null) ref.read(avisoLoginProvider.notifier).mostrar(aviso);
    state = const AsyncData(null);
    if (id != null) await CarritoGuardado(ref.read(preferenciasProvider)).borrar(id);
  }
}

/// Mensaje que se muestra una vez en el inicio de sesión (ej. "Tu cuenta fue
/// eliminada." o "Cambiaste tu contraseña.").
class AvisoLogin extends Notifier<String?> {
  @override
  String? build() => null;

  void mostrar(String texto) => state = texto;

  void borrar() => state = null;
}

final avisoLoginProvider = NotifierProvider<AvisoLogin, String?>(AvisoLogin.new);

final authControllerProvider = AsyncNotifierProvider<AuthController, Usuario?>(AuthController.new);

/// Número del usuario conectado (null si nadie). Cambia solo al entrar con otra
/// cuenta o cerrar sesión (no al editar el perfil). Los repositorios con datos
/// de la persona lo vigilan: así, al cambiar de cuenta en la misma pestaña,
/// sus pedidos, negocios, etc. se vuelven a pedir en vez de mostrar los de la
/// cuenta anterior.
final usuarioSesionProvider = Provider<int?>(
  (ref) => ref.watch(authControllerProvider.select((sesion) => sesion.value?.id)),
);
