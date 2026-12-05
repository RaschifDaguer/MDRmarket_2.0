import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_controller.dart';
import '../../catalogo/domain/producto.dart';
import '../../catalogo/domain/tienda.dart';
import '../data/favoritos_repository.dart';
import '../domain/favoritos.dart';

/// Favoritos de quien tiene la sesión. Se piden una vez; el corazón los cambia
/// al instante y, si la API falla, ese favorito vuelve a como estaba.
class FavoritosController extends AsyncNotifier<Favoritos> {
  @override
  Future<Favoritos> build() async {
    // Con otra cuenta (o sin sesión) son otros favoritos.
    final usuarioId = ref.watch(authControllerProvider.select((sesion) => sesion.value?.id));
    if (usuarioId == null) return const Favoritos();
    return ref.watch(favoritosRepositoryProvider).todos();
  }

  /// Guarda la tienda si no estaba, o la quita. Devuelve si quedó guardada.
  Future<bool> alternarTienda(Tienda tienda) async {
    final guardar = !(await future).tieneTienda(tienda.id);
    final repo = ref.read(favoritosRepositoryProvider);
    return _cambiar(
      (f) => f.conTienda(tienda, guardada: guardar),
      () => guardar ? repo.guardarTienda(tienda.id) : repo.quitarTienda(tienda.id),
      (f) => f.conTienda(tienda, guardada: !guardar),
      guardar,
    );
  }

  /// Guarda el producto si no estaba, o lo quita. Devuelve si quedó guardado.
  Future<bool> alternarProducto(Producto producto) async {
    final guardar = !(await future).tieneProducto(producto.id);
    final repo = ref.read(favoritosRepositoryProvider);
    return _cambiar(
      (f) => f.conProducto(producto, guardado: guardar),
      () => guardar ? repo.guardarProducto(producto.id) : repo.quitarProducto(producto.id),
      (f) => f.conProducto(producto, guardado: !guardar),
      guardar,
    );
  }

  Future<bool> _cambiar(
    Favoritos Function(Favoritos) cambio,
    Future<void> Function() enLaApi,
    Favoritos Function(Favoritos) deshacer,
    bool guardado,
  ) async {
    state = AsyncData(cambio(await future));
    try {
      await enLaApi();
      return guardado;
    } catch (_) {
      if (state.value case final actual?) state = AsyncData(deshacer(actual));
      rethrow;
    }
  }
}

final favoritosProvider = AsyncNotifierProvider<FavoritosController, Favoritos>(FavoritosController.new);
