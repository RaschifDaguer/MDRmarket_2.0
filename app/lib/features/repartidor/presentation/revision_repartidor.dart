import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../comerciante/domain/documento_subido.dart';
import '../../perfil/data/perfil_repository.dart';
import '../../perfil/domain/faltante.dart';
import '../../perfil/presentation/fecha_nacimiento.dart';
import '../../perfil/presentation/subir_documento_sheet.dart';
import '../../perfil/presentation/vencimiento.dart';
import '../data/repartidor_repository.dart';

/// Cómo va un documento del repartidor.
enum EstadoDocumento {
  rechazado('Rechazado', Icons.error_outline),
  vencido('Vencido', Icons.event_busy_outlined),
  falta('Falta subir', Icons.radio_button_unchecked),
  enRevision('En revisión', Icons.hourglass_top),
  aprobado('Aprobado', Icons.check_circle);

  const EstadoDocumento(this.texto, this.icono);
  final String texto;
  final IconData icono;
}

/// Una fila de "En revisión": el documento, cómo va y (si hay que subirlo) qué subir.
class FilaDocumento {
  const FilaDocumento({
    required this.titulo,
    required this.estado,
    this.observacion,
    this.faltante,
    this.venceEn,
    this.vencePronto = false,
  });

  final String titulo;
  final EstadoDocumento estado;

  /// Por qué se rechazó (lo escribe el admin).
  final String? observacion;

  /// Lo que se sube con "Subir" o "Volver a subir".
  final Faltante? faltante;

  /// Hasta cuándo vale (si el documento vence) y si falta poco.
  final DateTime? venceEn;
  final bool vencePronto;

  /// Une lo que subió ([documentos]) con lo que le falta ([faltantes], de la
  /// API: ya incluye los rechazados y pide el SOAT solo si el vehículo tiene
  /// placa). Los documentos de un negocio no cuentan.
  static List<FilaDocumento> armar(List<DocumentoSubido> documentos, List<Faltante> faltantes) {
    // La API los manda del más nuevo al más viejo: vale el último de cada uno.
    final vistos = <String>{};
    final actuales = [
      for (final d in documentos)
        if (d.negocioId == null && vistos.add('${d.tipo}:${d.vehiculoId}')) d,
    ];
    DocumentoSubido? de(Faltante f) =>
        actuales.where((d) => d.tipo == f.documento && d.vehiculoId == f.vehiculoId).firstOrNull;

    final filas = <FilaDocumento>[];
    final atendidos = <int>{};
    for (final f in faltantes.where((f) => f.esDocumento)) {
      final d = de(f);
      if (d != null && d.rechazado) {
        atendidos.add(d.id);
        filas.add(
          FilaDocumento(titulo: d.nombre, estado: EstadoDocumento.rechazado, observacion: d.observacion, faltante: f),
        );
      } else if (f.vencido || (d?.vencido ?? false)) {
        if (d != null) atendidos.add(d.id);
        filas.add(
          FilaDocumento(
            titulo: d?.nombre ?? f.texto,
            estado: EstadoDocumento.vencido,
            faltante: f,
            venceEn: d?.venceEn,
          ),
        );
      } else {
        filas.add(FilaDocumento(titulo: f.texto, estado: EstadoDocumento.falta, faltante: f));
      }
    }
    for (final d in actuales.where((d) => !d.rechazado && !atendidos.contains(d.id))) {
      if (d.vencido) {
        // Venció y la API no lo puso en "lo que falta": igual se puede subir de nuevo.
        filas.add(
          FilaDocumento(
            titulo: d.nombre,
            estado: EstadoDocumento.vencido,
            venceEn: d.venceEn,
            faltante: Faltante(
              codigo: 'documento.${d.tipo}',
              texto: d.nombre,
              documento: d.tipo,
              vehiculoId: d.vehiculoId,
              pideVencimiento: true,
              vencido: true,
            ),
          ),
        );
      } else {
        filas.add(
          FilaDocumento(
            titulo: d.nombre,
            estado: d.aprobado ? EstadoDocumento.aprobado : EstadoDocumento.enRevision,
            venceEn: d.venceEn,
            vencePronto: d.vencePronto,
          ),
        );
      }
    }
    return filas..sort((a, b) => a.estado.index.compareTo(b.estado.index));
  }
}

/// "Estamos revisando tus datos": cuántos documentos lleva y el estado de cada
/// uno (aprobado, en revisión, rechazado con su observación o falta subir),
/// con "Subir" o "Volver a subir".
///
/// Con [enRevision] en false (repartidor ya aprobado, desde "Mi cuenta") es la
/// lista "Mis documentos": sirve para subir de nuevo los que vencen.
class RevisionRepartidor extends ConsumerWidget {
  const RevisionRepartidor({super.key, this.enRevision = true});

  final bool enRevision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faltantes = ref.watch(faltantesProvider('repartidor'));
    final documentos = ref.watch(misDocumentosProvider);
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;

    Future<void> actualizar() async {
      ref.invalidate(misDocumentosProvider);
      ref.invalidate(faltantesProvider('repartidor'));
      await ref.read(faltantesProvider('repartidor').future);
    }

    if (!faltantes.hasValue || !documentos.hasValue) {
      final error = faltantes.error ?? documentos.error;
      return error != null
          ? VistaError(error: error, alReintentar: actualizar)
          : const Center(child: CircularProgressIndicator());
    }

    final filas = FilaDocumento.armar(documentos.value!, faltantes.value!);
    final otros = faltantes.value!.where((f) => !f.esDocumento).toList();
    final listos = filas
        .where((f) => f.estado == EstadoDocumento.aprobado || f.estado == EstadoDocumento.enRevision)
        .length;
    final completo = filas.isNotEmpty && listos == filas.length && otros.isEmpty;

    Future<void> subir(Faltante f) async {
      if (await mostrarSubirDocumento(context, f)) {
        ref.invalidate(misDocumentosProvider);
        ref.invalidate(faltantesProvider('repartidor'));
      }
    }

    // Solo, cada pocos segundos: si el equipo aprueba o rechaza algo, se ve
    // enseguida; al aprobarlo, se pasa sola a la vista de repartidor (estado en /me).
    void actualizarSolo() {
      ref.invalidate(misDocumentosProvider);
      ref.invalidate(faltantesProvider('repartidor'));
      ref.invalidate(miRepartidorProvider);
      ref.read(authControllerProvider.notifier).refrescar().catchError((_) {});
    }

    return ActualizacionAutomatica(
      alActualizar: actualizarSolo,
      cada: const Duration(seconds: 10),
      child: RefreshIndicator(
        onRefresh: actualizar,
        child: ListView(
          padding: const EdgeInsets.all(AppEspacios.m),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (enRevision) ...[
                      Text('Paso 3 de 3 · Documentos', style: textos.labelLarge?.copyWith(color: c.primary)),
                      const SizedBox(height: AppEspacios.xs),
                      Text(
                        'Estamos revisando tus datos',
                        style: textos.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ] else
                      Text(
                        'Si un documento vence, súbelo de nuevo para seguir repartiendo.',
                        style: textos.bodyMedium?.copyWith(color: c.onSurfaceVariant),
                      ),
                    if (enRevision) ...[
                      const SizedBox(height: AppEspacios.xs),
                      Text.rich(
                        key: const Key('llevas-documentos'),
                        TextSpan(
                          children: [
                            const TextSpan(text: 'Llevas '),
                            TextSpan(
                              text: '$listos de ${filas.length} documentos',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: completo
                                  ? '. El equipo de MDR Market los está revisando y te avisa cuando puedas repartir.'
                                  : '. Cuando estén todos, el equipo de MDR Market los revisa y te avisa.',
                            ),
                          ],
                        ),
                        style: textos.bodyMedium?.copyWith(color: c.onSurfaceVariant),
                      ),
                      if (filas.isNotEmpty) ...[
                        const SizedBox(height: AppEspacios.s),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(value: listos / filas.length, minHeight: 8),
                        ),
                      ],
                    ],
                    const SizedBox(height: AppEspacios.m),
                    for (final f in otros)
                      Card(
                        child: ListTile(
                          key: Key('falta-dato-${f.codigo}'),
                          leading: Icon(Icons.radio_button_unchecked, color: c.outline),
                          title: Text(f.texto),
                          trailing: f.codigo == 'vehiculo'
                              ? FilledButton.tonal(
                                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () => context.go('/registrar-repartidor'),
                                  child: const Text('Registrar'),
                                )
                              : f.esFechaNacimiento
                              ? FilledButton.tonal(
                                  key: const Key('completar-fecha_nacimiento'),
                                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () => pedirFechaNacimiento(context, ref, rol: 'repartidor'),
                                  child: const Text('Completar'),
                                )
                              : null,
                        ),
                      ),
                    for (final (i, f) in filas.indexed) _Fila(fila: f, alSubir: subir, indice: i),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.fila, required this.alSubir, required this.indice});

  final FilaDocumento fila;
  final ValueChanged<Faltante> alSubir;
  final int indice;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final color = switch (fila.estado) {
      EstadoDocumento.aprobado => c.primary,
      EstadoDocumento.enRevision => c.tertiary,
      EstadoDocumento.rechazado || EstadoDocumento.vencido => c.error,
      EstadoDocumento.falta => c.outline,
    };
    final boton = switch (fila.estado) {
      EstadoDocumento.falta => 'Subir',
      EstadoDocumento.rechazado => 'Volver a subir',
      EstadoDocumento.vencido => 'Subir de nuevo',
      _ => null,
    };

    return Card(
      key: Key('documento-$indice'),
      child: ListTile(
        leading: Icon(fila.estado.icono, color: color),
        title: Text(fila.titulo),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (fila.estado != EstadoDocumento.vencido) fila.estado.texto,
                ?fila.observacion,
                if (fila.venceEn != null) textoVence(fila.venceEn!),
              ].join(' · '),
              style: textos.bodySmall?.copyWith(
                color: fila.estado == EstadoDocumento.rechazado || fila.estado == EstadoDocumento.vencido
                    ? c.error
                    : color,
              ),
            ),
            if (fila.estado == EstadoDocumento.vencido || fila.vencePronto)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: InsigniaVencimiento(
                  key: Key('insignia-$indice'),
                  vencido: fila.estado == EstadoDocumento.vencido,
                  vencePronto: fila.vencePronto,
                ),
              ),
          ],
        ),
        trailing: boton == null
            ? null
            : FilledButton.tonal(
                key: Key('subir-$indice'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => alSubir(fila.faltante!),
                child: Text(boton),
              ),
      ),
    );
  }
}

/// "Mis documentos" del repartidor aprobado (desde "Mi cuenta"): ve cómo va cada
/// uno, cuándo vence y sube de nuevo los vencidos.
class DocumentosRepartidorScreen extends StatelessWidget {
  const DocumentosRepartidorScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Pantalla(titulo: 'Mis documentos', child: RevisionRepartidor(enRevision: false));
}
