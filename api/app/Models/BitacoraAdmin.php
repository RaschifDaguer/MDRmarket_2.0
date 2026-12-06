<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Una línea de la bitácora de acciones del administrador. Solo se agregan líneas:
 * la base de datos no deja cambiar ni borrar las que ya existen (triggers).
 * `admin_id` es null cuando lo hizo una tarea automática o la consola.
 */
class BitacoraAdmin extends Model
{
    protected $table = 'bitacora_admin';

    // Solo tiene created_at.
    public const UPDATED_AT = null;

    protected $fillable = ['admin_id', 'accion', 'entidad', 'entidad_id', 'detalle'];

    /** Código de la acción => cómo se lee en el panel. */
    public const ACCIONES = [
        'negocio_aprobado' => 'Aprobó un negocio',
        'negocio_rechazado' => 'Rechazó un negocio',
        'negocio_suspendido' => 'Suspendió un negocio',
        'repartidor_aprobado' => 'Aprobó a un repartidor',
        'repartidor_rechazado' => 'Rechazó a un repartidor',
        'repartidor_suspendido' => 'Suspendió a un repartidor',
        'documento_aprobado' => 'Aprobó un documento',
        'documento_rechazado' => 'Rechazó un documento',
        'admin_otorgado' => 'Dio permiso de administrador',
        'admin_quitado' => 'Quitó permiso de administrador',
        'cuenta_activada' => 'Activó una cuenta',
        'cuenta_desactivada' => 'Desactivó una cuenta',
        'pedido_cancelado' => 'Canceló un pedido',
        'reporte_resuelto' => 'Resolvió un reporte',
        'reporte_descartado' => 'Descartó un reporte',
        'configuracion_cambiada' => 'Cambió la configuración',
        'tarifa_envio_creada' => 'Creó una tarifa de envío',
        'tarifa_envio_editada' => 'Editó una tarifa de envío',
        'tarifa_envio_eliminada' => 'Eliminó una tarifa de envío',
        'cupon_creado' => 'Creó un cupón',
        'cupon_editado' => 'Editó un cupón',
        'cupon_eliminado' => 'Eliminó un cupón',
        'saldo_regalado' => 'Regaló saldo MDR',
    ];

    public const ENTIDADES = [
        'negocio' => 'Negocio',
        'repartidor' => 'Repartidor',
        'documento' => 'Documento',
        'usuario' => 'Usuario',
        'pedido' => 'Pedido',
        'reporte' => 'Reporte',
        'configuracion' => 'Configuración',
        'tarifa_envio' => 'Tarifa de envío',
        'cupon' => 'Cupón',
    ];

    public function admin(): BelongsTo
    {
        return $this->belongsTo(Usuario::class, 'admin_id')->withTrashed();
    }

    public function scopeDe(Builder $query, string $entidad, int|string $id): void
    {
        $query->where('entidad', $entidad)->where('entidad_id', $id);
    }

    public static function etiquetaAccion(string $accion): string
    {
        return self::ACCIONES[$accion] ?? ucfirst(str_replace('_', ' ', $accion));
    }

    public static function etiquetaEntidad(string $entidad): string
    {
        return self::ENTIDADES[$entidad] ?? ucfirst(str_replace('_', ' ', $entidad));
    }

    /** "Nombre (correo)" o "Tarea automática". */
    public function quien(): string
    {
        return $this->admin ? "{$this->admin->nombre_completo} ({$this->admin->email})" : 'Tarea automática';
    }
}
