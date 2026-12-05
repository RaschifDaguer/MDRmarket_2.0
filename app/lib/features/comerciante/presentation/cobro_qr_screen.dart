import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/archivo_elegido.dart';
import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../pedidos/presentation/widgets/imagen_pago.dart';
import '../data/mi_negocio_repository.dart';
import '../data/negocio_repository.dart';
import '../domain/negocio.dart';
import 'con_negocio.dart';

/// "Cobro con QR": la tienda sube el QR de cobro de su banco y a nombre de
/// quién sale. Con eso sus clientes pueden pagarle con QR (directo a su
/// cuenta); sin QR, solo en efectivo. La API revisa que la imagen tenga un QR.
class CobroQrScreen extends StatelessWidget {
  const CobroQrScreen({super.key});

  @override
  Widget build(BuildContext context) => ConNegocio(
    titulo: 'Cobro con QR',
    builder: (negocio) => _CobroQr(negocio: negocio),
  );
}

class _CobroQr extends ConsumerStatefulWidget {
  const _CobroQr({required this.negocio});

  final Negocio negocio;

  @override
  ConsumerState<_CobroQr> createState() => _CobroQrState();
}

class _CobroQrState extends ConsumerState<_CobroQr> {
  late final _titular = TextEditingController(text: widget.negocio.qrCobro?.titular ?? '');
  late final _banco = TextEditingController(text: widget.negocio.qrCobro?.banco ?? '');
  ArchivoElegido? _imagen;

  /// Subiendo uno nuevo (o cambiándolo). Sin QR todavía, se empieza así.
  late bool _editando = widget.negocio.qrCobro == null;
  bool _guardando = false;
  bool _quitando = false;
  String? _error;
  String? _errorTitular;

  @override
  void dispose() {
    _titular.dispose();
    _banco.dispose();
    super.dispose();
  }

  Future<void> _elegir() async {
    final foto = await ref.read(elegirCapturaProvider)();
    if (foto != null && mounted) {
      setState(() {
        _imagen = foto;
        _error = null;
      });
    }
  }

  Future<void> _guardar() async {
    final titular = _titular.text.trim();
    setState(() {
      _errorTitular = titular.length < 3 ? 'Escribe a nombre de quién sale el QR, como aparece en tu banco.' : null;
      _error = _imagen == null ? 'Elige la imagen de tu QR de cobro.' : null;
    });
    if (_errorTitular != null || _imagen == null) return;

    setState(() => _guardando = true);
    try {
      await ref
          .read(miNegocioRepositoryProvider)
          .guardarQr(widget.negocio.id, _imagen!, titular: titular, banco: _banco.text);
      ref.invalidate(misNegociosProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Listo: tus clientes ya pueden pagarte con QR')));
      setState(() {
        _editando = false;
        _imagen = null;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorTitular = e.errorDe('titular');
          _error = e.errorDe('imagen') ?? e.errorDe('banco') ?? (_errorTitular == null ? e.mensaje : null);
        });
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _quitar() async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('¿Dejar de recibir pagos con QR?'),
        content: const Text(
          'Tus clientes solo podrán pagarte en efectivo. Puedes volver a subir tu QR cuando quieras.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(contexto, false), child: const Text('No')),
          FilledButton(
            key: const Key('confirmar-quitar-qr'),
            onPressed: () => Navigator.pop(contexto, true),
            child: const Text('Sí, quitar mi QR'),
          ),
        ],
      ),
    );
    if (seguro != true || !mounted) return;
    setState(() => _quitando = true);
    final mensajes = ScaffoldMessenger.of(context);
    try {
      await ref.read(miNegocioRepositoryProvider).quitarQr(widget.negocio.id);
      ref.invalidate(misNegociosProvider);
      mensajes.showSnackBar(const SnackBar(content: Text('Quitaste tu QR: ahora solo recibes efectivo')));
    } on ApiException catch (e) {
      mensajes.showSnackBar(SnackBar(content: Text(e.errorDe('imagen') ?? e.mensaje)));
    } finally {
      if (mounted) setState(() => _quitando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final qr = widget.negocio.qrCobro;

    return Pantalla(
      titulo: 'Cobro con QR',
      abajo: _editando
          ? Padding(
              padding: const EdgeInsets.all(AppEspacios.m),
              child: BotonPrincipal(
                key: const Key('guardar-qr-cobro'),
                texto: 'Guardar QR',
                icono: Icons.check,
                cargando: _guardando,
                onPressed: _guardar,
              ),
            )
          : null,
      child: ListView(
        padding: const EdgeInsets.all(AppEspacios.m),
        children: [
          Card(
            key: const Key('como-funciona-qr'),
            color: c.secondaryContainer,
            child: ListTile(
              leading: Icon(Icons.info_outline, color: c.onSecondaryContainer),
              title: Text(
                'Así funciona',
                style: TextStyle(color: c.onSecondaryContainer, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Tus clientes te pagan directo a tu cuenta con este QR y te envían el comprobante. Tú revisas en tu '
                'banco que el dinero llegó y lo confirmas en el pedido: así queda aceptado. MDR Market no recibe '
                'el dinero.',
                style: TextStyle(color: c.onSecondaryContainer),
              ),
            ),
          ),
          const SizedBox(height: AppEspacios.m),
          if (qr != null && !_editando) ...[
            const TituloSeccion('Tu QR de cobro', Icons.qr_code_2),
            ImagenPago(
              key: const Key('mi-qr-cobro'),
              imagen: ref.watch(miQrCobroProvider((negocioId: widget.negocio.id, actualizado: qr.actualizado))),
              alto: 260,
              fondoBlanco: true,
              descripcion: 'Tu QR de cobro',
              alReintentar: () =>
                  ref.invalidate(miQrCobroProvider((negocioId: widget.negocio.id, actualizado: qr.actualizado))),
            ),
            const SizedBox(height: AppEspacios.s),
            Card(
              child: ListTile(
                key: const Key('titular-qr-cobro'),
                leading: const Icon(Icons.account_balance_outlined),
                title: Text('A nombre de ${qr.titular}'),
                subtitle: Text(
                  [?qr.banco, if (qr.actualizado != null) 'Subido ${Formato.hace(qr.actualizado)}'].join(' · '),
                ),
              ),
            ),
            const SizedBox(height: AppEspacios.s),
            OutlinedButton.icon(
              key: const Key('cambiar-qr'),
              onPressed: _quitando ? null : () => setState(() => _editando = true),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Cambiar QR'),
            ),
            TextButton.icon(
              key: const Key('quitar-qr'),
              style: TextButton.styleFrom(foregroundColor: c.error),
              onPressed: _quitando ? null : _quitar,
              icon: const Icon(Icons.qr_code_2),
              label: const Text('Dejar de recibir pagos con QR'),
            ),
          ] else ...[
            TituloSeccion(qr == null ? 'Sube tu QR de cobro' : 'Cambiar tu QR', Icons.qr_code_2),
            Text(
              'En la app de tu banco busca «Cobrar con QR» o «Mi QR», guarda la imagen y súbela aquí completa, '
              'sin recortar. Usa un QR sin monto fijo: cada pedido tiene su total.',
              style: textos.bodySmall,
            ),
            const SizedBox(height: AppEspacios.s),
            Semantics(
              button: true,
              label: _imagen == null ? 'Elegir la imagen del QR' : 'Cambiar la imagen del QR',
              child: InkWell(
                key: const Key('elegir-qr-cobro'),
                borderRadius: BorderRadius.circular(16),
                onTap: _guardando ? null : _elegir,
                child: Container(
                  height: 220,
                  padding: const EdgeInsets.all(AppEspacios.s),
                  decoration: BoxDecoration(
                    color: _imagen == null ? c.surfaceContainerHighest : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.outlineVariant),
                  ),
                  child: _imagen == null
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_photo_alternate_outlined, size: 40, color: c.primary),
                            const SizedBox(height: AppEspacios.xs),
                            const Text('Elegir la imagen del QR'),
                          ],
                        )
                      : Image.memory(_imagen!.bytes, fit: BoxFit.contain, excludeFromSemantics: true),
                ),
              ),
            ),
            const SizedBox(height: AppEspacios.m),
            TextField(
              key: const Key('campo-titular'),
              controller: _titular,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'A nombre de quién sale',
                helperText: 'Como aparece en tu banco: el cliente lo compara antes de pagar.',
                helperMaxLines: 2,
                errorText: _errorTitular,
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: AppEspacios.s),
            TextField(
              key: const Key('campo-banco'),
              controller: _banco,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Banco (opcional)',
                prefixIcon: Icon(Icons.account_balance_outlined),
              ),
            ),
            Text(
              'El QR tiene que ser de una cuenta a tu nombre o de tu negocio.',
              style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
            if (_error != null) ...[const SizedBox(height: AppEspacios.s), AvisoError(_error!)],
            if (qr != null)
              TextButton(
                onPressed: _guardando
                    ? null
                    : () => setState(() {
                        _editando = false;
                        _imagen = null;
                        _error = null;
                        _errorTitular = null;
                      }),
                child: const Text('Cancelar'),
              ),
          ],
        ],
      ),
    );
  }
}
