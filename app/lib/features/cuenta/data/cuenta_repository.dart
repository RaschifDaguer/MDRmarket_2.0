import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// Rutas de la cuenta: recuperar y cambiar la contraseña, y eliminar la cuenta.
/// Los errores llegan como [ApiException] (con los errores por campo si los hay).
class CuentaRepository {
  CuentaRepository(this._dio);

  final Dio _dio;

  /// Pide el código de 6 dígitos por correo. La API contesta igual exista o no
  /// la cuenta.
  Future<void> recuperar(String email) => _llamar(() => _dio.post('/auth/recuperar', data: {'email': email}));

  /// Cambia la contraseña con el código que llegó al correo. La API cierra
  /// todas las sesiones: hay que iniciar sesión de nuevo.
  Future<void> restablecer({
    required String email,
    required String codigo,
    required String password,
    required String passwordConfirmacion,
  }) => _llamar(
    () => _dio.post(
      '/auth/restablecer',
      data: {'email': email, 'codigo': codigo, 'password': password, 'password_confirmation': passwordConfirmacion},
    ),
  );

  /// Con sesión: cambia la contraseña. Las otras sesiones se cierran.
  Future<void> cambiarPassword({
    required String passwordActual,
    required String password,
    required String passwordConfirmacion,
  }) => _llamar(
    () => _dio.put(
      '/me/password',
      data: {'password_actual': passwordActual, 'password': password, 'password_confirmation': passwordConfirmacion},
    ),
  );

  /// Con sesión: elimina la cuenta. Falla (campo `cuenta`) si hay pedidos en
  /// curso o una sanción vigente.
  Future<void> eliminarCuenta(String password) => _llamar(() => _dio.delete('/me', data: {'password': password}));

  Future<void> _llamar(Future<Response<dynamic>> Function() peticion) async {
    try {
      await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final cuentaRepositoryProvider = Provider<CuentaRepository>((ref) => CuentaRepository(ref.watch(dioProvider)));
