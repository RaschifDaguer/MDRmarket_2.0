import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/app.dart';
import 'package:mdrmarket/core/network/api_exception.dart';
import 'package:mdrmarket/core/router/app_router.dart';
import 'package:mdrmarket/core/storage/preferencias.dart';
import 'package:mdrmarket/core/storage/token_storage.dart';
import 'package:mdrmarket/features/auth/domain/usuario.dart';
import 'package:mdrmarket/features/auth/presentation/auth_controller.dart';
import 'package:mdrmarket/features/carrito/data/carrito_guardado.dart';
import 'package:mdrmarket/features/comerciante/presentation/pestanas/mas_tab.dart';
import 'package:mdrmarket/features/cuenta/data/cuenta_repository.dart';
import 'package:mdrmarket/features/cuenta/presentation/cuenta_view.dart';
import 'package:mdrmarket/features/privacidad/data/privacidad_repository.dart';
import 'package:mdrmarket/features/privacidad/presentation/privacidad_screen.dart';
import 'package:mdrmarket/features/repartidor/presentation/cuenta_repartidor.dart';

import 'falsos.dart';

/// Recuperar contraseña, política de privacidad, cambiar contraseña y eliminar
/// la cuenta, con datos falsos (sin internet).

const privacidadDePrueba = Privacidad(
  version: '2026-11-25',
  actualizado: '25 de noviembre de 2026',
  resumen: 'Guardamos solo lo necesario para que tus pedidos lleguen.',
  secciones: [
    SeccionPrivacidad(
      titulo: '1. Qué datos guardamos',
      parrafos: ['Tu nombre, tu correo, tu carnet y tus direcciones de entrega.'],
    ),
    SeccionPrivacidad(
      titulo: '2. Cómo puedes borrarlos',
      parrafos: ['Desde Mi cuenta puedes eliminar tu cuenta y tus datos personales.'],
    ),
  ],
);

/// Token guardado en memoria (en las pruebas no hay almacenamiento seguro).
class _TokenEnMemoria implements TokenStorage {
  _TokenEnMemoria(this.token);

  String? token;

  @override
  Future<String?> leer() async => token;

  @override
  Future<void> guardar(String nuevo) async => token = nuevo;

  @override
  Future<void> borrar() async => token = null;
}

/// Sesión de prueba: con usuario, o sin nadie si [usuario] es null.
class _Sesion extends AuthController {
  _Sesion(this._usuario);

  final Usuario? _usuario;

  @override
  Future<Usuario?> build() async => _usuario;
}

/// Cuenta falsa: guarda lo que se le pide y puede contestar con errores de la API.
class _CuentaFalsa extends CuentaRepository {
  _CuentaFalsa() : super(Dio());

  final correosPedidos = <String>[];
  String codigoBueno = '654321';
  String passwordBuena = 'Actual123';
  String? errorEliminar; // campo con error al eliminar ('cuenta' o 'password')
  bool eliminada = false;
  String? passwordNueva;

  @override
  Future<void> recuperar(String email) async => correosPedidos.add(email);

  @override
  Future<void> restablecer({
    required String email,
    required String codigo,
    required String password,
    required String passwordConfirmacion,
  }) async {
    if (codigo != codigoBueno) {
      throw ApiException(
        'El código no es correcto.',
        statusCode: 422,
        errores: {
          'codigo': ['El código es incorrecto o ya venció.'],
        },
      );
    }
    passwordNueva = password;
  }

  @override
  Future<void> cambiarPassword({
    required String passwordActual,
    required String password,
    required String passwordConfirmacion,
  }) async {
    if (passwordActual != passwordBuena) {
      throw ApiException(
        'La contraseña actual no es correcta.',
        statusCode: 422,
        errores: {
          'password_actual': ['La contraseña actual no es correcta.'],
        },
      );
    }
    passwordNueva = password;
  }

  @override
  Future<void> eliminarCuenta(String password) async {
    final campo = errorEliminar;
    if (campo != null) {
      throw ApiException(
        'No se pudo.',
        statusCode: 422,
        errores: {
          campo: [
            campo == 'cuenta'
                ? 'Tienes pedidos en curso. Espera a que terminen para eliminar tu cuenta.'
                : 'La contraseña no es correcta.',
          ],
        },
      );
    }
    eliminada = true;
  }
}

void main() {
  late _CuentaFalsa cuenta;
  late _TokenEnMemoria token;
  late PreferenciasEnMemoria preferencias;

  List overrides(Usuario? usuario) => [
    ...overridesFalsos(usuario: cliente, sesion: () => _Sesion(usuario), preferencias: preferencias),
    tokenStorageProvider.overrideWithValue(token),
    cuentaRepositoryProvider.overrideWithValue(cuenta),
    privacidadProvider.overrideWith((ref) async => privacidadDePrueba),
  ];

  setUp(() {
    cuenta = _CuentaFalsa();
    token = _TokenEnMemoria('token-vivo');
    preferencias = PreferenciasEnMemoria();
  });

  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<ProviderContainer> abrirApp(WidgetTester tester, Usuario? usuario) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(retry: (_, _) => null, overrides: overrides(usuario).cast(), child: const MdrMarketApp()),
    );
    await esperar(tester);
    return ProviderScope.containerOf(tester.element(find.byType(MdrMarketApp)));
  }

  Finder campo(String etiqueta) => find.widgetWithText(TextFormField, etiqueta);

  Future<void> tocar(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await esperar(tester);
  }

  bool botonActivo(WidgetTester tester, Key clave) =>
      tester
          .widget<FilledButton>(find.descendant(of: find.byKey(clave), matching: find.byType(FilledButton)))
          .onPressed !=
      null;

  group('Recuperar contraseña', () {
    testWidgets('el enlace del inicio de sesión abre recuperar', (tester) async {
      await abrirApp(tester, null);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await tocar(tester, find.byKey(const Key('login-olvide')));
      expect(find.text('Recuperar contraseña'), findsWidgets);
      expect(find.byKey(const Key('recuperar-email')), findsOneWidget);
    });

    testWidgets('sin sesión se abre /recuperar y /privacidad', (tester) async {
      final contenedor = await abrirApp(tester, null);
      contenedor.read(routerProvider).go('/recuperar');
      await esperar(tester);
      expect(find.byKey(const Key('recuperar-email')), findsOneWidget);

      contenedor.read(routerProvider).go('/privacidad');
      await esperar(tester);
      expect(find.byKey(const Key('privacidad-texto')), findsOneWidget);
      expect(find.text('Iniciar sesión'), findsNothing);
    });

    testWidgets('flujo completo: código malo se ve bajo el campo y al final vuelve al login', (tester) async {
      await abrirApp(tester, null);
      await tocar(tester, find.byKey(const Key('login-olvide')));

      await tester.enterText(find.byKey(const Key('recuperar-email')), 'marta@correo.com');
      await tocar(tester, find.byKey(const Key('recuperar-enviar')));
      expect(cuenta.correosPedidos, ['marta@correo.com']);
      expect(find.textContaining('Si el correo marta@correo.com está registrado'), findsOneWidget);

      // Código equivocado: el error sale bajo el campo del código.
      await tester.enterText(find.byKey(const Key('recuperar-codigo')), '111111');
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Secreta123');
      await tester.enterText(find.byKey(const Key('campo-password-repetir')), 'Secreta123');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(find.text('El código es incorrecto o ya venció.'), findsOneWidget);
      expect(find.byKey(const Key('recuperar-codigo')), findsOneWidget);

      // Pedir otro código manda el correo otra vez.
      await tocar(tester, find.byKey(const Key('recuperar-otro-codigo')));
      expect(cuenta.correosPedidos.length, 2);
      expect(find.byKey(const Key('recuperar-info')), findsOneWidget);

      // Con el código bueno vuelve al inicio de sesión con un mensaje.
      await tester.enterText(find.byKey(const Key('recuperar-codigo')), '654321');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(cuenta.passwordNueva, 'Secreta123');
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.byKey(const Key('login-aviso')), findsOneWidget);
      expect(find.textContaining('Cambiaste tu contraseña'), findsOneWidget);
    });

    testWidgets('no deja enviar si la contraseña no cumple o no coincide', (tester) async {
      await abrirApp(tester, null);
      await tocar(tester, find.byKey(const Key('login-olvide')));
      await tester.enterText(find.byKey(const Key('recuperar-email')), 'marta@correo.com');
      await tocar(tester, find.byKey(const Key('recuperar-enviar')));

      await tester.enterText(find.byKey(const Key('recuperar-codigo')), '654321');
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'secreta');
      await tester.enterText(find.byKey(const Key('campo-password-repetir')), 'otra');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(find.text('La contraseña no cumple los requisitos'), findsOneWidget);
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
      expect(cuenta.passwordNueva, isNull);
    });

    testWidgets('el aviso de que no coinciden se va apenas las corrige, sin volver a tocar el botón', (tester) async {
      await abrirApp(tester, null);
      await tocar(tester, find.byKey(const Key('login-olvide')));
      await tester.enterText(find.byKey(const Key('recuperar-email')), 'marta@correo.com');
      await tocar(tester, find.byKey(const Key('recuperar-enviar')));
      expect(find.textContaining('revisa la carpeta de spam'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('recuperar-codigo')), '654321');

      // Toca "Cambiar contraseña" antes de terminar de escribir la segunda.
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Secreta1234');
      await tester.enterText(find.byKey(const Key('campo-password-repetir')), 'Secreta12');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);

      // Termina de escribirla: el aviso se va solo.
      await tester.enterText(find.byKey(const Key('campo-password-repetir')), 'Secreta1234');
      await tester.pump();
      expect(find.text('Las contraseñas no coinciden'), findsNothing);

      // Lo mismo si la que corrige es la primera.
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Secreta123');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Secreta1234');
      await tester.pump();
      expect(find.text('Las contraseñas no coinciden'), findsNothing);

      // Y el de los requisitos, cuando ya los cumple.
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'secreta');
      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(find.text('La contraseña no cumple los requisitos'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Secreta1234');
      await tester.pump();
      expect(find.text('La contraseña no cumple los requisitos'), findsNothing);
      expect(find.text('Las contraseñas no coinciden'), findsNothing);

      await tocar(tester, find.byKey(const Key('recuperar-cambiar')));
      expect(cuenta.passwordNueva, 'Secreta1234');
    });
  });

  group('Política de privacidad', () {
    testWidgets('muestra el resumen y las secciones', (tester) async {
      await abrirConFalsos(tester, const PrivacidadScreen(), overrides: overrides(cliente));
      expect(find.text('Política de privacidad'), findsOneWidget);
      expect(find.textContaining('25 de noviembre de 2026'), findsOneWidget);
      expect(find.textContaining('Guardamos solo lo necesario'), findsOneWidget);
      expect(find.text('1. Qué datos guardamos'), findsOneWidget);
      expect(find.text('2. Cómo puedes borrarlos'), findsOneWidget);
    });

    testWidgets('el registro tiene el enlace para leerla', (tester) async {
      final contenedor = await abrirApp(tester, null);
      contenedor.read(routerProvider).go('/registro');
      await esperar(tester);
      // Va hasta el paso "Cuenta" (donde está la casilla de los términos).
      await tester.enterText(campo('Nombre'), 'Lucía');
      await tester.enterText(campo('Apellido'), 'Rojas');
      await tocar(tester, find.byKey(const Key('registro-siguiente')));
      await tester.enterText(campo('Número de CI'), '9876543');
      await tocar(tester, find.byKey(const Key('registro-siguiente')));
      await tocar(tester, find.byKey(const Key('registro-ver-privacidad')));
      expect(find.byKey(const Key('privacidad-texto')), findsOneWidget);
      expect(find.text('1. Qué datos guardamos'), findsOneWidget);
    });
  });

  group('Cambiar contraseña', () {
    testWidgets('muestra el error de la contraseña actual y después cambia', (tester) async {
      final contenedor = await abrirApp(tester, cliente);
      contenedor.read(routerProvider).push('/cuenta/password');
      await esperar(tester);

      await tester.enterText(find.byKey(const Key('campo-password-actual')), 'Equivocada1');
      await tester.enterText(find.byKey(const Key('campo-password-nueva')), 'Nueva12345');
      await tester.enterText(find.byKey(const Key('campo-password-repetir')), 'Nueva12345');
      await tocar(tester, find.byKey(const Key('cambiar-password-guardar')));
      expect(find.text('La contraseña actual no es correcta.'), findsOneWidget);
      expect(cuenta.passwordNueva, isNull);

      await tester.enterText(find.byKey(const Key('campo-password-actual')), 'Actual123');
      await tocar(tester, find.byKey(const Key('cambiar-password-guardar')));
      expect(cuenta.passwordNueva, 'Nueva12345');
      expect(find.text('Listo, cambiaste tu contraseña.'), findsOneWidget);
      expect(find.byKey(const Key('cambiar-password-guardar')), findsNothing);
    });
  });

  group('Eliminar mi cuenta', () {
    Future<void> abrirEliminar(WidgetTester tester) async {
      final contenedor = await abrirApp(tester, cliente);
      contenedor.read(routerProvider).push('/cuenta/eliminar');
      await esperar(tester);
    }

    testWidgets('explica qué se borra y no deja seguir sin la casilla', (tester) async {
      await abrirEliminar(tester);
      expect(find.textContaining('tus documentos y sus fotos'), findsOneWidget);
      expect(find.textContaining('no se puede deshacer'), findsWidgets);

      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Actual123');
      await tester.pump();
      expect(botonActivo(tester, const Key('eliminar-boton')), isFalse);

      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      expect(botonActivo(tester, const Key('eliminar-boton')), isTrue);
      expect(cuenta.eliminada, isFalse);
    });

    testWidgets('si dice que no en la confirmación, no se elimina', (tester) async {
      await abrirEliminar(tester);
      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Actual123');
      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      await tocar(tester, find.byKey(const Key('eliminar-boton')));
      expect(find.text('¿Eliminar tu cuenta?'), findsOneWidget);
      await tocar(tester, find.byKey(const Key('eliminar-cancelar')));
      expect(cuenta.eliminada, isFalse);
      expect(token.token, 'token-vivo');
    });

    testWidgets('al terminar, la sesión se limpia y aparece el inicio de sesión', (tester) async {
      await abrirEliminar(tester);
      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Actual123');
      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      await tocar(tester, find.byKey(const Key('eliminar-boton')));
      await tocar(tester, find.byKey(const Key('eliminar-confirmar')));

      expect(cuenta.eliminada, isTrue);
      expect(token.token, isNull);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text('Tu cuenta fue eliminada.'), findsOneWidget);
      expect(find.byKey(const Key('eliminar-boton')), findsNothing);
    });

    testWidgets('al eliminarla también se borra el carrito guardado en el teléfono', (tester) async {
      preferencias.datos[CarritoGuardado.clave(cliente.id)] = '{"guardado":"2026-11-30T10:00:00.000","carrito":{}}';
      await abrirEliminar(tester);
      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Actual123');
      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      await tocar(tester, find.byKey(const Key('eliminar-boton')));
      await tocar(tester, find.byKey(const Key('eliminar-confirmar')));

      expect(cuenta.eliminada, isTrue);
      expect(preferencias.datos.containsKey(CarritoGuardado.clave(cliente.id)), isFalse);
    });

    testWidgets('con pedidos en curso muestra el motivo y la sesión sigue', (tester) async {
      cuenta.errorEliminar = 'cuenta';
      await abrirEliminar(tester);
      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Actual123');
      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      await tocar(tester, find.byKey(const Key('eliminar-boton')));
      await tocar(tester, find.byKey(const Key('eliminar-confirmar')));

      expect(find.byKey(const Key('eliminar-error-cuenta')), findsOneWidget);
      expect(find.textContaining('Tienes pedidos en curso'), findsOneWidget);
      expect(token.token, 'token-vivo');
    });

    testWidgets('contraseña equivocada: el error sale bajo el campo', (tester) async {
      cuenta.errorEliminar = 'password';
      await abrirEliminar(tester);
      await tester.enterText(find.byKey(const Key('eliminar-password')), 'Mala1234');
      await tocar(tester, find.byKey(const Key('eliminar-casilla')));
      await tocar(tester, find.byKey(const Key('eliminar-boton')));
      await tocar(tester, find.byKey(const Key('eliminar-confirmar')));
      expect(find.text('La contraseña no es correcta.'), findsOneWidget);
    });
  });

  group('Seguridad y privacidad en los tres roles', () {
    void verOpciones() {
      expect(find.text('Seguridad y privacidad'), findsOneWidget);
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      expect(find.text('Política de privacidad'), findsOneWidget);
      expect(find.text('Términos y condiciones'), findsOneWidget);
      expect(find.text('Eliminar mi cuenta'), findsOneWidget);
    }

    testWidgets('cliente', (tester) async {
      await abrirConFalsos(
        tester,
        CuentaView(usuario: cliente),
        overrides: overridesFalsos(usuario: cliente),
        tamano: const Size(390, 2000),
      );
      verOpciones();
    });

    testWidgets('repartidor', (tester) async {
      await abrirConFalsos(
        tester,
        const CuentaRepartidor(),
        overrides: overridesFalsos(usuario: cliente),
        tamano: const Size(390, 2000),
      );
      verOpciones();
    });

    testWidgets('comerciante', (tester) async {
      await abrirConFalsos(
        tester,
        const MasTab(negocio: negocioAprobado),
        overrides: overridesFalsos(usuario: comerciante),
        tamano: const Size(390, 2000),
      );
      verOpciones();
    });
  });
}
