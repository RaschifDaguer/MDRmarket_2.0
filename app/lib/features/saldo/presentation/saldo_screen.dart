import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../repartidor/presentation/pedido_actual_screen.dart' show abrirEnlaceProvider;
import '../data/saldo_repository.dart';
import '../domain/saldo.dart';

/// "Saldo MDR": cuánto tiene, cómo se gana (invitar a un amigo, el vuelto de
/// cada pedido), su código para invitar, el código de quien lo invitó y los
/// movimientos. El saldo se usa al confirmar un pedido ("Usar mi saldo").
class SaldoScreen extends ConsumerWidget {
  const SaldoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Pantalla(
    titulo: 'Saldo MDR',
    child: ref
        .watch(saldoProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(saldoProvider)),
          data: (saldo) => _Contenido(saldo: saldo),
        ),
  );
}

class _Contenido extends ConsumerWidget {
  const _Contenido({required this.saldo});

  final SaldoMdr saldo;

  Future<void> _invitar(BuildContext context, WidgetRef ref) async {
    final mensajes = ScaffoldMessenger.of(context);
    final ok = await ref.read(abrirEnlaceProvider)(Uri.https('wa.me', '/', {'text': saldo.mensajeInvitacion}));
    if (!ok) {
      mensajes.showSnackBar(
        const SnackBar(content: Text('No se pudo abrir WhatsApp. Copia tu código y envíaselo a tu amigo.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final minimo = saldo.compraMinimaInvitacion > 0 ? ' de ${_bs(saldo.compraMinimaInvitacion)} o más' : '';

    return RefreshIndicator(
      onRefresh: () => ref.refresh(saldoProvider.future),
      child: ListView(
        key: const Key('lista-saldo'),
        padding: const EdgeInsets.all(AppEspacios.m),
        children: [
          Card(
            key: const Key('saldo-actual'),
            color: c.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(AppEspacios.l),
              child: Column(
                children: [
                  Text('Tu saldo', style: textos.titleSmall?.copyWith(color: c.onPrimaryContainer)),
                  const SizedBox(height: AppEspacios.xs),
                  Text(
                    Formato.bs(saldo.saldo),
                    style: textos.displaySmall?.copyWith(color: c.onPrimaryContainer, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: AppEspacios.s),
                  Text(
                    'Úsalo al pagar tus pedidos: en «Confirmar pedido» activa «Usar mi saldo».',
                    textAlign: TextAlign.center,
                    style: textos.bodySmall?.copyWith(color: c.onPrimaryContainer),
                  ),
                ],
              ),
            ),
          ),
          if (saldo.cashbackPct > 0) ...[
            const SizedBox(height: AppEspacios.s),
            Card(
              key: const Key('como-gana-vuelto'),
              child: ListTile(
                leading: const Icon(Icons.savings_outlined),
                title: Text('Vuelto del ${_pct(saldo.cashbackPct)} %'),
                subtitle: const Text('De lo que pagas en productos, cada vez que recibes un pedido.'),
              ),
            ),
          ],
          if (saldo.invitacionesActivas) ...[
            const SizedBox(height: AppEspacios.l),
            const TituloSeccion('Invita a un amigo', Icons.card_giftcard_outlined),
            Card(
              key: const Key('invitar-amigo'),
              child: Padding(
                padding: const EdgeInsets.all(AppEspacios.m),
                child: Column(
                  children: [
                    Text(
                      'Cuando tu amigo reciba su primer pedido$minimo, ganan ${_bs(saldo.bonoInvitacion)} '
                      'cada uno.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppEspacios.m),
                    Text('Tu código', style: textos.labelMedium?.copyWith(color: c.onSurfaceVariant)),
                    SelectableText(
                      saldo.codigo,
                      key: const Key('codigo-invitacion'),
                      style: textos.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(height: AppEspacios.m),
                    BotonPrincipal(
                      key: const Key('invitar-whatsapp'),
                      texto: 'Invitar por WhatsApp',
                      icono: Icons.share_outlined,
                      onPressed: () => _invitar(context, ref),
                    ),
                    const SizedBox(height: AppEspacios.s),
                    OutlinedButton.icon(
                      key: const Key('copiar-codigo'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: () async {
                        final mensajes = ScaffoldMessenger.of(context);
                        await Clipboard.setData(ClipboardData(text: saldo.codigo));
                        mensajes.showSnackBar(const SnackBar(content: Text('Código copiado')));
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copiar código'),
                    ),
                    if (saldo.invitados > 0) ...[
                      const SizedBox(height: AppEspacios.m),
                      Text(
                        '${saldo.invitados == 1 ? 'Invitaste a 1 amigo' : 'Invitaste a ${saldo.invitados} amigos'}'
                        ' · ganaste ${Formato.bs(saldo.ganadoInvitando)}',
                        key: const Key('resumen-invitados'),
                        style: textos.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (saldo.invitadoPor != null)
              Card(
                key: const Key('invitado-por'),
                child: ListTile(
                  leading: const Icon(Icons.handshake_outlined),
                  title: Text('Te invitó ${saldo.invitadoPor}'),
                  subtitle: Text('Ganan los dos cuando recibas tu primer pedido$minimo.'),
                ),
              )
            else if (saldo.puedePonerCodigo)
              const _PonerCodigo(),
          ],
          const SizedBox(height: AppEspacios.l),
          const TituloSeccion('Movimientos', Icons.receipt_long_outlined),
          if (saldo.movimientos.isEmpty)
            const Card(
              key: Key('sin-movimientos'),
              child: Padding(
                padding: EdgeInsets.all(AppEspacios.m),
                child: Text('Todavía no tienes movimientos. ¡Invita a un amigo para empezar!'),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (i, m) in saldo.movimientos.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    _Movimiento(movimiento: m),
                  ],
                ],
              ),
            ),
          const SizedBox(height: AppEspacios.m),
          Text(
            'El saldo MDR solo sirve para pagar productos en MDR Market: no se retira, no se transfiere y se pierde '
            'si eliminas tu cuenta. El envío se paga aparte.',
            key: const Key('aviso-saldo'),
            textAlign: TextAlign.center,
            style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: AppEspacios.xl),
        ],
      ),
    );
  }
}

/// "¿Te invitó alguien?": solo en cuentas nuevas (antes de recibir su primer pedido).
class _PonerCodigo extends ConsumerStatefulWidget {
  const _PonerCodigo();

  @override
  ConsumerState<_PonerCodigo> createState() => _PonerCodigoState();
}

class _PonerCodigoState extends ConsumerState<_PonerCodigo> {
  final _codigo = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    final mensajes = ScaffoldMessenger.of(context);
    try {
      final saldo = await ref.read(saldoRepositoryProvider).ponerInvitacion(_codigo.text);
      ref.invalidate(saldoProvider);
      mensajes.showSnackBar(SnackBar(content: Text('Listo: te invitó ${saldo.invitadoPor ?? 'un amigo'}')));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.errorDe('codigo') ?? e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('poner-codigo-invitacion'),
    child: Padding(
      padding: const EdgeInsets.all(AppEspacios.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('¿Te invitó alguien?', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppEspacios.s),
          TextField(
            key: const Key('campo-codigo-invitacion'),
            controller: _codigo,
            textCapitalization: TextCapitalization.characters,
            maxLength: 12,
            decoration: InputDecoration(
              labelText: 'Código de tu amigo',
              prefixIcon: const Icon(Icons.confirmation_number_outlined),
              errorText: _error,
            ),
            onChanged: (_) => setState(() {}),
          ),
          FilledButton(
            key: const Key('guardar-codigo-invitacion'),
            onPressed: _enviando || _codigo.text.trim().isEmpty ? null : _guardar,
            child: Text(_enviando ? 'Guardando…' : 'Usar este código'),
          ),
        ],
      ),
    ),
  );
}

class _Movimiento extends StatelessWidget {
  const _Movimiento({required this.movimiento});

  final MovimientoSaldo movimiento;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final m = movimiento;
    return ListTile(
      key: Key('movimiento-${m.id}'),
      leading: CircleAvatar(
        backgroundColor: m.entra ? c.primaryContainer : c.surfaceContainerHighest,
        child: Icon(
          m.entra ? Icons.south_west_rounded : Icons.north_east_rounded,
          color: m.entra ? c.onPrimaryContainer : c.onSurfaceVariant,
        ),
      ),
      title: Text(m.titulo),
      subtitle: Text([m.descripcion, if (m.fecha != null) Formato.fecha(m.fecha!.toLocal())].join('\n')),
      isThreeLine: m.fecha != null,
      trailing: Text(
        '${m.entra ? '+' : '−'}${Formato.bs(m.monto.abs())}',
        style: TextStyle(fontWeight: FontWeight.w700, color: m.entra ? c.primary : c.onSurfaceVariant),
      ),
    );
  }
}

/// "Bs 30,00" sin que se corte entre "Bs" y el número al pasar de línea.
String _bs(double valor) => Formato.bs(valor).replaceAll(' ', '\u00A0');

/// 2 -> "2", 2.5 -> "2,5".
String _pct(double valor) =>
    valor == valor.roundToDouble() ? valor.toStringAsFixed(0) : valor.toString().replaceAll('.', ',');
