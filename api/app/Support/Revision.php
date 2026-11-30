<?php

namespace App\Support;

use App\Models\Documento;
use App\Models\Negocio;
use App\Models\Notificacion;
use App\Models\Repartidor;
use App\Models\Usuario;
use Illuminate\Support\Facades\DB;

/**
 * Decisiones del administrador sobre negocios, repartidores y documentos. Cada una deja un
 * aviso en `notificacion` para el dueño y una línea en la bitácora (en la misma transacción).
 * Las usa el panel (/admin).
 */
class Revision
{
    public static function aprobarNegocio(Negocio $negocio): void
    {
        DB::transaction(function () use ($negocio) {
            $negocio->forceFill(['estado_verificacion' => 'aprobado'])->save();
            Notificacion::avisar($negocio->usuario_id, 'negocio_aprobado',
                '¡Tu negocio está activo!', "«{$negocio->nombre}» ya aparece en el catálogo.");
            Bitacora::anotar('negocio_aprobado', 'negocio', $negocio->id, "«{$negocio->nombre}»");
        });
    }

    public static function rechazarNegocio(Negocio $negocio, string $motivo): void
    {
        DB::transaction(function () use ($negocio, $motivo) {
            $negocio->forceFill(['estado_verificacion' => 'rechazado'])->save();
            Notificacion::avisar($negocio->usuario_id, 'negocio_rechazado',
                'Tu negocio no fue aprobado', $motivo);
            Bitacora::anotar('negocio_rechazado', 'negocio', $negocio->id, "«{$negocio->nombre}». Motivo: $motivo");
        });
    }

    public static function suspenderNegocio(Negocio $negocio, string $motivo): void
    {
        DB::transaction(function () use ($negocio, $motivo) {
            $negocio->forceFill(['estado_verificacion' => 'suspendido'])->save();
            Notificacion::avisar($negocio->usuario_id, 'negocio_suspendido',
                'Tu negocio fue suspendido', $motivo);
            Bitacora::anotar('negocio_suspendido', 'negocio', $negocio->id, "«{$negocio->nombre}». Motivo: $motivo");
        });
    }

    /** Aprueba al repartidor y sus vehículos que estaban en revisión. */
    public static function aprobarRepartidor(Repartidor $repartidor): void
    {
        DB::transaction(function () use ($repartidor) {
            $repartidor->forceFill(['estado_verificacion' => 'aprobado', 'verificado_en' => now()])->save();
            $repartidor->vehiculos()->where('estado_verificacion', 'pendiente')->update(['estado_verificacion' => 'aprobado']);
            Notificacion::avisar($repartidor->usuario_id, 'repartidor_aprobado',
                '¡Ya eres repartidor!', 'Tu cuenta de repartidor fue aprobada. Ya puedes cambiar a la vista repartidor.');
            Bitacora::anotar('repartidor_aprobado', 'repartidor', $repartidor->usuario_id, self::nombreDe($repartidor));
        });
    }

    /** Rechaza al repartidor y sus vehículos que estaban en revisión. */
    public static function rechazarRepartidor(Repartidor $repartidor, string $motivo): void
    {
        DB::transaction(function () use ($repartidor, $motivo) {
            $repartidor->forceFill(['estado_verificacion' => 'rechazado'])->save();
            $repartidor->vehiculos()->where('estado_verificacion', 'pendiente')->update(['estado_verificacion' => 'rechazado']);
            Notificacion::avisar($repartidor->usuario_id, 'repartidor_rechazado',
                'Tu solicitud de repartidor no fue aprobada', $motivo);
            Bitacora::anotar('repartidor_rechazado', 'repartidor', $repartidor->usuario_id, self::nombreDe($repartidor).". Motivo: $motivo");
        });
    }

    public static function suspenderRepartidor(Repartidor $repartidor, string $motivo): void
    {
        DB::transaction(function () use ($repartidor, $motivo) {
            $repartidor->forceFill(['estado_verificacion' => 'suspendido', 'disponible' => false])->save();
            Notificacion::avisar($repartidor->usuario_id, 'repartidor_suspendido',
                'Tu cuenta de repartidor fue suspendida', $motivo);
            Bitacora::anotar('repartidor_suspendido', 'repartidor', $repartidor->usuario_id, self::nombreDe($repartidor).". Motivo: $motivo");
        });
    }

    /**
     * Aprueba un documento. Si es de los que vencen (licencia, permisos), $venceEn
     * es la fecha (YYYY-MM-DD) que el administrador leyó en la foto.
     */
    public static function aprobarDocumento(Documento $documento, Usuario $admin, ?string $venceEn = null): void
    {
        DB::transaction(function () use ($documento, $admin, $venceEn) {
            $datos = [
                'estado' => 'aprobado',
                'observacion' => null,
                'revisado_por' => $admin->id,
                'revisado_en' => now(),
            ];
            if ($venceEn !== null) {
                $datos['vence_en'] = $venceEn;
            }
            $documento->forceFill($datos)->save();

            $detalle = $documento->tipo?->nombre;
            if ($venceEn !== null) {
                $detalle .= '. Vence el '.date('d/m/Y', strtotime($venceEn));
            }
            Bitacora::anotar('documento_aprobado', 'documento', $documento->id, $detalle, $admin);
        });
    }

    /**
     * Rechaza uno o varios documentos de la misma persona (ej. los dos lados
     * del carnet) y le deja un solo aviso con lo que debe volver a subir.
     * En la bitácora queda una línea por documento.
     *
     * @param  iterable<Documento>  $documentos
     */
    public static function rechazarDocumentos(iterable $documentos, Usuario $admin, string $motivo): void
    {
        $documentos = collect($documentos);
        DB::transaction(function () use ($documentos, $admin, $motivo) {
            foreach ($documentos as $documento) {
                $documento->forceFill([
                    'estado' => 'rechazado',
                    'observacion' => $motivo,
                    'revisado_por' => $admin->id,
                    'revisado_en' => now(),
                ])->save();
                Bitacora::anotar('documento_rechazado', 'documento', $documento->id,
                    $documento->tipo?->nombre.". Motivo: $motivo", $admin);
            }
            Notificacion::avisar($documentos->first()->usuario_id, 'documento_rechazado',
                'Vuelve a subir: '.Documento::nombreDe($documentos), $motivo);
        });
    }

    private static function nombreDe(Repartidor $repartidor): string
    {
        return (string) $repartidor->usuario?->nombre_completo;
    }
}
