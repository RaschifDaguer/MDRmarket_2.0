import 'dart:convert';

import '../../../core/storage/preferencias.dart';
import '../domain/carrito.dart';

/// El carrito guardado en el teléfono, uno por usuario (clave `carrito_u{id}`).
///
/// Se guarda como JSON con la fecha en que se guardó; si pasaron más de
/// [vigencia] o no se puede leer, se descarta.
class CarritoGuardado {
  const CarritoGuardado(this._preferencias);

  final Preferencias _preferencias;

  static const vigencia = Duration(days: 7);

  static String clave(int usuarioId) => 'carrito_u$usuarioId';

  /// El carrito guardado de [usuarioId], o null si no hay, venció o está dañado.
  Future<Carrito?> leer(int usuarioId, {DateTime? ahora}) async {
    try {
      final texto = await _preferencias.leer(clave(usuarioId));
      if (texto == null || texto.isEmpty) return null;
      final datos = jsonDecode(texto) as Map<String, dynamic>;
      final fecha = DateTime.parse(datos['guardado'] as String);
      if ((ahora ?? DateTime.now()).difference(fecha) > vigencia) {
        await borrar(usuarioId);
        return null;
      }
      final carrito = Carrito.fromJson(datos['carrito'] as Map<String, dynamic>);
      return carrito.vacio ? null : carrito;
    } catch (_) {
      // JSON dañado o de otra versión de la app: se ignora y se limpia.
      await borrar(usuarioId);
      return null;
    }
  }

  /// Guarda [carrito]; null o vacío borra lo guardado.
  Future<void> guardar(int usuarioId, Carrito? carrito, {DateTime? ahora}) async {
    try {
      if (carrito == null || carrito.vacio) return await _preferencias.borrar(clave(usuarioId));
      await _preferencias.guardar(
        clave(usuarioId),
        jsonEncode({'guardado': (ahora ?? DateTime.now()).toIso8601String(), 'carrito': carrito.toJson()}),
      );
    } catch (_) {
      // Si no se puede guardar, el carrito sigue funcionando en memoria.
    }
  }

  Future<void> borrar(int usuarioId) async {
    try {
      await _preferencias.borrar(clave(usuarioId));
    } catch (_) {}
  }
}
