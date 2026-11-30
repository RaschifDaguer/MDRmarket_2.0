<?php

namespace App\Filament;

use App\Models\Usuario;
use Closure;
use Filament\Infolists\Components\TextEntry;

/**
 * Fecha de nacimiento y edad de una persona en el panel, con un aviso en rojo si es
 * menor de 18 años o si no cargó su fecha. Aprobar sigue siendo posible: es solo una alerta.
 */
class Edad
{
    /** "15/03/2001 (24 años)" o "—". */
    public static function texto(?Usuario $usuario): string
    {
        $fecha = $usuario?->fecha_nacimiento;

        return $fecha ? $fecha->format('d/m/Y').' ('.$fecha->age.' años)' : '—';
    }

    /** "Menor de 18 años", "Sin fecha de nacimiento" o null si todo está bien. */
    public static function aviso(?Usuario $usuario): ?string
    {
        return match (true) {
            $usuario === null => null,
            $usuario->fecha_nacimiento === null => 'Sin fecha de nacimiento',
            $usuario->esMenorDeEdad() => 'Menor de 18 años',
            default => null,
        };
    }

    /**
     * Dos campos para un infolist.
     *
     * @param  Closure(mixed): ?Usuario  $usuarioDe  Saca la persona del registro que se está viendo.
     * @return array<TextEntry>
     */
    public static function campos(Closure $usuarioDe): array
    {
        return [
            TextEntry::make('nacimiento')
                ->label('Nacimiento')
                ->state(fn ($record) => self::texto($usuarioDe($record))),
            TextEntry::make('aviso_edad')
                ->hiddenLabel()
                ->badge()
                ->color('danger')
                ->icon('heroicon-o-exclamation-triangle')
                ->state(fn ($record) => self::aviso($usuarioDe($record)))
                ->visible(fn ($record) => self::aviso($usuarioDe($record)) !== null),
        ];
    }
}
