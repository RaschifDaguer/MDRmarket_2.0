import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/saldo.dart';

/// Saldo MDR y cupones en la API (los dos los paga MDR Market, no la tienda).
class SaldoRepository {
  SaldoRepository(this._dio);

  final Dio _dio;

  Future<SaldoMdr> saldo() => _llamar(() async {
    final r = await _dio.get('/saldo');
    return SaldoMdr.fromJson(r.data as Map<String, dynamic>);
  });

  /// El código de quien lo invitó. 422 en "codigo" con el motivo.
  Future<SaldoMdr> ponerInvitacion(String codigo) => _llamar(() async {
    final r = await _dio.post('/saldo/invitacion', data: {'codigo': codigo.trim()});
    return SaldoMdr.fromJson(r.data as Map<String, dynamic>);
  });

  /// Si el cupón sirve en esa tienda con ese valor de productos. 422 en "cupon" con el motivo.
  Future<CuponValidado> validarCupon(String codigo, {required int negocioId, required double subtotal}) =>
      _llamar(() async {
        final r = await _dio.post(
          '/cupones/validar',
          data: {'codigo': codigo.trim(), 'negocio_id': negocioId, 'subtotal': subtotal},
        );
        return CuponValidado.fromJson(r.data as Map<String, dynamic>);
      });

  Future<T> _llamar<T>(Future<T> Function() peticion) async {
    try {
      return await peticion();
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final saldoRepositoryProvider = Provider<SaldoRepository>((ref) {
  ref.watch(usuarioSesionProvider); // otra cuenta: otro saldo
  return SaldoRepository(ref.watch(dioProvider));
});

/// Saldo MDR del usuario. Invalidar después de pedir con saldo o de cancelar.
final saldoProvider = FutureProvider.autoDispose<SaldoMdr>((ref) => ref.watch(saldoRepositoryProvider).saldo());
