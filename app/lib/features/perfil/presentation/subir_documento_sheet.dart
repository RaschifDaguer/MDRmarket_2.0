import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/archivo_elegido.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../data/perfil_repository.dart';
import '../domain/faltante.dart';

/// Hoja inferior para subir la foto de un documento que falta (carnet,
/// licencia, RUAT…). Devuelve `true` si se subió.
Future<bool> mostrarSubirDocumento(BuildContext context, Faltante faltante) async {
  final subido = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SubirDocumento(faltante),
  );
  return subido ?? false;
}

class _SubirDocumento extends ConsumerStatefulWidget {
  const _SubirDocumento(this.faltante);

  final Faltante faltante;

  @override
  ConsumerState<_SubirDocumento> createState() => _SubirDocumentoState();
}

class _SubirDocumentoState extends ConsumerState<_SubirDocumento> {
  ArchivoElegido? _archivo;

  /// Hasta cuándo vale (solo si el documento vence).
  DateTime? _venceEn;
  String? _errorFecha;
  bool _enviando = false;
  String? _error;

  Future<void> _subir() async {
    if (_archivo == null) {
      setState(
        () =>
            _error = widget.faltante.documento == 'foto_rostro' ? 'Tómate la foto primero.' : 'Elige la foto primero.',
      );
      return;
    }
    if (widget.faltante.pideVencimiento && _venceEn == null) {
      setState(() => _errorFecha = 'Escribe hasta cuándo vale el documento.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
      _errorFecha = null;
    });
    try {
      await ref
          .read(perfilRepositoryProvider)
          .subirDocumento(
            widget.faltante.documento!,
            _archivo!,
            negocioId: widget.faltante.negocioId,
            vehiculoId: widget.faltante.vehiculoId,
            venceEn: widget.faltante.pideVencimiento ? _venceEn : null,
          );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorFecha = e.errorDe('vence_en');
          _error = e.errorDe('archivo') ?? (_errorFecha == null ? e.mensaje : null);
        });
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = widget.faltante.texto.replaceFirst('Foto: ', '');
    // La selfie se toma en el momento con la cámara delantera.
    final selfie = widget.faltante.documento == 'foto_rostro';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppEspacios.l,
        0,
        AppEspacios.l,
        AppEspacios.l + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppEspacios.xs),
          Text(
            selfie
                ? 'Tómate una foto de frente, con buena luz y sin lentes ni gorra. La compararemos con la foto '
                      'de tu carnet. Solo la ve el equipo de MDR Market.'
                : [
                    // Ej. licencia de funcionamiento: qué es y qué debe decir.
                    if (widget.faltante.ayuda case final ayuda? when ayuda.isNotEmpty) '$ayuda.',
                    'Que se lea bien y sin reflejos. Solo lo ve el equipo de MDR Market.',
                  ].join('\n\n'),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          if (widget.faltante.vencido) ...[
            const SizedBox(height: AppEspacios.s),
            Text(
              'Este documento venció. Sube el nuevo.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: AppEspacios.m),
          SelectorFoto(
            valor: _archivo,
            texto: titulo,
            icono: selfie ? Icons.face_outlined : Icons.badge_outlined,
            selfie: selfie,
            error: _error,
            alElegir: (a) => setState(() {
              _archivo = a;
              _error = null;
            }),
          ),
          if (widget.faltante.pideVencimiento) ...[
            const SizedBox(height: AppEspacios.m),
            CampoFecha(
              key: const Key('campo-vence-en'),
              etiqueta: '¿Hasta cuándo vale?',
              ayuda: '¿Hasta cuándo vale?',
              valor: _venceEn,
              error: _errorFecha,
              // Solo fechas futuras (desde mañana).
              primera: hoySinHora().add(const Duration(days: 1)),
              ultima: DateTime(hoySinHora().year + 20, 12, 31),
              inicial: DateTime(hoySinHora().year + 1, hoySinHora().month, hoySinHora().day),
              alElegir: (f) => setState(() {
                _venceEn = f;
                _errorFecha = null;
              }),
            ),
          ],
          const SizedBox(height: AppEspacios.l),
          BotonPrincipal(texto: 'Subir foto', icono: Icons.upload_outlined, cargando: _enviando, onPressed: _subir),
        ],
      ),
    );
  }
}
