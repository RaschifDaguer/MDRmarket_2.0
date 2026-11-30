{{-- Eliminar la cuenta desde la web (la pide Google Play). Mismo proceso que DELETE /api/me: App\Support\EliminarCuenta. --}}
<!doctype html>
<html lang="es">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Eliminar mi cuenta · MDR Market</title>
    <style>
        :root { --verde: #1b8a5a; --texto: #1d2321; --suave: #5b6663; --fondo: #f3f6f5; --tarjeta: #fff; --borde: #dfe6e3;
                --aviso-fondo: #fff4d6; --aviso-texto: #6b4e00; --error-fondo: #fde8e8; --error-texto: #8a1c1c;
                --ok-fondo: #e3f5ec; --ok-texto: #14573a; --peligro: #b3261e; }
        @media (prefers-color-scheme: dark) {
            :root { --texto: #e8eeeb; --suave: #a3b0ac; --fondo: #121615; --tarjeta: #1c2220; --borde: #2c3532;
                    --aviso-fondo: #3a3018; --aviso-texto: #f3dc9b; --error-fondo: #3b1b1b; --error-texto: #f5b5b5;
                    --ok-fondo: #173326; --ok-texto: #a8e3c5; --peligro: #e05a50; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; padding: 24px 16px 48px; background: var(--fondo); color: var(--texto); line-height: 1.6;
               font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
        main { max-width: 760px; margin: 0 auto; background: var(--tarjeta); border: 1px solid var(--borde);
               border-radius: 16px; padding: 28px 24px; }
        .marca { font-weight: 700; color: var(--verde); letter-spacing: .02em; }
        h1 { font-size: 28px; line-height: 1.25; margin: 4px 0 12px; }
        h2 { font-size: 18px; margin: 28px 0 6px; }
        p { margin: 0 0 10px; }
        ul { margin: 0 0 10px; padding-left: 22px; }
        li { margin-bottom: 4px; }
        .resumen { padding: 12px 16px; border-radius: 10px; background: var(--aviso-fondo); color: var(--aviso-texto); }
        .error { padding: 12px 16px; border-radius: 10px; background: var(--error-fondo); color: var(--error-texto); margin-bottom: 16px; }
        .ok { padding: 12px 16px; border-radius: 10px; background: var(--ok-fondo); color: var(--ok-texto); }
        label { display: block; font-weight: 600; margin: 14px 0 4px; }
        input[type=email], input[type=password] { width: 100%; padding: 10px 12px; font-size: 16px; color: var(--texto);
               background: var(--fondo); border: 1px solid var(--borde); border-radius: 8px; }
        .casilla { display: flex; gap: 10px; align-items: flex-start; margin: 18px 0; font-weight: 400; }
        .casilla input { margin-top: 5px; }
        button { padding: 12px 20px; font-size: 16px; font-weight: 700; color: #fff; background: var(--peligro);
                 border: 0; border-radius: 10px; cursor: pointer; }
    </style>
</head>
<body>
<main>
    <div class="marca">MDR Market</div>
    <h1>Eliminar mi cuenta</h1>

    @if ($resultado === 'eliminada')
        <p class="ok">Tu cuenta fue eliminada. Ya no puedes entrar con ese correo y borramos tus datos personales. Gracias por haber usado MDR Market.</p>
    @else
        <p class="resumen">Si eliminas tu cuenta no se puede deshacer. Antes asegúrate de no tener pedidos en curso.</p>

        <h2>Qué se borra</h2>
        <ul>
            <li>Tu nombre, apellido, correo, teléfono, número de carnet y fecha de nacimiento.</li>
            <li>Tu foto de perfil y los documentos que subiste (carnet, selfie, licencia, RUAT).</li>
            <li>Tus direcciones guardadas, tus favoritos y tus notificaciones.</li>
            <li>Tus fotos, videos, audios y PDF de la sección multimedia.</li>
            <li>Tu acceso: se cierran todas tus sesiones y ya no puedes iniciar sesión con ese correo.</li>
            <li>Si tienes un negocio, deja de aparecer en el catálogo. Si eres repartidor, quedas fuera de línea.</li>
        </ul>

        <h2>Qué se conserva y por qué</h2>
        <ul>
            <li>El historial de pedidos, las reseñas y los registros de venta, porque los negocios los necesitan para su contabilidad. Quedan a nombre de una cuenta anónima ("Cuenta eliminada"), sin tus datos personales ni la dirección exacta de entrega.</li>
        </ul>

        <h2>Pedir la eliminación</h2>
        <p>Escribe el correo y la contraseña de tu cuenta para confirmar que eres tú.</p>

        @if ($error ?? $errors->any())
            <p class="error">{{ $error ?? $errors->first() }}</p>
        @endif

        <form method="POST" action="{{ route('cuenta.eliminar') }}">
            @csrf
            <label for="email">Correo</label>
            <input type="email" id="email" name="email" value="{{ request()->input('email') }}" required autocomplete="email">

            <label for="password">Contraseña</label>
            <input type="password" id="password" name="password" required autocomplete="current-password">

            <label class="casilla" for="entiendo">
                <input type="checkbox" id="entiendo" name="entiendo" value="1" required>
                <span>Entiendo que no se puede deshacer</span>
            </label>

            <button type="submit">Eliminar mi cuenta</button>
        </form>
    @endif
</main>
</body>
</html>
