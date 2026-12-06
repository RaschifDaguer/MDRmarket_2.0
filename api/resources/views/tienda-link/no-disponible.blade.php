{{-- Link de una tienda que no existe, cambió de nombre o no está disponible (en revisión o suspendida). --}}
<!doctype html>
<html lang="es">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Tienda no disponible · MDR Market</title>
    <meta name="robots" content="noindex">
    <style>
        :root { --verde: #1b8a5a; --texto: #1d2321; --suave: #5b6663; --fondo: #f3f6f5; --tarjeta: #fff; --borde: #dfe6e3; }
        @media (prefers-color-scheme: dark) {
            :root { --texto: #e8eeeb; --suave: #a3b0ac; --fondo: #121615; --tarjeta: #1c2220; --borde: #2c3532; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px 16px; background: var(--fondo);
               color: var(--texto); line-height: 1.5; font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
        main { width: 100%; max-width: 420px; text-align: center; background: var(--tarjeta); border: 1px solid var(--borde);
               border-radius: 16px; padding: 28px 24px; }
        .marca { font-weight: 700; color: var(--verde); letter-spacing: .02em; }
        h1 { font-size: 24px; line-height: 1.25; margin: 4px 0 8px; }
        p { margin: 0 0 18px; color: var(--suave); }
        .boton { display: inline-block; background: var(--verde); color: #fff; text-decoration: none; font-weight: 600;
                 padding: 12px 24px; border-radius: 999px; }
    </style>
</head>
<body>
<main>
    <div class="marca">MDR Market</div>
    <h1>Esta tienda no está disponible</h1>
    <p>Puede que el link haya cambiado o que la tienda no esté atendiendo por ahora.</p>
    <a class="boton" href="{{ $app }}">Ver otras tiendas</a>
</main>
</body>
</html>
