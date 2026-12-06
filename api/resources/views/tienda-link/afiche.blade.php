{{-- /t/{slug}/afiche: afiche para imprimir con el QR del link propio de la tienda (ver App\Support\LinkTienda). --}}
<!doctype html>
<html lang="es">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Afiche de {{ $negocio->nombre }} · MDR Market</title>
    <meta name="robots" content="noindex">
    <style>
        :root { --verde: #1b8a5a; --verde-claro: #e6f4ed; --texto: #1d2321; --suave: #5b6663; --borde: #dfe6e3; }
        * { box-sizing: border-box; }
        @page { size: auto; margin: 12mm; }
        body { margin: 0; padding: 24px 16px 48px; background: #eef2f0; color: var(--texto);
               font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; line-height: 1.4; }
        .afiche { max-width: 640px; margin: 0 auto; background: #fff; border: 3px solid var(--verde); border-radius: 24px;
                  padding: 32px 28px 28px; text-align: center; }
        .marca { display: inline-block; background: var(--verde); color: #fff; font-weight: 700; letter-spacing: .04em;
                 padding: 6px 16px; border-radius: 999px; font-size: 18px; }
        .logo { display: block; width: 110px; height: 110px; margin: 20px auto 0; border-radius: 50%; object-fit: cover;
                border: 1px solid var(--borde); }
        h1 { font-size: 40px; line-height: 1.15; margin: 14px 0 6px; overflow-wrap: anywhere; }
        .llamado { font-size: 22px; margin: 0 0 18px; color: var(--suave); }
        .qr { display: block; width: min(330px, 80vw); height: auto; margin: 0 auto; }
        .instruccion { font-size: 20px; font-weight: 600; margin: 14px 0 4px; }
        .link { font-size: 18px; color: var(--verde); font-weight: 600; margin: 0 0 20px; overflow-wrap: anywhere; }
        .ventajas { list-style: none; padding: 14px 16px; margin: 0; background: var(--verde-claro); border-radius: 14px;
                    font-size: 17px; display: grid; gap: 6px; }
        .ventajas li::before { content: "✓ "; color: var(--verde); font-weight: 700; }
        .acciones { max-width: 640px; margin: 18px auto 0; text-align: center; color: var(--suave); font-size: 15px; }
        .acciones button { font: inherit; font-weight: 600; font-size: 17px; color: #fff; background: var(--verde); border: 0;
                           border-radius: 999px; padding: 12px 28px; cursor: pointer; }
        @media print {
            body { background: #fff; padding: 0; }
            .afiche { border-width: 2px; max-width: none; }
            .no-imprimir { display: none; }
            * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        }
    </style>
</head>
<body>
<main class="afiche">
    <span class="marca">MDR Market</span>
    @if ($logo)
        <img class="logo" src="{{ $logo }}" alt="" width="110" height="110">
    @endif
    <h1>{{ $negocio->nombre }}</h1>
    <p class="llamado">Pide a domicilio desde tu celular</p>
    <img class="qr" src="{{ $qr }}" alt="Código QR para abrir {{ $negocio->nombre }} en MDR Market">
    <p class="instruccion">Escanea el código con la cámara de tu celular</p>
    <p class="link">{{ $url_corta }}</p>
    <ul class="ventajas">
        <li>Te lo lleva un repartidor hasta tu casa</li>
        <li>{{ $acepta_qr ? 'Pagas con QR o en efectivo' : 'Pagas en efectivo al recibir' }}</li>
        <li>Sigues tu pedido en el mapa</li>
    </ul>
</main>
<div class="acciones no-imprimir">
    <p><button type="button" onclick="window.print()">Imprimir afiche</button></p>
    <p>Imprímelo en una hoja tamaño carta y pégalo en tu mostrador, tu puesto o tu vitrina.</p>
</div>
</body>
</html>
