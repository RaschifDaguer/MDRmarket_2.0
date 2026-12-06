import '../../../core/formato/formato.dart';

/// Saldo MDR del cliente: dinero dentro de la app que solo sirve para pagar
/// productos en MDR Market (no se retira). Se gana invitando a un amigo, con
/// regalos de MDR Market y con el vuelto de cada pedido recibido.
class SaldoMdr {
  const SaldoMdr({
    required this.saldo,
    required this.codigo,
    this.urlApp = '',
    this.bonoInvitacion = 0,
    this.compraMinimaInvitacion = 0,
    this.cashbackPct = 0,
    this.invitadoPor,
    this.puedePonerCodigo = false,
    this.invitados = 0,
    this.ganadoInvitando = 0,
    this.movimientos = const [],
  });

  final double saldo;

  /// Su código para invitar (ej. EMMA7KQ).
  final String codigo;

  /// Dónde se abre la app (para el mensaje de la invitación).
  final String urlApp;

  /// Bs que ganan los dos cuando el amigo recibe su primer pedido de al
  /// menos [compraMinimaInvitacion] en productos (0 = invitaciones pausadas).
  final double bonoInvitacion;
  final double compraMinimaInvitacion;

  /// % de vuelto de cada pedido recibido (0 = apagado).
  final double cashbackPct;

  /// Nombre de quien lo invitó (null si no puso ningún código).
  final String? invitadoPor;

  /// Puede escribir el código de quien lo invitó (cuenta nueva, sin pedidos recibidos).
  final bool puedePonerCodigo;

  /// Amigos que usaron su código y cuánto ganó por ellos.
  final int invitados;
  final double ganadoInvitando;

  final List<MovimientoSaldo> movimientos;

  bool get invitacionesActivas => bonoInvitacion > 0;

  /// Mensaje para invitar por WhatsApp.
  String get mensajeInvitacion {
    final minimo = compraMinimaInvitacion > 0 ? ' de ${Formato.bs(compraMinimaInvitacion)} o más' : '';
    return 'Te invito a MDR Market, para pedir de las tiendas de Santa Cruz a tu casa. '
        'Crea tu cuenta, entra a «Saldo MDR» y escribe mi código $codigo: cuando recibas tu primer pedido$minimo, '
        'ganamos ${Formato.bs(bonoInvitacion)} cada uno. $urlApp';
  }

  factory SaldoMdr.fromJson(Map<String, dynamic> json) => SaldoMdr(
    saldo: Formato.numero(json['saldo']),
    codigo: (json['codigo_invitacion'] as String?) ?? '',
    urlApp: (json['url_app'] as String?) ?? '',
    bonoInvitacion: Formato.numero(json['bono_invitacion']),
    compraMinimaInvitacion: Formato.numero(json['compra_minima_invitacion']),
    cashbackPct: Formato.numero(json['cashback_pct']),
    invitadoPor: json['invitado_por'] as String?,
    puedePonerCodigo: json['puede_poner_codigo'] == true,
    invitados: (json['invitados'] as num?)?.toInt() ?? 0,
    ganadoInvitando: Formato.numero(json['ganado_invitando']),
    movimientos: [
      for (final m in (json['movimientos'] as List?) ?? const []) MovimientoSaldo.fromJson(m as Map<String, dynamic>),
    ],
  );
}

/// Lo que entró (monto positivo) o salió (negativo) del saldo.
class MovimientoSaldo {
  const MovimientoSaldo({
    required this.id,
    required this.tipo,
    required this.monto,
    required this.descripcion,
    this.saldoDespues = 0,
    this.pedidoId,
    this.fecha,
  });

  final int id;

  /// invitacion, regalo, cashback, pago o devolucion.
  final String tipo;
  final double monto;
  final double saldoDespues;
  final String descripcion;
  final int? pedidoId;
  final DateTime? fecha;

  bool get entra => monto > 0;

  String get titulo => switch (tipo) {
    'invitacion' => 'Invitación',
    'regalo' => 'Regalo de MDR Market',
    'cashback' => 'Vuelto de tu pedido',
    'pago' => 'Pagaste un pedido',
    'devolucion' => 'Te devolvimos tu saldo',
    _ => 'Movimiento',
  };

  factory MovimientoSaldo.fromJson(Map<String, dynamic> json) => MovimientoSaldo(
    id: json['id'] as int,
    tipo: (json['tipo'] as String?) ?? '',
    monto: Formato.numero(json['monto']),
    saldoDespues: Formato.numero(json['saldo_despues']),
    descripcion: (json['descripcion'] as String?) ?? '',
    pedidoId: (json['pedido_id'] as num?)?.toInt(),
    fecha: Formato.fechaDe(json['fecha']),
  );
}

/// Un cupón que sirve para el pedido que está armando y cuánto descuenta
/// (al pedir, la API lo vuelve a calcular con los precios reales).
class CuponValidado {
  const CuponValidado({required this.codigo, required this.texto, required this.descuento, this.descripcion});

  final String codigo;

  /// "10 % de descuento (hasta Bs 15.00)".
  final String texto;
  final String? descripcion;
  final double descuento;

  factory CuponValidado.fromJson(Map<String, dynamic> json) => CuponValidado(
    codigo: (json['codigo'] as String?) ?? '',
    texto: (json['texto'] as String?) ?? '',
    descripcion: json['descripcion'] as String?,
    descuento: Formato.numero(json['descuento']),
  );
}
