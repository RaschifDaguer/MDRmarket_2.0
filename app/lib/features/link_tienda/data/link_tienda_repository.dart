import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/mi_link.dart';

/// Link propio de cada tienda en la API: "Tu link" (solo el dueño), cambiar
/// cómo termina y avisar que un cliente entró por el link de una tienda.
class LinkTiendaRepository {
  LinkTiendaRepository(this._dio);

  final Dio _dio;

  Future<MiLink> miLink(int negocioId) => _llamar(() async {
    final r = await _dio.get('/negocios/$negocioId/link');
    return MiLink.fromJson(r.data as Map<String, dynamic>);
  });

  /// El link anterior (y los afiches impresos con él) deja de funcionar.
  Future<MiLink> cambiarSlug(int negocioId, String slug) => _llamar(() async {
    final r = await _dio.put('/negocios/$negocioId/link', data: {'slug': slug});
    return MiLink.fromJson(r.data as Map<String, dynamic>);
  });

  /// El cliente abrió la tienda desde su link o su afiche.
  Future<void> registrarLlegada(int tiendaId) => _llamar(() => _dio.post<void>('/tiendas/$tiendaId/llegada-link'));

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final linkTiendaRepositoryProvider = Provider<LinkTiendaRepository>((ref) {
  ref.watch(usuarioSesionProvider); // otra cuenta: otro negocio
  return LinkTiendaRepository(ref.watch(dioProvider));
});

/// "Tu link" del negocio.
final miLinkProvider = FutureProvider.autoDispose.family<MiLink, int>(
  (ref, negocioId) => ref.watch(linkTiendaRepositoryProvider).miLink(negocioId),
);

/// Anota (una vez por visita a la tienda) que el cliente llegó por el link.
/// Si falla (sin internet, tienda que ya no está), no se muestra nada: el
/// cliente igual ve la tienda.
final llegadaLinkProvider = FutureProvider.autoDispose.family<void, int>((ref, tiendaId) async {
  try {
    await ref.read(linkTiendaRepositoryProvider).registrarLlegada(tiendaId);
  } on ApiException {
    // Nada: la comisión del link es asunto de la tienda, no del cliente.
  }
});

/// Dirección con la que se abrió la app. En la web, el link de una tienda
/// (/t/pollos-marta) abre /app/?tienda=12.
final direccionDeEntradaProvider = Provider<Uri>((ref) => Uri.base);

/// La tienda del link con el que se abrió la app (null si no se abrió así).
int? tiendaDelLink(Uri direccion) {
  final id = int.tryParse(direccion.queryParameters['tienda'] ?? '');
  return id != null && id > 0 ? id : null;
}
