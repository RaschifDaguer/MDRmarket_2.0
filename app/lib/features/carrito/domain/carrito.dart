import '../../catalogo/domain/producto.dart';

/// Un producto en el carrito con su cantidad.
class ItemCarrito {
  const ItemCarrito({required this.producto, required this.cantidad, this.notas});

  final Producto producto;
  final int cantidad;

  /// Ej. "sin cebolla".
  final String? notas;

  double get subtotal => producto.precioFinal * cantidad;

  ItemCarrito copyWith({int? cantidad, String? notas}) =>
      ItemCarrito(producto: producto, cantidad: cantidad ?? this.cantidad, notas: notas ?? this.notas);

  /// Lo mismo, pero con el producto actualizado desde el catálogo.
  ItemCarrito conProducto(Producto nuevo) => ItemCarrito(producto: nuevo, cantidad: cantidad, notas: notas);

  factory ItemCarrito.fromJson(Map<String, dynamic> json) => ItemCarrito(
    producto: Producto.fromJson(json['producto'] as Map<String, dynamic>),
    cantidad: json['cantidad'] as int,
    notas: json['notas'] as String?,
  );

  Map<String, dynamic> toJson() => {'producto': producto.toJson(), 'cantidad': cantidad, 'notas': notas};
}

/// Carrito: productos de UN negocio (cada pedido va a un solo negocio).
class Carrito {
  const Carrito({required this.negocio, this.items = const []});

  final NegocioResumen negocio;
  final List<ItemCarrito> items;

  int get unidades => items.fold(0, (total, i) => total + i.cantidad);

  /// Lleva bebidas alcohólicas: antes de pedir se confirma ser mayor de 18.
  bool get soloMayores => items.any((i) => i.producto.soloMayores);
  double get subtotal => items.fold(0, (total, i) => total + i.subtotal);
  bool get vacio => items.isEmpty;

  factory Carrito.fromJson(Map<String, dynamic> json) => Carrito(
    negocio: NegocioResumen.fromJson(json['negocio'] as Map<String, dynamic>),
    items: [for (final i in json['items'] as List) ItemCarrito.fromJson(i as Map<String, dynamic>)],
  );

  Map<String, dynamic> toJson() => {
    'negocio': negocio.toJson(),
    'items': [for (final i in items) i.toJson()],
  };

  int cantidadDe(int productoId) =>
      items.where((i) => i.producto.id == productoId).fold(0, (total, i) => total + i.cantidad);
}
