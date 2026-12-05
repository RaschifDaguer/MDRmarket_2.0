import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/push/push_navegador.dart';

/// Notificaciones push en el navegador, del lado del servidor: su clave y en
/// qué navegadores de la persona hay que mandarlas.
class PushRepository {
  PushRepository(this._dio);

  final Dio _dio;

  /// Si el servidor tiene las notificaciones activadas, con su clave pública.
  Future<({bool activo, String? clavePublica})> clave() => _llamar(() async {
    final datos = (await _dio.get('/push/clave')).data as Map<String, dynamic>;
    return (activo: datos['activo'] == true, clavePublica: datos['clave_publica'] as String?);
  });

  Future<void> guardar(SuscripcionPush suscripcion, String navegador) => _llamar(
    () => _dio.post(
      '/push/dispositivos',
      data: {
        'endpoint': suscripcion.endpoint,
        'claves': {'p256dh': suscripcion.p256dh, 'auth': suscripcion.auth},
        if (navegador.isNotEmpty) 'navegador': navegador,
      },
    ),
  );

  Future<void> borrar(String endpoint) =>
      _llamar(() => _dio.delete('/push/dispositivos', data: {'endpoint': endpoint}));

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final pushRepositoryProvider = Provider<PushRepository>((ref) => PushRepository(ref.watch(dioProvider)));
