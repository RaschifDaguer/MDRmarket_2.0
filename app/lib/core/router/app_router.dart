import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/catalogo/presentation/buscar_view.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/catalogo/presentation/tiendas_view.dart';
import '../../features/cuenta/presentation/direcciones_screen.dart';
import '../../features/favoritos/presentation/favoritos_screen.dart';
import '../../features/saldo/presentation/saldo_screen.dart';
import '../../features/link_tienda/data/link_tienda_repository.dart';
import '../../features/link_tienda/presentation/mi_link_screen.dart';
import '../../features/notificaciones/presentation/notificaciones_screen.dart';
import '../../features/pedidos/presentation/pedido_enviado_screen.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/recuperar_screen.dart';
import '../../features/auth/presentation/registro_screen.dart';
import '../../features/cuenta/presentation/cambiar_password_screen.dart';
import '../../features/cuenta/presentation/eliminar_cuenta_screen.dart';
import '../../features/privacidad/presentation/privacidad_screen.dart';
import '../../features/auth/presentation/splash_screen.dart';
import '../../features/carrito/presentation/carrito_screen.dart';
import '../../features/catalogo/presentation/producto_screen.dart';
import '../../features/catalogo/presentation/tienda_screen.dart';
import '../../features/comerciante/domain/mi_producto.dart';
import '../../features/comerciante/presentation/calificaciones_screen.dart';
import '../../features/comerciante/presentation/horario_screen.dart';
import '../../features/comerciante/presentation/documentos_negocio_screen.dart';
import '../../features/comerciante/presentation/pedido_negocio_screen.dart';
import '../../features/comerciante/presentation/perfil_negocio_screen.dart';
import '../../features/comerciante/presentation/producto_form_screen.dart';
import '../../features/comerciante/presentation/registrar_negocio_screen.dart';
import '../../features/comerciante/presentation/registros_screen.dart';
import '../../features/inicio/presentation/inicio_screen.dart';
import '../../features/pedidos/presentation/checkout_screen.dart';
import '../../features/pedidos/presentation/pago_qr_screen.dart';
import '../../features/comerciante/presentation/cobro_qr_screen.dart';
import '../../features/pedidos/presentation/pedido_screen.dart';
import '../../features/repartidor/presentation/entregar_pin_screen.dart';
import '../../features/repartidor/presentation/navegacion_screen.dart';
import '../../features/repartidor/presentation/pedido_actual_screen.dart';
import '../../features/repartidor/presentation/registrar_repartidor_screen.dart';
import '../../features/repartidor/presentation/revision_repartidor.dart';
import '../../features/terminos/presentation/terminos_screen.dart';
import '../push/push_navegador.dart' as push;

/// Número de la ruta (ej. /producto/12 → 12).
int _id(GoRouterState estado) => int.tryParse(estado.pathParameters['id'] ?? '') ?? 0;

/// Pantallas que puede abrir una notificación push al tocarla (la ruta llega
/// del servicio de notificaciones: no se abre cualquier cosa).
String? _rutaDeNotificacion(String? ruta) {
  if (ruta == null) return null;
  const fijas = {'/notificaciones', '/inicio', '/repartidor/pedido'};
  if (fijas.contains(ruta) || RegExp(r'^/((negocio/)?pedido|chat)/\d+$').hasMatch(ruta)) return ruta;
  return null;
}

/// Rutas de la app. Lleva solo a cada pantalla según la sesión:
/// - revisando sesión o servidor caído -> /splash
/// - sin sesión                       -> /login (o /registro)
/// - con sesión, sin aceptar términos -> /aceptar-terminos
/// - con sesión                       -> /inicio
/// /terminos y /privacidad (solo leerlos) se abren con o sin sesión.
final routerProvider = Provider<GoRouter>((ref) {
  final cambiosDeSesion = ValueNotifier(0);
  ref.listen(authControllerProvider, (_, _) => cambiosDeSesion.value++);
  ref.onDispose(cambiosDeSesion.dispose);

  const rutasPublicas = {'/login', '/registro', '/recuperar'};
  const aceptarTerminos = '/aceptar-terminos';

  // Notificación push tocada con la app cerrada (abre /app/?ir=...): esa
  // pantalla se abre encima del inicio apenas haya sesión, así tiene "Atrás".
  // Link propio de una tienda (/t/pollos-marta abre /app/?tienda=12): su
  // página, marcada para anotar que el cliente llegó por ahí.
  final tiendaLink = tiendaDelLink(ref.read(direccionDeEntradaProvider));
  String? pendiente =
      _rutaDeNotificacion(push.rutaInicial()) ?? (tiendaLink == null ? null : '/tienda/$tiendaLink?via=link');
  late final GoRouter router;
  void abrirPendiente() {
    final ruta = pendiente;
    if (ruta == null) return;
    pendiente = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => router.push(ruta));
  }

  router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: cambiosDeSesion,
    redirect: (context, state) {
      final ruta = state.matchedLocation;
      final sesion = ref.read(authControllerProvider);

      if (sesion is! AsyncData) return ruta == '/splash' ? null : '/splash';
      if (ruta == '/terminos' || ruta == '/privacidad') return null;

      final usuario = sesion.value;
      if (usuario == null) return rutasPublicas.contains(ruta) ? null : '/login';
      // Cuenta antigua o términos nuevos: primero aceptarlos.
      if (usuario.terminosPendientes) return ruta == aceptarTerminos ? null : aceptarTerminos;
      if (rutasPublicas.contains(ruta) || ruta == '/splash' || ruta == aceptarTerminos) {
        abrirPendiente();
        return '/inicio';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/registro', builder: (_, _) => const RegistroScreen()),
      GoRoute(path: '/recuperar', builder: (_, _) => const RecuperarScreen()),
      GoRoute(path: '/privacidad', builder: (_, _) => const PrivacidadScreen()),
      GoRoute(path: '/cuenta/password', builder: (_, _) => const CambiarPasswordScreen()),
      GoRoute(path: '/cuenta/eliminar', builder: (_, _) => const EliminarCuentaScreen()),
      GoRoute(path: '/terminos', builder: (_, _) => const TerminosScreen()),
      GoRoute(path: aceptarTerminos, builder: (_, _) => const TerminosScreen(aceptar: true)),
      GoRoute(path: '/inicio', builder: (_, _) => const InicioScreen()),
      GoRoute(path: '/registrar-negocio', builder: (_, _) => const RegistrarNegocioScreen()),
      GoRoute(path: '/registrar-repartidor', builder: (_, _) => const RegistrarRepartidorScreen()),

      // Repartidor (el pedido que lleva)
      GoRoute(path: '/repartidor/documentos', builder: (_, _) => const DocumentosRepartidorScreen()),
      GoRoute(path: '/repartidor/pedido', builder: (_, _) => const PedidoActualScreen()),
      GoRoute(path: '/repartidor/entregar', builder: (_, _) => const EntregarPinScreen()),
      // Modo GPS ("Cómo llegar"): la ruta por las calles, dentro de la app.
      GoRoute(path: '/repartidor/navegar', builder: (_, _) => const NavegacionScreen()),

      // Cliente
      GoRoute(
        path: '/producto/:id',
        builder: (_, s) => ProductoScreen(productoId: _id(s)),
      ),
      GoRoute(
        path: '/tienda/:id',
        builder: (_, s) => TiendaScreen(tiendaId: _id(s), porLink: s.uri.queryParameters['via'] == 'link'),
      ),
      GoRoute(path: '/carrito', builder: (_, _) => const CarritoScreen()),
      GoRoute(path: '/checkout', builder: (_, _) => const CheckoutScreen()),
      GoRoute(
        path: '/pedido/:id',
        builder: (_, s) => PedidoScreen(pedidoId: _id(s)),
      ),
      GoRoute(
        path: '/pedido/:id/pagar-qr',
        builder: (_, s) => PagoQrScreen(pedidoId: _id(s)),
      ),
      GoRoute(
        path: '/pedido/:id/enviado',
        builder: (_, s) => PedidoEnviadoScreen(pedidoId: _id(s)),
      ),
      GoRoute(path: '/tiendas', builder: (_, _) => const TiendasScreen()),
      GoRoute(
        path: '/buscar',
        builder: (_, s) => BuscarScreen(categoria: int.tryParse(s.uri.queryParameters['categoria'] ?? '')),
      ),
      GoRoute(path: '/direcciones', builder: (_, _) => const DireccionesScreen()),
      GoRoute(path: '/favoritos', builder: (_, _) => const FavoritosScreen()),
      // Saldo MDR: su saldo, invitar a un amigo y los movimientos.
      GoRoute(path: '/saldo', builder: (_, _) => const SaldoScreen()),
      GoRoute(path: '/notificaciones', builder: (_, _) => const NotificacionesScreen()),
      // Chat del pedido (cliente, tienda y repartidor).
      GoRoute(
        path: '/chat/:id',
        builder: (_, s) => ChatScreen(pedidoId: _id(s)),
      ),

      // Comerciante (su negocio)
      GoRoute(
        path: '/negocio/producto',
        builder: (_, s) => ProductoFormScreen(producto: s.extra is MiProducto ? s.extra! as MiProducto : null),
      ),
      GoRoute(
        path: '/negocio/pedido/:id',
        builder: (_, s) => PedidoNegocioScreen(pedidoId: _id(s)),
      ),
      GoRoute(path: '/negocio/registros', builder: (_, _) => const RegistrosScreen()),
      GoRoute(path: '/negocio/calificaciones', builder: (_, _) => const CalificacionesScreen()),
      GoRoute(path: '/negocio/perfil', builder: (_, _) => const PerfilNegocioScreen()),
      GoRoute(path: '/negocio/horario', builder: (_, _) => const HorarioScreen()),
      GoRoute(path: '/negocio/documentos', builder: (_, _) => const DocumentosNegocioScreen()),
      GoRoute(path: '/negocio/cobro-qr', builder: (_, _) => const CobroQrScreen()),
      GoRoute(path: '/negocio/link', builder: (_, _) => const MiLinkScreen()),
    ],
  );

  // Notificación push tocada con la app abierta: se abre esa pantalla (si hay
  // sesión; si no, después de entrar).
  push.escucharToques((recibida) {
    final ruta = _rutaDeNotificacion(recibida);
    if (ruta == null) return;
    final usuario = ref.read(authControllerProvider).value;
    if (usuario == null || usuario.terminosPendientes) {
      pendiente = ruta;
    } else {
      router.push(ruta);
    }
  });

  return router;
});
