import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../data/privacidad_repository.dart';

/// Política de privacidad de MDR Market (solo para leer). Se abre con o sin sesión.
class PrivacidadScreen extends ConsumerWidget {
  const PrivacidadScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final privacidad = ref.watch(privacidadProvider);
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;

    return Pantalla(
      titulo: 'Política de privacidad',
      child: privacidad.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(privacidadProvider)),
        data: (p) => ListView(
          key: const Key('privacidad-texto'),
          padding: const EdgeInsets.all(AppEspacios.m + 4),
          children: [
            Text('Actualizada el ${p.actualizado}', style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant)),
            const SizedBox(height: AppEspacios.s),
            Container(
              padding: const EdgeInsets.all(AppEspacios.m),
              decoration: BoxDecoration(color: c.tertiaryContainer, borderRadius: BorderRadius.circular(12)),
              child: Text(p.resumen, style: textos.bodyMedium?.copyWith(color: c.onTertiaryContainer)),
            ),
            for (final s in p.secciones) ...[
              const SizedBox(height: AppEspacios.l),
              Text(s.titulo, style: textos.titleMedium),
              const SizedBox(height: AppEspacios.xs),
              for (final parrafo in s.parrafos)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppEspacios.s),
                  child: Text(parrafo, style: textos.bodyMedium?.copyWith(height: 1.45)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
