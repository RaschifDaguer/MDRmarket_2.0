import 'package:flutter/material.dart';

import '../../../core/formato/formato.dart';
import '../../../core/maps/coordenada.dart';

/// Estados de un pedido, con cómo se muestran y cómo se llama el botón que
/// lleva a ese estado (para el comerciante).
enum EstadoPedido {
  pendiente('Esperando al negocio', 'Pendiente', Icons.hourglass_top),
  confirmado('Aceptado', 'Aceptar', Icons.thumb_up_alt_outlined),
  // Una caja guardándose (no solo comida: hay farmacias, tecnología, etc.).
  preparando('Alistando', 'Empezar a alistar', Icons.archive_outlined),
  listo('Listo', 'Marcar como listo', Icons.inventory_2_outlined),
  enCamino('En camino', 'Salió a entregar', Icons.delivery_dining_outlined),
  entregado('Entregado', 'Entregar (pedir PIN)', Icons.check_circle_outline),
  cancelado('Cancelado', 'Cancelar', Icons.cancel_outlined),
  rechazado('Rechazado', 'Rechazar', Icons.block);

  const EstadoPedido(this.texto, this.accion, this.icono);

  final String texto;

  /// Texto del botón que lleva a este estado.
  final String accion;
  final IconData icono;

  /// Como lo manda la API ("en_camino").
  String get api => this == enCamino ? 'en_camino' : name;

  bool get terminado => this == entregado || this == cancelado || this == rechazado;
  bool get fallido => this == cancelado || this == rechazado;

  /// Pasos del camino normal, para la línea de avance.
  static const camino = [pendiente, confirmado, preparando, listo, enCamino, entregado];

  static EstadoPedido desde(String? valor) =>
      EstadoPedido.values.firstWhere((e) => e.api == valor, orElse: () => pendiente);
}

class ItemPedido {
  const ItemPedido({
    required this.productoId,
    required this.nombre,
    required this.precioUnitario,
    required this.cantidad,
    required this.subtotal,
    this.imagenUrl,
    this.notas,
    this.precioOriginal,
    this.id = 0,
    this.alistado = false,
  });

  /// Id de la línea del pedido (para marcarla como alistada).
  final int id;
  final int productoId;
  final String nombre;
  final double precioUnitario;
  final int cantidad;
  final double subtotal;
  final String? imagenUrl;
  final String? notas;

  /// Precio sin oferta al momento de la compra (para mostrar cuánto ahorró).
  final double? precioOriginal;

  /// La tienda ya lo puso en la bolsa ("Alista los productos").
  final bool alistado;

  factory ItemPedido.fromJson(Map<String, dynamic> json) => ItemPedido(
    id: (json['id'] as num?)?.toInt() ?? 0,
    alistado: json['alistado'] == true,
    productoId: (json['producto_id'] as num).toInt(),
    nombre: json['nombre'] as String,
    precioUnitario: Formato.numero(json['precio_unitario']),
    cantidad: (json['cantidad'] as num).toInt(),
    subtotal: Formato.numero(json['subtotal']),
    imagenUrl: json['imagen_url'] as String?,
    notas: json['notas'] as String?,
    precioOriginal: json['precio_original'] == null ? null : Formato.numero(json['precio_original']),
  );
}

/// Lo que el comprador ya calificó de un pedido entregado.
class MiResena {
  const MiResena({required this.estrellas, this.comentario, this.productoId, this.etiquetas = const []});

  final int estrellas;
  final String? comentario;
  final int? productoId;

  /// Solo en la del repartidor: "Puntual", "Amable", "Cuidó el paquete".
  final List<String> etiquetas;

  factory MiResena.fromJson(Map<String, dynamic> json) => MiResena(
    estrellas: (json['estrellas'] as num).toInt(),
    comentario: json['comentario'] as String?,
    productoId: (json['producto_id'] as num?)?.toInt(),
    etiquetas: ((json['etiquetas'] as List?) ?? const []).cast<String>(),
  );
}

/// Pago con QR de un pedido: el cliente le paga a la tienda con el QR de su
/// banco y envía el comprobante; la tienda confirma que le llegó.
class PagoQr {
  const PagoQr({
    this.titular,
    this.banco,
    this.tieneComprobante = false,
    this.comprobanteSubido,
    this.numeroOperacion,
    this.motivoRechazo,
    this.confirmado,
    this.enviados = 0,
    this.maximo = 3,
    this.pagarAntes,
    this.devuelto,
  });

  /// A nombre de quién sale el QR de la tienda (el cliente lo compara con su banco).
  final String? titular;
  final String? banco;

  /// El cliente ya envió la foto del comprobante (se pide aparte, es privada).
  final bool tieneComprobante;
  final DateTime? comprobanteSubido;

  /// Número de operación del banco, si el cliente lo escribió.
  final String? numeroOperacion;

  /// Por qué la tienda no confirmó el último comprobante (null si no lo rechazó).
  final String? motivoRechazo;

  /// Cuándo la tienda confirmó que el pago le llegó.
  final DateTime? confirmado;

  /// Comprobantes enviados y cuántos se pueden enviar como mucho.
  final int enviados;
  final int maximo;

  /// Hasta cuándo tiene el cliente para pagar y enviar el comprobante.
  final DateTime? pagarAntes;

  /// Cuándo la tienda marcó la devolución (devuelto o "no llegó").
  final DateTime? devuelto;

  /// Ya usó todos los intentos: tiene que hablar con la tienda o cancelar.
  bool get sinIntentos => enviados >= maximo;

  int get intentosQuedan => (maximo - enviados).clamp(0, maximo);

  factory PagoQr.fromJson(Map<String, dynamic> json) => PagoQr(
    titular: json['titular'] as String?,
    banco: json['banco'] as String?,
    tieneComprobante: json['tiene_comprobante'] == true,
    comprobanteSubido: Formato.fechaDe(json['comprobante_subido_en']),
    numeroOperacion: json['numero_operacion'] as String?,
    motivoRechazo: json['motivo_rechazo'] as String?,
    confirmado: Formato.fechaDe(json['confirmado_en']),
    enviados: (json['comprobantes_enviados'] as num?)?.toInt() ?? 0,
    maximo: (json['maximo_comprobantes'] as num?)?.toInt() ?? 3,
    pagarAntes: Formato.fechaDe(json['pagar_antes']),
    devuelto: Formato.fechaDe(json['devuelto_en']),
  );
}

class Pedido {
  const Pedido({
    required this.id,
    required this.estado,
    required this.negocioId,
    required this.negocioNombre,
    required this.direccionEntrega,
    required this.subtotal,
    required this.costoEnvio,
    required this.tarifaServicio,
    required this.total,
    required this.metodoPago,
    this.pagaCon,
    this.cambio,
    this.ahorro = 0,
    this.soloMayores = false,
    this.repartidorId,
    this.resenaRepartidor,
    this.negocioLogo,
    this.negocioTelefono,
    this.clienteNombre,
    this.clienteTelefono,
    this.referenciaEntrega,
    this.latitudEntrega,
    this.longitudEntrega,
    this.notas,
    this.estadoPago = 'pendiente',
    this.pagoQr,
    this.codigoEntrega,
    this.distanciaKm,
    this.motivoCancelacion,
    this.totalItems,
    this.items = const [],
    this.historial = const [],
    this.acciones = const [],
    this.resenaNegocio,
    this.resenasProductos = const [],
    this.creado,
    this.entregado,
    this.repartidorNombre,
    this.repartidorTelefono,
    this.repartidorVehiculo,
    this.repartidorPlaca,
    this.tamano,
    this.aceptarAntes,
    this.repartidoresCerca,
    this.confirmado,
    this.negocioUbicacion,
    this.negocioDireccion,
    this.chatSinLeer = 0,
    this.chatMensajes = 0,
    this.chatAbierto = false,
    this.origen = 'app',
    this.comision,
    this.cupon,
    this.descuentoCupon = 0,
    this.saldoUsado = 0,
    this.pagadoPorMdr,
  });

  final int id;
  final EstadoPedido estado;
  final int negocioId;
  final String negocioNombre;
  final String? negocioLogo;
  final String? negocioTelefono;

  /// Solo lo ve el negocio.
  final String? clienteNombre;
  final String? clienteTelefono;

  final String direccionEntrega;
  final String? referenciaEntrega;
  final double? latitudEntrega;
  final double? longitudEntrega;
  final String? notas;
  final double subtotal;
  final double costoEnvio;
  final double tarifaServicio;
  final double total;
  final String metodoPago;

  /// Efectivo: con cuánto paga el cliente y cuánto cambio le dan (null si no lo dijo).
  final double? pagaCon;
  final double? cambio;

  /// Lo que se ahorró con las ofertas (precio sin oferta − precio cobrado).
  final double ahorro;

  /// Lleva bebidas alcohólicas: el repartidor pide el carnet al entregar.
  final bool soloMayores;

  /// El repartidor que lo entregó (para calificarlo) y lo que ya le puso.
  final int? repartidorId;
  final MiResena? resenaRepartidor;

  /// pendiente, en_revision (envió el comprobante), pagado, por_devolver (se
  /// canceló ya pagado), reembolsado (la tienda lo devolvió) o fallido (la
  /// tienda dice que el pago no le llegó).
  final String estadoPago;

  /// Datos del pago con QR. Lo reciben el cliente y la tienda (no el repartidor).
  final PagoQr? pagoQr;

  /// PIN de 4 números. Solo lo ve el comprador.
  final String? codigoEntrega;
  final double? distanciaKm;
  final String? motivoCancelacion;
  final int? totalItems;
  final List<ItemPedido> items;

  /// Cambios de estado con su fecha.
  final List<({EstadoPedido estado, DateTime? fecha, String? motivo})> historial;

  /// Estados a los que puede pasarlo quien lo está viendo.
  final List<EstadoPedido> acciones;
  final MiResena? resenaNegocio;
  final List<MiResena> resenasProductos;
  final DateTime? creado;
  final DateTime? entregado;

  /// Quién lo lleva (null si nadie lo aceptó o lo entrega el propio negocio).
  final String? repartidorNombre;
  final String? repartidorTelefono;

  /// Ej. "Moto" y "1234-ABC".
  final String? repartidorVehiculo;
  final String? repartidorPlaca;

  /// Tamaño de vehículo que necesita: Liviano, Mediano o Grande.
  final String? tamano;

  /// Pedido nuevo: hasta cuándo puede aceptarlo la tienda (después se
  /// rechaza solo). Null si el plazo todavía no corre (QR sin pagar).
  final DateTime? aceptarAntes;

  /// Listo y sin repartidor: cuántos repartidores en línea hay cerca de la tienda.
  final int? repartidoresCerca;

  /// Cuándo lo aceptó la tienda.
  final DateTime? confirmado;

  /// Dónde está la tienda (para el mapa del repartidor).
  final Coordenada? negocioUbicacion;
  final String? negocioDireccion;

  /// Chat del pedido: mensajes de los demás que todavía no leí, cuántos hay
  /// (solo en el detalle) y si todavía se puede escribir (pedido en curso).
  final int chatSinLeer;
  final int chatMensajes;
  final bool chatAbierto;

  /// Por dónde llegó el cliente: 'app' o 'link_tienda' (entró por el link
  /// propio de la tienda: paga la comisión del link, normalmente 0 %).
  final String origen;

  /// Comisión de MDR Market en este pedido (solo la ve la tienda).
  final double? comision;

  /// Cupón usado (código) y cuánto descontó; saldo MDR que usó el cliente.
  /// Los dos los paga MDR Market, solo sobre los productos.
  final String? cupon;
  final double descuentoCupon;
  final double saldoUsado;

  /// Solo la tienda: el descuento del cliente que le paga MDR Market (se
  /// resta de su comisión).
  final double? pagadoPorMdr;

  bool get porLinkDeTienda => origen == 'link_tienda';

  /// Se muestra el botón del chat: para escribir, o para leer lo que se habló.
  bool get conChat => chatAbierto || chatMensajes > 0;

  /// Dónde se entrega (null si la dirección no tiene ubicación).
  Coordenada? get destino =>
      latitudEntrega == null || longitudEntrega == null ? null : Coordenada(latitudEntrega!, longitudEntrega!);

  /// Cuántos productos (líneas) ya están alistados.
  int get alistados => items.where((i) => i.alistado).length;

  /// Todos los productos alistados: ya se puede marcar como listo.
  bool get todoAlistado => items.isNotEmpty && items.every((i) => i.alistado);

  bool get tieneRepartidor => repartidorNombre != null;

  /// "Moto · 1234-ABC" (solo lo que tenga).
  String get vehiculoTexto => [?repartidorVehiculo, ?repartidorPlaca].join(' · ');

  int get unidades => totalItems ?? items.fold(0, (t, i) => t + i.cantidad);

  /// Hoy solo se paga en efectivo o con QR; transferencia y tarjeta quedan
  /// para mostrar pedidos antiguos.
  String get metodoPagoTexto => switch (metodoPago) {
    'qr' => 'Pago con QR',
    'transferencia' => 'Transferencia',
    'tarjeta' => 'Tarjeta',
    _ => 'Efectivo al recibir',
  };

  /// Pedido con QR todavía sin pago confirmado (y sigue activo): la tienda lo
  /// acepta recién cuando confirma el pago.
  bool get esperandoPagoQr =>
      metodoPago == 'qr' && (estadoPago == 'pendiente' || estadoPago == 'en_revision') && !estado.fallido;

  /// Falta que el cliente pague y envíe el comprobante.
  bool get faltaPagarQr => esperandoPagoQr && estadoPago == 'pendiente';

  /// El cliente envió el comprobante: la tienda tiene que revisarlo.
  bool get pagoEnRevision => esperandoPagoQr && estadoPago == 'en_revision';

  /// Se canceló con el pago enviado: la tienda tiene que devolverlo.
  bool get pagoPorDevolver => estadoPago == 'por_devolver';

  /// Cómo va el pago, para mostrarlo junto al método (null si no hay nada que decir).
  String? get estadoPagoTexto => switch (estadoPago) {
    'pagado' => 'Pagado',
    'por_devolver' => 'Pago por devolver',
    'reembolsado' => 'Devuelto',
    'fallido' => 'La tienda dice que el pago no llegó',
    'en_revision' when esperandoPagoQr => 'Comprobante en revisión',
    _ => esperandoPagoQr ? 'Esperando el pago' : null,
  };

  /// Cuándo pasó a [e] (null si todavía no).
  DateTime? fechaDe(EstadoPedido e) => historial.where((h) => h.estado == e).firstOrNull?.fecha;

  MiResena? resenaDe(int productoId) => resenasProductos.where((r) => r.productoId == productoId).firstOrNull;

  factory Pedido.fromJson(Map<String, dynamic> json) {
    final negocio = (json['negocio'] as Map?) ?? const {};
    final cliente = json['cliente'] as Map?;
    final repartidor = json['repartidor'] as Map?;
    final resenas = json['mis_resenas'] as Map?;
    return Pedido(
      id: json['id'] as int,
      estado: EstadoPedido.desde(json['estado'] as String?),
      negocioId: (negocio['id'] as num?)?.toInt() ?? 0,
      negocioNombre: (negocio['nombre'] as String?) ?? '',
      negocioLogo: negocio['logo_url'] as String?,
      negocioTelefono: negocio['telefono'] as String?,
      clienteNombre: cliente?['nombre'] as String?,
      clienteTelefono: cliente?['telefono'] as String?,
      direccionEntrega: (json['direccion_entrega'] as String?) ?? '',
      referenciaEntrega: json['referencia_entrega'] as String?,
      latitudEntrega: (json['latitud_entrega'] as num?)?.toDouble(),
      longitudEntrega: (json['longitud_entrega'] as num?)?.toDouble(),
      notas: json['notas'] as String?,
      subtotal: Formato.numero(json['subtotal']),
      costoEnvio: Formato.numero(json['costo_envio']),
      tarifaServicio: Formato.numero(json['tarifa_servicio']),
      total: Formato.numero(json['total']),
      metodoPago: (json['metodo_pago'] as String?) ?? 'efectivo',
      pagaCon: json['paga_con'] == null ? null : Formato.numero(json['paga_con']),
      soloMayores: json['solo_mayores'] == true,
      cambio: json['cambio'] == null ? null : Formato.numero(json['cambio']),
      ahorro: Formato.numero(json['ahorro']),
      origen: (json['origen'] as String?) ?? 'app',
      comision: json['comision'] == null ? null : Formato.numero(json['comision']),
      cupon: json['cupon'] as String?,
      descuentoCupon: Formato.numero(json['descuento_cupon']),
      saldoUsado: Formato.numero(json['saldo_usado']),
      pagadoPorMdr: json['pagado_por_mdr'] == null ? null : Formato.numero(json['pagado_por_mdr']),
      repartidorId: (resenas?['repartidor_id'] as num?)?.toInt(),
      resenaRepartidor: resenas?['repartidor'] is Map
          ? MiResena.fromJson(resenas!['repartidor'] as Map<String, dynamic>)
          : null,
      estadoPago: (json['estado_pago'] as String?) ?? 'pendiente',
      pagoQr: json['pago_qr'] is Map ? PagoQr.fromJson(json['pago_qr'] as Map<String, dynamic>) : null,
      codigoEntrega: json['codigo_entrega'] as String?,
      distanciaKm: (json['distancia_km'] as num?)?.toDouble(),
      motivoCancelacion: json['motivo_cancelacion'] as String?,
      totalItems: (json['total_items'] as num?)?.toInt(),
      items: ((json['items'] as List?) ?? const []).map((i) => ItemPedido.fromJson(i as Map<String, dynamic>)).toList(),
      historial: [
        for (final h in (json['historial'] as List?) ?? const [])
          (
            estado: EstadoPedido.desde((h as Map)['estado'] as String?),
            fecha: Formato.fechaDe(h['fecha']),
            motivo: h['motivo'] as String?,
          ),
      ],
      acciones: ((json['acciones'] as List?) ?? const []).map((a) => EstadoPedido.desde(a as String)).toList(),
      resenaNegocio: resenas?['negocio'] is Map ? MiResena.fromJson(resenas!['negocio'] as Map<String, dynamic>) : null,
      resenasProductos: ((resenas?['productos'] as List?) ?? const [])
          .map((r) => MiResena.fromJson(r as Map<String, dynamic>))
          .toList(),
      creado: Formato.fechaDe(json['created_at']),
      entregado: Formato.fechaDe(json['entregado_en']),
      repartidorNombre: repartidor?['nombre'] as String?,
      repartidorTelefono: repartidor?['telefono'] as String?,
      repartidorVehiculo: repartidor?['vehiculo'] as String?,
      repartidorPlaca: repartidor?['placa'] as String?,
      tamano: json['tamano'] as String?,
      aceptarAntes: Formato.fechaDe(json['aceptar_antes']),
      repartidoresCerca: (json['repartidores_cerca'] as num?)?.toInt(),
      confirmado: Formato.fechaDe(json['confirmado_en']),
      negocioDireccion: negocio['direccion'] as String?,
      negocioUbicacion: negocio['latitud'] == null || negocio['longitud'] == null
          ? null
          : Coordenada(Formato.numero(negocio['latitud']), Formato.numero(negocio['longitud'])),
      chatSinLeer: (json['chat_sin_leer'] as num?)?.toInt() ?? 0,
      chatMensajes: (json['chat_mensajes'] as num?)?.toInt() ?? 0,
      chatAbierto: json['chat_abierto'] == true,
    );
  }
}
