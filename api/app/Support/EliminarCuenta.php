<?php

namespace App\Support;

use App\Models\Documento;
use App\Models\Pedido;
use App\Models\Usuario;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Eliminar la cuenta de un usuario (lo usan DELETE /api/me y la página web
 * /eliminar-cuenta). No se borra la fila: se anonimiza y se da de baja, porque
 * los pedidos, reseñas y registros de venta de los negocios siguen apuntando
 * a ella. Se borra todo lo personal: carnet, selfie, licencias, direcciones,
 * archivos multimedia, dispositivos, notificaciones, favoritos, chats,
 * comprobantes de pago y el QR de cobro de sus negocios.
 */
class EliminarCuenta
{
    /**
     * Comprueba la contraseña y que no tenga pedidos en curso, y elimina la cuenta.
     *
     * @throws ValidationException con el error en "password" (contraseña mala) o "cuenta" (no se puede eliminar todavía)
     */
    public static function eliminar(Usuario $usuario, string $password): void
    {
        if (! Hash::check($password, $usuario->password)) {
            throw ValidationException::withMessages(['password' => 'La contraseña es incorrecta.']);
        }
        if ($usuario->tieneSancion('todos')) {
            throw ValidationException::withMessages([
                'cuenta' => 'Tu cuenta tiene una sanción vigente, por ahora no se puede eliminar.',
            ]);
        }

        $archivos = DB::transaction(function () use ($usuario) {
            // Se bloquea la fila para que no entre un pedido nuevo mientras se elimina.
            $usuario = Usuario::lockForUpdate()->findOrFail($usuario->id);
            self::verificarPedidos($usuario);

            $archivos = self::datosPersonales($usuario);
            self::darDeBajaNegociosYRepartidor($usuario);
            self::anonimizar($usuario);

            return $archivos;
        });

        // Los archivos se borran al final: si algo falló antes, no se pierden.
        foreach ($archivos['privados'] as $ruta) {
            Archivos::borrarPrivado($ruta);
        }
        Archivos::borrarPublico($archivos['foto']);
        Storage::disk(config('filesystems.media_disk'))->deleteDirectory('multimedia/u'.$usuario->id);
    }

    /** No se puede eliminar con pedidos en curso: como cliente, como dueño de un negocio o como repartidor. */
    private static function verificarPedidos(Usuario $usuario): void
    {
        $activos = fn () => Pedido::whereIn('estado', Pedido::ESTADOS_ACTIVOS);

        if ($activos()->where('comprador_id', $usuario->id)->exists()) {
            throw ValidationException::withMessages([
                'cuenta' => 'Tienes pedidos en curso. Espera a que lleguen o cancélalos antes de eliminar tu cuenta.',
            ]);
        }
        if ($activos()->whereIn('negocio_id', $usuario->negocios()->select('id'))->exists()) {
            throw ValidationException::withMessages([
                'cuenta' => 'Tu negocio tiene pedidos en curso. Termínalos antes de eliminar tu cuenta.',
            ]);
        }
        // Pagos con QR que su negocio tiene que devolver: primero se resuelven.
        if (Pedido::whereIn('negocio_id', $usuario->negocios()->select('id'))->where('estado_pago', 'por_devolver')->exists()) {
            throw ValidationException::withMessages([
                'cuenta' => 'Tu negocio tiene pagos con QR por devolver. Devuélvelos y márcalos en la app antes de eliminar tu cuenta.',
            ]);
        }
        if ($activos()->where('repartidor_id', $usuario->id)->exists()) {
            throw ValidationException::withMessages([
                'cuenta' => 'Tienes una entrega en curso. Termínala antes de eliminar tu cuenta.',
            ]);
        }
    }

    /** Borra de la base lo personal y devuelve las rutas de los archivos que hay que borrar del disco. */
    private static function datosPersonales(Usuario $usuario): array
    {
        $privados = Documento::where('usuario_id', $usuario->id)->pluck('archivo_url')->all();
        // Comprobantes de sus pagos con QR y el QR de cobro de sus negocios (ver PagoQr).
        $privados = array_merge($privados,
            DB::table('pedido')->where('comprador_id', $usuario->id)->whereNotNull('comprobante_url')->pluck('comprobante_url')->all(),
            $usuario->negocios()->whereNotNull('qr_cobro_url')->pluck('qr_cobro_url')->all());
        DB::table('pedido')->where('comprador_id', $usuario->id)->update(['comprobante_url' => null]);
        $usuario->negocios()->update([
            'qr_cobro_url' => null, 'qr_cobro_banco' => null, 'qr_cobro_titular' => null, 'qr_cobro_actualizado_en' => now(),
        ]);

        Documento::where('usuario_id', $usuario->id)->delete();
        $usuario->direcciones()->delete();
        DB::table('dispositivo')->where('usuario_id', $usuario->id)->delete();
        DB::table('notificacion')->where('usuario_id', $usuario->id)->delete();
        DB::table('favorito')->where('usuario_id', $usuario->id)->delete();
        DB::table('llegada_link')->where('usuario_id', $usuario->id)->delete();
        // Su rastro GPS como repartidor (de todos modos se borra solo a los días).
        DB::table('ubicacion_repartidor')->where('repartidor_id', $usuario->id)->delete();
        // Chats: lo que escribió y las conversaciones completas de sus compras
        // (ahí se habla de su casa y de cómo encontrarla).
        DB::table('mensaje_pedido')
            ->where('usuario_id', $usuario->id)
            ->orWhereIn('pedido_id', DB::table('pedido')->where('comprador_id', $usuario->id)->select('id'))
            ->delete();
        DB::table('chat_lectura')->where('usuario_id', $usuario->id)->delete();

        // Sus pedidos quedan para el historial del negocio, pero sin su dirección
        // exacta ni sus notas: el punto se redondea a unos 1 km (sirve para
        // estadísticas por zona, no para encontrar la casa).
        DB::table('pedido')->where('comprador_id', $usuario->id)->update([
            'direccion_entrega' => 'Dirección eliminada',
            'referencia_entrega' => null,
            'notas' => null,
            'latitud_entrega' => DB::raw('ROUND(latitud_entrega, 2)'),
            'longitud_entrega' => DB::raw('ROUND(longitud_entrega, 2)'),
        ]);

        return ['privados' => $privados, 'foto' => $usuario->foto_perfil_url];
    }

    /** Sus negocios salen del catálogo (el historial queda) y su perfil de repartidor queda fuera de línea. */
    private static function darDeBajaNegociosYRepartidor(Usuario $usuario): void
    {
        $negocios = $usuario->negocios()->select('id');

        // Solo se muestran los negocios "aprobado": al suspenderlo sale del catálogo y se cierra.
        $usuario->negocios()->update(['abierto' => false, 'estado_verificacion' => 'suspendido']);
        DB::table('producto')->whereIn('negocio_id', $negocios)->update(['disponible' => false]);

        if ($usuario->repartidor) {
            $usuario->repartidor->forceFill(['disponible' => false, 'estado_verificacion' => 'suspendido'])->save();
            // La placa y el RUAT son datos personales (y la placa no se puede repetir).
            DB::table('vehiculo')->where('repartidor_id', $usuario->id)->update([
                'placa' => null, 'ruat' => null, 'en_uso' => false, 'deleted_at' => now(),
            ]);
        }
    }

    /** Deja la cuenta sin datos personales, sin acceso, y la da de baja (borrado lógico). */
    private static function anonimizar(Usuario $usuario): void
    {
        $emailAnterior = $usuario->email;

        $usuario->forceFill([
            'nombre' => 'Cuenta',
            'apellido' => 'eliminada',
            'email' => "eliminada-{$usuario->id}@mdrmarket.invalid",
            'telefono' => null,
            'ci_numero' => null,
            'ci_complemento' => '',
            'ci_expedido' => null,
            'fecha_nacimiento' => null,
            'foto_perfil_url' => null,
            'password' => Hash::make(Str::random(40)),
            'activo' => false,
            'es_admin' => false,
            'app_authentication_secret' => null,
            'app_authentication_recovery_codes' => null,
            'remember_token' => null,
            // El saldo MDR no se retira: se pierde al eliminar la cuenta (Términos, punto 9).
            'saldo' => 0,
            'codigo_invitacion' => null,
        ])->save();

        $usuario->tokens()->delete();
        DB::table('password_reset_tokens')->where('email', $emailAnterior)->delete();
        $usuario->delete();
    }
}
