import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_movimiento.dart';
import '../../catalogo/domain/producto.dart';
import '../../catalogo/domain/tienda.dart';
import 'favoritos_controller.dart';

/// Rojo del corazón lleno (se ve bien en el tema claro y en el oscuro).
const rojoFavorito = Color(0xFFE53935);

/// Corazón para guardar una tienda o un producto en "Mis favoritos" (o
/// quitarlo). Avisa con un mensaje: "Ver" lleva a la lista y "Deshacer" lo
/// vuelve a guardar.
class BotonFavorito extends ConsumerWidget {
  const BotonFavorito.tienda(Tienda this.tienda, {super.key, this.sobreFoto = false}) : producto = null;

  const BotonFavorito.producto(Producto this.producto, {super.key, this.sobreFoto = false}) : tienda = null;

  final Tienda? tienda;
  final Producto? producto;

  /// Encima de una foto: chico y con un círculo blanco detrás para que se vea.
  final bool sobreFoto;

  String get _nombre => tienda?.nombre ?? producto!.nombre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritos = ref.watch(favoritosProvider).value;
    final guardado =
        favoritos != null &&
        (tienda != null ? favoritos.tieneTienda(tienda!.id) : favoritos.tieneProducto(producto!.id));

    final corazon = AnimatedSwitcher(
      duration: AppMovimiento.normal,
      transitionBuilder: (hijo, animacion) => ScaleTransition(scale: animacion, child: hijo),
      child: Icon(
        guardado ? Icons.favorite : Icons.favorite_border,
        key: ValueKey(guardado),
        size: sobreFoto ? 20 : null,
        color: guardado ? rojoFavorito : (sobreFoto ? Colors.black87 : null),
      ),
    );

    return IconButton(
      key: Key(tienda != null ? 'favorito-tienda-${tienda!.id}' : 'favorito-producto-${producto!.id}'),
      tooltip: guardado ? 'Quitar de favoritos' : 'Guardar en favoritos',
      // Mientras se cargan los favoritos todavía no se sabe si está guardado.
      onPressed: favoritos == null ? null : () => _alternar(context, ref),
      style: sobreFoto
          ? IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.9),
              minimumSize: const Size(36, 36),
              padding: EdgeInsets.zero,
            )
          : null,
      icon: corazon,
    );
  }

  Future<void> _alternar(BuildContext context, WidgetRef ref) async {
    final mensajero = ScaffoldMessenger.of(context);
    final router = GoRouter.maybeOf(context);
    final control = ref.read(favoritosProvider.notifier);
    Future<bool> alternar() => tienda != null ? control.alternarTienda(tienda!) : control.alternarProducto(producto!);

    try {
      final guardado = await alternar();
      mensajero
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(guardado ? '$_nombre está en tus favoritos' : 'Quitaste $_nombre de tus favoritos'),
            action: guardado
                ? (router == null ? null : SnackBarAction(label: 'Ver', onPressed: () => router.push('/favoritos')))
                : SnackBarAction(label: 'Deshacer', onPressed: () => alternar().ignore()),
          ),
        );
    } on ApiException catch (e) {
      mensajero
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }
}
