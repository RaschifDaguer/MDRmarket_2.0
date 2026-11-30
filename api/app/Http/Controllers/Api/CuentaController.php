<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\RegistroRequest;
use App\Mail\CodigoRecuperacion;
use App\Models\Usuario;
use App\Support\EliminarCuenta;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Mail;
use Illuminate\Validation\ValidationException;
use Throwable;

/** Recuperar y cambiar la contraseña, y eliminar la cuenta. */
class CuentaController extends Controller
{
    /** Minutos que vale el código que llega al correo. */
    private const MINUTOS_CODIGO = 15;

    /** Códigos equivocados que se aceptan antes de invalidar el código. */
    private const MAX_INTENTOS = 5;

    /**
     * POST /api/auth/recuperar — manda al correo un código de 6 dígitos.
     * Siempre responde lo mismo, exista o no la cuenta (para no revelar quién está registrado).
     */
    public function recuperar(Request $request): JsonResponse
    {
        $datos = $request->validate(['email' => ['required', 'email', 'max:191']]);

        $usuario = Usuario::where('email', $datos['email'])->first();
        if ($usuario && $usuario->activo) {
            $codigo = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);

            // Un código por correo: el nuevo reemplaza al anterior y reinicia los intentos.
            DB::table('password_reset_tokens')->updateOrInsert(
                ['email' => $usuario->email],
                ['token' => Hash::make($codigo), 'created_at' => now()],
            );
            Cache::forget($this->claveIntentos($usuario->email));

            // Se envía al momento (no hay cola de trabajos en el servidor). Si el
            // correo falla, se anota el error pero se responde igual: un 500 solo
            // para cuentas que existen revelaría quién está registrado.
            try {
                Mail::to($usuario->email)->send(new CodigoRecuperacion($usuario->nombre, $codigo, self::MINUTOS_CODIGO));
            } catch (Throwable $e) {
                report($e);
            }
        }

        return response()->json([
            'message' => 'Si el correo está registrado, te enviamos un código para cambiar tu contraseña.',
        ]);
    }

    /** POST /api/auth/restablecer — cambia la contraseña con el código del correo y cierra todas las sesiones. */
    public function restablecer(Request $request): JsonResponse
    {
        $datos = $request->validate([
            'email' => ['required', 'email', 'max:191'],
            'codigo' => ['required', 'digits:6'],
            'password' => ['required', 'string', 'confirmed', RegistroRequest::reglaPassword()],
        ], [
            'codigo.digits' => 'El código tiene 6 números.',
        ]);

        $usuario = Usuario::where('email', $datos['email'])->first();
        $fila = $usuario && $usuario->activo
            ? DB::table('password_reset_tokens')->where('email', $usuario->email)->first()
            : null;

        $vencido = $fila && Carbon::parse($fila->created_at)->addMinutes(self::MINUTOS_CODIGO)->isPast();
        if (! $fila || $vencido) {
            if ($fila) {
                DB::table('password_reset_tokens')->where('email', $fila->email)->delete();
            }
            throw ValidationException::withMessages(['codigo' => 'El código no es válido o ya venció.']);
        }

        if (! Hash::check($datos['codigo'], $fila->token)) {
            $clave = $this->claveIntentos($usuario->email);
            $intentos = Cache::add($clave, 1, now()->addMinutes(self::MINUTOS_CODIGO)) ? 1 : Cache::increment($clave);

            if ($intentos >= self::MAX_INTENTOS) {
                DB::table('password_reset_tokens')->where('email', $usuario->email)->delete();
                Cache::forget($clave);
                throw ValidationException::withMessages([
                    'codigo' => 'Te equivocaste demasiadas veces. Pide un código nuevo.',
                ]);
            }
            throw ValidationException::withMessages(['codigo' => 'El código no es válido o ya venció.']);
        }

        $usuario->forceFill(['password' => $datos['password']])->save();
        DB::table('password_reset_tokens')->where('email', $usuario->email)->delete();
        Cache::forget($this->claveIntentos($usuario->email));
        // Si alguien más tenía la cuenta abierta, queda afuera.
        $usuario->tokens()->delete();

        return response()->json(['message' => 'Listo, cambiamos tu contraseña. Inicia sesión con la nueva.']);
    }

    /** PUT /api/me/password — cambia la contraseña con la sesión abierta; las demás sesiones se cierran. */
    public function cambiarPassword(Request $request): JsonResponse
    {
        $usuario = $request->user();
        $datos = $request->validate([
            'password_actual' => ['required', 'string'],
            'password' => ['required', 'string', 'confirmed', 'different:password_actual', RegistroRequest::reglaPassword()],
        ], [
            'password.different' => 'La contraseña nueva tiene que ser distinta a la actual.',
        ]);

        if (! Hash::check($datos['password_actual'], $usuario->password)) {
            throw ValidationException::withMessages(['password_actual' => 'La contraseña actual es incorrecta.']);
        }

        $usuario->forceFill(['password' => $datos['password']])->save();

        // Se cierran las demás sesiones; esta sigue abierta.
        $actual = $usuario->currentAccessToken();
        $usuario->tokens()->when($actual?->id, fn ($consulta, $id) => $consulta->where('id', '<>', $id))->delete();

        return response()->json(['message' => 'Contraseña cambiada.']);
    }

    /** DELETE /api/me — elimina la cuenta (ver App\Support\EliminarCuenta). */
    public function eliminar(Request $request): JsonResponse
    {
        $datos = $request->validate(['password' => ['required', 'string']]);

        EliminarCuenta::eliminar($request->user(), $datos['password']);

        return response()->json(['message' => 'Tu cuenta fue eliminada.']);
    }

    private function claveIntentos(string $email): string
    {
        return 'restablecer-intentos:'.mb_strtolower($email);
    }
}
