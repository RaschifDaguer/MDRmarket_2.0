<?php

namespace App\Support;

use App\Models\BitacoraAdmin;
use App\Models\Usuario;
use Illuminate\Support\Str;

/**
 * Deja una línea en la bitácora del administrador. Si quien lo llama ya abrió
 * una transacción (aprobar, cancelar…), la línea entra en esa misma
 * transacción: no se guarda una aprobación sin su línea de bitácora.
 */
class Bitacora
{
    /**
     * @param  Usuario|null  $admin  Quien lo hizo; si no se indica, el usuario con sesión
     *                               (sin sesión, como en la consola o una tarea automática, queda vacío).
     */
    public static function anotar(string $accion, string $entidad, int|string|null $entidadId, ?string $detalle = null, ?Usuario $admin = null): BitacoraAdmin
    {
        $admin ??= auth()->user();

        return BitacoraAdmin::create([
            'admin_id' => $admin?->id,
            'accion' => $accion,
            'entidad' => $entidad,
            'entidad_id' => is_numeric($entidadId) ? (int) $entidadId : null,
            'detalle' => $detalle === null ? null : Str::limit($detalle, 500, '…'),
        ]);
    }
}
