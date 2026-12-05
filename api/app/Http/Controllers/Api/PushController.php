<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Dispositivo;
use App\Support\PushWeb;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Notificaciones push en el navegador (Web Push): la app pide la clave del
 * servidor, el navegador da una dirección (endpoint) con dos claves y la app
 * la guarda aquí. Desde ahí cada aviso nuevo también llega como notificación
 * (ver PushWeb y Notificacion::booted).
 */
class PushController extends Controller
{
    /** GET /api/push/clave — si el servidor tiene las notificaciones activadas y su clave pública. */
    public function clave(): JsonResponse
    {
        return response()->json([
            'activo' => PushWeb::activo(),
            'clave_publica' => PushWeb::activo() ? PushWeb::clavePublica() : null,
        ]);
    }

    /** POST /api/push/dispositivos — guarda (o renueva) el navegador del usuario. */
    public function guardar(Request $request): JsonResponse
    {
        abort_unless(PushWeb::activo(), 503, 'Las notificaciones no están activadas en este servidor.');

        $datos = $request->validate([
            'endpoint' => ['required', 'string', 'max:500', 'url:https', function (string $campo, mixed $valor, \Closure $falla) {
                if (! PushWeb::endpointPermitido((string) $valor)) {
                    $falla('Esa dirección no es de un servicio de notificaciones conocido.');
                }
            }],
            'claves.p256dh' => ['required', 'string', 'max:100', 'regex:/^[A-Za-z0-9_-]+=*$/'],
            'claves.auth' => ['required', 'string', 'max:50', 'regex:/^[A-Za-z0-9_-]+=*$/'],
            'navegador' => ['nullable', 'string', 'max:120'],
        ], [
            'endpoint.url' => 'La dirección de notificaciones no es válida.',
        ]);

        $usuario = $request->user();

        // La dirección es de ESTE navegador: si antes era de otra cuenta (otra
        // persona usó el mismo navegador), pasa a la cuenta que está ahora.
        Dispositivo::updateOrCreate(['token' => $datos['endpoint']], [
            'usuario_id' => $usuario->id,
            'plataforma' => 'web',
            'clave_p256dh' => $datos['claves']['p256dh'],
            'clave_auth' => $datos['claves']['auth'],
            'navegador' => $datos['navegador'] ?? null,
            'ultimo_uso_en' => now(),
        ]);

        // Como mucho los últimos aparatos usados: los viejos casi seguro ya no existen.
        Dispositivo::where('usuario_id', $usuario->id)
            ->latest('ultimo_uso_en')->latest('id')
            ->skip(PushWeb::MAXIMO_POR_USUARIO)->take(100)
            ->pluck('id')
            ->whenNotEmpty(fn ($viejos) => Dispositivo::whereIn('id', $viejos)->delete());

        return response()->json([
            'message' => 'Listo: en este dispositivo te llegarán las notificaciones.',
            'dispositivos' => Dispositivo::where('usuario_id', $usuario->id)->count(),
        ], 201);
    }

    /** DELETE /api/push/dispositivos — deja de mandar a ese navegador (al desactivar o al cerrar sesión). */
    public function borrar(Request $request): JsonResponse
    {
        $datos = $request->validate(['endpoint' => ['required', 'string', 'max:500']]);

        $borrados = Dispositivo::where('usuario_id', $request->user()->id)
            ->where('token', $datos['endpoint'])
            ->delete();

        return response()->json([
            'message' => 'Listo: en este dispositivo ya no te llegarán notificaciones.',
            'borrados' => $borrados,
        ]);
    }
}
