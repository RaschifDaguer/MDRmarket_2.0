import '../../../core/formato/formato.dart';

/// Un aviso para el usuario.
class Notificacion {
  const Notificacion({
    required this.id,
    required this.tipo,
    required this.titulo,
    this.cuerpo,
    this.pedidoId,
    this.ruta,
    this.leida = false,
    this.fecha,
  });

  final int id;

  /// pedido_nuevo, pedido_en_camino, pedido_entregado, reporte_resuelto…
  final String tipo;
  final String titulo;
  final String? cuerpo;
  final int? pedidoId;

  /// Pantalla que abre: el pedido del cliente, el de la tienda o el del repartidor.
  final String? ruta;
  final bool leida;
  final DateTime? fecha;

  Notificacion leidaYa() => Notificacion(
    id: id,
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    pedidoId: pedidoId,
    ruta: ruta,
    leida: true,
    fecha: fecha,
  );

  factory Notificacion.fromJson(Map<String, dynamic> json) => Notificacion(
    id: json['id'] as int,
    tipo: (json['tipo'] as String?) ?? '',
    titulo: json['titulo'] as String,
    cuerpo: json['cuerpo'] as String?,
    pedidoId: (json['pedido_id'] as num?)?.toInt(),
    ruta: json['ruta'] as String?,
    leida: json['leida'] == true,
    fecha: Formato.fechaDe(json['created_at']),
  );
}
