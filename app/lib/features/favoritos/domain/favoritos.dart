import '../../catalogo/domain/producto.dart';
import '../../catalogo/domain/tienda.dart';

/// Tiendas y productos que el usuario guardó con el corazón (el último
/// primero). Solo trae los que el catálogo deja ver.
class Favoritos {
  const Favoritos({this.tiendas = const [], this.productos = const []});

  final List<Tienda> tiendas;
  final List<Producto> productos;

  bool get vacio => tiendas.isEmpty && productos.isEmpty;

  int get total => tiendas.length + productos.length;

  bool tieneTienda(int id) => tiendas.any((t) => t.id == id);

  bool tieneProducto(int id) => productos.any((p) => p.id == id);

  /// Con [tienda] guardada (al principio) o quitada.
  Favoritos conTienda(Tienda tienda, {required bool guardada}) =>
      Favoritos(tiendas: [if (guardada) tienda, ...tiendas.where((t) => t.id != tienda.id)], productos: productos);

  /// Con [producto] guardado (al principio) o quitado.
  Favoritos conProducto(Producto producto, {required bool guardado}) =>
      Favoritos(tiendas: tiendas, productos: [if (guardado) producto, ...productos.where((p) => p.id != producto.id)]);

  factory Favoritos.fromJson(Map<String, dynamic> json) => Favoritos(
    tiendas: ((json['tiendas'] as List?) ?? const []).map((t) => Tienda.fromJson(t as Map<String, dynamic>)).toList(),
    productos: ((json['productos'] as List?) ?? const [])
        .map((p) => Producto.fromJson(p as Map<String, dynamic>))
        .toList(),
  );
}
