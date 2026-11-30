import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/core/network/api_exception.dart';
import 'package:mdrmarket/core/storage/preferencias.dart';
import 'package:mdrmarket/core/storage/token_storage.dart';
import 'package:mdrmarket/features/auth/data/auth_repository.dart';
import 'package:mdrmarket/features/auth/domain/usuario.dart';
import 'package:mdrmarket/features/auth/presentation/auth_controller.dart';
import 'package:mdrmarket/features/carrito/presentation/carrito_controller.dart';
import 'package:mdrmarket/features/catalogo/data/catalogo_repository.dart';
import 'package:mdrmarket/features/catalogo/domain/producto.dart';

import 'falsos.dart';

/// Sesión de prueba: el usuario con el que se abre la app.
class _Sesion extends AuthController {
  _Sesion(this._usuario);

  final Usuario _usuario;

  @override
  Future<Usuario?> build() async => _usuario;

  void cambiarA(Usuario usuario) => state = AsyncData(usuario);
}

class _TokenFalso implements TokenStorage {
  @override
  Future<String?> leer() async => 'token';
  @override
  Future<void> guardar(String token) async {}
  @override
  Future<void> borrar() async {}
}

/// Catálogo falso: solo responde el detalle de los productos que se le dan.
class _Catalogo extends CatalogoRepository {
  _Catalogo(this.datos, {this.sinInternet = false}) : super(Dio());

  final Map<int, Producto> datos;
  final bool sinInternet;
  final pedidos = <int>[];

  @override
  Future<ProductoDetalle> producto(int id) async {
    pedidos.add(id);
    if (sinInternet) throw ApiException('No se pudo conectar con el servidor.');
    final p = datos[id];
    if (p == null) throw ApiException('No encontrado.', statusCode: 404);
    return ProductoDetalle(producto: p);
  }
}

Usuario _usuario(int id) =>
    Usuario(id: id, nombre: 'U$id', email: 'u$id@correo.com', vistas: const [Vista.cliente], vistaGuardada: 'cliente');

Future<void> _reposo() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// El carrito se guarda en el teléfono por usuario. "Cerrar la app" = crear
/// otro contenedor de providers con las mismas preferencias.
void main() {
  late PreferenciasEnMemoria prefs;

  setUp(() => prefs = PreferenciasEnMemoria());

  /// Abre la app: espera la sesión, arranca el carrito y deja terminar lo asíncrono.
  Future<ProviderContainer> abrir({
    Usuario? usuario,
    Map<int, Producto>? catalogo,
    bool sinInternet = false,
    _Catalogo? repo,
  }) async {
    final contenedor = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        preferenciasProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(() => _Sesion(usuario ?? _usuario(1))),
        catalogoRepositoryProvider.overrideWithValue(
          repo ?? _Catalogo(catalogo ?? {pollo.id: pollo, papas.id: papas}, sinInternet: sinInternet),
        ),
        authRepositoryProvider.overrideWithValue(
          AuthRepository(
            Dio(BaseOptions(baseUrl: 'http://api.falsa'))
              ..interceptors.add(
                InterceptorsWrapper(
                  onRequest: (o, h) => h.resolve(Response(requestOptions: o, statusCode: 200, data: {})),
                ),
              ),
            _TokenFalso(),
          ),
        ),
      ],
    );
    addTearDown(contenedor.dispose);
    await contenedor.read(authControllerProvider.future);
    contenedor.read(carritoProvider);
    await _reposo();
    return contenedor;
  }

  String guardadoDe(Producto producto, int cantidad, DateTime fecha) => jsonEncode({
    'guardado': fecha.toIso8601String(),
    'carrito': {
      'negocio': polleria.toJson(),
      'items': [
        {'producto': producto.toJson(), 'cantidad': cantidad, 'notas': null},
      ],
    },
  });

  const clave = 'carrito_u1';

  test('el carrito se guarda y se recupera para el mismo usuario al reabrir la app', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier)
      ..agregar(pollo, 2)
      ..notas(pollo.id, 'sin ají');
    await _reposo();
    final guardado = jsonDecode(prefs.datos[clave]!) as Map<String, dynamic>;
    expect(DateTime.tryParse(guardado['guardado'] as String), isNotNull);

    final segunda = await abrir(); // se cerró y se volvió a abrir la app
    final carrito = segunda.read(carritoProvider)!;
    expect(carrito.negocio.id, polleria.id);
    expect(carrito.cantidadDe(pollo.id), 2);
    expect(carrito.items.single.notas, 'sin ají');
    expect(carrito.items.single.producto.precioFinal, 28);
    expect(segunda.read(avisoCarritoProvider), isNull); // nada cambió: sin aviso
  });

  test('otro usuario no ve el carrito guardado', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier).agregar(pollo, 1);
    await _reposo();

    final otro = await abrir(usuario: _usuario(2));
    expect(otro.read(carritoProvider), isNull);
    expect(prefs.datos.containsKey('carrito_u2'), isFalse);
    expect(prefs.datos.containsKey(clave), isTrue); // el del primero sigue ahí
  });

  test('un carrito de hace 8 días se ignora', () async {
    prefs.datos[clave] = guardadoDe(pollo, 1, DateTime.now().subtract(const Duration(days: 8)));
    final contenedor = await abrir();
    expect(contenedor.read(carritoProvider), isNull);
    expect(prefs.datos.containsKey(clave), isFalse);
  });

  test('un carrito de hace 6 días sí se recupera', () async {
    prefs.datos[clave] = guardadoDe(pollo, 1, DateTime.now().subtract(const Duration(days: 6)));
    final contenedor = await abrir();
    expect(contenedor.read(carritoProvider)!.cantidadDe(pollo.id), 1);
  });

  for (final dano in [
    '{esto no es json',
    '[]',
    '{"guardado":"ayer","carrito":{}}',
    '{"guardado":"2026-11-29T10:00:00","carrito":{"items":3}}',
  ]) {
    test('un carrito dañado ($dano) se ignora sin romper la app', () async {
      prefs.datos[clave] = dano;
      final contenedor = await abrir();
      expect(contenedor.read(carritoProvider), isNull);
      // Y se puede seguir usando.
      contenedor.read(carritoProvider.notifier).agregar(papas, 1);
      expect(contenedor.read(carritoProvider)!.unidades, 1);
    });
  }

  test('lo que ya no existe se quita, la cantidad se ajusta al stock y se avisa', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier)
      ..agregar(pollo, 7) // en ese momento había 8
      ..agregar(papas, 1);
    await _reposo();

    // Hoy: el pollo tiene 3 en stock a otro precio y las papas ya no existen.
    const polloHoy = Producto(
      id: 10,
      nombre: 'Pollo a la broaster',
      precio: 35,
      precioFinal: 30,
      stock: 3,
      negocio: polleria,
    );
    final segunda = await abrir(catalogo: {polloHoy.id: polloHoy});
    final carrito = segunda.read(carritoProvider)!;
    expect(carrito.items.length, 1);
    expect(carrito.items.single.producto.id, pollo.id);
    expect(carrito.items.single.cantidad, 3);
    expect(carrito.items.single.producto.precioFinal, 30);
    expect(segunda.read(avisoCarritoProvider), 'Algunos productos de tu carrito ya no están disponibles');
    // Lo actualizado también queda guardado.
    final guardado = jsonDecode(prefs.datos[clave]!) as Map<String, dynamic>;
    expect(((guardado['carrito'] as Map)['items'] as List).length, 1);
  });

  test('un producto agotado se quita y, si no queda nada, el carrito queda vacío', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier).agregar(papas, 1);
    await _reposo();

    const agotado = Producto(id: 11, nombre: 'Papas fritas', precio: 12, precioFinal: 12, stock: 0, negocio: polleria);
    final segunda = await abrir(catalogo: {agotado.id: agotado});
    expect(segunda.read(carritoProvider), isNull);
    expect(segunda.read(avisoCarritoProvider), isNotNull);
    expect(prefs.datos.containsKey(clave), isFalse);
  });

  test('si solo cambió un precio, el aviso habla de precios', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier).agregar(papas, 2);
    await _reposo();

    const caras = Producto(id: 11, nombre: 'Papas fritas', precio: 15, precioFinal: 15, negocio: polleria);
    final segunda = await abrir(catalogo: {caras.id: caras});
    expect(segunda.read(carritoProvider)!.subtotal, 30);
    expect(segunda.read(avisoCarritoProvider), 'Actualizamos los precios de tu carrito');
  });

  test('un negocio cerrado no rompe el carrito', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier).agregar(papas, 1);
    await _reposo();

    const cerrado = NegocioResumen(id: 5, nombre: 'Pollos Marta', abierto: false);
    const papasCerrado = Producto(id: 11, nombre: 'Papas fritas', precio: 12, precioFinal: 12, negocio: cerrado);
    final segunda = await abrir(catalogo: {papasCerrado.id: papasCerrado});
    final carrito = segunda.read(carritoProvider)!;
    expect(carrito.unidades, 1);
    expect(carrito.negocio.abierto, isFalse);
  });

  test('sin internet se queda el carrito guardado tal cual', () async {
    final primera = await abrir();
    primera.read(carritoProvider.notifier).agregar(pollo, 2);
    await _reposo();

    final repo = _Catalogo({}, sinInternet: true);
    final segunda = await abrir(repo: repo);
    expect(repo.pedidos, [pollo.id]); // lo intentó
    expect(segunda.read(carritoProvider)!.cantidadDe(pollo.id), 2);
    expect(segunda.read(avisoCarritoProvider), isNull);
  });

  test('cerrar sesión borra el carrito guardado de esa persona (y solo el suyo)', () async {
    prefs.datos['carrito_u2'] = 'del otro usuario';
    final contenedor = await abrir();
    contenedor.read(carritoProvider.notifier).agregar(pollo, 1);
    await _reposo();
    expect(prefs.datos.containsKey(clave), isTrue);

    await contenedor.read(authControllerProvider.notifier).logout();
    await _reposo();
    expect(prefs.datos.containsKey(clave), isFalse);
    expect(prefs.datos['carrito_u2'], 'del otro usuario');
    expect(contenedor.read(carritoProvider), isNull); // y en pantalla tampoco
  });

  test('al hacer el pedido se vacía el carrito y también la copia guardada', () async {
    final contenedor = await abrir();
    contenedor.read(carritoProvider.notifier).agregar(pollo, 2);
    await _reposo();
    expect(prefs.datos.containsKey(clave), isTrue);

    // El checkout llama a vaciar() cuando el servidor acepta el pedido.
    contenedor.read(carritoProvider.notifier).vaciar();
    await _reposo();
    expect(contenedor.read(carritoProvider), isNull);
    expect(prefs.datos.containsKey(clave), isFalse);

    final reabierta = await abrir();
    expect(reabierta.read(carritoProvider), isNull);
  });

  test('si cambia la cuenta, el carrito de la anterior no pasa a la nueva (y se guarda aparte)', () async {
    final contenedor = await abrir();
    contenedor.read(carritoProvider.notifier).agregar(pollo, 1);
    await _reposo();
    expect(contenedor.read(carritoProvider)!.unidades, 1);

    // Entra otra cuenta en la misma app abierta.
    (contenedor.read(authControllerProvider.notifier) as _Sesion).cambiarA(_usuario(2));
    await _reposo();
    expect(contenedor.read(carritoProvider), isNull);
    contenedor.read(carritoProvider.notifier).agregar(papas, 1);
    await _reposo();
    final u1 = jsonDecode(prefs.datos['carrito_u1']!) as Map<String, dynamic>;
    final u2 = jsonDecode(prefs.datos['carrito_u2']!) as Map<String, dynamic>;
    expect(((u1['carrito'] as Map)['items'] as List).single['producto']['id'], pollo.id);
    expect(((u2['carrito'] as Map)['items'] as List).single['producto']['id'], papas.id);
  });
}
