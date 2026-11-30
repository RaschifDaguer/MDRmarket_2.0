<?php

namespace App\Http\Controllers;

use App\Models\Usuario;
use App\Support\EliminarCuenta;
use Illuminate\Contracts\View\View;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\ValidationException;

/** Página web para pedir la eliminación de la cuenta (la pide Google Play). */
class EliminarCuentaController extends Controller
{
    public function formulario(): View
    {
        return view('eliminar-cuenta', ['resultado' => null, 'error' => null]);
    }

    public function eliminar(Request $request): View
    {
        $datos = $request->validate([
            'email' => ['required', 'email', 'max:191'],
            'password' => ['required', 'string'],
            'entiendo' => ['accepted'],
        ], [
            'entiendo.accepted' => 'Marca la casilla para confirmar que entiendes que no se puede deshacer.',
        ]);

        $usuario = Usuario::where('email', $datos['email'])->first();

        try {
            if (! $usuario || ! Hash::check($datos['password'], $usuario->password)) {
                throw ValidationException::withMessages(['password' => 'Correo o contraseña incorrectos.']);
            }
            EliminarCuenta::eliminar($usuario, $datos['password']);
        } catch (ValidationException $e) {
            return view('eliminar-cuenta', ['resultado' => null, 'error' => $e->validator->errors()->first()]);
        }

        return view('eliminar-cuenta', ['resultado' => 'eliminada', 'error' => null]);
    }
}
