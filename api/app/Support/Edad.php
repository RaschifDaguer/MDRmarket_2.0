<?php

namespace App\Support;

use App\Models\Usuario;
use Illuminate\Validation\ValidationException;

/**
 * Edad mínima para trabajar en MDR Market: 18 años para ser repartidor o
 * registrar un negocio. La edad sale de usuario.fecha_nacimiento.
 */
class Edad
{
    public const MINIMA = 18;

    /** ¿Cumplió ya la edad mínima? Falso si no tiene fecha de nacimiento. */
    public static function esMayor(Usuario $usuario): bool
    {
        return $usuario->fecha_nacimiento !== null
            && $usuario->fecha_nacimiento->copy()->addYears(self::MINIMA)->toDateString() <= Vencimientos::hoyTexto();
    }

    /**
     * 422 en "fecha_nacimiento" si no la escribió o si es menor de edad.
     * Las cuentas que ya son repartidor o comerciante no se revisan de nuevo.
     */
    public static function exigirMayor(Usuario $usuario, string $mensajeMenor): void
    {
        if ($usuario->fecha_nacimiento === null) {
            throw ValidationException::withMessages(['fecha_nacimiento' => 'Escribe tu fecha de nacimiento.']);
        }
        if (! self::esMayor($usuario)) {
            throw ValidationException::withMessages(['fecha_nacimiento' => $mensajeMenor]);
        }
    }
}
