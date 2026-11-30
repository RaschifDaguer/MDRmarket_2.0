import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// Una sección de la política: título y sus párrafos.
class SeccionPrivacidad {
  const SeccionPrivacidad({required this.titulo, required this.parrafos});

  final String titulo;
  final List<String> parrafos;
}

/// Política de privacidad vigente (GET /api/privacidad).
class Privacidad {
  const Privacidad({required this.version, required this.actualizado, required this.resumen, required this.secciones});

  final String version;
  final String actualizado;
  final String resumen;
  final List<SeccionPrivacidad> secciones;

  factory Privacidad.fromJson(Map<String, dynamic> json) => Privacidad(
    version: json['version'] as String,
    actualizado: json['actualizado'] as String,
    resumen: json['resumen'] as String,
    secciones: ((json['secciones'] as List?) ?? const [])
        .map(
          (s) => SeccionPrivacidad(
            titulo: (s as Map)['titulo'] as String,
            parrafos: ((s['parrafos'] as List?) ?? const []).cast<String>(),
          ),
        )
        .toList(),
  );
}

class PrivacidadRepository {
  PrivacidadRepository(this._dio);

  final Dio _dio;

  Future<Privacidad> vigente() async {
    try {
      final r = await _dio.get('/privacidad');
      return Privacidad.fromJson(r.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.desdeDio(e);
    }
  }
}

final privacidadRepositoryProvider = Provider<PrivacidadRepository>(
  (ref) => PrivacidadRepository(ref.watch(dioProvider)),
);

final privacidadProvider = FutureProvider<Privacidad>((ref) => ref.watch(privacidadRepositoryProvider).vigente());
