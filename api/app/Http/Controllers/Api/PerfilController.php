<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\UsuarioResource;
use App\Models\TipoDocumento;
use App\Support\Vencimientos;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class PerfilController extends Controller
{
    /**
     * GET /api/me/faltantes/{rol} — qué le falta al usuario para usar un rol
     * (sale de sp_datos_faltantes). La app muestra solo eso, sin repetir lo
     * que ya llenó. Lista vacía = completo.
     */
    public function faltantes(Request $request, string $rol): JsonResponse
    {
        abort_unless(in_array($rol, ['cliente', 'repartidor', 'comerciante'], true), 404);

        $codigos = array_map(
            fn ($fila) => $fila->dato,
            DB::select('CALL sp_datos_faltantes(?, ?)', [$request->user()->id, $rol])
        );
        $tipos = TipoDocumento::get(['codigo', 'nombre', 'descripcion', 'pide_vencimiento'])->keyBy('codigo');

        // Repartidores y comerciantes tienen que ser mayores de 18: se pide la fecha de nacimiento.
        $usuario = $request->user();
        if ($rol !== 'cliente' && $usuario->fecha_nacimiento === null) {
            $codigos[] = 'fecha_nacimiento';
        }

        $faltantes = array_map(fn (string $codigo) => $this->describir($codigo, $tipos), $codigos);

        // Documentos aprobados que ya vencieron: hay que subir uno nuevo (salvo que ya lo subió y está en revisión).
        $existentes = array_column($faltantes, 'codigo');
        foreach (Vencimientos::vencidos($usuario, $rol) as $vencido) {
            $codigo = 'documento.'.$vencido['tipo']->codigo
                .($vencido['vehiculo_id'] ? ':vehiculo'.$vencido['vehiculo_id'] : '')
                .($vencido['negocio_id'] ? ':negocio'.$vencido['negocio_id'] : '');
            if ($vencido['en_revision'] || in_array($codigo, $existentes, true)) {
                continue;
            }
            $item = $this->describir($codigo, $tipos);
            $faltantes[] = [
                ...$item,
                'texto' => $item['texto'].' (venció el '.$vencido['documento']->vence_en->format('d/m/Y').')',
                'vencido' => true,
            ];
        }

        return response()->json([
            'rol' => $rol,
            'completo' => $faltantes === [],
            'faltantes' => $faltantes,
        ]);
    }

    /** PUT /api/me — actualizar datos personales (ej. cuentas antiguas sin apellido o CI). */
    public function actualizar(Request $request): UsuarioResource
    {
        $usuario = $request->user();
        $complemento = (string) $request->input('ci_complemento', $usuario->ci_complemento ?? '');

        $datos = $request->validate([
            'nombre' => ['sometimes', 'required', 'string', 'max:100'],
            'apellido' => ['sometimes', 'required', 'string', 'max:100'],
            'telefono' => ['sometimes', 'nullable', 'string', 'max:20'],
            'ci_numero' => [
                'sometimes', 'required', 'string', 'max:20',
                Rule::unique('usuario', 'ci_numero')->where('ci_complemento', $complemento)->ignore($usuario->id),
            ],
            'ci_complemento' => ['sometimes', 'nullable', 'string', 'max:5'],
            'ci_expedido' => ['sometimes', 'nullable', Rule::in(['LP', 'CB', 'SC', 'OR', 'PT', 'CH', 'TJ', 'BE', 'PD'])],
            'fecha_nacimiento' => ['sometimes', 'nullable', 'date_format:Y-m-d', 'before:today', 'after:1900-01-01'],
        ], [
            'fecha_nacimiento.date_format' => 'Escribe tu fecha de nacimiento así: aaaa-mm-dd.',
            'fecha_nacimiento.before' => 'Esa fecha de nacimiento no es válida.',
            'fecha_nacimiento.after' => 'Esa fecha de nacimiento no es válida.',
        ], ['ci_numero' => 'número de carnet']);

        // La fecha de nacimiento se escribe una sola vez (de ella depende la edad mínima para repartir y vender).
        if (array_key_exists('fecha_nacimiento', $datos)) {
            $actual = $usuario->fecha_nacimiento?->toDateString();
            if ($actual !== null && $datos['fecha_nacimiento'] !== $actual) {
                throw ValidationException::withMessages([
                    'fecha_nacimiento' => 'Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.',
                ]);
            }
            if ($datos['fecha_nacimiento'] === null) {
                unset($datos['fecha_nacimiento']);
            }
        }

        if (array_key_exists('ci_complemento', $datos)) {
            $datos['ci_complemento'] = (string) ($datos['ci_complemento'] ?? '');
        }
        $usuario->update($datos);

        return new UsuarioResource($usuario);
    }

    /**
     * Convierte el código de sp_datos_faltantes en algo que la app pueda
     * mostrar y resolver. Ej. "documento.ci_reverso" → "Foto del carnet de identidad (reverso)".
     */
    private function describir(string $codigo, $tipos): array
    {
        if (str_starts_with($codigo, 'documento.')) {
            [$tipo, $de] = array_pad(explode(':', substr($codigo, strlen('documento.')), 2), 2, null);
            $nombre = $tipos[$tipo]->nombre ?? $tipo;

            return [
                'codigo' => $codigo,
                'tipo' => 'documento',
                'documento' => $tipo,
                // true = al subirlo hay que escribir hasta cuándo vale (campo vence_en).
                'pide_vencimiento' => (bool) ($tipos[$tipo]->pide_vencimiento ?? false),
                'vencido' => false,
                // "Foto: Carnet de identidad (anverso)"; sin repetir si ya dice "Foto…".
                'texto' => str_starts_with($nombre, 'Foto') ? $nombre : 'Foto: '.$nombre,
                // Qué es y dónde se saca (ej. "Permiso especial de la Alcaldía…").
                'ayuda' => $tipos[$tipo]->descripcion ?? null,
                'vehiculo_id' => $de && str_starts_with($de, 'vehiculo') ? (int) substr($de, 8) : null,
                'negocio_id' => $de && str_starts_with($de, 'negocio') ? (int) substr($de, 7) : null,
            ];
        }

        [$base, $id] = array_pad(explode(':', $codigo, 2), 2, null);
        $texto = match ($base) {
            'apellido' => 'Tu apellido',
            'ci_numero' => 'Tu número de carnet',
            'fecha_nacimiento' => 'Tu fecha de nacimiento',
            'vehiculo' => 'Registrar tu vehículo',
            'vehiculo.placa' => 'Número de placa del vehículo',
            'vehiculo.ruat' => 'Número de RUAT del vehículo',
            'negocio' => 'Registrar tu negocio',
            'negocio.ubicacion' => 'Ubicación de tu negocio en el mapa',
            'negocio.foto' => 'Foto de tu negocio',
            default => $codigo,
        };

        return [
            'codigo' => $codigo,
            'tipo' => 'dato',
            'documento' => null,
            'texto' => $texto,
            'ayuda' => null,
            'vehiculo_id' => str_starts_with($base, 'vehiculo.') ? (int) $id : null,
            'negocio_id' => str_starts_with($base, 'negocio.') ? (int) $id : null,
        ];
    }
}
