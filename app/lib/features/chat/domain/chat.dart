import '../../../core/formato/formato.dart';

/// Un mensaje del chat del pedido.
class MensajeChat {
  const MensajeChat({
    required this.id,
    required this.rol,
    required this.autor,
    required this.texto,
    required this.mio,
    this.fecha,
  });

  final int id;

  /// Quién lo escribió: 'cliente', 'comerciante' (la tienda) o 'repartidor'.
  final String rol;

  /// Ej. "Ana P.", "Pollos Marta" o "Repartidor anterior".
  final String autor;
  final String texto;

  /// Lo escribí yo (va a la derecha).
  final bool mio;
  final DateTime? fecha;

  factory MensajeChat.fromJson(Map<String, dynamic> json) => MensajeChat(
    id: (json['id'] as num).toInt(),
    rol: (json['rol'] as String?) ?? '',
    autor: (json['autor'] as String?) ?? '',
    texto: (json['texto'] as String?) ?? '',
    mio: json['mio'] == true,
    fecha: Formato.fechaDe(json['fecha']),
  );
}

/// El chat de un pedido: quiénes participan, si todavía se puede escribir y
/// los mensajes (los últimos, o solo los nuevos si se pidió "después de").
class Chat {
  const Chat({
    required this.pedidoId,
    required this.miRol,
    required this.abierto,
    required this.mensajes,
    this.participantes = const {},
    this.vistoHasta = 0,
  });

  final int pedidoId;
  final String miRol;

  /// Pedido en curso: se puede escribir. Terminado: solo para leer.
  final bool abierto;

  /// rol → nombre ("cliente" → "Ana P."). El repartidor falta si nadie lo lleva.
  final Map<String, String> participantes;

  /// Mis mensajes con id hasta este ya los leyó alguien más ("Visto").
  final int vistoHasta;
  final List<MensajeChat> mensajes;

  /// Con quién hablo, ej. "Pollos Marta · Diego R." (sin mí).
  String get conQuien => [
    for (final rol in const ['cliente', 'comerciante', 'repartidor'])
      if (rol != miRol && (participantes[rol] ?? '').isNotEmpty) participantes[rol]!,
  ].join(' · ');

  factory Chat.fromJson(Map<String, dynamic> json) => Chat(
    pedidoId: (json['pedido_id'] as num).toInt(),
    miRol: (json['mi_rol'] as String?) ?? '',
    abierto: json['abierto'] == true,
    vistoHasta: (json['visto_hasta'] as num?)?.toInt() ?? 0,
    participantes: {
      for (final MapEntry(:key, :value) in ((json['participantes'] as Map?) ?? const {}).entries)
        if (value is String && value.isNotEmpty) key as String: value,
    },
    mensajes: ((json['mensajes'] as List?) ?? const [])
        .map((m) => MensajeChat.fromJson(m as Map<String, dynamic>))
        .toList(),
  );
}
