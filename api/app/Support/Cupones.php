<?php

namespace App\Support;

use App\Models\Cupon;
use App\Models\Negocio;
use App\Models\Usuario;
use Illuminate\Validation\ValidationException;

/**
 * Cupones de descuento. Los crea el administrador en el panel y los paga MDR
 * Market, no la tienda: el cliente paga el total con el descuento y MDR Market
 * le reconoce a la tienda ese monto, que se resta de la comisión que la tienda
 * le debe. El descuento es solo sobre los productos (el envío se paga
 * completo, es del repartidor).
 *
 * Un cupón cuenta como usado mientras su pedido no esté cancelado ni
 * rechazado: si el pedido se cancela, el cliente lo puede volver a usar.
 */
final class Cupones
{
    /** Busca el cupón por su código (sin importar mayúsculas ni espacios). Bloqueado = dentro de una transacción, para contar bien los usos. */
    public static function buscar(string $codigo, bool $bloquear = false): ?Cupon
    {
        $codigo = mb_strtoupper(preg_replace('/\s+/', '', $codigo));
        $query = Cupon::where('codigo', $codigo);

        return ($bloquear ? $query->lockForUpdate() : $query)->first();
    }

    /**
     * Revisa que el cupón sirva para este pedido y devuelve el descuento en Bs.
     *
     * @throws ValidationException en "cupon", con el motivo
     */
    public static function descuento(?Cupon $cupon, Usuario $usuario, Negocio $negocio, float $subtotal): float
    {
        $error = fn (string $mensaje) => throw ValidationException::withMessages(['cupon' => $mensaje]);

        if ($cupon === null) {
            $error('Ese cupón no existe. Revisa que esté bien escrito.');
        }
        if (! $cupon->activo) {
            $error('Este cupón ya no está activo.');
        }
        if ($cupon->inicia_en !== null && $cupon->inicia_en->isFuture()) {
            $error('Este cupón vale desde el '.$cupon->inicia_en->setTimezone('America/La_Paz')->format('d/m/Y H:i').'.');
        }
        if ($cupon->vence_en !== null && $cupon->vence_en->isPast()) {
            $error('Este cupón ya venció.');
        }
        if ($cupon->negocio_id !== null && (int) $cupon->negocio_id !== (int) $negocio->id) {
            $error('Este cupón es solo para «'.($cupon->negocio?->nombre ?? 'otra tienda').'».');
        }
        if ($subtotal < (float) $cupon->compra_minima) {
            $error('Este cupón es para compras desde Bs '.number_format((float) $cupon->compra_minima, 2).' en productos.');
        }
        $enPie = fn () => $usuario->pedidos()->whereNotIn('estado', ['cancelado', 'rechazado']);
        if ($cupon->solo_primer_pedido && $enPie()->exists()) {
            $error('Este cupón es solo para tu primer pedido.');
        }
        if ($cupon->usos_maximos !== null && $cupon->usos()->count() >= $cupon->usos_maximos) {
            $error('Este cupón ya se terminó.');
        }
        if ($enPie()->where('cupon_id', $cupon->id)->count() >= $cupon->usos_por_usuario) {
            $error($cupon->usos_por_usuario === 1 ? 'Ya usaste este cupón.' : 'Ya usaste este cupón las '.$cupon->usos_por_usuario.' veces que se puede.');
        }

        return self::calcular($cupon, $subtotal);
    }

    /** Cuánto descuenta sobre ese valor de productos (nunca más que los productos). */
    public static function calcular(Cupon $cupon, float $subtotal): float
    {
        $descuento = $cupon->tipo === 'porcentaje'
            ? round($subtotal * (float) $cupon->valor / 100, 2)
            : (float) $cupon->valor;
        if ($cupon->tope !== null) {
            $descuento = min($descuento, (float) $cupon->tope);
        }

        return round(max(0, min($descuento, $subtotal)), 2);
    }

    /** "10 % de descuento (hasta Bs 15.00)" o "Bs 5.00 de descuento". */
    public static function texto(Cupon $cupon): string
    {
        $texto = $cupon->tipo === 'porcentaje'
            ? rtrim(rtrim(number_format((float) $cupon->valor, 2, '.', ''), '0'), '.').' % de descuento'
            : 'Bs '.number_format((float) $cupon->valor, 2).' de descuento';
        if ($cupon->tipo === 'porcentaje' && $cupon->tope !== null) {
            $texto .= ' (hasta Bs '.number_format((float) $cupon->tope, 2).')';
        }
        if ((float) $cupon->compra_minima > 0) {
            $texto .= ' en compras desde Bs '.number_format((float) $cupon->compra_minima, 2);
        }

        return $texto;
    }
}
