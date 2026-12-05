import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../catalogo/presentation/widgets/tarjetas_catalogo.dart';
import '../domain/favoritos.dart';
import 'boton_favorito.dart';
import 'favoritos_controller.dart';

/// "Mis favoritos": las tiendas y los productos guardados con el corazón.
/// Tocar el corazón de uno lo quita de la lista (con "Deshacer").
class FavoritosScreen extends ConsumerWidget {
  const FavoritosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritos = ref.watch(favoritosProvider);

    return Pantalla(
      titulo: 'Mis favoritos',
      anchoMaximo: 1100,
      child: favoritos.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => VistaError(error: e, alReintentar: () => ref.invalidate(favoritosProvider)),
        data: (f) => RefreshIndicator(
          onRefresh: () => ref.refresh(favoritosProvider.future),
          child: f.vacio ? const _SinFavoritos() : _Lista(favoritos: f),
        ),
      ),
    );
  }
}

class _SinFavoritos extends StatelessWidget {
  const _SinFavoritos();

  @override
  Widget build(BuildContext context) {
    // Con ListView se puede deslizar para recargar aunque no haya nada.
    return ListView(
      children: [
        const SizedBox(height: AppEspacios.xl),
        EstadoVacio(
          icono: Icons.favorite_border,
          titulo: 'Todavía no tienes favoritos',
          texto: 'Toca el corazón de una tienda o de un producto para guardarlo aquí.',
          accion: FilledButton.icon(
            onPressed: () => context.push('/tiendas'),
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('Ver tiendas'),
          ),
        ),
      ],
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista({required this.favoritos});

  final Favoritos favoritos;

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final tiendas = favoritos.tiendas;
    final productos = favoritos.productos;

    Widget titulo(String texto) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(AppEspacios.m, AppEspacios.m, AppEspacios.m, AppEspacios.s),
      sliver: SliverToBoxAdapter(child: Text(texto, style: textos.titleMedium)),
    );

    return CustomScrollView(
      slivers: [
        if (tiendas.isNotEmpty) ...[
          titulo('Tiendas (${tiendas.length})'),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppEspacios.m),
            sliver: SliverList.builder(
              itemCount: tiendas.length,
              itemBuilder: (context, i) => TarjetaTienda(
                tienda: tiendas[i],
                alTocar: () => context.push('/tienda/${tiendas[i].id}'),
                alFinal: BotonFavorito.tienda(tiendas[i]),
              ),
            ),
          ),
        ],
        if (productos.isNotEmpty) ...[
          titulo('Productos (${productos.length})'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppEspacios.m, 0, AppEspacios.m, AppEspacios.xl),
            sliver: SliverLayoutBuilder(
              builder: (context, limites) {
                final columnas = columnasPara(limites.crossAxisExtent);
                return SliverGrid(
                  // Igual que la grilla del catálogo: foto 4:3 + el texto (que crece con la letra).
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columnas,
                    mainAxisSpacing: AppEspacios.m - 4,
                    crossAxisSpacing: AppEspacios.m - 4,
                    mainAxisExtent:
                        (limites.crossAxisExtent - (columnas - 1) * 12) / columnas * 3 / 4 +
                        MediaQuery.textScalerOf(context).scale(122),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => TarjetaProducto(
                      prefijoClave: 'favorito',
                      producto: productos[i],
                      alTocar: () => context.push('/producto/${productos[i].id}'),
                      sobreFoto: BotonFavorito.producto(productos[i], sobreFoto: true),
                    ),
                    childCount: productos.length,
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
