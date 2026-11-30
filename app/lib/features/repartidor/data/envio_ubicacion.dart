import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/maps/coordenada.dart';
import '../../../core/network/api_exception.dart';
import 'repartidor_repository.dart';

/// Una lectura del GPS: el punto, o por qué no hay.
class LecturaGps {
  const LecturaGps(
    this.punto, {
    this.precisionM,
    this.aproximada = false,
    this.sinPermiso = false,
    this.gpsApagado = false,
  });

  final Coordenada? punto;

  /// Margen de error de la lectura, en metros (null si no se sabe).
  final double? precisionM;

  /// El permiso es solo de ubicación "aproximada" (Android 12 o más nuevo deja
  /// elegirla al dar el permiso): el punto sale corrido cientos de metros.
  final bool aproximada;

  /// No dio permiso de ubicación (o lo negó para siempre).
  final bool sinPermiso;

  /// La ubicación (GPS) del teléfono está apagada.
  final bool gpsApagado;

  bool get falla => sinPermiso || gpsApagado;
}

/// Cómo se lee el GPS mientras reparte. En Android, con un servicio en primer
/// plano (la notificación "Llevando un pedido"): así sigue leyendo con la
/// pantalla apagada o la app en segundo plano, que es lo normal mientras maneja.
/// Sin eso, Android deja de dar la ubicación a los pocos segundos.
LocationSettings ajustesGpsReparto() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 3,
      intervalDuration: const Duration(seconds: 2),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Llevando un pedido',
        notificationText: 'MDR Market comparte tu ubicación con el cliente hasta que lo entregues.',
        notificationChannelName: 'Ubicación durante el reparto',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
  }
  return const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 3);
}

/// Sigue el GPS (una lectura cada vez que se mueve unos metros). Revisa antes
/// que esté encendido y con permiso, y avisa si se apaga en el camino.
Stream<LecturaGps> seguirGps() async* {
  if (!await Geolocator.isLocationServiceEnabled()) {
    yield const LecturaGps(null, gpsApagado: true);
    return;
  }
  var permiso = await Geolocator.checkPermission();
  if (permiso == LocationPermission.denied) permiso = await Geolocator.requestPermission();
  if (permiso == LocationPermission.denied || permiso == LocationPermission.deniedForever) {
    yield const LecturaGps(null, sinPermiso: true);
    return;
  }
  final aproximada = await permisoAproximado();
  LecturaGps lectura(Position p) =>
      LecturaGps(Coordenada(p.latitude, p.longitude), precisionM: p.accuracy, aproximada: aproximada);
  // Mientras llega la primera lectura precisa, la última conocida (si es reciente).
  try {
    final ultima = kIsWeb ? null : await Geolocator.getLastKnownPosition();
    if (ultima != null && DateTime.now().difference(ultima.timestamp) < const Duration(minutes: 2)) {
      yield lectura(ultima);
    }
  } catch (_) {}
  yield* Geolocator.getPositionStream(locationSettings: ajustesGpsReparto()).transform(
    StreamTransformer<Position, LecturaGps>.fromHandlers(
      handleData: (p, salida) => salida.add(lectura(p)),
      handleError: (e, _, salida) => salida.add(
        LecturaGps(null, gpsApagado: e is LocationServiceDisabledException, sinPermiso: e is PermissionDeniedException),
      ),
    ),
  );
}

/// Si el permiso es solo de ubicación aproximada. En el navegador no se puede saber.
Future<bool> permisoAproximado() async {
  if (kIsWeb) return false;
  try {
    return await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced;
  } catch (_) {
    return false;
  }
}

/// De dónde sale el GPS. Las pruebas lo reemplazan.
final fuenteGpsProvider = Provider<Stream<LecturaGps> Function()>((ref) => seguirGps);

/// Una lectura suelta, por si el GPS preciso no responde (ej. bajo techo, donde
/// no ve los satélites): primero la ubicación aproximada del teléfono (wifi y
/// antenas) y, si tampoco, la última que conoce. Las pruebas lo reemplazan.
final leerGpsUnaVezProvider = Provider<Future<Coordenada?> Function()>(
  (ref) => () async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 12)),
      );
      return Coordenada(p.latitude, p.longitude);
    } catch (_) {
      try {
        final ultima = kIsWeb ? null : await Geolocator.getLastKnownPosition();
        return ultima == null ? null : Coordenada(ultima.latitude, ultima.longitude);
      } catch (_) {
        return null;
      }
    }
  },
);

/// Abre los ajustes para encender la ubicación (o el permiso de la app). Las pruebas lo reemplazan.
final abrirAjustesGpsProvider = Provider<Future<void> Function(LecturaGps)>(
  (ref) => (lectura) async {
    if (kIsWeb) return; // en el navegador, el permiso se da en el candado de la barra de direcciones
    if (lectura.aproximada) {
      // Android vuelve a ofrecer "Precisa"; si ya no lo ofrece, se abren los permisos de la app.
      await Geolocator.requestPermission();
      if (await permisoAproximado()) await Geolocator.openAppSettings();
    } else if (lectura.gpsApagado) {
      await Geolocator.openLocationSettings();
    } else if (await Geolocator.checkPermission() == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
    } else {
      await Geolocator.requestPermission();
    }
  },
);

/// - buscando: esperando la primera lectura;
/// - sinSenal: pasaron 20 s sin ninguna lectura (bajo techo, sin satélites);
/// - enviando: hay posición y se manda al cliente;
/// - aproximada: se manda, pero el permiso es solo de ubicación aproximada;
/// - sinInternet: hay posición, pero no llega a la API (el cliente no la ve).
enum EstadoGps {
  inactivo,
  buscando,
  enviando,
  aproximada,
  sinInternet,
  sinSenal,
  sinPermiso,
  gpsApagado;

  /// Ya hay posición (se manda o se intenta mandar).
  bool get conPosicion => this == enviando || this == aproximada || this == sinInternet;
}

/// La última posición del repartidor que se leyó del GPS (para su mapa y su modo GPS).
class MiUbicacion extends Notifier<Coordenada?> {
  @override
  Coordenada? build() => null;

  void poner(Coordenada punto) => state = punto;
}

final miUbicacionProvider = NotifierProvider<MiUbicacion, Coordenada?>(MiUbicacion.new);

/// Mientras el repartidor lleva un pedido (listo para recoger o en camino),
/// sigue su GPS y lo manda a la API para que el cliente lo vea moverse:
/// - cada lectura nueva actualiza enseguida su propio mapa;
/// - a la API manda como mucho una cada [minimoEntreEnvios] (acepta una cada 3 s);
/// - si está quieto, igual repite la última cada [latido] (el cliente ve que sigue conectado);
/// - si se corta internet, avisa al repartidor y manda la más reciente cuando vuelve;
/// - no usa las lecturas imprecisas (wifi o antenas) si el GPS dio una buena hace poco;
/// - si el GPS se apaga, falta el permiso o es solo "aproximada", avisa y
///   reintenta solo (y al volver a la app).
/// Deja de mandar al entregar o soltar el pedido, o si lo cancelaron.
class EnvioUbicacion extends Notifier<EstadoGps> {
  static const minimoEntreEnvios = Duration(seconds: 4);
  static const latido = Duration(seconds: 15);
  static const reintentoGps = Duration(seconds: 8);

  /// Cada cuánto se revisa si el GPS ya dio alguna posición.
  static const vigia = Duration(seconds: 10);

  /// Una lectura con más margen de error que esto (la ubicación por wifi o
  /// antenas, cuando el GPS pierde los satélites) no se usa si hubo una buena
  /// hace menos de [vigenciaLecturaBuena]: haría saltar la moto lejos de donde está.
  static const precisionBuenaM = 50.0;
  static const vigenciaLecturaBuena = Duration(seconds: 20);

  /// Si la API no contesta en este tiempo (señal muy débil), se avisa que no
  /// hay internet sin esperar a que falle.
  static const esperaInternet = Duration(seconds: 10);

  StreamSubscription<LecturaGps>? _gps;
  Timer? _relojLatido;
  Timer? _relojVigia;
  int _vigiasSinLectura = 0;
  bool _leyendoUnaVez = false;
  Timer? _relojEnvio;
  Timer? _relojReintento;
  AppLifecycleListener? _ciclo;
  LecturaGps? _ultimaFalla;
  Coordenada? _ultimo;
  bool _hayNuevo = false;
  bool _puedeEnviar = true;
  bool _enviando = false;
  bool _envioDesdeLatido = false;
  bool _buenaReciente = false;
  Timer? _relojBuena;
  bool _aproximada = false;
  bool _sinInternet = false;
  int _fallasDeRed = 0;
  Timer? _relojInternet;

  @override
  EstadoGps build() {
    // Solo el número del pedido: la pantalla lo actualiza cada pocos segundos y
    // si se vigilara el pedido entero, cada actualización reiniciaría el GPS.
    final pedidoId = ref.watch(pedidoActualProvider.select((actual) => actual.value?.id));
    if (pedidoId == null) return EstadoGps.inactivo;

    ref.onDispose(_parar);
    _ultimo = null;
    _vigiasSinLectura = 0;
    _buenaReciente = false;
    _aproximada = false;
    _sinInternet = false;
    _fallasDeRed = 0;
    _relojLatido = Timer.periodic(latido, (_) => _alLatir());
    _relojVigia = Timer.periodic(vigia, (_) => _vigilar());
    _ciclo = AppLifecycleListener(
      onResume: () {
        // Vuelve de los ajustes: quizá ya encendió el GPS, dio el permiso o activó "Precisa".
        if (state == EstadoGps.sinPermiso || state == EstadoGps.gpsApagado || state == EstadoGps.aproximada) {
          reintentar();
        }
      },
    );
    Future.microtask(_escuchar);
    return EstadoGps.buscando;
  }

  void _escuchar() {
    if (!ref.mounted) return;
    _gps?.cancel();
    _gps = ref
        .read(fuenteGpsProvider)()
        .listen(_alLeer, onError: (_) => _alLeer(const LecturaGps(null, gpsApagado: true)), cancelOnError: false);
  }

  /// Vuelve a intentar leer el GPS (ej. después de encenderlo).
  void reintentar() {
    if (!ref.mounted) return;
    _relojReintento?.cancel();
    if (!state.conPosicion) state = EstadoGps.buscando;
    _escuchar();
  }

  /// Abre los ajustes del teléfono para encender la ubicación, dar el permiso
  /// o pasar de ubicación aproximada a precisa.
  Future<void> activarUbicacion() async {
    final falla = state == EstadoGps.aproximada
        ? const LecturaGps(null, aproximada: true)
        : _ultimaFalla ?? const LecturaGps(null, sinPermiso: true);
    await ref.read(abrirAjustesGpsProvider)(falla);
    reintentar();
  }

  void _alLeer(LecturaGps lectura) {
    if (!ref.mounted) return;
    if (lectura.falla) {
      _ultimaFalla = lectura;
      state = lectura.gpsApagado ? EstadoGps.gpsApagado : EstadoGps.sinPermiso;
      // Se reintenta solo cada pocos segundos (por si lo enciende sin volver a la app).
      _relojReintento?.cancel();
      _relojReintento = Timer(reintentoGps, reintentar);
      return;
    }
    final punto = lectura.punto;
    if (punto == null) return;
    _ultimaFalla = null;
    final precision = lectura.precisionM;
    if (precision != null && precision > precisionBuenaM) {
      // Un salto de la ubicación por wifi o antenas: mejor esperar al GPS.
      if (_buenaReciente) return;
    } else if (precision != null) {
      _buenaReciente = true;
      _relojBuena?.cancel();
      _relojBuena = Timer(vigenciaLecturaBuena, () => _buenaReciente = false);
    }
    _aproximada = lectura.aproximada;
    state = _estadoConPosicion();
    ref.read(miUbicacionProvider.notifier).poner(punto);
    _ultimo = punto;
    _hayNuevo = true;
    _enviarSiToca();
  }

  void _enviarSiToca() {
    if (_puedeEnviar && _hayNuevo) unawaited(_enviar());
  }

  Future<void> _enviar() async {
    final punto = _ultimo;
    if (_enviando || punto == null || !ref.mounted) return;
    _enviando = true;
    _hayNuevo = false;
    _puedeEnviar = false;
    _envioDesdeLatido = true;
    _relojEnvio?.cancel();
    _relojEnvio = Timer(minimoEntreEnvios, () {
      _puedeEnviar = true;
      _enviarSiToca(); // si se movió mientras tanto, va la más reciente
    });
    _relojInternet?.cancel();
    _relojInternet = Timer(esperaInternet, () => _marcarInternet(hay: false));
    try {
      await ref.read(repartidorRepositoryProvider).enviarUbicacion(punto);
      _marcarInternet(hay: true);
    } on ApiException catch (e) {
      if (e.statusCode == null) {
        _noLlego();
      } else {
        _marcarInternet(hay: true); // la API contestó: hay internet
        // Ya no lleva el pedido: se vuelve a preguntar y, si no hay ninguno, se deja de enviar.
        if (e.statusCode == 422 && ref.mounted) ref.invalidate(pedidoActualProvider);
      }
    } catch (_) {
      _noLlego();
    } finally {
      _relojInternet?.cancel();
      _enviando = false;
    }
  }

  EstadoGps _estadoConPosicion() => _sinInternet
      ? EstadoGps.sinInternet
      : _aproximada
      ? EstadoGps.aproximada
      : EstadoGps.enviando;

  /// No llegó a la API (sin internet): se manda la más reciente en cuanto se
  /// pueda y, si falla dos veces seguidas, se avisa al repartidor.
  void _noLlego() {
    _hayNuevo = true;
    if (++_fallasDeRed >= 2) _marcarInternet(hay: false);
  }

  void _marcarInternet({required bool hay}) {
    if (hay) _fallasDeRed = 0;
    if (!ref.mounted) return;
    _sinInternet = !hay;
    if (state.conPosicion) state = _estadoConPosicion();
  }

  /// Si todavía no hubo ninguna posición: pide una suelta (aproximada o la
  /// última conocida), avisa a los 20 s y cada 30 s vuelve a abrir el GPS.
  /// (Si ya hubo una y no llegan más, es que está quieto: el latido la repite.)
  void _vigilar() {
    if (!ref.mounted || _ultimo != null) return;
    if (state == EstadoGps.sinPermiso || state == EstadoGps.gpsApagado) return;
    _vigiasSinLectura++;
    unawaited(_leerUnaVez());
    if (_vigiasSinLectura >= 2) state = EstadoGps.sinSenal;
    if (_vigiasSinLectura % 3 == 0) _escuchar();
  }

  Future<void> _leerUnaVez() async {
    if (_leyendoUnaVez) return;
    _leyendoUnaVez = true;
    try {
      final punto = await ref.read(leerGpsUnaVezProvider)();
      if (punto != null && ref.mounted && _ultimo == null) _alLeer(LecturaGps(punto));
    } finally {
      _leyendoUnaVez = false;
    }
  }

  void _alLatir() {
    if (!ref.mounted) return;
    if (!_envioDesdeLatido && _ultimo != null) {
      _hayNuevo = true; // quieto: se repite la última para que el cliente vea que sigue
      _enviarSiToca();
    }
    _envioDesdeLatido = false;
  }

  void _parar() {
    _gps?.cancel();
    _relojLatido?.cancel();
    _relojEnvio?.cancel();
    _relojReintento?.cancel();
    _relojVigia?.cancel();
    _relojBuena?.cancel();
    _relojInternet?.cancel();
    _ciclo?.dispose();
    _gps = null;
  }
}

final envioUbicacionProvider = NotifierProvider<EnvioUbicacion, EstadoGps>(EnvioUbicacion.new);
