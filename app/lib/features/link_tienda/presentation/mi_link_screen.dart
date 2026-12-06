import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../comerciante/domain/negocio.dart';
import '../../comerciante/presentation/con_negocio.dart';
import '../../repartidor/presentation/pedido_actual_screen.dart' show abrirEnlaceProvider;
import '../data/link_tienda_repository.dart';
import '../domain/mi_link.dart';

/// "Tu link para compartir": la dirección propia de la tienda con su QR,
/// compartirla por WhatsApp, copiarla, imprimir el afiche y cuánto trajo
/// este mes. Los pedidos de los clientes que entran por ahí pagan la
/// comisión del link (normalmente 0 %).
class MiLinkScreen extends StatelessWidget {
  const MiLinkScreen({super.key});

  @override
  Widget build(BuildContext context) => ConNegocio(
    titulo: 'Tu link para compartir',
    builder: (negocio) => _MiLink(negocio: negocio),
  );
}

class _MiLink extends ConsumerWidget {
  const _MiLink({required this.negocio});

  final Negocio negocio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proveedor = miLinkProvider(negocio.id);
    return Pantalla(
      titulo: 'Tu link para compartir',
      child: ref
          .watch(proveedor)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(proveedor)),
            data: (link) => _Contenido(negocio: negocio, link: link),
          ),
    );
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido({required this.negocio, required this.link});

  final Negocio negocio;
  final MiLink link;

  /// "no pagan comisión" o "pagan 2,5 % de comisión (en vez de 10 %)".
  String get _beneficio =>
      link.comisionLinkPct == 0 ? 'no pagan comisión' : 'pagan ${MiLink.pct(link.comisionLinkPct)} % de comisión';

  Future<void> _abrir(BuildContext context, WidgetRef ref, Uri direccion, String siFalla) async {
    final mensajes = ScaffoldMessenger.of(context);
    final ok = await ref.read(abrirEnlaceProvider)(direccion);
    if (!ok) mensajes.showSnackBar(SnackBar(content: Text(siFalla)));
  }

  Future<void> _cambiar(BuildContext context, WidgetRef ref) async {
    final nuevo = await showDialog<MiLink>(
      context: context,
      builder: (_) => _CambiarLink(negocioId: negocio.id, link: link),
    );
    if (nuevo == null || !context.mounted) return;
    ref.invalidate(miLinkProvider(negocio.id));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Listo: tu link ahora es ${nuevo.urlCorta}')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final normal = MiLink.pct(link.comisionPct);
    final mensaje = 'Pide de ${negocio.nombre} a domicilio en MDR Market: ${link.url}';

    return RefreshIndicator(
      onRefresh: () => ref.refresh(miLinkProvider(negocio.id).future),
      child: ListView(
        key: const Key('lista-mi-link'),
        padding: const EdgeInsets.all(AppEspacios.m),
        children: [
          if (!link.disponible) ...[
            Card(
              key: const Key('link-no-disponible'),
              color: c.errorContainer,
              child: ListTile(
                leading: Icon(Icons.info_outline, color: c.onErrorContainer),
                title: Text(
                  'Tu link todavía no abre tu tienda',
                  style: TextStyle(color: c.onErrorContainer, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Funciona cuando tu tienda está aprobada y aparece en MDR Market. Ya puedes prepararlo.',
                  style: TextStyle(color: c.onErrorContainer),
                ),
              ),
            ),
            const SizedBox(height: AppEspacios.m),
          ],
          Card(
            key: const Key('como-funciona-link'),
            color: c.secondaryContainer,
            child: ListTile(
              leading: Icon(Icons.savings_outlined, color: c.onSecondaryContainer),
              title: Text(
                'Tus clientes, sin comisión',
                style: TextStyle(color: c.onSecondaryContainer, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Compártelo por WhatsApp o en tus redes, o pega el afiche en tu local. Los pedidos de quien entre '
                'por tu link $_beneficio (la normal es $normal %) durante ${link.dias} días desde la última vez '
                'que entró.',
                style: TextStyle(color: c.onSecondaryContainer),
              ),
            ),
          ),
          const SizedBox(height: AppEspacios.m),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppEspacios.m),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppEspacios.s),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                    child: QrImageView(
                      key: const Key('qr-mi-link'),
                      data: link.url,
                      size: 200,
                      backgroundColor: Colors.white,
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                      semanticsLabel: 'QR de tu link',
                    ),
                  ),
                  const SizedBox(height: AppEspacios.s),
                  SelectableText(
                    link.urlCorta,
                    key: const Key('url-mi-link'),
                    textAlign: TextAlign.center,
                    style: textos.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: c.primary),
                  ),
                  const SizedBox(height: AppEspacios.m),
                  BotonPrincipal(
                    key: const Key('compartir-whatsapp'),
                    texto: 'Compartir por WhatsApp',
                    icono: Icons.share_outlined,
                    onPressed: () => _abrir(
                      context,
                      ref,
                      Uri.https('wa.me', '/', {'text': mensaje}),
                      'No se pudo abrir WhatsApp. Copia el link y pégalo donde quieras.',
                    ),
                  ),
                  const SizedBox(height: AppEspacios.s),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('copiar-link'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          onPressed: () async {
                            final mensajes = ScaffoldMessenger.of(context);
                            await Clipboard.setData(ClipboardData(text: link.url));
                            mensajes.showSnackBar(const SnackBar(content: Text('Link copiado')));
                          },
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('Copiar link'),
                        ),
                      ),
                      const SizedBox(width: AppEspacios.s),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('imprimir-afiche'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          onPressed: () => _abrir(
                            context,
                            ref,
                            Uri.parse(link.urlAfiche),
                            'No se pudo abrir el afiche. Inténtalo de nuevo.',
                          ),
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Imprimir afiche'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppEspacios.l),
          const TituloSeccion('Este mes por tu link', Icons.insights_outlined),
          Card(
            key: const Key('resumen-link'),
            child: Padding(
              padding: const EdgeInsets.all(AppEspacios.m),
              child: link.pedidosMes == 0
                  ? const Text('Todavía no llegaron pedidos por tu link este mes. ¡Compártelo!')
                  : Row(
                      children: [
                        _Dato(titulo: link.pedidosMes == 1 ? 'Pedido' : 'Pedidos', valor: '${link.pedidosMes}'),
                        _Dato(titulo: 'Ventas', valor: Formato.bs(link.ventasMes)),
                        _Dato(titulo: 'Te ahorraste', valor: Formato.bs(link.ahorroMes), destacado: true),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: AppEspacios.l),
          const TituloSeccion('Cómo termina tu link', Icons.edit_outlined),
          Card(
            child: ListTile(
              title: Text(link.slug, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Usa un nombre corto y fácil de escribir'),
              trailing: TextButton(
                key: const Key('cambiar-link'),
                onPressed: () => _cambiar(context, ref),
                child: const Text('Cambiar'),
              ),
            ),
          ),
          const SizedBox(height: AppEspacios.xl),
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.titulo, required this.valor, this.destacado = false});

  final String titulo;
  final String valor;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            valor,
            style: textos.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: destacado ? c.primary : null),
          ),
          Text(titulo, style: textos.bodySmall),
        ],
      ),
    );
  }
}

/// Cambiar cómo termina el link. El anterior y los afiches ya impresos
/// dejan de funcionar.
class _CambiarLink extends ConsumerStatefulWidget {
  const _CambiarLink({required this.negocioId, required this.link});

  final int negocioId;
  final MiLink link;

  @override
  ConsumerState<_CambiarLink> createState() => _CambiarLinkState();
}

class _CambiarLinkState extends ConsumerState<_CambiarLink> {
  late final _slug = TextEditingController(text: widget.link.slug);
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _slug.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final slug = _slug.text.trim().toLowerCase();
    if (slug == widget.link.slug) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final nuevo = await ref.read(linkTiendaRepositoryProvider).cambiarSlug(widget.negocioId, slug);
      if (mounted) Navigator.pop(context, nuevo);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.errorDe('slug') ?? e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Cambiar tu link'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.link.base.replaceFirst(RegExp(r'^https?://'), ''), style: TextStyle(color: c.outline)),
          const SizedBox(height: AppEspacios.xs),
          TextField(
            key: const Key('campo-link'),
            controller: _slug,
            autofocus: true,
            maxLength: 30,
            decoration: InputDecoration(hintText: 'pollos-marta', errorText: _error, errorMaxLines: 3),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9-]'))],
            onSubmitted: (_) => _guardar(),
          ),
          const SizedBox(height: AppEspacios.s),
          Text(
            'Tu link de ahora y los afiches que ya imprimiste dejarán de funcionar.',
            key: const Key('aviso-cambiar-link'),
            style: TextStyle(color: c.error),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _guardando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('guardar-link'),
          onPressed: _guardando ? null : _guardar,
          child: _guardando
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Guardar'),
        ),
      ],
    );
  }
}
