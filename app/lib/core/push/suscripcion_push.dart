/// Lo que da el navegador al activar las notificaciones: a dónde mandarlas
/// (endpoint) y las dos claves con las que el servidor las cifra.
class SuscripcionPush {
  const SuscripcionPush({required this.endpoint, required this.p256dh, required this.auth});

  final String endpoint;
  final String p256dh;
  final String auth;
}
