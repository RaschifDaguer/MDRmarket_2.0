/// Algo que le falta al usuario para usar un rol (repartidor o comerciante),
/// según `GET /api/me/faltantes/{rol}`.
class Faltante {
  const Faltante({
    required this.codigo,
    required this.texto,
    this.documento,
    this.negocioId,
    this.vehiculoId,
    this.ayuda,
    this.pideVencimiento = false,
    this.vencido = false,
  });

  /// Código interno, ej. "documento.ci_reverso" o "negocio.foto:12".
  final String codigo;

  /// Texto listo para mostrar, ej. "Foto: Carnet de identidad (reverso)".
  final String texto;

  /// Si falta un documento: su tipo (ci_anverso, licencia_conducir, ruat…).
  final String? documento;
  final int? negocioId;
  final int? vehiculoId;

  /// Qué es el documento y dónde se saca (ej. "Permiso especial de la Alcaldía…").
  final String? ayuda;

  /// Este documento tiene fecha de vencimiento: al subirlo hay que decir hasta cuándo vale.
  final bool pideVencimiento;

  /// Estaba aprobado pero venció: hay que subir el nuevo.
  final bool vencido;

  /// Es la fecha de nacimiento del usuario (se completa con un calendario).
  bool get esFechaNacimiento => codigo == 'fecha_nacimiento';

  bool get esDocumento => documento != null;

  factory Faltante.fromJson(Map<String, dynamic> json) => Faltante(
    codigo: json['codigo'] as String,
    texto: json['texto'] as String,
    documento: json['documento'] as String?,
    negocioId: json['negocio_id'] as int?,
    vehiculoId: json['vehiculo_id'] as int?,
    ayuda: json['ayuda'] as String?,
    pideVencimiento: json['pide_vencimiento'] == true,
    vencido: json['vencido'] == true,
  );
}
