import '../../../core/formato/formato.dart';

/// "Tu link" de la tienda: la dirección propia para compartir (ej.
/// https://…/t/pollos-marta), su afiche con QR y lo que trajo este mes.
///
/// Los pedidos de los clientes que entran por ese link (o escaneando el
/// afiche) pagan [comisionLinkPct] en vez de [comisionPct] durante [dias]
/// días desde la última vez que entraron.
class MiLink {
  const MiLink({
    required this.slug,
    required this.url,
    required this.urlAfiche,
    required this.disponible,
    required this.comisionPct,
    required this.comisionLinkPct,
    required this.dias,
    this.pedidosMes = 0,
    this.ventasMes = 0,
    this.ahorroMes = 0,
  });

  /// Cómo termina el link (ej. "pollos-marta").
  final String slug;
  final String url;

  /// Página del afiche para imprimir (con el QR del link).
  final String urlAfiche;

  /// El link abre la tienda: solo con la tienda aprobada y visible en el catálogo.
  final bool disponible;

  /// Comisión normal de MDR Market y la de los pedidos que llegan por el link (%).
  final double comisionPct;
  final double comisionLinkPct;

  /// Días que cuenta un cliente como "llegó por tu link".
  final int dias;

  /// Este mes, pedidos entregados de clientes que llegaron por el link.
  final int pedidosMes;
  final double ventasMes;

  /// Lo que la tienda no pagó de comisión gracias al link (este mes).
  final double ahorroMes;

  /// El link sin la parte que se puede cambiar (ej. "https://…/t/").
  String get base => url.endsWith(slug) ? url.substring(0, url.length - slug.length) : '$url/';

  /// El link sin "https://", para mostrarlo corto.
  String get urlCorta => url.replaceFirst(RegExp(r'^https?://'), '');

  /// "0", "2,5"…
  static String pct(double valor) {
    final texto = valor.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
    return texto.replaceAll('.', ',');
  }

  factory MiLink.fromJson(Map<String, dynamic> json) {
    final mes = (json['este_mes'] as Map?) ?? const {};
    return MiLink(
      slug: (json['slug'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      urlAfiche: (json['url_afiche'] as String?) ?? '',
      disponible: json['disponible'] == true,
      comisionPct: Formato.numero(json['comision_pct']),
      comisionLinkPct: Formato.numero(json['comision_link_pct']),
      dias: (json['dias'] as num?)?.toInt() ?? 30,
      pedidosMes: (mes['pedidos'] as num?)?.toInt() ?? 0,
      ventasMes: Formato.numero(mes['ventas']),
      ahorroMes: Formato.numero(mes['ahorro']),
    );
  }
}
