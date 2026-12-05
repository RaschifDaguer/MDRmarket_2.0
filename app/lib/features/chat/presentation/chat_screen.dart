import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato/formato.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../data/chat_repository.dart';
import '../domain/chat.dart';

/// Chat del pedido entre el cliente, la tienda y el repartidor que lo lleva.
/// Mientras está abierta, la pantalla trae los mensajes nuevos cada 3 segundos
/// (así quedan leídos y no llega la notificación push de algo que ya se vio).
/// Cuando el pedido termina, queda solo para leer.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.pedidoId});

  final int pedidoId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  /// Lo mismo que acepta la API.
  static const _largoMaximo = 500;

  final _texto = TextEditingController();
  final _mensajes = <MensajeChat>[];
  Chat? _chat;
  Object? _error;
  bool _pidiendo = false;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final chat = await ref.read(chatRepositoryProvider).chat(widget.pedidoId);
      if (!mounted) return;
      setState(() {
        _chat = chat;
        _mensajes
          ..clear()
          ..addAll(chat.mensajes);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Solo los mensajes nuevos (cada pocos segundos).
  Future<void> _actualizar() async {
    if (_pidiendo || _chat == null) return;
    _pidiendo = true;
    try {
      final nuevo = await ref.read(chatRepositoryProvider).chat(widget.pedidoId, despues: _mensajes.lastOrNull?.id);
      if (mounted) {
        setState(() {
          _chat = nuevo;
          _agregar(nuevo.mensajes);
        });
      }
    } catch (_) {
      // Sin internet un momento: se vuelve a intentar en la próxima vuelta.
    } finally {
      _pidiendo = false;
    }
  }

  /// Suma mensajes sin repetir (el mío puede volver también en la actualización).
  void _agregar(Iterable<MensajeChat> nuevos) {
    final ids = {for (final m in _mensajes) m.id};
    _mensajes
      ..addAll(nuevos.where((m) => ids.add(m.id)))
      ..sort((a, b) => a.id.compareTo(b.id));
  }

  Future<void> _enviar() async {
    final texto = _texto.text.trim();
    if (texto.isEmpty || _enviando) return;
    setState(() => _enviando = true);
    try {
      final mensaje = await ref.read(chatRepositoryProvider).enviar(widget.pedidoId, texto);
      _texto.clear();
      if (mounted) setState(() => _agregar([mensaje]));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.errorDe('texto') ?? e.mensaje)));
      }
      // Ej. el pedido justo terminó: se muestra "solo para leer".
      unawaited(_actualizar());
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = 'Chat del pedido #${widget.pedidoId}';
    final chat = _chat;
    final error = _error;

    if (chat == null) {
      return Pantalla(
        titulo: titulo,
        child: switch (error) {
          null => const Center(child: CircularProgressIndicator()),
          // Ej. el repartidor soltó el pedido y tocó un aviso viejo.
          ApiException(statusCode: 404) => const EstadoVacio(
            key: Key('chat-sin-acceso'),
            icono: Icons.lock_outline,
            titulo: 'No puedes ver este chat',
            texto: 'Solo lo ven el cliente, la tienda y el repartidor que lleva el pedido.',
          ),
          _ => VistaError(error: error, alReintentar: _cargar),
        },
      );
    }

    return ActualizacionAutomatica(
      cada: const Duration(seconds: 3),
      alActualizar: () {
        if (_chat?.abierto ?? false) _actualizar();
      },
      child: Pantalla(
        titulo: titulo,
        child: Column(
          children: [
            _Cabecera(chat: chat),
            Expanded(
              child: _mensajes.isEmpty
                  ? _SinMensajes(chat: chat)
                  : _Mensajes(mensajes: _mensajes, vistoHasta: chat.vistoHasta),
            ),
            if (chat.abierto)
              _Campo(texto: _texto, enviando: _enviando, alEnviar: _enviar, largoMaximo: _largoMaximo)
            else
              const _SoloLectura(),
          ],
        ),
      ),
    );
  }
}

/// Con quién se habla y quién más lo lee.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.chat});

  final Chat chat;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppEspacios.m, AppEspacios.s, AppEspacios.m, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chat.conQuien.isNotEmpty)
            Text(
              'Con ${chat.conQuien}',
              key: const Key('chat-con-quien'),
              style: textos.titleSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          Text(
            'Solo lo ven el cliente, la tienda y el repartidor de este pedido.',
            style: textos.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
          const Divider(height: AppEspacios.m),
        ],
      ),
    );
  }
}

class _SinMensajes extends StatelessWidget {
  const _SinMensajes({required this.chat});

  final Chat chat;

  @override
  Widget build(BuildContext context) {
    final sugerencia = switch (chat.miRol) {
      'comerciante' => 'Escríbele al cliente si falta algún producto o hay un cambio.',
      'repartidor' => 'Escríbele al cliente si no encuentras la dirección.',
      _ => 'Escríbele a la tienda (y al repartidor cuando lo tome). Ej.: «Toquen el timbre, por favor».',
    };
    // Con el teclado abierto queda poco alto: se puede deslizar en vez de desbordarse.
    return LayoutBuilder(
      builder: (context, medidas) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: medidas.maxHeight),
          child: EstadoVacio(
            key: const Key('chat-vacio'),
            icono: Icons.chat_bubble_outline,
            titulo: chat.abierto ? 'Todavía no hay mensajes' : 'No hubo mensajes en este pedido',
            texto: chat.abierto ? sugerencia : null,
          ),
        ),
      ),
    );
  }
}

/// Los mensajes, del más viejo (arriba) al más nuevo (abajo). La lista va
/// "al revés" para que lo nuevo quede siempre a la vista, junto al campo.
class _Mensajes extends StatelessWidget {
  const _Mensajes({required this.mensajes, required this.vistoHasta});

  final List<MensajeChat> mensajes;
  final int vistoHasta;

  @override
  Widget build(BuildContext context) {
    final ultimoMio = mensajes.lastWhere((m) => m.mio, orElse: () => mensajes.first);
    return LayoutBuilder(
      builder: (context, medidas) => ListView.builder(
        key: const Key('lista-mensajes'),
        reverse: true,
        padding: const EdgeInsets.fromLTRB(AppEspacios.m, AppEspacios.xs, AppEspacios.m, AppEspacios.s),
        itemCount: mensajes.length,
        itemBuilder: (context, i) {
          final indice = mensajes.length - 1 - i;
          final m = mensajes[indice];
          final anterior = indice > 0 ? mensajes[indice - 1] : null;
          // El nombre va solo al empezar una seguidilla de la misma persona.
          final seguido = anterior != null && anterior.mio == m.mio && anterior.autor == m.autor;
          return _Burbuja(
            mensaje: m,
            mostrarAutor: !m.mio && !seguido,
            separado: !seguido,
            anchoMaximo: medidas.maxWidth * 0.8,
            estado: m.mio && m.id == ultimoMio.id ? (m.id <= vistoHasta ? 'Visto' : 'Enviado') : null,
          );
        },
      ),
    );
  }
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({
    required this.mensaje,
    required this.mostrarAutor,
    required this.separado,
    required this.anchoMaximo,
    this.estado,
  });

  final MensajeChat mensaje;
  final bool mostrarAutor;
  final bool separado;
  final double anchoMaximo;

  /// "Enviado" o "Visto", solo en mi último mensaje.
  final String? estado;

  static const _roles = {'cliente': 'Cliente', 'comerciante': 'Tienda', 'repartidor': 'Repartidor'};

  /// "14:32" si es de hoy; si no, con la fecha.
  static String _hora(DateTime? f) {
    if (f == null) return '';
    final local = f.toLocal();
    final hoy = DateTime.now();
    if (local.year == hoy.year && local.month == hoy.month && local.day == hoy.day) {
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    return Formato.fechaHora(local);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final m = mensaje;
    final colorRol = switch (m.rol) {
      'comerciante' => c.tertiary,
      'repartidor' => c.secondary,
      _ => c.primary,
    };
    final rol = _roles[m.rol];
    final autor = rol == null || m.autor.startsWith('Repartidor') ? m.autor : '${m.autor} · $rol';
    const radio = Radius.circular(18);
    const pico = Radius.circular(4);

    return Padding(
      padding: EdgeInsets.only(top: separado ? AppEspacios.s : 2),
      child: Align(
        alignment: m.mio ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: anchoMaximo),
          child: Column(
            crossAxisAlignment: m.mio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (mostrarAutor)
                Padding(
                  padding: const EdgeInsets.only(left: AppEspacios.s + 4, bottom: 2),
                  child: Text(
                    autor,
                    style: textos.labelMedium?.copyWith(color: colorRol, fontWeight: FontWeight.w700),
                  ),
                ),
              GestureDetector(
                // Un toque largo copia el mensaje (ej. una dirección o un número).
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: m.texto));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mensaje copiado')));
                },
                child: Container(
                  key: Key('mensaje-${m.id}'),
                  padding: const EdgeInsets.symmetric(horizontal: AppEspacios.s + 6, vertical: AppEspacios.s + 2),
                  decoration: BoxDecoration(
                    color: m.mio ? c.primary : c.surfaceContainerHighest,
                    borderRadius: BorderRadius.only(
                      topLeft: radio,
                      topRight: radio,
                      bottomLeft: m.mio ? radio : pico,
                      bottomRight: m.mio ? pico : radio,
                    ),
                  ),
                  child: Text(m.texto, style: textos.bodyMedium?.copyWith(color: m.mio ? c.onPrimary : c.onSurface)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppEspacios.xs, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_hora(m.fecha), style: textos.labelSmall?.copyWith(color: c.onSurfaceVariant)),
                    if (estado != null) ...[
                      const SizedBox(width: AppEspacios.xs),
                      Icon(
                        estado == 'Visto' ? Icons.done_all : Icons.check,
                        size: 14,
                        color: estado == 'Visto' ? c.primary : c.onSurfaceVariant,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        estado!,
                        key: const Key('estado-ultimo-mensaje'),
                        style: textos.labelSmall?.copyWith(color: c.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Donde se escribe. Enter (o el botón) envía.
class _Campo extends StatelessWidget {
  const _Campo({required this.texto, required this.enviando, required this.alEnviar, required this.largoMaximo});

  final TextEditingController texto;
  final bool enviando;
  final VoidCallback alEnviar;
  final int largoMaximo;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppEspacios.m, AppEspacios.xs, AppEspacios.s, AppEspacios.s),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('campo-mensaje'),
                controller: texto,
                minLines: 1,
                maxLines: 4,
                maxLength: largoMaximo,
                // El contador recién aparece cerca del límite.
                buildCounter: (context, {required currentLength, required isFocused, required maxLength}) =>
                    currentLength > largoMaximo - 100 ? Text('$currentLength/$maxLength') : null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                decoration: const InputDecoration(hintText: 'Escribe un mensaje', isDense: true),
                // Sigue con el teclado abierto después de enviar.
                onEditingComplete: () {},
                onSubmitted: (_) => alEnviar(),
              ),
            ),
            const SizedBox(width: AppEspacios.s),
            ListenableBuilder(
              listenable: texto,
              builder: (context, _) => IconButton.filled(
                key: const Key('enviar-mensaje'),
                tooltip: 'Enviar',
                onPressed: enviando || texto.text.trim().isEmpty ? null : alEnviar,
                icon: enviando
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoloLectura extends StatelessWidget {
  const _SoloLectura();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      key: const Key('chat-solo-lectura'),
      width: double.infinity,
      color: c.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppEspacios.m),
          child: Row(
            children: [
              Icon(Icons.lock_outline, color: c.onSurfaceVariant),
              const SizedBox(width: AppEspacios.s),
              Expanded(
                child: Text(
                  'Este pedido terminó: el chat queda solo para leer.',
                  style: TextStyle(color: c.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
