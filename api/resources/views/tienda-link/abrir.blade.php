{{-- /t/{slug}: link propio de una tienda (ver App\Support\LinkTienda). Lleva a la tienda dentro de la app.
     Las etiquetas og: son la vista previa que muestran WhatsApp y Facebook al compartir el link. --}}
<!doctype html>
<html lang="es">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{{ $negocio->nombre }} · MDR Market</title>
    <meta name="description" content="{{ $descripcion }}">
    <link rel="canonical" href="{{ $url }}">
    <meta property="og:type" content="website">
    <meta property="og:site_name" content="MDR Market">
    <meta property="og:locale" content="es_BO">
    <meta property="og:title" content="{{ $negocio->nombre }} en MDR Market">
    <meta property="og:description" content="{{ $descripcion }}">
    <meta property="og:url" content="{{ $url }}">
    @if ($logo)
        <meta property="og:image" content="{{ $logo }}">
    @endif
    <meta name="twitter:card" content="summary">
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
        .logo { width: 96px; height: 96px; border-radius: 50%; object-fit: cover; border: 1px solid var(--borde); }
        .marca { font-weight: 700; color: var(--verde); letter-spacing: .02em; margin-top: 12px; }
        h1 { font-size: 26px; line-height: 1.25; margin: 4px 0 8px; }
        p { margin: 0 0 16px; color: var(--suave); }
        .boton { display: inline-block; background: var(--verde); color: #fff; text-decoration: none; font-weight: 600;
                 padding: 12px 24px; border-radius: 999px; }
        .nota { margin: 14px 0 0; font-size: 14px; }
    </style>
</head>
<body>
<main>
    @if ($logo)
        <img class="logo" src="{{ $logo }}" alt="" width="96" height="96">
    @endif
    <div class="marca">MDR Market</div>
    <h1>{{ $negocio->nombre }}</h1>
    <p>{{ $descripcion }}</p>
    <a class="boton" href="{{ $app }}">Ver la tienda y pedir</a>
    <p class="nota">Abriendo la tienda…</p>
</main>
<script>location.replace(@json($app));</script>
</body>
</html>
