<?php

namespace App\Support;

use App\Models\Configuracion;
use App\Models\Documento;
use Carbon\Carbon;

/**
 * Cómo se muestra en el panel el vencimiento de un documento (etiqueta y color).
 * Las fechas ("hoy en Bolivia" y hasta cuándo es "vence pronto") salen de
 * App\Support\Vencimientos, la misma regla que usa la API: así el panel y la
 * app nunca dicen cosas distintas.
 */
class Vencimiento
{
    public const VENCIDO = 'vencido';

    public const POR_VENCER = 'por_vencer';

    /** Fecha de vencimiento (puede venir como texto o como fecha según el modelo), o null. */
    public static function fecha(Documento $documento): ?Carbon
    {
        $valor = $documento->vence_en;

        return blank($valor) ? null : Carbon::parse($valor)->startOfDay();
    }

    /** Hoy en Bolivia, como fecha (YYYY-MM-DD). */
    public static function hoy(): string
    {
        return Vencimientos::hoyTexto();
    }

    public static function diasAviso(): int
    {
        return (int) Configuracion::valor('dias_aviso_vencimiento', Vencimientos::DIAS_AVISO);
    }

    /** Último día (inclusive) en que un documento cuenta como "por vencer". */
    public static function limiteAviso(): string
    {
        return Vencimientos::limiteAvisoTexto();
    }

    /** 'vencido', 'por_vencer' o null (sin fecha o todavía lejos). */
    public static function estado(Documento $documento): ?string
    {
        $fecha = self::fecha($documento)?->toDateString();
        if ($fecha === null) {
            return null;
        }

        return match (true) {
            $fecha < self::hoy() => self::VENCIDO,
            $fecha <= self::limiteAviso() => self::POR_VENCER,
            default => null,
        };
    }

    public static function etiqueta(?string $estado): ?string
    {
        return match ($estado) {
            self::VENCIDO => 'Vencido',
            self::POR_VENCER => 'Vence pronto',
            default => null,
        };
    }

    public static function color(?string $estado): string
    {
        return $estado === self::VENCIDO ? 'danger' : 'warning';
    }
}
