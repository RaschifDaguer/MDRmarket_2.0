import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/archivo_elegido.dart';
import '../../../core/maps/coordenada.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/pagina.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../carrito/domain/carrito.dart';
import '../domain/direccion.dart';
import '../domain/pedido.dart';
import '../domain/seguimiento.dart';

/// Un motivo para reportar un problema ("Pedido incompleto o en mal estado").
typedef MotivoReporte = ({String codigo, String nombre});

/// Dónde entregar: una dirección guardada o una nueva (texto + punto en el mapa).
typedef DestinoPedido = ({int? direccionId, String? direccion, String? referencia, Coordenada? ubicacion});

/// Pedidos, direcciones y reseñas del cliente.
class PedidosRepository {
  PedidosRepository(this._dio);

  final Dio _dio;

  Future<Cotizacion> cotizar(int negocioId, Coordenada destino, List<int> productos) => _llamar(() async {
    final r = await _dio.post(
      '/envio/cotizar',
      data: {'negocio_id': negocioId, 'latitud': destino.latitud, 'longitud': destino.longitud, 'productos': productos},
    );
    return Cotizacion.fromJson(r.data as Map<String, dynamic>);
  });

  /// Hace el pedido con lo que hay en el carrito.
  Future<Pedido> crear(
    Carrito carrito,
    DestinoPedido destino, {
    required String metodoPago,
    String? notas,
    double? pagaCon,
    bool confirmaMayorEdad = false,
    String? cupon,
    bool usarSaldo = false,
  }) => _llamar(() async {
    final r = await _dio.post(
      '/pedidos',
      data: {
        'negocio_id': carrito.negocio.id,
        'direccion_id': ?destino.direccionId,
        'direccion': ?destino.direccion,
        'referencia': ?destino.referencia,
        'latitud': ?destino.ubicacion?.latitud,
        'longitud': ?destino.ubicacion?.longitud,
        'metodo_pago': metodoPago,
        // Efectivo: con cuánto paga (para que el repartidor lleve cambio).
        'paga_con': ?pagaCon,
        // Alcohol o tabaco: dijo "Sí, soy mayor de 18" y aceptó la declaración de compra (la API exige las dos).
        if (confirmaMayorEdad) 'confirma_mayor_edad': true,
        if (confirmaMayorEdad) 'acepta_declaracion': true,
        if (notas != null && notas.trim().isNotEmpty) 'notas': notas.trim(),
        // Cupón y saldo MDR (los paga MDR Market, solo sobre los productos).
        'cupon': ?cupon,
        if (usarSaldo) 'usar_saldo': true,
        'items': [
          for (final item in carrito.items)
            {
              'producto_id': item.producto.id,
              'cantidad': item.cantidad,
              if (item.notas != null && item.notas!.trim().isNotEmpty) 'notas': item.notas!.trim(),
            },
        ],
      },
    );
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  Future<Pagina<Pedido>> misPedidos({int pagina = 1}) => _llamar(() async {
    final r = await _dio.get('/pedidos', queryParameters: {'page': pagina});
    return Pagina.desdeJson(r.data as Map<String, dynamic>, Pedido.fromJson);
  });

  Future<Pedido> pedido(int id) => _llamar(() async {
    final r = await _dio.get('/pedidos/$id');
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  /// Dónde va el pedido: posición del repartidor y tiempo estimado (rastreo).
  Future<Seguimiento> seguimiento(int id) => _llamar(() async {
    final r = await _dio.get('/pedidos/$id/seguimiento');
    return Seguimiento.fromJson(r.data as Map<String, dynamic>);
  });

  Future<Pedido> cancelar(int id, {String? motivo}) => _llamar(() async {
    final r = await _dio.post('/pedidos/$id/cancelar', data: {'motivo': ?motivo});
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  // ----- Pago con QR (el cliente le paga directo a la tienda) -----

  /// QR de cobro de la tienda para pagar el pedido (PNG). Solo mientras falta pagarlo.
  Future<Uint8List> qrCobro(int id) => _bytes('/pedidos/$id/qr-cobro');

  /// Foto del comprobante que envió el cliente (la ven él y la tienda).
  Future<Uint8List> comprobante(int id) => _bytes('/pedidos/$id/comprobante');

  /// Envía la captura del comprobante y, si lo escribió, el número de operación.
  Future<Pedido> enviarComprobante(int id, ArchivoElegido foto, {String? numeroOperacion}) => _llamar(() async {
    final r = await _dio.post(
      '/pedidos/$id/comprobante',
      data: FormData.fromMap({
        'imagen': MultipartFile.fromBytes(foto.bytes, filename: foto.nombre),
        if (numeroOperacion != null && numeroOperacion.trim().isNotEmpty) 'numero_operacion': numeroOperacion.trim(),
      }),
    );
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  /// Una imagen privada (se pide con la sesión, no por URL pública).
  Future<Uint8List> _bytes(String ruta) => _llamar(() async {
    final r = await _dio.get<List<int>>(ruta, options: Options(responseType: ResponseType.bytes));
    return Uint8List.fromList(r.data ?? const []);
  });

  /// Crea o edita la reseña del usuario (una por producto o negocio).
  Future<void> calificar({int? productoId, int? negocioId, required int estrellas, String? comentario}) =>
      _llamar(() async {
        await _dio.put(
          '/resenas',
          data: {
            'tipo': productoId != null ? 'producto' : 'negocio',
            'producto_id': ?productoId,
            'negocio_id': ?negocioId,
            'estrellas': estrellas,
            if (comentario != null && comentario.trim().isNotEmpty) 'comentario': comentario.trim(),
          },
        );
      });

  /// Califica al repartidor que le entregó un pedido, con etiquetas opcionales.
  Future<void> calificarRepartidor({
    required int repartidorId,
    required int estrellas,
    List<String> etiquetas = const [],
    String? comentario,
  }) => _llamar(() async {
    await _dio.put(
      '/resenas',
      data: {
        'tipo': 'repartidor',
        'repartidor_id': repartidorId,
        'estrellas': estrellas,
        'etiquetas': etiquetas,
        if (comentario != null && comentario.trim().isNotEmpty) 'comentario': comentario.trim(),
      },
    );
  });

  // ----- Reportar un problema -----

  /// Motivos para reportar a la tienda ('negocio') o al repartidor.
  Future<List<MotivoReporte>> motivosReporte(String sobre) => _llamar(() async {
    final r = await _dio.get('/motivos-reporte', queryParameters: {'tipo': sobre});
    return (r.data as List)
        .map((m) => (codigo: (m as Map)['codigo'] as String, nombre: m['nombre'] as String))
        .toList();
  });

  /// "Hubo un problema" con la tienda o el repartidor de un pedido. Devuelve el mensaje de la API.
  Future<String> reportar(int pedidoId, {required String sobre, required String motivo, String? descripcion}) =>
      _llamar(() async {
        final r = await _dio.post(
          '/pedidos/$pedidoId/reportes',
          data: {
            'sobre': sobre,
            'motivo': motivo,
            if (descripcion != null && descripcion.trim().isNotEmpty) 'descripcion': descripcion.trim(),
          },
        );
        return (r.data as Map)['mensaje'] as String? ?? 'Gracias por avisarnos.';
      });

  // ----- Direcciones -----

  /// Direcciones guardadas. Las que no tienen coordenadas (datos viejos o de
  /// ejemplo) no sirven para calcular el envío: se omiten en vez de romper la lista.
  Future<List<Direccion>> direcciones() => _llamar(() async {
    final r = await _dio.get('/direcciones');
    return (r.data as List)
        .cast<Map<String, dynamic>>()
        .where((d) => d['latitud'] is num && d['longitud'] is num)
        .map(Direccion.fromJson)
        .toList();
  });

  Future<Direccion> guardarDireccion({
    int? id,
    String? etiqueta,
    required String direccion,
    String? referencia,
    required Coordenada ubicacion,
    bool predeterminada = false,
  }) => _llamar(() async {
    final datos = {
      'etiqueta': etiqueta,
      'direccion': direccion,
      'referencia': referencia,
      'latitud': ubicacion.latitud,
      'longitud': ubicacion.longitud,
      'predeterminada': predeterminada,
    };
    final r = id == null
        ? await _dio.post('/direcciones', data: datos)
        : await _dio.put('/direcciones/$id', data: datos);
    return Direccion.fromJson(r.data as Map<String, dynamic>);
  });

  Future<void> borrarDireccion(int id) => _llamar(() => _dio.delete('/direcciones/$id'));

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final pedidosRepositoryProvider = Provider<PedidosRepository>((ref) {
  ref.watch(usuarioSesionProvider); // otra cuenta: sus pedidos se vuelven a pedir
  return PedidosRepository(ref.watch(dioProvider));
});

/// Primera página de mis pedidos. Invalidar después de pedir o cancelar.
final misPedidosProvider = FutureProvider<Pagina<Pedido>>((ref) => ref.watch(pedidosRepositoryProvider).misPedidos());

final pedidoProvider = FutureProvider.family<Pedido, int>((ref, id) => ref.watch(pedidosRepositoryProvider).pedido(id));

/// QR de la tienda para pagar un pedido (imagen privada).
final qrCobroPedidoProvider = FutureProvider.autoDispose.family<Uint8List, int>(
  (ref, id) => ref.watch(pedidosRepositoryProvider).qrCobro(id),
);

/// Foto del comprobante de un pedido. [subido] cambia si envía otro: así se vuelve a pedir.
final comprobantePedidoProvider = FutureProvider.autoDispose.family<Uint8List, ({int pedidoId, DateTime? subido})>(
  (ref, c) => ref.watch(pedidosRepositoryProvider).comprobante(c.pedidoId),
);

/// Rastreo de un pedido. La pantalla lo vuelve a pedir cada pocos segundos.
final seguimientoProvider = FutureProvider.family<Seguimiento, int>(
  (ref, id) => ref.watch(pedidosRepositoryProvider).seguimiento(id),
);

final direccionesProvider = FutureProvider<List<Direccion>>(
  (ref) => ref.watch(pedidosRepositoryProvider).direcciones(),
);

/// Dirección donde el cliente recibe: la predeterminada (o la primera
/// guardada). Sirve para el "Entregar en…" del Inicio y para calcular envíos y
/// tiempos. null si todavía no guardó ninguna.
final entregaClienteProvider = FutureProvider<Direccion?>((ref) async {
  final direcciones = await ref.watch(direccionesProvider.future);
  return direcciones.where((d) => d.predeterminada).firstOrNull ?? direcciones.firstOrNull;
});
