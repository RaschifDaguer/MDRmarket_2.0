<?php

namespace App\Support;

use App\Models\Configuracion;
use App\Models\MovimientoSaldo;
use App\Models\Notificacion;
use App\Models\Pedido;
use App\Models\Usuario;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Saldo MDR: dinero dentro de la app que solo sirve para pagar productos en
 * MDR Market (no se retira ni se transfiere). Lo paga MDR Market, igual que
 * los cupones (ver Cupones). Se gana:
 * - invitando a un amigo: los dos ganan `bono_invitacion` cuando el amigo
 *   recibe su primer pedido de al menos `compra_minima_invitacion` en productos;
 * - con un regalo del administrador (panel: Usuarios -> Regalar saldo);
 * - con el vuelto: `cashback_pct` % de los productos de cada pedido recibido.
 * Se usa en el checkout ("Usar mi saldo") y vuelve si ese pedido se cancela.
 */
final class Saldo
{
    /** Letras y números que no se confunden (sin 0/O ni 1/I/L). */
    private const CARACTERES = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

    /**
     * Suma (monto positivo) o resta (negativo) saldo y deja el movimiento.
     * Bloquea la fila del usuario: dos movimientos a la vez no se pisan.
     *
     * @param  array{pedido_id?: int, referido_id?: int, creado_por?: int}  $extra
     *
     * @throws ValidationException en "saldo" si no alcanza
     */
    public static function mover(int $usuarioId, float $monto, string $tipo, string $descripcion, array $extra = []): MovimientoSaldo
    {
        $monto = round($monto, 2);

        return DB::transaction(function () use ($usuarioId, $monto, $tipo, $descripcion, $extra) {
            $usuario = Usuario::withTrashed()->lockForUpdate()->findOrFail($usuarioId);
            $nuevo = round((float) $usuario->saldo + $monto, 2);
            if ($nuevo < 0) {
                throw ValidationException::withMessages(['saldo' => 'No tienes saldo suficiente.']);
            }
            $usuario->forceFill(['saldo' => $nuevo])->save();

            return MovimientoSaldo::create([
                'usuario_id' => $usuarioId,
                'tipo' => $tipo,
                'monto' => $monto,
                'saldo_despues' => $nuevo,
                'descripcion' => Str::limit($descripcion, 250, '…'),
            ] + $extra);
        });
    }

    /** Pedido cancelado o rechazado: le devuelve el saldo que usó (una sola vez). */
    public static function devolverDelPedido(Pedido $pedido): void
    {
        if ((float) $pedido->saldo_usado <= 0 || self::yaTiene($pedido->comprador_id, $pedido->id, 'devolucion')) {
            return;
        }
        $que = $pedido->estado === 'rechazado' ? "La tienda rechazó el pedido #{$pedido->id}" : "Se canceló el pedido #{$pedido->id}";
        self::mover($pedido->comprador_id, (float) $pedido->saldo_usado, 'devolucion',
            "{$que}: te devolvimos el saldo que usaste", ['pedido_id' => $pedido->id]);
    }

    /** Pedido entregado: el vuelto del cliente y, si es su primer pedido, el bono de la invitación. */
    public static function alEntregar(Pedido $pedido): void
    {
        self::vuelto($pedido);
        self::bonoInvitacion($pedido);
    }

    /** `cashback_pct` % de lo que pagó por los productos (sin lo que puso MDR Market). */
    private static function vuelto(Pedido $pedido): void
    {
        $pct = (float) Configuracion::valor('cashback_pct', 0);
        // round() antes de floor(): 35 × 2 puede dar 69.999… y perder un centavo.
        $monto = floor(round(((float) $pedido->subtotal - (float) $pedido->descuento) * $pct, 6)) / 100;
        if ($monto < 0.01 || self::yaTiene($pedido->comprador_id, $pedido->id, 'cashback')) {
            return;
        }
        $pctTexto = self::numero($pct);
        self::mover($pedido->comprador_id, $monto, 'cashback', "Vuelto del {$pctTexto} % de tu pedido #{$pedido->id}", ['pedido_id' => $pedido->id]);
        Notificacion::avisar($pedido->comprador_id, 'saldo_ganado', 'Ganaste Bs '.number_format($monto, 2).' de saldo MDR',
            "Es el {$pctTexto} % de tu pedido #{$pedido->id}. Úsalo en tu próxima compra.", $pedido->id);
    }

    /** Los dos ganan cuando el amigo invitado recibe su primer pedido que llega a la compra mínima. */
    private static function bonoInvitacion(Pedido $pedido): void
    {
        $bono = round((float) Configuracion::valor('bono_invitacion', 0), 2);
        $amigo = Usuario::find($pedido->comprador_id);
        if ($bono <= 0 || $amigo?->invitado_por === null
            || (float) $pedido->subtotal < (float) Configuracion::valor('compra_minima_invitacion', 0)
            // Ya lo ganó con un pedido anterior (su propio bono no tiene referido_id).
            || MovimientoSaldo::where('usuario_id', $amigo->id)->where('tipo', 'invitacion')->whereNull('referido_id')->exists()) {
            return;
        }

        $texto = 'Bs '.number_format($bono, 2);
        $invitador = Usuario::where('activo', true)->find($amigo->invitado_por);
        self::mover($amigo->id, $bono, 'invitacion',
            'Bono de bienvenida por usar el código de '.($invitador?->nombre ?? 'un amigo'), ['pedido_id' => $pedido->id]);
        Notificacion::avisar($amigo->id, 'saldo_ganado', "Ganaste {$texto} de saldo MDR",
            'Es tu bono de bienvenida por usar un código de invitación.', $pedido->id);

        // Si quien lo invitó eliminó o le desactivaron la cuenta, solo gana el amigo.
        if ($invitador !== null) {
            self::mover($invitador->id, $bono, 'invitacion', "{$amigo->nombre} recibió su primer pedido con tu código",
                ['pedido_id' => $pedido->id, 'referido_id' => $amigo->id]);
            Notificacion::avisar($invitador->id, 'saldo_ganado', "Ganaste {$texto} de saldo MDR",
                "{$amigo->nombre} usó tu código y recibió su primer pedido. ¡Gracias por invitar!");
        }
    }

    /** Su código para invitar. La primera vez se arma con su nombre (ej. EMMA7KQ) y se guarda. */
    public static function codigo(Usuario $usuario): string
    {
        if ($usuario->codigo_invitacion === null) {
            $base = Str::limit(preg_replace('/[^A-Z]/', '', Str::upper(Str::ascii($usuario->nombre))), 4, '') ?: 'MDR';
            do {
                $codigo = $base.collect(range(1, 3))->map(fn () => self::CARACTERES[random_int(0, strlen(self::CARACTERES) - 1)])->implode('');
            } while (Usuario::withTrashed()->where('codigo_invitacion', $codigo)->exists());
            $usuario->forceFill(['codigo_invitacion' => $codigo])->save();
        }

        return $usuario->codigo_invitacion;
    }

    /** Puede escribir el código de quien lo invitó: todavía no puso uno y no recibió ningún pedido. */
    public static function puedePonerCodigo(Usuario $usuario): bool
    {
        return $usuario->invitado_por === null
            && ! $usuario->pedidos()->where('estado', 'entregado')->exists();
    }

    /**
     * Anota quién lo invitó (con el código de esa persona).
     *
     * @throws ValidationException en "codigo"
     */
    public static function ponerInvitacion(Usuario $usuario, string $codigo): void
    {
        $error = fn (string $mensaje) => throw ValidationException::withMessages(['codigo' => $mensaje]);
        $codigo = Str::upper(preg_replace('/\s+/', '', $codigo));

        DB::transaction(function () use ($usuario, $codigo, $error) {
            $usuario = Usuario::lockForUpdate()->findOrFail($usuario->id);
            if ($usuario->invitado_por !== null) {
                $error('Ya pusiste el código de quien te invitó.');
            }
            if (! self::puedePonerCodigo($usuario)) {
                $error('El código de invitación es para cuentas nuevas: se pone antes de recibir tu primer pedido.');
            }
            if ((float) Configuracion::valor('bono_invitacion', 0) <= 0) {
                $error('Las invitaciones están pausadas por ahora.');
            }
            $invitador = Usuario::where('codigo_invitacion', $codigo)->where('activo', true)->first();
            if ($invitador === null) {
                $error('Ese código no existe. Revisa que esté bien escrito.');
            }
            if ($invitador->is($usuario)) {
                $error('No puedes usar tu propio código.');
            }
            if ((int) $invitador->invitado_por === (int) $usuario->id) {
                $error('No puedes usar el código de alguien que invitaste tú.');
            }
            $usuario->forceFill(['invitado_por' => $invitador->id])->save();
        });
    }

    /** GET /api/saldo: su saldo, su código, cómo se gana y los últimos movimientos. */
    public static function datos(Usuario $usuario): array
    {
        $usuario->refresh();
        $invitador = $usuario->invitado_por ? Usuario::withTrashed()->find($usuario->invitado_por) : null;

        return [
            'saldo' => number_format((float) $usuario->saldo, 2, '.', ''),
            'codigo_invitacion' => self::codigo($usuario),
            // Para el mensaje de "Invita a un amigo": dónde se abre la app.
            'url_app' => url('/app/'),
            'bono_invitacion' => number_format((float) Configuracion::valor('bono_invitacion', 0), 2, '.', ''),
            'compra_minima_invitacion' => number_format((float) Configuracion::valor('compra_minima_invitacion', 0), 2, '.', ''),
            'cashback_pct' => (float) Configuracion::valor('cashback_pct', 0),
            // Solo el nombre de quien lo invitó (sin apellido ni datos de contacto).
            'invitado_por' => $invitador?->trashed() ? 'Cuenta eliminada' : $invitador?->nombre,
            'puede_poner_codigo' => self::puedePonerCodigo($usuario),
            'invitados' => Usuario::where('invitado_por', $usuario->id)->count(),
            'ganado_invitando' => number_format((float) MovimientoSaldo::where('usuario_id', $usuario->id)
                ->where('tipo', 'invitacion')->whereNotNull('referido_id')->sum('monto'), 2, '.', ''),
            'movimientos' => MovimientoSaldo::where('usuario_id', $usuario->id)
                ->latest('id')->limit(50)->get()
                ->map(fn (MovimientoSaldo $m) => [
                    'id' => $m->id,
                    'tipo' => $m->tipo,
                    'monto' => $m->monto,
                    'saldo_despues' => $m->saldo_despues,
                    'descripcion' => $m->descripcion,
                    'pedido_id' => $m->pedido_id,
                    'fecha' => $m->created_at,
                ])->values(),
        ];
    }

    private static function yaTiene(int $usuarioId, int $pedidoId, string $tipo): bool
    {
        return MovimientoSaldo::where('usuario_id', $usuarioId)->where('pedido_id', $pedidoId)->where('tipo', $tipo)->exists();
    }

    /** 2 -> "2", 2.5 -> "2.5". */
    private static function numero(float $valor): string
    {
        return rtrim(rtrim(number_format($valor, 2, '.', ''), '0'), '.');
    }
}
