import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/favoritos.dart';

/// Favoritos en la API: la lista y guardar o quitar una tienda o un producto.
/// Guardar lo que ya estaba (o quitar lo que no estaba) no da error.
class FavoritosRepository {
  FavoritosRepository(this._dio);

  final Dio _dio;

  Future<Favoritos> todos() => _llamar(() async {
    final r = await _dio.get('/favoritos');
    return Favoritos.fromJson(r.data as Map<String, dynamic>);
  });

  Future<void> guardarTienda(int id) => _llamar(() => _dio.put<void>('/favoritos/tiendas/$id'));

  Future<void> quitarTienda(int id) => _llamar(() => _dio.delete<void>('/favoritos/tiendas/$id'));

  Future<void> guardarProducto(int id) => _llamar(() => _dio.put<void>('/favoritos/productos/$id'));

  Future<void> quitarProducto(int id) => _llamar(() => _dio.delete<void>('/favoritos/productos/$id'));

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final favoritosRepositoryProvider = Provider<FavoritosRepository>((ref) => FavoritosRepository(ref.watch(dioProvider)));
