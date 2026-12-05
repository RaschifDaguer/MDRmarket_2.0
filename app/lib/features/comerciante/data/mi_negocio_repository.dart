import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/archivo_elegido.dart';
import '../../../core/formato/formato.dart';
import '../../../core/maps/coordenada.dart';
import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/pagina.dart';
import '../../catalogo/domain/resena.dart';
import '../../pedidos/domain/pedido.dart';
import '../domain/documento_subido.dart';
import '../domain/finanzas.dart';
import '../domain/horario.dart';
import '../domain/mi_producto.dart';
import '../domain/negocio.dart';
import 'negocio_repository.dart';

/// Formulario de producto (crear o editar).
class DatosProducto {
  const DatosProducto({
    required this.nombre,
    required this.categoriaId,
    required this.precio,
    this.descripcion,
    this.costo,
    this.precioOferta,
    this.ofertaFin,
    this.stock,
    this.disponible = true,
    this.tamano = 1,
    this.confirmaVentaLibre = false,
  });

  /// Medicamento: la farmacia confirmó (en dos pasos) que se vende sin receta.
  final bool confirmaVentaLibre;

  final String nombre;
  final int categoriaId;
  final double precio;
  final String? descripcion;
  final double? costo;
  final double? precioOferta;
  final DateTime? ofertaFin;

  /// Unidades para vender (obligatorio: al publicar, al menos 1).
  final int? stock;
  final bool disponible;

  /// Vehículo mínimo: 1 moto, 2 auto, 3 camión.
  final int tamano;
}

/// Perfil del negocio (editar).
class DatosPerfil {
  const DatosPerfil({
    required this.nombre,
    required this.categoriaId,
    required this.direccion,
    required this.ubicacion,
    this.descripcion,
    this.telefono,
    this.referencia,
    this.nit,
    this.razonSocial,
    this.tiempoPreparacionMin,
    this.pedidoMinimo,
    this.vendeAlcohol = false,
    this.esFarmacia = false,
  });

  final String nombre;
  final int categoriaId;
  final String direccion;
  final Coordenada ubicacion;
  final String? descripcion;
  final String? telefono;
  final String? referencia;
  final String? nit;
  final String? razonSocial;
  final int? tiempoPreparacionMin;
  final double? pedidoMinimo;

  /// Licorería o farmacia (piden documentos extra).
  final bool vendeAlcohol;
  final bool esFarmacia;
}

/// Todo lo que el comerciante hace con SU negocio (/api/negocios/{id}/…).
class MiNegocioRepository {
  MiNegocioRepository(this._dio);

  final Dio _dio;

  // ----- Perfil -----

  Future<Negocio> actualizarPerfil(int negocioId, DatosPerfil datos, {ArchivoElegido? foto}) => _llamar(() async {
    final r = await _dio.post(
      '/negocios/$negocioId',
      data: FormData.fromMap({
        'nombre': datos.nombre.trim(),
        'categoria_id': datos.categoriaId,
        'direccion': datos.direccion.trim(),
        'latitud': datos.ubicacion.latitud,
        'longitud': datos.ubicacion.longitud,
        'descripcion': datos.descripcion?.trim() ?? '',
        'telefono': datos.telefono?.trim() ?? '',
        'referencia': datos.referencia?.trim() ?? '',
        'nit': datos.nit?.trim() ?? '',
        'razon_social': datos.razonSocial?.trim() ?? '',
        'tiempo_preparacion_min': datos.tiempoPreparacionMin?.toString() ?? '',
        'pedido_minimo': datos.pedidoMinimo?.toString() ?? '',
        // En multipart los booleanos van como "1" / "0".
        'vende_alcohol': datos.vendeAlcohol ? '1' : '0',
        'es_farmacia': datos.esFarmacia ? '1' : '0',
        if (foto != null) 'foto': MultipartFile.fromBytes(foto.bytes, filename: foto.nombre),
      }),
    );
    return Negocio.fromJson(r.data as Map<String, dynamic>);
  });

  Future<Negocio> abierto(int negocioId, bool abierto) => _llamar(() async {
    final r = await _dio.patch('/negocios/$negocioId/abierto', data: {'abierto': abierto});
    return Negocio.fromJson(r.data as Map<String, dynamic>);
  });

  Future<Negocio> horario(int negocioId, List<Horario> horarios) => _llamar(() async {
    final r = await _dio.put(
      '/negocios/$negocioId/horario',
      data: {'horarios': horarios.map((h) => h.toJson()).toList()},
    );
    return Negocio.fromJson(r.data as Map<String, dynamic>);
  });

  Future<ResumenNegocio> resumen(int negocioId) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/resumen');
    return ResumenNegocio.fromJson(r.data as Map<String, dynamic>);
  });

  // ----- Productos -----

  Future<List<MiProducto>> productos(int negocioId) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/productos');
    return (r.data as List).map((p) => MiProducto.fromJson(p as Map<String, dynamic>)).toList();
  });

  /// Crea (sin [productoId]) o edita un producto. [fotos] se agregan a las
  /// que ya tenga (hasta 4 en total); en uno nuevo, la primera es la portada.
  Future<MiProducto> guardarProducto(
    int negocioId,
    DatosProducto datos, {
    int? productoId,
    List<ArchivoElegido> fotos = const [],
  }) => _llamar(() async {
    String numero(double? v) => v == null ? '' : v.toStringAsFixed(2);
    final ruta = '/negocios/$negocioId/productos${productoId == null ? '' : '/$productoId'}';
    final formulario = FormData.fromMap({
      'nombre': datos.nombre.trim(),
      'categoria_id': datos.categoriaId,
      'descripcion': datos.descripcion?.trim() ?? '',
      'precio': numero(datos.precio),
      'costo': numero(datos.costo),
      'precio_oferta': numero(datos.precioOferta),
      'oferta_fin': datos.ofertaFin == null ? '' : '${Formato.fechaApi(datos.ofertaFin!)} 23:59:59',
      'stock': datos.stock?.toString() ?? '',
      // Laravel acepta 1/0 como booleano (no "true"/"false").
      'disponible': datos.disponible ? '1' : '0',
      'categoria_vehiculo_id': datos.tamano,
      if (datos.confirmaVentaLibre) 'confirma_venta_libre': '1',
    });
    // Laravel recibe la lista como "fotos[]".
    for (final f in fotos) {
      formulario.files.add(MapEntry('fotos[]', MultipartFile.fromBytes(f.bytes, filename: f.nombre)));
    }
    final r = await _dio.post(ruta, data: formulario);
    return MiProducto.fromJson(r.data as Map<String, dynamic>);
  });

  /// Quita una foto del producto (si era la portada, pasa a serlo la siguiente).
  Future<MiProducto> borrarFoto(int negocioId, int productoId, int imagenId) => _llamar(() async {
    final r = await _dio.delete('/negocios/$negocioId/productos/$productoId/fotos/$imagenId');
    return MiProducto.fromJson(r.data as Map<String, dynamic>);
  });

  /// Esa foto pasa a ser la portada.
  Future<MiProducto> portada(int negocioId, int productoId, int imagenId) => _llamar(() async {
    final r = await _dio.post('/negocios/$negocioId/productos/$productoId/fotos/$imagenId/portada');
    return MiProducto.fromJson(r.data as Map<String, dynamic>);
  });

  Future<MiProducto> disponible(int negocioId, int productoId, bool disponible) => _llamar(() async {
    final r = await _dio.patch(
      '/negocios/$negocioId/productos/$productoId/disponible',
      data: {'disponible': disponible},
    );
    return MiProducto.fromJson(r.data as Map<String, dynamic>);
  });

  /// "Renovar stock": cuántas unidades hay ahora (sin editar lo demás).
  Future<MiProducto> renovarStock(int negocioId, int productoId, int stock) => _llamar(() async {
    final r = await _dio.patch('/negocios/$negocioId/productos/$productoId/stock', data: {'stock': stock});
    return MiProducto.fromJson(r.data as Map<String, dynamic>);
  });

  Future<void> borrarProducto(int negocioId, int productoId) =>
      _llamar(() => _dio.delete('/negocios/$negocioId/productos/$productoId'));

  // ----- Pedidos que llegan -----

  /// grupo: nuevos · en_curso · terminados
  Future<Pagina<Pedido>> pedidos(int negocioId, String grupo, {int pagina = 1}) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/pedidos', queryParameters: {'grupo': grupo, 'page': pagina});
    return Pagina.desdeJson(r.data as Map<String, dynamic>, Pedido.fromJson);
  });

  Future<Pedido> pedido(int negocioId, int pedidoId) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/pedidos/$pedidoId');
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  /// Para "entregado" hace falta el [codigo] (PIN del cliente); para rechazar o cancelar, el [motivo].
  /// Marca (o desmarca) un producto del pedido como alistado. Devuelve el pedido.
  Future<Pedido> marcarAlistado(int negocioId, int pedidoId, int itemId, bool alistado) => _llamar(() async {
    final r = await _dio.patch(
      '/negocios/$negocioId/pedidos/$pedidoId/items/$itemId/alistado',
      data: {'alistado': alistado},
    );
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  /// Documentos que subió el dueño (los del negocio tienen negocio_id).
  Future<List<DocumentoSubido>> documentos() => _llamar(() async {
    final r = await _dio.get('/documentos');
    return (r.data as List).map((d) => DocumentoSubido.fromJson(d as Map<String, dynamic>)).toList();
  });

  Future<Pedido> cambiarEstado(int negocioId, int pedidoId, EstadoPedido estado, {String? motivo, String? codigo}) =>
      _llamar(() async {
        final r = await _dio.put(
          '/negocios/$negocioId/pedidos/$pedidoId/estado',
          data: {'estado': estado.api, 'motivo': ?motivo, 'codigo': ?codigo},
        );
        return Pedido.fromJson(r.data as Map<String, dynamic>);
      });

  // ----- Cobro con QR (los clientes le pagan directo a su cuenta) -----

  /// La imagen de su QR de cobro (PNG, privada).
  Future<Uint8List> qrCobro(int negocioId) => _llamar(() async {
    final r = await _dio.get<List<int>>(
      '/negocios/$negocioId/qr-cobro',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(r.data ?? const []);
  });

  /// Sube (o cambia) el QR de cobro de su banco y a nombre de quién sale.
  Future<Negocio> guardarQr(int negocioId, ArchivoElegido imagen, {required String titular, String? banco}) =>
      _llamar(() async {
        final r = await _dio.post(
          '/negocios/$negocioId/qr-cobro',
          data: FormData.fromMap({
            'imagen': MultipartFile.fromBytes(imagen.bytes, filename: imagen.nombre),
            'titular': titular.trim(),
            'banco': banco?.trim() ?? '',
          }),
        );
        return Negocio.fromJson(r.data as Map<String, dynamic>);
      });

  /// Deja de recibir pagos con QR (la API no deja si hay pedidos esperando el pago).
  Future<Negocio> quitarQr(int negocioId) => _llamar(() async {
    final r = await _dio.delete('/negocios/$negocioId/qr-cobro');
    return Negocio.fromJson(r.data as Map<String, dynamic>);
  });

  /// Revisó el comprobante: [llego] el dinero a su cuenta (acepta el pedido)
  /// o no (con el [motivo] que verá el cliente).
  Future<Pedido> revisarPago(int negocioId, int pedidoId, {required bool llego, String? motivo}) => _llamar(() async {
    final r = await _dio.post('/negocios/$negocioId/pedidos/$pedidoId/pago', data: {'llego': llego, 'motivo': ?motivo});
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  /// Pedido cancelado con el pago enviado: ya le [devuelto] el dinero al
  /// cliente, o el pago nunca le llegó.
  Future<Pedido> devolucion(int negocioId, int pedidoId, {required bool devuelto}) => _llamar(() async {
    final r = await _dio.post('/negocios/$negocioId/pedidos/$pedidoId/devolucion', data: {'devuelto': devuelto});
    return Pedido.fromJson(r.data as Map<String, dynamic>);
  });

  // ----- Compras y gastos -----

  Future<Pagina<Registro>> registros(int negocioId, {String? tipo, int pagina = 1}) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/registros', queryParameters: {'tipo': ?tipo, 'page': pagina});
    return Pagina.desdeJson(r.data as Map<String, dynamic>, Registro.fromJson);
  });

  Future<Registro> registrarCompra(
    int negocioId, {
    required int productoId,
    required int cantidad,
    required double costoUnitario,
    String? proveedor,
    DateTime? fecha,
  }) => _llamar(() async {
    final r = await _dio.post(
      '/negocios/$negocioId/registros',
      data: {
        'tipo': 'compra',
        'producto_id': productoId,
        'cantidad': cantidad,
        'costo_unitario': costoUnitario,
        if (proveedor != null && proveedor.trim().isNotEmpty) 'proveedor': proveedor.trim(),
        if (fecha != null) 'fecha': Formato.fechaApi(fecha),
      },
    );
    return Registro.fromJson(r.data as Map<String, dynamic>);
  });

  Future<Registro> registrarGasto(
    int negocioId, {
    required String descripcion,
    required double monto,
    DateTime? fecha,
  }) => _llamar(() async {
    final r = await _dio.post(
      '/negocios/$negocioId/registros',
      data: {
        'tipo': 'gasto',
        'descripcion': descripcion.trim(),
        'monto': monto,
        if (fecha != null) 'fecha': Formato.fechaApi(fecha),
      },
    );
    return Registro.fromJson(r.data as Map<String, dynamic>);
  });

  Future<void> borrarRegistro(int negocioId, int registroId) =>
      _llamar(() => _dio.delete('/negocios/$negocioId/registros/$registroId'));

  // ----- Ganancias -----

  /// agrupar: dia · semana · mes · anio
  Future<Reporte> reporte(int negocioId, DateTime desde, DateTime hasta, String agrupar) => _llamar(() async {
    final r = await _dio.get(
      '/negocios/$negocioId/reporte',
      queryParameters: {'desde': Formato.fechaApi(desde), 'hasta': Formato.fechaApi(hasta), 'agrupar': agrupar},
    );
    return Reporte.fromJson(r.data as Map<String, dynamic>);
  });

  Future<List<ReporteProducto>> reporteProductos(int negocioId, DateTime desde, DateTime hasta) => _llamar(() async {
    final r = await _dio.get(
      '/negocios/$negocioId/reporte-productos',
      queryParameters: {'desde': Formato.fechaApi(desde), 'hasta': Formato.fechaApi(hasta)},
    );
    return (r.data as List).map((p) => ReporteProducto.fromJson(p as Map<String, dynamic>)).toList();
  });

  // ----- Calificaciones -----

  Future<({Calificaciones resumen, Pagina<Resena> resenas})> resenas(int negocioId, {int pagina = 1}) => _llamar(
    () async {
      final r = await _dio.get('/negocios/$negocioId/resenas', queryParameters: {'page': pagina});
      final json = r.data as Map<String, dynamic>;
      final porEstrellas = (json['por_estrellas'] as Map).map((k, v) => MapEntry(int.parse('$k'), (v as num).toInt()));
      return (
        resumen: Calificaciones(
          rating: (json['rating_promedio'] as num?)?.toDouble(),
          total: (json['total_resenas'] as num?)?.toInt() ?? 0,
          porEstrellas: porEstrellas,
        ),
        resenas: Pagina.desdeJson(json, Resena.fromJson),
      );
    },
  );

  Future<Resena> responder(int negocioId, int resenaId, String respuesta) => _llamar(() async {
    final r = await _dio.put('/negocios/$negocioId/resenas/$resenaId/respuesta', data: {'respuesta': respuesta});
    return Resena.fromJson(r.data as Map<String, dynamic>);
  });

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final miNegocioRepositoryProvider = Provider<MiNegocioRepository>((ref) {
  ref.watch(usuarioSesionProvider); // otra cuenta: los datos de su negocio se vuelven a pedir
  return MiNegocioRepository(ref.watch(dioProvider));
});

/// El negocio con el que trabaja la vista comerciante (por ahora, el primero).
final negocioActualProvider = FutureProvider<Negocio?>((ref) async {
  final negocios = await ref.watch(misNegociosProvider.future);
  return negocios.firstOrNull;
});

final resumenNegocioProvider = FutureProvider.family<ResumenNegocio, int>(
  (ref, negocioId) => ref.watch(miNegocioRepositoryProvider).resumen(negocioId),
);

/// Ventas día por día de los últimos 7 días (gráfico "Esta semana" del resumen).
final semanaNegocioProvider = FutureProvider.family<Reporte, int>((ref, negocioId) {
  final hoy = DateTime.now();
  return ref.watch(miNegocioRepositoryProvider).reporte(negocioId, hoy.subtract(const Duration(days: 6)), hoy, 'dia');
});

/// Imagen del QR de cobro de la tienda. [actualizado] cambia al subir otro: así se vuelve a pedir.
final miQrCobroProvider = FutureProvider.autoDispose.family<Uint8List, ({int negocioId, DateTime? actualizado})>(
  (ref, q) => ref.watch(miNegocioRepositoryProvider).qrCobro(q.negocioId),
);

/// Documentos del dueño del negocio (para "Más · Documentos").
final documentosNegocioProvider = FutureProvider<List<DocumentoSubido>>(
  (ref) => ref.watch(miNegocioRepositoryProvider).documentos(),
);

final misProductosProvider = FutureProvider.family<List<MiProducto>, int>(
  (ref, negocioId) => ref.watch(miNegocioRepositoryProvider).productos(negocioId),
);

/// Pedidos del negocio por grupo (nuevos · en_curso · terminados).
final pedidosNegocioProvider = FutureProvider.family<Pagina<Pedido>, ({int negocioId, String grupo})>(
  (ref, filtro) => ref.watch(miNegocioRepositoryProvider).pedidos(filtro.negocioId, filtro.grupo),
);

final pedidoNegocioProvider = FutureProvider.family<Pedido, ({int negocioId, int pedidoId})>(
  (ref, id) => ref.watch(miNegocioRepositoryProvider).pedido(id.negocioId, id.pedidoId),
);
