<?php

namespace App\Http\Controllers;

use App\Models\Negocio;
use App\Support\Archivos;
use App\Support\LinkTienda;
use App\Support\PagoQr;
use chillerlan\QRCode\Common\EccLevel;
use chillerlan\QRCode\QRCode;
use chillerlan\QRCode\QROptions;
use Illuminate\Http\Response;
use Illuminate\Support\Str;

/**
 * Páginas públicas del link propio de cada tienda (ver LinkTienda):
 * - /t/{slug}: lleva a la tienda dentro de la app. Trae la foto y el nombre
 *   de la tienda para que WhatsApp y Facebook muestren una vista previa.
 * - /t/{slug}/afiche: afiche con el QR del link, listo para imprimir.
 */
class TiendaLinkController extends Controller
{
    public function abrir(string $slug): Response
    {
        $negocio = LinkTienda::tiendaDe($slug);
        if ($negocio === null) {
            return $this->noDisponible();
        }

        return response()->view('tienda-link.abrir', [
            ...$this->datos($negocio),
            // La app abre la tienda apenas hay sesión y avisa que llegó por el link.
            'app' => url('/app').'/?'.http_build_query(['tienda' => $negocio->id]),
        ]);
    }

    public function afiche(string $slug): Response
    {
        $negocio = LinkTienda::tiendaDe($slug);
        if ($negocio === null) {
            return $this->noDisponible();
        }
        $datos = $this->datos($negocio);
        $qr = (new QRCode(new QROptions([
            'eccLevel' => EccLevel::M,
            'connectPaths' => true,
            'drawLightModules' => false,
            'svgAddXmlHeader' => false,
        ])))->render($datos['url']);

        return response()->view('tienda-link.afiche', [...$datos, 'qr' => $qr]);
    }

    /** @return array{negocio: Negocio, url: string, url_corta: string, logo: ?string, acepta_qr: bool, descripcion: string} */
    private function datos(Negocio $negocio): array
    {
        $url = LinkTienda::url($negocio);

        return [
            'negocio' => $negocio,
            'url' => $url,
            // Para escribirla en el afiche, sin "https://".
            'url_corta' => preg_replace('#^https?://#', '', $url),
            'logo' => Archivos::url($negocio->logo_url),
            'acepta_qr' => PagoQr::aceptaQr($negocio),
            'descripcion' => Str::limit(trim((string) $negocio->descripcion) ?: 'Pide a domicilio en Santa Cruz de la Sierra.', 150),
        ];
    }

    private function noDisponible(): Response
    {
        return response()->view('tienda-link.no-disponible', ['app' => url('/app').'/'], 404);
    }
}
