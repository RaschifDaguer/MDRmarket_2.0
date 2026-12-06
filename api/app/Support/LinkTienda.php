<?php

namespace App\Support;

use App\Models\Configuracion;
use App\Models\Negocio;
use App\Models\Usuario;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Link propio de cada tienda: /t/{slug} y su afiche con QR para imprimir.
 *
 * Cuando un cliente entra a MDR Market por ese link (o escaneando el afiche),
 * la app lo anota (tabla llegada_link). Desde ese momento y durante
 * `dias_cliente_por_link` días, sus pedidos a esa tienda llegan con origen
 * "link_tienda" y pagan `comision_link_propio_pct` (0 % al empezar) en vez de
 * la comisión normal: la tienda trajo a ese cliente, no MDR Market. Cada vez
 * que vuelve a entrar por el link, el plazo empieza de nuevo.
 */
final class LinkTienda
{
    public const LARGO_MINIMO = 3;

    public const LARGO_MAXIMO = 30;

    /** Nombres que no puede usar una tienda (se confunden con partes de MDR Market). */
    public const RESERVADOS = [
        'admin', 'administrador', 'afiche', 'api', 'app', 'ayuda', 'login', 'mdr', 'mdrmarket', 'mdr-market',
        'panel', 'privacidad', 'registro', 'soporte', 'terminos', 'tienda', 'tiendas',
    ];

    /** Nombre del link de la tienda. La primera vez se arma con su nombre (y se guarda). */
    public static function slug(Negocio $negocio): string
    {
        if ($negocio->slug === null) {
            $negocio->forceFill(['slug' => self::slugLibre($negocio->nombre, $negocio->id)])->save();
        }

        return $negocio->slug;
    }

    /** "Pollería Doña Marta" -> "polleria-dona-marta" (o "-2", "-3"… si ya lo usa otra tienda). */
    public static function slugLibre(string $nombre, int $negocioId): string
    {
        $base = rtrim(Str::limit(Str::slug($nombre), self::LARGO_MAXIMO - 3, ''), '-');
        if (strlen($base) < self::LARGO_MINIMO || in_array($base, self::RESERVADOS, true)) {
            $base = "tienda-{$negocioId}";
        }
        $slug = $base;
        for ($n = 2; self::enUso($slug, $negocioId); $n++) {
            $slug = "{$base}-{$n}";
        }

        return $slug;
    }

    /**
     * La tienda elige otro nombre para su link. 422 en "slug" si no sirve. El
     * link anterior deja de funcionar (los afiches impresos también).
     */
    public static function cambiarSlug(Negocio $negocio, string $pedido): string
    {
        $slug = Str::lower(trim($pedido));
        $error = match (true) {
            strlen($slug) < self::LARGO_MINIMO => 'Usa al menos '.self::LARGO_MINIMO.' letras o números.',
            strlen($slug) > self::LARGO_MAXIMO => 'Usa '.self::LARGO_MAXIMO.' caracteres o menos.',
            ! preg_match('/^[a-z0-9]+(-[a-z0-9]+)*$/', $slug) => 'Usa solo letras sin tilde, números y guiones (ej. pollos-marta).',
            in_array($slug, self::RESERVADOS, true) => 'Ese nombre está reservado. Elige otro.',
            self::enUso($slug, $negocio->id) => 'Otra tienda ya usa ese link. Prueba con otro.',
            default => null,
        };
        if ($error !== null) {
            throw ValidationException::withMessages(['slug' => $error]);
        }
        $negocio->forceFill(['slug' => $slug])->save();

        return $slug;
    }

    /** Dirección pública del link: https://…/t/{slug}. */
    public static function url(Negocio $negocio): string
    {
        return url('/t/'.self::slug($negocio));
    }

    /** La tienda visible que tiene ese link (sin importar mayúsculas), o null. */
    public static function tiendaDe(string $slug): ?Negocio
    {
        return Catalogo::tiendasVisibles()->where('slug', Str::lower($slug))->first();
    }

    /** El cliente entró por el link de la tienda: empieza (o vuelve a empezar) su plazo. */
    public static function registrarLlegada(Usuario $usuario, Negocio $negocio): void
    {
        // A su propia tienda no puede pedir: no se anota.
        if ((int) $negocio->usuario_id === (int) $usuario->id) {
            return;
        }
        DB::table('llegada_link')->upsert(
            ['usuario_id' => $usuario->id, 'negocio_id' => $negocio->id, 'llego_en' => now()],
            ['usuario_id', 'negocio_id'],
            ['llego_en'],
        );
    }

    /** "link_tienda" si el cliente entró por el link de la tienda hace menos de los días del plazo; si no, "app". */
    public static function origenPara(Usuario $usuario, Negocio $negocio): string
    {
        $porLink = DB::table('llegada_link')
            ->where('usuario_id', $usuario->id)
            ->where('negocio_id', $negocio->id)
            ->where('llego_en', '>=', now()->subDays(self::diasCliente()))
            ->exists();

        return $porLink ? 'link_tienda' : 'app';
    }

    /** % de comisión según por dónde llegó el pedido. */
    public static function comisionPct(string $origen): float
    {
        return $origen === 'link_tienda' ? self::comisionLinkPct() : self::comisionNormalPct();
    }

    public static function comisionNormalPct(): float
    {
        return (float) Configuracion::valor('comision_plataforma_pct', 0);
    }

    public static function comisionLinkPct(): float
    {
        return (float) Configuracion::valor('comision_link_propio_pct', 0);
    }

    public static function diasCliente(): int
    {
        return max(1, (int) Configuracion::valor('dias_cliente_por_link', 30));
    }

    /**
     * Lo que le trajo el link a la tienda este mes (pedidos entregados): cuántos,
     * cuánto vendió y cuánto se ahorró frente a la comisión normal de hoy.
     *
     * @return array{pedidos: int, ventas: string, ahorro: string}
     */
    public static function resumenDelMes(Negocio $negocio): array
    {
        $fila = DB::table('pedido')
            ->where('negocio_id', $negocio->id)
            ->where('origen', 'link_tienda')
            ->where('estado', 'entregado')
            ->where('entregado_en', '>=', now()->startOfMonth())
            ->selectRaw('COUNT(*) AS pedidos, COALESCE(SUM(subtotal), 0) AS ventas, COALESCE(SUM(comision_plataforma), 0) AS comision')
            ->first();
        $ahorro = max(0, (float) $fila->ventas * self::comisionNormalPct() / 100 - (float) $fila->comision);

        return [
            'pedidos' => (int) $fila->pedidos,
            'ventas' => number_format((float) $fila->ventas, 2, '.', ''),
            'ahorro' => number_format($ahorro, 2, '.', ''),
        ];
    }

    /** "8" o "2,5": el % como se escribe en los textos. */
    public static function textoPct(float $pct): string
    {
        return rtrim(rtrim(number_format($pct, 2, ',', ''), '0'), ',');
    }

    private static function enUso(string $slug, int $negocioId): bool
    {
        // Las tiendas borradas guardan su link: así un afiche viejo nunca abre otra tienda.
        return Negocio::withTrashed()->where('slug', $slug)->where('id', '!=', $negocioId)->exists();
    }
}
