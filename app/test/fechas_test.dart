import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdrmarket/core/network/api_exception.dart';
import 'package:mdrmarket/features/auth/domain/usuario.dart';
import 'package:mdrmarket/features/comerciante/domain/documento_subido.dart';
import 'package:mdrmarket/features/comerciante/presentation/documentos_negocio_screen.dart';
import 'package:mdrmarket/features/comerciante/presentation/registrar_negocio_screen.dart';
import 'package:mdrmarket/features/perfil/domain/faltante.dart';
import 'package:mdrmarket/features/perfil/presentation/subir_documento_sheet.dart';
import 'package:mdrmarket/features/repartidor/domain/repartidor.dart';
import 'package:mdrmarket/features/repartidor/presentation/registrar_repartidor_screen.dart';
import 'package:mdrmarket/features/repartidor/presentation/revision_repartidor.dart';
import 'package:mdrmarket/features/repartidor/presentation/vista_repartidor.dart';

import 'falsos.dart';

/// Fecha de nacimiento y vencimiento de documentos, con datos falsos (sin internet).
void main() {
  final campoFecha = find.byKey(const Key('campo-fecha-nacimiento'));

  // La API manda el motivo en `message` de un 422.
  ApiException error422msg(String mensaje) => ApiException(mensaje, statusCode: 422);

  Future<void> tocar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Registro de repartidor: pasa del paso 1 al 2, elige bicicleta y envía.
  Future<void> enviarRegistro(WidgetTester tester) async {
    await tocar(tester, find.byKey(const Key('siguiente-vehiculo')));
    await tocar(tester, find.byKey(const Key('grupo-0')));
    await tocar(tester, find.byKey(const Key('tipo-bicicleta')));
    await tocar(tester, find.byKey(const Key('siguiente-documentos')));
  }

  group('Fecha de nacimiento al registrarse como repartidor', () {
    testWidgets('el campo aparece solo si falta', (tester) async {
      await abrirConFalsos(
        tester,
        const RegistrarRepartidorScreen(),
        overrides: overridesFalsos(usuario: clienteSinFecha),
      );
      expect(campoFecha, findsOneWidget);
      expect(find.text('Fecha de nacimiento'), findsOneWidget);
      await cerrar(tester);

      await abrirConFalsos(tester, const RegistrarRepartidorScreen(), overrides: overridesFalsos(usuario: cliente));
      expect(campoFecha, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin fecha no deja pasar al paso 2', (tester) async {
      await abrirConFalsos(
        tester,
        const RegistrarRepartidorScreen(),
        overrides: overridesFalsos(usuario: clienteSinFecha),
      );
      await tocar(tester, find.byKey(const Key('siguiente-vehiculo')));
      expect(find.text('Escribe tu fecha de nacimiento'), findsOneWidget);
      expect(find.text('Paso 1 de 3'), findsOneWidget);
    });

    testWidgets('la manda en el mismo PUT /me', (tester) async {
      final perfil = PerfilFalso(clienteSinFecha);
      final repartidor = RepartidorFalso();
      await abrirConFalsos(
        tester,
        const RegistrarRepartidorScreen(),
        overrides: [
          ...overridesFalsos(usuario: clienteSinFecha, repartidor: repartidor, perfil: perfil),
          fechaElegida(DateTime(2000, 3, 15)),
        ],
      );
      await tocar(tester, campoFecha);
      expect(find.text('15/03/2000'), findsOneWidget);
      await enviarRegistro(tester);

      expect(perfil.actualizaciones.single, {'fecha_nacimiento': '2000-03-15'});
      expect(repartidor.solicitudes, 1);
    });

    testWidgets('el error de PUT /me vuelve al paso 1 y sale debajo del campo', (tester) async {
      final perfil = PerfilFalso(clienteSinFecha)
        ..errorActualizar = error422(
          'fecha_nacimiento',
          'Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.',
        );
      await abrirConFalsos(
        tester,
        const RegistrarRepartidorScreen(),
        overrides: [
          ...overridesFalsos(usuario: clienteSinFecha, perfil: perfil),
          fechaElegida(DateTime(2000, 3, 15)),
        ],
      );
      await tocar(tester, campoFecha);
      await enviarRegistro(tester);

      expect(find.text('Paso 1 de 3'), findsOneWidget);
      expect(find.text('Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.'), findsOneWidget);
    });

    testWidgets('si es menor de edad, el error de POST /repartidor sale debajo del campo', (tester) async {
      final perfil = PerfilFalso(clienteSinFecha);
      final repartidor = RepartidorFalso(
        errorSolicitar: error422('fecha_nacimiento', 'Para ser repartidor tienes que tener 18 años o más.'),
      );
      await abrirConFalsos(
        tester,
        const RegistrarRepartidorScreen(),
        overrides: [
          ...overridesFalsos(usuario: clienteSinFecha, repartidor: repartidor, perfil: perfil),
          fechaElegida(DateTime(2015, 1, 10)),
        ],
      );
      await tocar(tester, campoFecha);
      await enviarRegistro(tester);

      expect(find.text('Paso 1 de 3'), findsOneWidget);
      expect(campoFecha, findsOneWidget);
      expect(find.text('Para ser repartidor tienes que tener 18 años o más.'), findsOneWidget);
    });
  });

  group('Fecha de nacimiento al registrar un negocio', () {
    testWidgets('el campo aparece solo si falta y avisa si no se llena', (tester) async {
      await abrirConFalsos(tester, const RegistrarNegocioScreen(), overrides: overridesFalsos(usuario: cliente));
      expect(campoFecha, findsNothing);
      await cerrar(tester);

      await abrirConFalsos(
        tester,
        const RegistrarNegocioScreen(),
        overrides: overridesFalsos(usuario: clienteSinFecha),
      );
      expect(campoFecha, findsOneWidget);
      await tocar(tester, find.widgetWithText(FilledButton, 'Registrar negocio'));
      expect(find.text('Escribe tu fecha de nacimiento'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Fecha de nacimiento en "lo que falta"', () {
    const faltaFecha = [Faltante(codigo: 'fecha_nacimiento', texto: 'Tu fecha de nacimiento')];

    testWidgets('el repartidor la completa con un diálogo y se guarda con PUT /me', (tester) async {
      final perfil = PerfilFalso(repartidorEnRevision);
      await abrirConFalsos(
        tester,
        const RevisionRepartidor(),
        overrides: [
          ...overridesFalsos(usuario: repartidorEnRevision, faltantes: faltaFecha, perfil: perfil),
          fechaElegida(DateTime(1990, 8, 2)),
        ],
        tamano: const Size(390, 1000),
      );
      expect(find.text('Tu fecha de nacimiento'), findsOneWidget);
      await tocar(tester, find.byKey(const Key('completar-fecha_nacimiento')));
      expect(find.text('Fecha de nacimiento'), findsOneWidget); // el diálogo
      await tocar(tester, campoFecha);
      expect(find.text('02/08/1990'), findsOneWidget);
      await tocar(tester, find.byKey(const Key('guardar-fecha-nacimiento')));
      await tester.pump(const Duration(seconds: 1)); // termina de cerrarse el diálogo

      expect(perfil.actualizaciones.single, {'fecha_nacimiento': '1990-08-02'});
      expect(find.byKey(const Key('guardar-fecha-nacimiento')), findsNothing); // se cerró
      await cerrar(tester);
    });

    testWidgets('si la API lo rechaza, el error sale en el diálogo', (tester) async {
      final perfil = PerfilFalso(repartidorEnRevision)
        ..errorActualizar = error422(
          'fecha_nacimiento',
          'Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.',
        );
      await abrirConFalsos(
        tester,
        const RevisionRepartidor(),
        overrides: [
          ...overridesFalsos(usuario: repartidorEnRevision, faltantes: faltaFecha, perfil: perfil),
          fechaElegida(DateTime(1990, 8, 2)),
        ],
        tamano: const Size(390, 1000),
      );
      await tocar(tester, find.byKey(const Key('completar-fecha_nacimiento')));
      await tocar(tester, campoFecha);
      await tocar(tester, find.byKey(const Key('guardar-fecha-nacimiento')));
      expect(find.text('Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('el comerciante la completa desde "Documentos"', (tester) async {
      final perfil = PerfilFalso(comerciante);
      await abrirConFalsos(
        tester,
        const DocumentosNegocioScreen(),
        overrides: [
          ...overridesFalsos(
            usuario: comerciante,
            negocios: const [negocioAprobado],
            faltantes: faltaFecha,
            perfil: perfil,
          ),
          fechaElegida(DateTime(1988, 12, 25)),
        ],
      );
      await esperar(tester);
      await tocar(tester, find.byKey(const Key('accion-fecha_nacimiento')));
      await tocar(tester, campoFecha);
      await tocar(tester, find.byKey(const Key('guardar-fecha-nacimiento')));
      expect(perfil.actualizaciones.single, {'fecha_nacimiento': '1988-12-25'});
      await cerrar(tester);
    });
  });

  group('Subir un documento que vence', () {
    const licencia = Faltante(
      codigo: 'documento.licencia_conducir',
      texto: 'Foto: Licencia de conducir',
      documento: 'licencia_conducir',
      pideVencimiento: true,
    );

    Future<void> abrirHoja(WidgetTester tester, Faltante faltante, PerfilFalso perfil, {DateTime? fecha}) async {
      await abrirConFalsos(
        tester,
        Builder(
          builder: (contexto) =>
              TextButton(onPressed: () => mostrarSubirDocumento(contexto, faltante), child: const Text('abrir')),
        ),
        overrides: [
          ...overridesFalsos(usuario: cliente, perfil: perfil),
          fechaElegida(fecha),
        ],
        tamano: const Size(390, 1000),
      );
      await tocar(tester, find.text('abrir'));
      await tester.pump(const Duration(seconds: 1)); // termina de subir la hoja
    }

    final selector = find.byKey(const Key('campo-vence-en'));

    testWidgets('sin la fecha, avisa y no sube', (tester) async {
      final perfil = PerfilFalso(cliente);
      await abrirHoja(tester, licencia, perfil);
      expect(selector, findsOneWidget);
      await tocar(tester, find.textContaining('Toca para'));
      await tocar(tester, find.text('Subir foto'));
      expect(find.text('Escribe hasta cuándo vale el documento.'), findsOneWidget);
      expect(perfil.subidos, isEmpty);
      await cerrar(tester);
    });

    testWidgets('con la fecha, la sube con vence_en', (tester) async {
      final perfil = PerfilFalso(cliente);
      await abrirHoja(tester, licencia, perfil, fecha: DateTime(2028, 6, 30));
      await tocar(tester, find.textContaining('Toca para'));
      await tocar(tester, selector);
      expect(find.text('30/06/2028'), findsOneWidget);
      await tocar(tester, find.text('Subir foto'));
      expect(perfil.subidos.single, (tipo: 'licencia_conducir', venceEn: DateTime(2028, 6, 30)));
      await cerrar(tester);
    });

    testWidgets('el error de vence_en sale debajo del campo', (tester) async {
      final perfil = PerfilFalso(cliente)
        ..errorSubir = error422('vence_en', 'Ese documento ya venció: sube uno vigente.');
      await abrirHoja(tester, licencia, perfil, fecha: DateTime(2028, 6, 30));
      await tocar(tester, find.textContaining('Toca para'));
      await tocar(tester, selector);
      await tocar(tester, find.text('Subir foto'));
      expect(find.text('Ese documento ya venció: sube uno vigente.'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('un documento que no vence no pide la fecha', (tester) async {
      final perfil = PerfilFalso(cliente);
      await abrirHoja(
        tester,
        const Faltante(codigo: 'documento.ci_anverso', texto: 'Foto: Carnet', documento: 'ci_anverso'),
        perfil,
      );
      expect(selector, findsNothing);
      await tocar(tester, find.textContaining('Toca para'));
      await tocar(tester, find.text('Subir foto'));
      expect(perfil.subidos.single, (tipo: 'ci_anverso', venceEn: null));
      await cerrar(tester);
    });

    testWidgets('si venció, lo dice claro', (tester) async {
      await abrirHoja(
        tester,
        const Faltante(
          codigo: 'documento.licencia_conducir',
          texto: 'Foto: Licencia de conducir (venció el 12/11/2026)',
          documento: 'licencia_conducir',
          pideVencimiento: true,
          vencido: true,
        ),
        PerfilFalso(cliente),
      );
      expect(find.text('Este documento venció. Sube el nuevo.'), findsOneWidget);
      await cerrar(tester);
    });
  });

  group('Vencimientos en las listas de documentos', () {
    final hoy = DateTime.now();
    final vencido = DocumentoSubido(
      id: 1,
      tipo: 'licencia_conducir',
      nombre: 'Licencia de conducir',
      estado: 'aprobado',
      venceEn: DateTime(2026, 11, 12),
      vencido: true,
    );
    final pronto = DocumentoSubido(
      id: 2,
      tipo: 'soat',
      nombre: 'SOAT',
      estado: 'aprobado',
      vehiculoId: 4,
      venceEn: DateTime(hoy.year, hoy.month, hoy.day + 10),
      vencePronto: true,
    );
    const faltaVencida = Faltante(
      codigo: 'documento.licencia_conducir',
      texto: 'Foto: Licencia de conducir (venció el 12/11/2026)',
      documento: 'licencia_conducir',
      pideVencimiento: true,
      vencido: true,
    );

    test('el JSON nuevo se lee y el viejo sigue funcionando', () {
      final d = DocumentoSubido.fromJson({
        'id': 1,
        'tipo': 'soat',
        'nombre': 'SOAT',
        'estado': 'aprobado',
        'vence_en': '2026-12-01',
        'vencido': false,
        'vence_pronto': true,
      });
      expect(d.venceEn, DateTime(2026, 12, 1));
      expect(d.vencePronto, isTrue);
      expect(d.vencido, isFalse);
      final viejo = DocumentoSubido.fromJson({'id': 2, 'tipo': 'nit', 'nombre': 'NIT', 'estado': 'pendiente'});
      expect(viejo.venceEn, isNull);
      expect(viejo.vencido, isFalse);

      final f = Faltante.fromJson({
        'codigo': 'documento.soat',
        'texto': 'Foto: SOAT',
        'documento': 'soat',
        'pide_vencimiento': true,
        'vencido': true,
      });
      expect(f.pideVencimiento && f.vencido, isTrue);
      final u = Usuario.fromJson({'id': 1, 'nombre': 'A', 'email': 'a@b.c', 'fecha_nacimiento': '1995-05-20'});
      expect(u.fechaNacimiento, DateTime(1995, 5, 20));
      expect(Usuario.fromJson({'id': 1, 'nombre': 'A', 'email': 'a@b.c'}).fechaNacimiento, isNull);
    });

    testWidgets('comerciante: "Vence el", "Vencido" y "Vence pronto"', (tester) async {
      await abrirConFalsos(
        tester,
        const DocumentosNegocioScreen(),
        overrides: overridesFalsos(
          usuario: comerciante,
          negocios: const [negocioAprobado],
          miNegocio: MiNegocioFalso()..misDocumentos = [vencido, pronto],
        ),
        tamano: const Size(900, 1200),
      );
      await esperar(tester);
      expect(find.textContaining('Vence el 12/11/2026'), findsOneWidget);
      expect(find.textContaining('Vencido'), findsOneWidget);
      expect(find.textContaining('Vence pronto'), findsOneWidget);
      expect(find.text('Subir de nuevo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cerrar(tester);
    });

    testWidgets('comerciante: un faltante vencido se lee claro', (tester) async {
      await abrirConFalsos(
        tester,
        const DocumentosNegocioScreen(),
        overrides: overridesFalsos(
          usuario: comerciante,
          negocios: const [negocioAprobado],
          faltantes: const [faltaVencida],
        ),
        tamano: const Size(900, 1200),
      );
      await esperar(tester);
      expect(find.textContaining('venció el 12/11/2026'), findsOneWidget);
      expect(find.text('Venció: sube el nuevo.'), findsOneWidget);
      expect(find.text('Subir de nuevo'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('repartidor: filas con vencimiento y "Subir de nuevo"', (tester) async {
      await abrirConFalsos(
        tester,
        const RevisionRepartidor(),
        overrides: overridesFalsos(
          usuario: repartidorAprobado,
          documentos: [vencido, pronto],
          faltantes: const [faltaVencida],
        ),
        tamano: const Size(900, 1200),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Vencido'), findsOneWidget);
      expect(find.textContaining('Vence pronto'), findsOneWidget);
      expect(find.textContaining('Vence el 12/11/2026'), findsOneWidget);
      expect(find.text('Subir de nuevo'), findsOneWidget);
      // El vencido no cuenta como listo.
      expect(find.textContaining('1 de 2 documentos'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('repartidor aprobado: "Mis documentos" muestra sus documentos y el vencido', (tester) async {
      await abrirConFalsos(
        tester,
        const DocumentosRepartidorScreen(),
        overrides: overridesFalsos(
          usuario: repartidorAprobado,
          documentos: [vencido, pronto],
          faltantes: const [faltaVencida],
        ),
        tamano: const Size(900, 1200),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Mis documentos'), findsOneWidget);
      expect(find.textContaining('Vencido'), findsOneWidget);
      expect(find.text('Subir de nuevo'), findsOneWidget);
      await cerrar(tester);
    });

    test('repartidor: un vencido que la API no lista igual se puede subir de nuevo', () {
      final filas = FilaDocumento.armar([vencido], const []);
      expect(filas.single.estado, EstadoDocumento.vencido);
      expect(filas.single.faltante?.pideVencimiento, isTrue);
    });
  });

  group('Repartidor que no puede conectarse', () {
    testWidgets('al conectarse, se ve el mensaje de la licencia vencida', (tester) async {
      const mensaje = 'Tu licencia de conducir venció el 12/11/2026. Sube la nueva para seguir repartiendo.';
      final repartidor = RepartidorFalso(perfil: const PerfilRepartidor(estado: 'aprobado', disponible: false))
        ..errorDisponible = error422msg(mensaje);
      await abrirConFalsos(
        tester,
        const VistaRepartidor(),
        overrides: overridesFalsos(usuario: repartidorAprobado, repartidor: repartidor),
        tamano: const Size(390, 1400),
      );
      await tocar(tester, find.byKey(const Key('interruptor-en-linea')));
      expect(find.text(mensaje), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('al aceptar un pedido, se ve el mensaje', (tester) async {
      const mensaje = 'Tu SOAT venció el 01/11/2026. Sube el nuevo para seguir repartiendo.';
      final repartidor = RepartidorFalso(perfil: const PerfilRepartidor(estado: 'aprobado', disponible: true))
        ..listaDisponibles = disponiblesDePrueba
        ..errorAceptar = error422msg(mensaje);
      await abrirConFalsos(
        tester,
        const VistaRepartidor(),
        overrides: overridesFalsos(usuario: repartidorAprobado, repartidor: repartidor),
        tamano: const Size(390, 1400),
      );
      await tocar(tester, find.byKey(const Key('aceptar-42')));
      expect(find.text(mensaje), findsOneWidget);
      await cerrar(tester);
    });
  });
}
