import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_espacios.dart';
import '../../../core/widgets/widgets.dart';
import '../../cuenta/data/cuenta_repository.dart';
import 'auth_controller.dart';
import 'widgets/campos_password_nueva.dart';

/// Recuperar la contraseña (sin sesión), en dos pasos:
/// 1. el correo: la API manda un código de 6 dígitos;
/// 2. el código y la contraseña nueva dos veces.
/// Al terminar vuelve al inicio de sesión con un mensaje.
class RecuperarScreen extends ConsumerStatefulWidget {
  const RecuperarScreen({super.key});

  @override
  ConsumerState<RecuperarScreen> createState() => _RecuperarScreenState();
}

class _RecuperarScreenState extends ConsumerState<RecuperarScreen> {
  final _form1 = GlobalKey<FormState>();
  final _form2 = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _codigo = TextEditingController();
  final _password = TextEditingController();
  final _repetir = TextEditingController();

  int _paso = 0;
  bool _enviando = false;
  String? _errorGeneral;
  String? _info;
  Map<String, String> _errores = {};

  @override
  void dispose() {
    for (final c in [_email, _codigo, _password, _repetir]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Corre [accion] mostrando el círculo de carga y guardando los errores de la API.
  Future<bool> _enviar(Future<void> Function() accion) async {
    setState(() {
      _enviando = true;
      _errorGeneral = null;
      _info = null;
      _errores = {};
    });
    try {
      await accion();
      return true;
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errores = {
            for (final campo in e.errores.keys)
              if (e.errorDe(campo) != null) campo: e.errorDe(campo)!,
          };
          if (_errores.isEmpty) _errorGeneral = e.mensaje;
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Quita los errores viejos de la API y espera a que se redibuje, para que
  /// no hagan fallar la validación de lo que se vuelve a enviar.
  Future<void> _limpiarErrores() async {
    setState(() {
      _errorGeneral = null;
      _errores = {};
    });
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _pedirCodigo() async {
    await _limpiarErrores();
    if (!mounted || !_form1.currentState!.validate()) return;
    final bien = await _enviar(() => ref.read(cuentaRepositoryProvider).recuperar(_email.text.trim()));
    if (bien && mounted) setState(() => _paso = 1);
  }

  Future<void> _pedirOtroCodigo() async {
    final bien = await _enviar(() => ref.read(cuentaRepositoryProvider).recuperar(_email.text.trim()));
    if (bien && mounted) {
      _codigo.clear();
      setState(() => _info = 'Te enviamos un código nuevo. El anterior ya no sirve.');
    }
  }

  Future<void> _restablecer() async {
    await _limpiarErrores();
    if (!mounted || !_form2.currentState!.validate()) return;
    final bien = await _enviar(
      () => ref
          .read(cuentaRepositoryProvider)
          .restablecer(
            email: _email.text.trim(),
            codigo: _codigo.text.trim(),
            password: _password.text,
            passwordConfirmacion: _repetir.text,
          ),
    );
    if (bien && mounted) {
      ref.read(avisoLoginProvider.notifier).mostrar('Cambiaste tu contraseña. Ya puedes iniciar sesión.');
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Pantalla(
      titulo: 'Recuperar contraseña',
      anchoMaximo: 480,
      child: ListView(padding: const EdgeInsets.all(AppEspacios.m + 4), children: [_paso == 0 ? _paso1() : _paso2()]),
    );
  }

  Widget _mensajes() {
    final c = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_info != null)
          Padding(
            padding: const EdgeInsets.only(top: AppEspacios.m),
            child: Container(
              key: const Key('recuperar-info'),
              padding: const EdgeInsets.all(AppEspacios.m - 2),
              decoration: BoxDecoration(
                color: c.secondaryContainer,
                borderRadius: BorderRadius.circular(AppRadios.campo),
              ),
              child: Text(_info!, style: TextStyle(color: c.onSecondaryContainer)),
            ),
          ),
        if (_errorGeneral != null)
          Padding(
            padding: const EdgeInsets.only(top: AppEspacios.m),
            child: AvisoError(_errorGeneral!),
          ),
      ],
    );
  }

  Widget _paso1() {
    final textos = Theme.of(context).textTheme;
    return Form(
      key: _form1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('¿Olvidaste tu contraseña?', style: textos.titleLarge),
          const SizedBox(height: AppEspacios.s),
          const Text('Escribe tu correo y te enviamos un código de 6 dígitos para crear una contraseña nueva.'),
          const SizedBox(height: AppEspacios.l),
          TextFormField(
            key: const Key('recuperar-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            enabled: !_enviando,
            decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Icons.email_outlined)),
            forceErrorText: _errores['email'],
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Escribe tu correo';
              return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim()) ? null : 'Correo no válido';
            },
          ),
          _mensajes(),
          const SizedBox(height: AppEspacios.l),
          BotonPrincipal(
            key: const Key('recuperar-enviar'),
            texto: 'Enviarme el código',
            cargando: _enviando,
            onPressed: _pedirCodigo,
          ),
          const SizedBox(height: AppEspacios.s),
          TextButton(
            onPressed: _enviando ? null : () => context.go('/login'),
            child: const Text('Volver a iniciar sesión'),
          ),
        ],
      ),
    );
  }

  Widget _paso2() {
    final textos = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Form(
      key: _form2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Revisa tu correo', style: textos.titleLarge),
          const SizedBox(height: AppEspacios.s),
          Container(
            key: const Key('recuperar-aviso-codigo'),
            padding: const EdgeInsets.all(AppEspacios.m - 2),
            decoration: BoxDecoration(
              color: c.secondaryContainer,
              borderRadius: BorderRadius.circular(AppRadios.campo),
            ),
            child: Text(
              'Si el correo ${_email.text.trim()} está registrado, te enviamos un código de 6 dígitos. '
              'Escríbelo aquí abajo junto con tu contraseña nueva. Si no lo ves en unos minutos, '
              'revisa la carpeta de spam o correo no deseado.',
              style: TextStyle(color: c.onSecondaryContainer),
            ),
          ),
          const SizedBox(height: AppEspacios.l),
          TextFormField(
            key: const Key('recuperar-codigo'),
            controller: _codigo,
            enabled: !_enviando,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Código de 6 dígitos',
              prefixIcon: Icon(Icons.pin_outlined),
              counterText: '',
            ),
            forceErrorText: _errores['codigo'],
            validator: (v) => (v ?? '').trim().length == 6 ? null : 'El código tiene 6 dígitos',
          ),
          const SizedBox(height: AppEspacios.m),
          CamposPasswordNueva(
            password: _password,
            repetir: _repetir,
            errorPassword: _errores['password'],
            habilitado: !_enviando,
          ),
          _mensajes(),
          const SizedBox(height: AppEspacios.l),
          BotonPrincipal(
            key: const Key('recuperar-cambiar'),
            texto: 'Cambiar contraseña',
            cargando: _enviando,
            onPressed: _restablecer,
          ),
          const SizedBox(height: AppEspacios.s),
          TextButton(
            key: const Key('recuperar-otro-codigo'),
            onPressed: _enviando ? null : _pedirOtroCodigo,
            child: const Text('Pedir otro código'),
          ),
          TextButton(
            key: const Key('recuperar-cambiar-correo'),
            onPressed: _enviando
                ? null
                : () => setState(() {
                    _paso = 0;
                    _errorGeneral = null;
                    _info = null;
                    _errores = {};
                  }),
            child: const Text('Cambiar el correo'),
          ),
        ],
      ),
    );
  }
}
