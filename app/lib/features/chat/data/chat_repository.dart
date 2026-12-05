import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/chat.dart';

/// Chat del pedido entre el cliente, la tienda y el repartidor.
class ChatRepository {
  ChatRepository(this._dio);

  final Dio _dio;

  /// Los últimos mensajes, o solo los que llegaron después de [despues]. Los
  /// marca como leídos.
  Future<Chat> chat(int pedidoId, {int? despues}) => _llamar(() async {
    final r = await _dio.get('/pedidos/$pedidoId/mensajes', queryParameters: {'despues': ?despues});
    return Chat.fromJson(r.data as Map<String, dynamic>);
  });

  Future<MensajeChat> enviar(int pedidoId, String texto) => _llamar(() async {
    final r = await _dio.post('/pedidos/$pedidoId/mensajes', data: {'texto': texto});
    return MensajeChat.fromJson(r.data as Map<String, dynamic>);
  });

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  ref.watch(usuarioSesionProvider); // otra cuenta: otros chats
  return ChatRepository(ref.watch(dioProvider));
});
