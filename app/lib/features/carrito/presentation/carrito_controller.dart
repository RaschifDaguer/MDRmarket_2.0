import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/preferencias.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../catalogo/data/catalogo_repository.dart';
import '../../catalogo/domain/producto.dart';
import '../data/carrito_guardado.dart';
import '../domain/carrito.dart';

/// Aviso (una sola vez) cuando al abrir la app se cambió algo del carrito
/// guardado. Lo muestra la barra del carrito y lo borra.
class AvisoCarrito extends Notifier<String?> {
  @override
  String? build() => null;

  void mostrar(String texto) => state = texto;
  void limpiar() => state = null;
}

final avisoCarritoProvider = NotifierProvider<AvisoCarrito, String?>(AvisoCarrito.new);

/// Carrito de compras. null = vacío.
///
/// Vive en memoria y se guarda en el teléfono, por usuario: al abrir la app (o
/// entrar) se recupera el carrito de esa persona y se actualiza con el catálogo.
class CarritoController extends Notifier<Carrito?> {
  /// Cambia cuando el carrito cambia por otra causa: una recuperación que
  /// todavía estaba leyendo del teléfono no debe pisar lo que acaba de pasar.
  int _cambios = 0;

  /// Los guardados se hacen de a uno, en orden.
  Future<void> _cola = Future.value();

  CarritoGuardado get _guardado => CarritoGuardado(ref.read(preferenciasProvider));

  int? get _usuario => ref.read(usuarioSesionProvider);

  @override
  Carrito? build() {
    // Al cerrar sesión (o cambiar de cuenta) el carrito en memoria se vacía: no
    // se le muestra a otra persona. Al tener sesión, se recupera el suyo. Al
    // terminar de cargar la sesión (de "sin usuario todavía" a la cuenta) solo
    // se recupera.
    ref.listen(usuarioSesionProvider, (anterior, actual) {
      if (anterior != null && anterior != actual) {
        _cambios++;
        state = null;
      }
      if (actual != null) _recuperar(actual);
    }, fireImmediately: true);
    return null;
  }

  /// Todo cambio hecho por la persona pasa por aquí: se muestra y se guarda.
  void _asignar(Carrito? nuevo) {
    _cambios++;
    state = nuevo;
    final id = _usuario;
    if (id == null) return;
    _cola = _cola.then((_) => _guardado.guardar(id, nuevo));
  }

  Future<void> _recuperar(int id) async {
    final cambiosAlEmpezar = _cambios;
    final guardado = await _guardado.leer(id);
    // Ya pasó algo mientras leíamos (otra cuenta, o la persona tocó el carrito).
    if (!ref.mounted || _usuario != id || _cambios != cambiosAlEmpezar || guardado == null) return;
    state = guardado;
    await _actualizarConCatalogo(id);
  }

  /// Pone al día lo guardado con lo que hay hoy en el catálogo: quita lo que ya
  /// no existe o se agotó, actualiza precios y stock, y ajusta las cantidades.
  /// Sin internet no toca nada. (El servidor vuelve a validar al pedir.)
  Future<void> _actualizarConCatalogo(int id) async {
    final inicial = state;
    if (inicial == null) return;
    final repo = ref.read(catalogoRepositoryProvider);

    // Un pedido por producto. null = ya no existe; si falla por otra causa
    // (sin internet) no se sabe nada y el producto se queda como está.
    final frescos = <int, Producto?>{};
    await Future.wait([
      for (final item in inicial.items)
        () async {
          try {
            frescos[item.producto.id] = (await repo.producto(item.producto.id)).producto;
          } on ApiException catch (e) {
            if (e.statusCode == 404 || e.statusCode == 410) frescos[item.producto.id] = null;
          } catch (_) {
            // Sin internet: se deja el producto como estaba guardado.
          }
        }(),
    ]);
    if (!ref.mounted || _usuario != id || frescos.isEmpty) return;

    // Se parte de lo que hay AHORA en el carrito (la persona pudo agregar algo).
    final actual = state;
    if (actual == null) return;
    var quitados = false;
    var preciosCambiados = false;
    var hayCambios = false;
    NegocioResumen? negocio;
    final items = <ItemCarrito>[];
    for (final item in actual.items) {
      if (!frescos.containsKey(item.producto.id)) {
        items.add(item);
        continue;
      }
      final fresco = frescos[item.producto.id];
      if (fresco == null || fresco.agotado) {
        quitados = true;
        continue;
      }
      negocio ??= fresco.negocio;
      final viejo = item.producto;
      if (fresco.precioFinal != viejo.precioFinal || fresco.precio != viejo.precio) preciosCambiados = true;
      if (fresco.stock != viejo.stock || fresco.nombre != viejo.nombre || fresco.enOferta != viejo.enOferta) {
        hayCambios = true;
      }
      final cantidad = _limitar(fresco, item.cantidad);
      if (cantidad < item.cantidad) quitados = true;
      items.add(ItemCarrito(producto: fresco, cantidad: cantidad, notas: item.notas));
    }

    if (!quitados && !preciosCambiados && !hayCambios && negocio?.abierto == actual.negocio.abierto) return;
    _asignar(items.isEmpty ? null : Carrito(negocio: negocio ?? actual.negocio, items: items));
    if (quitados) {
      ref.read(avisoCarritoProvider.notifier).mostrar('Algunos productos de tu carrito ya no están disponibles');
    } else if (preciosCambiados) {
      ref.read(avisoCarritoProvider.notifier).mostrar('Actualizamos los precios de tu carrito');
    }
  }

  /// Agrega [cantidad] unidades. Devuelve false si el carrito tiene productos
  /// de OTRO negocio: la pantalla pregunta si se vacía (ver [reemplazarCon]).
  bool agregar(Producto producto, int cantidad) {
    final actual = state;
    if (actual != null && !actual.vacio && actual.negocio.id != producto.negocio.id) return false;

    final items = [...?actual?.items];
    final i = items.indexWhere((item) => item.producto.id == producto.id);
    final nueva = _limitar(producto, (i >= 0 ? items[i].cantidad : 0) + cantidad);
    if (i >= 0) {
      items[i] = items[i].copyWith(cantidad: nueva);
    } else {
      items.add(ItemCarrito(producto: producto, cantidad: nueva));
    }
    _asignar(Carrito(negocio: producto.negocio, items: items));
    return true;
  }

  /// Vacía el carrito y agrega este producto (de otro negocio).
  void reemplazarCon(Producto producto, int cantidad) {
    _asignar(null);
    agregar(producto, cantidad);
  }

  /// 0 = quitar.
  void cambiarCantidad(int productoId, int cantidad) {
    final actual = state;
    if (actual == null) return;
    final items = [
      for (final item in actual.items)
        if (item.producto.id != productoId)
          item
        else if (cantidad > 0)
          item.copyWith(cantidad: _limitar(item.producto, cantidad)),
    ];
    _asignar(items.isEmpty ? null : Carrito(negocio: actual.negocio, items: items));
  }

  void notas(int productoId, String notas) {
    final actual = state;
    if (actual == null) return;
    _asignar(
      Carrito(
        negocio: actual.negocio,
        items: [for (final item in actual.items) item.producto.id == productoId ? item.copyWith(notas: notas) : item],
      ),
    );
  }

  /// Vacía el carrito (también borra la copia guardada en el teléfono).
  void vaciar() => _asignar(null);

  /// Nunca más que el stock (si el producto lleva stock) ni más de 99.
  int _limitar(Producto producto, int cantidad) => math.max(1, math.min(cantidad, math.min(99, producto.stock ?? 99)));
}

final carritoProvider = NotifierProvider<CarritoController, Carrito?>(CarritoController.new);
