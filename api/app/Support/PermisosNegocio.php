<?php

namespace App\Support;

use App\Models\Categoria;
use App\Models\Documento;
use App\Models\Negocio;
use App\Models\TipoDocumento;
use Illuminate\Database\Query\Builder as QueryBuilder;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Permisos especiales de un negocio: vender bebidas alcohólicas (licorería)
 * o medicamentos (farmacia). Cada permiso pide documentos extra, definidos en
 * la base (tipo_documento.condicion_negocio + requisito_rol):
 *   alcohol  → Autorización de expendio + Licencia de funcionamiento
 *   farmacia → Resolución del SEDES + Licencia de funcionamiento
 */
class PermisosNegocio
{
    public const NOMBRES = [
        'alcohol' => 'vender bebidas alcohólicas',
        'farmacia' => 'vender medicamentos',
    ];

    /** Permisos que tiene marcados el negocio. @return list<string> */
    public static function delNegocio(Negocio $negocio): array
    {
        return array_values(array_filter([
            $negocio->vende_alcohol ? 'alcohol' : null,
            $negocio->es_farmacia ? 'farmacia' : null,
        ]));
    }

    /** Documentos obligatorios para ese permiso. @return Collection<int, TipoDocumento> */
    public static function documentos(string $permiso): Collection
    {
        return TipoDocumento::query()
            ->where('activo', true)
            ->where('ambito', 'negocio')
            ->whereRaw('FIND_IN_SET(?, condicion_negocio) > 0', [$permiso])
            ->whereIn('id', fn ($q) => $q->select('tipo_documento_id')->from('requisito_rol')
                ->where('rol', 'comerciante')->where('obligatorio', 1))
            ->orderBy('id')
            ->get();
    }

    /**
     * Documentos de ese permiso que todavía no están aprobados para el negocio.
     * Uno aprobado pero vencido cuenta como no aprobado: es igual que no tenerlo.
     *
     * @return Collection<int, TipoDocumento>
     */
    public static function sinAprobar(Negocio $negocio, string $permiso): Collection
    {
        $aprobados = Documento::where('negocio_id', $negocio->id)
            ->where('estado', 'aprobado')
            ->where(fn ($q) => $q->whereNull('vence_en')->orWhere('vence_en', '>=', Vencimientos::hoyTexto()))
            ->pluck('tipo_documento_id')
            ->map(fn ($id) => (int) $id)
            ->all();

        return static::documentos($permiso)
            ->reject(fn (TipoDocumento $t) => in_array((int) $t->id, $aprobados, true))
            ->values();
    }

    /**
     * Negocios que tienen vencido un documento de un permiso (aprobado pero
     * vencido, sin otro aprobado que todavía valga), por permiso:
     * ['alcohol' => [3, 8], 'farmacia' => [4]]. Hasta que suban el nuevo, ese
     * negocio no puede vender los productos de ese permiso.
     *
     * @return array<string, list<int>>
     */
    public static function negociosConPermisoVencido(): array
    {
        $hoy = Vencimientos::hoyTexto();
        $filas = Documento::query()
            ->join('tipo_documento as td', 'td.id', '=', 'documento.tipo_documento_id')
            ->join('negocio as n', 'n.id', '=', 'documento.negocio_id')
            ->whereNull('n.deleted_at')
            ->where('documento.estado', 'aprobado')
            ->where('documento.vence_en', '<', $hoy)
            ->where('td.pide_vencimiento', 1)
            ->whereNotNull('td.condicion_negocio')
            ->whereNotExists(fn ($q) => $q->selectRaw('1')->from('documento as vigente')
                ->whereColumn('vigente.negocio_id', 'documento.negocio_id')
                ->whereColumn('vigente.tipo_documento_id', 'documento.tipo_documento_id')
                ->where('vigente.estado', 'aprobado')
                ->where(fn ($w) => $w->whereNull('vigente.vence_en')->orWhere('vigente.vence_en', '>=', $hoy)))
            ->get(['documento.negocio_id', 'documento.tipo_documento_id', 'td.condicion_negocio', 'n.vende_alcohol', 'n.es_farmacia']);

        $exigidos = DB::table('requisito_rol')->where('rol', 'comerciante')->where('obligatorio', 1)
            ->pluck('tipo_documento_id')->map(fn ($id) => (int) $id)->all();

        $vencidos = [];
        foreach ($filas as $fila) {
            if (! in_array((int) $fila->tipo_documento_id, $exigidos, true)) {
                continue;
            }
            $permisos = explode(',', $fila->condicion_negocio);
            foreach (['alcohol' => $fila->vende_alcohol, 'farmacia' => $fila->es_farmacia] as $permiso => $marcado) {
                if ($marcado && in_array($permiso, $permisos, true)) {
                    $vencidos[$permiso][] = (int) $fila->negocio_id;
                }
            }
        }

        return array_map(fn (array $ids) => array_values(array_unique($ids)), $vencidos);
    }

    /**
     * Saca del catálogo (consulta sobre v_catalogo_producto) los productos de
     * los negocios con el permiso vencido. Es el único lugar donde se decide:
     * el catálogo y los pedidos pasan por aquí, así un permiso vencido cuenta
     * como un permiso que falta.
     */
    public static function sinPermisosVencidos(QueryBuilder $consulta): QueryBuilder
    {
        foreach (static::negociosConPermisoVencido() as $permiso => $negocioIds) {
            $categorias = Categoria::where('permiso', $permiso)->pluck('id');
            $consulta->whereNot(fn ($q) => $q->whereIn('negocio_id', $negocioIds)->whereIn('categoria_id', $categorias));
        }

        return $consulta;
    }

    /**
     * Documentos que le falta aprobar al negocio según sus permisos (para el
     * panel). La licencia de funcionamiento cuenta una sola vez.
     *
     * @return list<string>
     */
    public static function pendientes(Negocio $negocio): array
    {
        $pendientes = [];
        foreach (static::delNegocio($negocio) as $permiso) {
            foreach (static::sinAprobar($negocio, $permiso) as $tipo) {
                $pendientes[$tipo->codigo] = $tipo->nombre;
            }
        }

        return array_values($pendientes);
    }

    /**
     * Publicar un producto en una categoría que pide permiso (bebidas
     * alcohólicas, medicamentos):
     *   - el negocio tiene que tener marcado ese permiso;
     *   - si ya está aprobado (se ve en el catálogo), sus documentos de ese
     *     permiso tienen que estar aprobados. Si está en revisión, el
     *     administrador los revisa antes de aprobar el negocio.
     * Si no, 422 en "categoria_id".
     */
    public static function exigirParaCategoria(Negocio $negocio, int $categoriaId): void
    {
        $permiso = Categoria::whereKey($categoriaId)->value('permiso');
        if ($permiso === null) {
            return;
        }

        if (! in_array($permiso, static::delNegocio($negocio), true)) {
            throw ValidationException::withMessages(['categoria_id' => $permiso === 'alcohol'
                ? 'Para vender bebidas alcohólicas, marca «Vendo bebidas alcohólicas» en el perfil de tu negocio y sube sus permisos.'
                : 'Solo las farmacias pueden vender medicamentos. Marca «Es una farmacia» en el perfil de tu negocio y sube sus permisos.']);
        }

        if ($negocio->estaAprobado() && ($faltan = static::sinAprobar($negocio, $permiso))->isNotEmpty()) {
            throw ValidationException::withMessages(['categoria_id' => 'Para '.self::NOMBRES[$permiso]
                .' tienen que estar aprobados: '.$faltan->pluck('nombre')->implode(', ')
                .'. Súbelos en Más → Documentos; te avisamos cuando los revisemos.']);
        }
    }
}
