import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'suscripcion_push.dart';

// Notificaciones push en el navegador (Web Push). El service worker que las
// muestra es web/push-sw.js, con alcance push/ (ver ese archivo): así no
// choca con el de Flutter.
const _script = 'push-sw.js';
const _alcance = 'push/';

/// El navegador sabe recibir notificaciones push.
bool soportado() {
  final navegador = web.window.navigator as JSObject;
  final ventana = web.window as JSObject;
  return navegador.has('serviceWorker') && ventana.has('PushManager') && ventana.has('Notification');
}

/// iPhone o iPad con la app abierta en Safari: ahí Apple solo deja recibir
/// notificaciones si la app se agrega a la pantalla de inicio.
bool esIphoneSinInstalar() {
  final agente = web.window.navigator.userAgent;
  final esIos =
      RegExp(r'iPhone|iPad|iPod').hasMatch(agente) ||
      // El iPad se presenta como Mac, pero tiene pantalla táctil.
      (agente.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);
  if (!esIos) return false;
  final instalada =
      web.window.matchMedia('(display-mode: standalone)').matches ||
      ((web.window.navigator as JSObject).getProperty<JSAny?>('standalone'.toJS)?.dartify() == true);
  return !instalada;
}

/// 'granted' (aceptó), 'denied' (bloqueó) o 'default' (todavía no respondió).
String permiso() => soportado() ? web.Notification.permission : 'denied';

/// Pide el permiso. Hay que llamarlo apenas se toca el botón: Safari no deja
/// pedirlo si antes se espera otra cosa (ej. una respuesta del servidor).
Future<String> pedirPermiso() async => (await web.Notification.requestPermission().toDart).toDart;

/// La suscripción de este navegador, si tiene una hecha con [clavePublica].
/// Si se hizo con otra clave (el servidor cambió las suyas), se anula: ya no sirve.
Future<SuscripcionPush?> suscripcionActual(String clavePublica) async {
  if (!soportado()) return null;
  final registro = await web.window.navigator.serviceWorker.getRegistration(_alcance).toDart;
  if (registro == null) return null;
  final suscripcion = await registro.pushManager.getSubscription().toDart;
  if (suscripcion == null) return null;

  final suya = suscripcion.options.applicationServerKey?.toDart.asUint8List();
  if (suya != null && !_iguales(suya, _desdeBase64Url(clavePublica))) {
    await suscripcion.unsubscribe().toDart;
    return null;
  }
  return _datos(suscripcion);
}

/// Registra el service worker y suscribe este navegador. El permiso ya tiene
/// que estar dado (ver [pedirPermiso]).
Future<SuscripcionPush> suscribir(String clavePublica) async {
  final registro = await _registrar();
  final suscripcion = await registro.pushManager
      .subscribe(
        web.PushSubscriptionOptionsInit(
          userVisibleOnly: true,
          applicationServerKey: _desdeBase64Url(clavePublica).toJS,
        ),
      )
      .toDart;
  return _datos(suscripcion);
}

/// Dirección (endpoint) de la suscripción de este navegador, sea cual sea su clave.
Future<String?> endpointActual() async {
  if (!soportado()) return null;
  final registro = await web.window.navigator.serviceWorker.getRegistration(_alcance).toDart;
  return (await registro?.pushManager.getSubscription().toDart)?.endpoint;
}

/// Anula la suscripción de este navegador (si tenía una).
Future<void> desuscribir() async {
  if (!soportado()) return;
  final registro = await web.window.navigator.serviceWorker.getRegistration(_alcance).toDart;
  final suscripcion = await registro?.pushManager.getSubscription().toDart;
  await suscripcion?.unsubscribe().toDart;
}

/// Para que la persona reconozca el aparato, ej. "Chrome en Android".
String nombreNavegador() {
  final a = web.window.navigator.userAgent;
  final programa = switch (a) {
    _ when a.contains('Edg/') => 'Edge',
    _ when a.contains('OPR/') => 'Opera',
    _ when a.contains('SamsungBrowser') => 'Samsung Internet',
    _ when a.contains('Firefox/') => 'Firefox',
    _ when a.contains('Chrome/') || a.contains('CriOS') => 'Chrome',
    _ when a.contains('Safari/') => 'Safari',
    _ => 'Navegador',
  };
  final sistema = switch (a) {
    _ when a.contains('Android') => 'Android',
    _ when RegExp(r'iPhone|iPod').hasMatch(a) => 'iPhone',
    _ when a.contains('iPad') => 'iPad',
    _ when a.contains('Windows') => 'Windows',
    _ when a.contains('Macintosh') => web.window.navigator.maxTouchPoints > 1 ? 'iPad' : 'Mac',
    _ when a.contains('Linux') => 'Linux',
    _ => null,
  };
  return sistema == null ? programa : '$programa en $sistema';
}

/// Pantalla que pidió abrir la notificación al tocarla con la app cerrada
/// (el service worker abre `/app/?ir=/notificaciones`).
String? rutaInicial() => Uri.base.queryParameters['ir'];

/// Avisa a [alTocar] cuando se toca una notificación con la app ya abierta.
void escucharToques(void Function(String ruta) alTocar) {
  if (!soportado()) return;
  final contenedor = web.window.navigator.serviceWorker;
  contenedor.addEventListener(
    'message',
    ((web.MessageEvent evento) {
      final datos = evento.data?.dartify();
      if (datos is Map && datos['tipo'] == 'mdr-abrir' && datos['ruta'] is String) {
        alTocar(datos['ruta'] as String);
      }
    }).toJS,
  );
  contenedor.startMessages();
}

/// Registra el service worker y espera a que quede activo (sin eso el
/// navegador no deja suscribirse).
Future<web.ServiceWorkerRegistration> _registrar() async {
  final registro = await web.window.navigator.serviceWorker
      .register(_script.toJS, web.RegistrationOptions(scope: _alcance))
      .toDart;
  if (registro.active != null) return registro;

  final trabajador = registro.installing ?? registro.waiting;
  if (trabajador != null) {
    final listo = Completer<void>();
    trabajador.addEventListener(
      'statechange',
      ((web.Event _) {
        if (trabajador.state == 'activated' && !listo.isCompleted) listo.complete();
      }).toJS,
    );
    if (trabajador.state == 'activated') return registro;
    await listo.future.timeout(const Duration(seconds: 15));
  }
  return registro;
}

SuscripcionPush _datos(web.PushSubscription s) =>
    SuscripcionPush(endpoint: s.endpoint, p256dh: _aBase64Url(s.getKey('p256dh')), auth: _aBase64Url(s.getKey('auth')));

String _aBase64Url(JSArrayBuffer? bytes) =>
    bytes == null ? '' : base64Url.encode(bytes.toDart.asUint8List()).replaceAll('=', '');

Uint8List _desdeBase64Url(String texto) => base64Url.decode(base64Url.normalize(texto.trim()));

bool _iguales(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
