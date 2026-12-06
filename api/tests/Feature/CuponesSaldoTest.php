<?php

namespace Tests\Feature;

use App\Filament\Resources\Cupones\Pages\ManageCupones;
use App\Filament\Resources\Usuarios\Pages\ListUsuarios;
use App\Models\BitacoraAdmin;
use App\Models\Configuracion;
use App\Models\Cupon;
use App\Models\MovimientoSaldo;
use App\Models\Negocio;
use App\Models\Notificacion;
use App\Models\Pedido;
use App\Models\Producto;
use App\Models\Usuario;
use App\Support\FlujoPedido;
use App\Support\Saldo;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Testing\TestResponse;
use Laravel\Sanctum\Sanctum;
use Livewire\Livewire;
use Tests\TestCase;

/**
 * Cupones de descuento y saldo MDR (ver App\Support\Cupones y App\Support\Saldo).
 * Los dos los paga MDR Market: la tienda cobra el total con descuento, su
 * comisión se calcula sobre el precio completo y ve cuánto le pone MDR Market.
 */
class CuponesSaldoTest extends TestCase
{
    use DatabaseTransactions;

    private const CASA = ['latitud' => -17.7895, 'longitud' => -63.1803];

    private Negocio $negocio;

    private Producto $producto;

    protected function setUp(): void
    {
        parent::setUp();
        // Valores fijos para las cuentas (la base de prueba podría tener otros).
        Configuracion::whereKey('comision_plataforma_pct')->update(['valor' => '10']);
        Configuracion::whereKey('bono_invitacion')->update(['valor' => '10']);
        Configuracion::whereKey('compra_minima_invitacion')->update(['valor' => '30']);
        Configuracion::whereKey('cashback_pct')->update(['valor' => '2']);
        $this->negocio = $this->crearNegocio(datos: ['nombre' => 'Salteñería Zzcupon']);
        $this->producto = $this->crearProducto($this->negocio, ['precio' => 20, 'stock' => 50]);
    }

    // ---------- Cupones ----------

    public function test_un_cupon_descuenta_solo_los_productos_y_lo_paga_mdr(): void
    {
        $this->crearCupon(['codigo' => 'ZZDIEZ', 'tipo' => 'porcentaje', 'valor' => 10, 'tope' => 3]);
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);

        // 2 × Bs 20 = Bs 40 en productos: el 10 % es 4, pero el tope es 3.
        $respuesta = $this->pedir(cantidad: 2, extra: ['cupon' => ' zzdiez '])->assertCreated();
        $envio = (float) $respuesta->json('costo_envio');
        $respuesta
            ->assertJsonPath('subtotal', '40.00')
            ->assertJsonPath('cupon', 'ZZDIEZ')
            ->assertJsonPath('descuento_cupon', '3.00')
            ->assertJsonPath('saldo_usado', '0.00')
            ->assertJsonPath('descuento', '3.00')
            // El envío se cobra completo.
            ->assertJsonPath('total', number_format(40 + $envio - 3, 2, '.', ''))
            // El cliente no ve la comisión ni lo que pone MDR Market.
            ->assertJsonMissingPath('comision')
            ->assertJsonMissingPath('pagado_por_mdr');

        $pedido = Pedido::findOrFail($respuesta->json('id'));
        // La comisión es sobre el precio completo: el descuento no lo pone la tienda.
        $this->assertSame('4.00', $pedido->comision_plataforma);

        Sanctum::actingAs($this->negocio->usuario);
        $this->getJson("/api/negocios/{$this->negocio->id}/pedidos/{$pedido->id}")
            ->assertOk()
            ->assertJsonPath('comision', '4.00')
            ->assertJsonPath('pagado_por_mdr', '3.00');
    }

    public function test_el_checkout_revisa_el_cupon_antes_de_pedir(): void
    {
        $this->crearCupon(['codigo' => 'ZZCINCO', 'tipo' => 'monto', 'valor' => 5, 'compra_minima' => 30,
            'descripcion' => 'Bs 5 de regalo']);
        Sanctum::actingAs($this->crearUsuario());

        $this->postJson('/api/cupones/validar', ['codigo' => 'zz cinco', 'negocio_id' => $this->negocio->id, 'subtotal' => 40])
            ->assertOk()
            ->assertExactJson([
                'codigo' => 'ZZCINCO',
                'descripcion' => 'Bs 5 de regalo',
                'texto' => 'Bs 5.00 de descuento en compras desde Bs 30.00',
                'descuento' => '5.00',
            ]);
        // Nunca descuenta más que los productos.
        Cupon::where('codigo', 'ZZCINCO')->update(['valor' => 100, 'compra_minima' => 0]);
        $this->postJson('/api/cupones/validar', ['codigo' => 'ZZCINCO', 'negocio_id' => $this->negocio->id, 'subtotal' => 12.5])
            ->assertOk()->assertJsonPath('descuento', '12.50');

        $this->postJson('/api/cupones/validar', ['negocio_id' => $this->negocio->id, 'subtotal' => 40])
            ->assertUnprocessable()->assertJsonValidationErrors(['codigo' => 'Escribe el código del cupón.']);
        $this->postJson('/api/cupones/validar', ['codigo' => 'ZZCINCO', 'negocio_id' => 999999999, 'subtotal' => 40])
            ->assertNotFound();
    }

    public function test_motivos_por_los_que_un_cupon_no_sirve(): void
    {
        $otraTienda = $this->crearNegocio(datos: ['nombre' => 'Heladería Zzotra']);
        $cliente = $this->crearUsuario();
        $casos = [
            'NOEXISTE' => [null, 'Ese cupón no existe. Revisa que esté bien escrito.'],
            'ZZAPAGADO' => [['activo' => false], 'Este cupón ya no está activo.'],
            'ZZVENCIDO' => [['vence_en' => now()->subMinute()], 'Este cupón ya venció.'],
            'ZZFUTURO' => [['inicia_en' => '2037-01-05 16:00:00'], 'Este cupón vale desde el 05/01/2037 12:00.'],
            'ZZOTRA' => [['negocio_id' => $otraTienda->id], 'Este cupón es solo para «Heladería Zzotra».'],
            'ZZMINIMO' => [['compra_minima' => 50], 'Este cupón es para compras desde Bs 50.00 en productos.'],
            'ZZAGOTADO' => [['usos_maximos' => 1], 'Este cupón ya se terminó.'],
        ];
        foreach ($casos as $codigo => [$datos, $mensaje]) {
            if ($datos !== null) {
                $this->crearCupon(['codigo' => $codigo, ...$datos]);
            }
        }
        // Otro cliente ya usó el único uso de ZZAGOTADO.
        $this->crearPedidoConCupon('ZZAGOTADO', $this->crearUsuario());

        Sanctum::actingAs($cliente);
        foreach ($casos as $codigo => [, $mensaje]) {
            $this->postJson('/api/cupones/validar', ['codigo' => $codigo, 'negocio_id' => $this->negocio->id, 'subtotal' => 40])
                ->assertUnprocessable()
                ->assertJsonValidationErrors(['cupon' => $mensaje]);
        }

        // Al pedir se revisa igual, y no se guarda nada.
        $antes = Pedido::count();
        $this->pedir(extra: ['cupon' => 'ZZVENCIDO'])
            ->assertUnprocessable()
            ->assertJsonValidationErrors(['cupon' => 'Este cupón ya venció.']);
        $this->assertSame($antes, Pedido::count());
    }

    public function test_un_cupon_por_cliente_y_vuelve_si_se_cancela_el_pedido(): void
    {
        $this->crearCupon(['codigo' => 'ZZUNAVEZ', 'tipo' => 'monto', 'valor' => 5]);
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);

        $id = $this->pedir(extra: ['cupon' => 'ZZUNAVEZ'])->assertCreated()->json('id');
        $this->pedir(extra: ['cupon' => 'ZZUNAVEZ'])
            ->assertUnprocessable()
            ->assertJsonValidationErrors(['cupon' => 'Ya usaste este cupón.']);

        // Cancelado: el cupón vuelve a quedar libre.
        $this->postJson("/api/pedidos/{$id}/cancelar", ['motivo' => 'Me equivoqué'])->assertOk();
        $this->pedir(extra: ['cupon' => 'ZZUNAVEZ'])->assertCreated()->assertJsonPath('descuento_cupon', '5.00');

        // Con más usos por cliente, el mensaje dice cuántos.
        Cupon::where('codigo', 'ZZUNAVEZ')->update(['usos_por_usuario' => 2]);
        $this->pedir(extra: ['cupon' => 'ZZUNAVEZ'])->assertCreated();
        $this->pedir(extra: ['cupon' => 'ZZUNAVEZ'])
            ->assertJsonValidationErrors(['cupon' => 'Ya usaste este cupón las 2 veces que se puede.']);
    }

    public function test_cupon_de_primer_pedido(): void
    {
        $this->crearCupon(['codigo' => 'ZZPRIMERO', 'solo_primer_pedido' => true]);
        $nuevo = $this->crearUsuario();
        Sanctum::actingAs($nuevo);
        $this->postJson('/api/cupones/validar', ['codigo' => 'ZZPRIMERO', 'negocio_id' => $this->negocio->id, 'subtotal' => 40])
            ->assertOk();

        $conPedidos = $this->crearUsuario();
        $this->crearPedido($this->negocio, $this->producto, comprador: $conPedidos);
        Sanctum::actingAs($conPedidos);
        $this->postJson('/api/cupones/validar', ['codigo' => 'ZZPRIMERO', 'negocio_id' => $this->negocio->id, 'subtotal' => 40])
            ->assertJsonValidationErrors(['cupon' => 'Este cupón es solo para tu primer pedido.']);
    }

    public function test_con_cuanto_paga_se_compara_con_el_total_con_descuento(): void
    {
        $this->crearCupon(['codigo' => 'ZZPAGA', 'tipo' => 'monto', 'valor' => 10]);
        Sanctum::actingAs($this->crearUsuario());

        $sinDescuento = $this->pedir(cantidad: 2)->assertCreated();
        $envio = (float) $sinDescuento->json('costo_envio');
        $justo = 40 + $envio - 10;

        $this->pedir(cantidad: 2, extra: ['cupon' => 'ZZPAGA', 'paga_con' => $justo - 1])
            ->assertJsonValidationErrors(['paga_con' => 'Tiene que ser al menos el total del pedido: Bs '.number_format($justo, 2).'.']);
        $this->pedir(cantidad: 2, extra: ['cupon' => 'ZZPAGA', 'paga_con' => $justo])
            ->assertCreated()
            ->assertJsonPath('cambio', '0.00');
    }

    // ---------- Saldo MDR ----------

    public function test_el_saldo_paga_productos_y_vuelve_si_se_cancela(): void
    {
        $cliente = $this->crearUsuario();
        Saldo::mover($cliente->id, 15, 'regalo', 'Para probar');
        Sanctum::actingAs($cliente);

        $respuesta = $this->pedir(cantidad: 2, extra: ['usar_saldo' => true])->assertCreated()
            ->assertJsonPath('saldo_usado', '15.00')
            ->assertJsonPath('descuento', '15.00');
        $id = $respuesta->json('id');
        $this->assertSame('0.00', $cliente->refresh()->saldo);
        $this->assertDatabaseHas('movimiento_saldo', [
            'usuario_id' => $cliente->id, 'tipo' => 'pago', 'monto' => -15, 'saldo_despues' => 0, 'pedido_id' => $id,
        ]);

        // La tienda lo rechaza: el saldo vuelve, una sola vez.
        $pedido = FlujoPedido::cambiar(Pedido::findOrFail($id), 'rechazado', $this->negocio->usuario, 'comerciante', 'Sin stock');
        $this->assertSame('15.00', $cliente->refresh()->saldo);
        Saldo::devolverDelPedido($pedido);
        $this->assertSame('15.00', $cliente->refresh()->saldo);
        $this->assertSame(1, MovimientoSaldo::where('pedido_id', $id)->where('tipo', 'devolucion')->count());

        // Rechazado: la tienda no vendió nada, así que MDR Market no le paga el descuento.
        Sanctum::actingAs($this->negocio->usuario);
        $this->getJson("/api/negocios/{$this->negocio->id}/pedidos/{$id}")
            ->assertOk()
            ->assertJsonPath('pagado_por_mdr', '0.00');

        Sanctum::actingAs($cliente);
        $this->getJson('/api/saldo')
            ->assertOk()
            ->assertJsonPath('saldo', '15.00')
            ->assertJsonPath('movimientos.0.tipo', 'devolucion')
            ->assertJsonPath('movimientos.0.monto', '15.00')
            ->assertJsonPath('movimientos.0.descripcion', "La tienda rechazó el pedido #{$id}: te devolvimos el saldo que usaste")
            ->assertJsonPath('movimientos.1.tipo', 'pago')
            ->assertJsonPath('movimientos.1.monto', '-15.00')
            ->assertJsonPath('movimientos.2.tipo', 'regalo');
    }

    public function test_el_saldo_no_paga_el_envio_y_se_suma_al_cupon(): void
    {
        $this->crearCupon(['codigo' => 'ZZJUNTOS', 'tipo' => 'monto', 'valor' => 5]);
        $cliente = $this->crearUsuario();
        Saldo::mover($cliente->id, 100, 'regalo', 'Para probar');
        Sanctum::actingAs($cliente);

        // Bs 40 en productos: 5 del cupón y 35 del saldo. El envío lo paga el cliente.
        $respuesta = $this->pedir(cantidad: 2, extra: ['cupon' => 'ZZJUNTOS', 'usar_saldo' => true])->assertCreated()
            ->assertJsonPath('descuento_cupon', '5.00')
            ->assertJsonPath('saldo_usado', '35.00')
            ->assertJsonPath('descuento', '40.00');
        $this->assertSame($respuesta->json('costo_envio'), $respuesta->json('total'));
        $this->assertSame('65.00', $cliente->refresh()->saldo);

        // Sin "usar_saldo" no se toca.
        $this->pedir(cantidad: 1)->assertCreated()->assertJsonPath('saldo_usado', '0.00');
        $this->assertSame('65.00', $cliente->refresh()->saldo);
    }

    public function test_al_recibir_el_pedido_gana_el_vuelto(): void
    {
        $this->crearCupon(['codigo' => 'ZZVUELTO', 'tipo' => 'monto', 'valor' => 5]);
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);

        // Bs 40 − 5 del cupón = 35 pagados: el 2 % es 0.70.
        $pedido = Pedido::findOrFail($this->pedir(cantidad: 2, extra: ['cupon' => 'ZZVUELTO'])->json('id'));
        $this->entregarPedido($pedido);

        $this->assertSame('0.70', $cliente->refresh()->saldo);
        $this->assertDatabaseHas('movimiento_saldo', [
            'usuario_id' => $cliente->id, 'tipo' => 'cashback', 'monto' => 0.70, 'pedido_id' => $pedido->id,
            'descripcion' => "Vuelto del 2 % de tu pedido #{$pedido->id}",
        ]);
        $this->assertDatabaseHas('notificacion', [
            'usuario_id' => $cliente->id, 'tipo' => 'saldo_ganado', 'titulo' => 'Ganaste Bs 0.70 de saldo MDR',
        ]);
        // Al tocar el aviso se abre su saldo, no el pedido.
        $aviso = collect($this->getJson('/api/notificaciones')->assertOk()->json('data'))->firstWhere('tipo', 'saldo_ganado');
        $this->assertSame('/saldo', $aviso['ruta']);

        // Apagado (0 %): no gana nada.
        Configuracion::whereKey('cashback_pct')->update(['valor' => '0']);
        $otro = Pedido::findOrFail($this->pedir(cantidad: 2)->json('id'));
        $this->entregarPedido($otro);
        $this->assertSame('0.70', $cliente->refresh()->saldo);
    }

    public function test_invitar_a_un_amigo_los_dos_ganan_con_su_primer_pedido(): void
    {
        Configuracion::whereKey('cashback_pct')->update(['valor' => '0']);
        $ana = $this->crearUsuario(['nombre' => 'Ana', 'apellido' => 'Zzinvita']);
        $beto = $this->crearUsuario(['nombre' => 'Beto', 'apellido' => 'Zzamigo']);

        Sanctum::actingAs($ana);
        $codigo = $this->getJson('/api/saldo')
            ->assertOk()
            ->assertJsonPath('saldo', '0.00')
            ->assertJsonPath('bono_invitacion', '10.00')
            ->assertJsonPath('compra_minima_invitacion', '30.00')
            ->assertJsonPath('cashback_pct', 0)
            ->json('codigo_invitacion');
        $this->assertMatchesRegularExpression('/^ANA[A-HJ-NP-Z2-9]{3}$/', $codigo);
        // Es siempre el mismo.
        $this->getJson('/api/saldo')->assertJsonPath('codigo_invitacion', $codigo);

        Sanctum::actingAs($beto);
        $this->postJson('/api/saldo/invitacion', ['codigo' => strtolower($codigo)])
            ->assertOk()
            ->assertJsonPath('invitado_por', 'Ana')
            ->assertJsonPath('puede_poner_codigo', false);

        // Primer pedido de solo Bs 20: no llega a la compra mínima, nadie gana todavía.
        $chico = Pedido::findOrFail($this->pedir(cantidad: 1)->json('id'));
        $this->entregarPedido($chico);
        $this->assertSame('0.00', $beto->refresh()->saldo);

        // El siguiente, de Bs 40, sí.
        $grande = Pedido::findOrFail($this->pedir(cantidad: 2)->json('id'));
        $this->entregarPedido($grande);
        $this->assertSame('10.00', $beto->refresh()->saldo);
        $this->assertSame('10.00', $ana->refresh()->saldo);
        $this->assertDatabaseHas('movimiento_saldo', [
            'usuario_id' => $ana->id, 'tipo' => 'invitacion', 'monto' => 10, 'referido_id' => $beto->id,
            'descripcion' => 'Beto recibió su primer pedido con tu código',
        ]);
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $ana->id, 'tipo' => 'saldo_ganado']);

        // Solo una vez.
        $otro = Pedido::findOrFail($this->pedir(cantidad: 2)->json('id'));
        $this->entregarPedido($otro);
        $this->assertSame('10.00', $beto->refresh()->saldo);
        $this->assertSame('10.00', $ana->refresh()->saldo);

        Sanctum::actingAs($ana);
        $this->getJson('/api/saldo')
            ->assertJsonPath('invitados', 1)
            ->assertJsonPath('ganado_invitando', '10.00')
            ->assertJsonPath('invitado_por', null);
    }

    public function test_reglas_del_codigo_de_invitacion(): void
    {
        $ana = $this->crearUsuario(['nombre' => 'Ana']);
        $codigoAna = Saldo::codigo($ana);
        $beto = $this->crearUsuario(['nombre' => 'Beto']);
        $codigoBeto = Saldo::codigo($beto);

        Sanctum::actingAs($ana);
        $casos = [
            '' => 'Escribe el código de quien te invitó.',
            'NOEXISTE1' => 'Ese código no existe. Revisa que esté bien escrito.',
            $codigoAna => 'No puedes usar tu propio código.',
        ];
        foreach ($casos as $codigo => $mensaje) {
            $this->postJson('/api/saldo/invitacion', ['codigo' => $codigo])
                ->assertUnprocessable()
                ->assertJsonValidationErrors(['codigo' => $mensaje]);
        }

        // Beto ya está invitado por Ana: Ana no puede usar el código de Beto.
        $beto->forceFill(['invitado_por' => $ana->id])->save();
        $this->postJson('/api/saldo/invitacion', ['codigo' => $codigoBeto])
            ->assertJsonValidationErrors(['codigo' => 'No puedes usar el código de alguien que invitaste tú.']);

        // Ya tiene uno puesto.
        Sanctum::actingAs($beto);
        $this->postJson('/api/saldo/invitacion', ['codigo' => $codigoAna])
            ->assertJsonValidationErrors(['codigo' => 'Ya pusiste el código de quien te invitó.']);

        // Ya recibió un pedido: no es cuenta nueva.
        $carla = $this->crearUsuario();
        $this->entregarPedido($this->crearPedido($this->negocio, $this->producto, comprador: $carla));
        Sanctum::actingAs($carla);
        $this->getJson('/api/saldo')->assertJsonPath('puede_poner_codigo', false);
        $this->postJson('/api/saldo/invitacion', ['codigo' => $codigoAna])
            ->assertJsonValidationErrors(['codigo' => 'El código de invitación es para cuentas nuevas: se pone antes de recibir tu primer pedido.']);

        // Invitaciones apagadas desde el panel.
        Configuracion::whereKey('bono_invitacion')->update(['valor' => '0']);
        Sanctum::actingAs($this->crearUsuario());
        $this->postJson('/api/saldo/invitacion', ['codigo' => $codigoAna])
            ->assertJsonValidationErrors(['codigo' => 'Las invitaciones están pausadas por ahora.']);
    }

    public function test_la_tienda_ve_lo_que_mdr_le_pago_en_el_mes(): void
    {
        Configuracion::whereKey('cashback_pct')->update(['valor' => '0']);
        $this->crearCupon(['codigo' => 'ZZMES', 'tipo' => 'monto', 'valor' => 6]);
        Sanctum::actingAs($this->crearUsuario());
        $pedido = Pedido::findOrFail($this->pedir(cantidad: 2, extra: ['cupon' => 'ZZMES'])->json('id'));
        $this->entregarPedido($pedido);
        // Los que no se entregaron no cuentan.
        $this->pedir(cantidad: 2, extra: ['cupon' => 'ZZMES', 'usar_saldo' => true]);

        Sanctum::actingAs($this->negocio->usuario);
        $this->getJson("/api/negocios/{$this->negocio->id}/resumen")
            ->assertOk()
            ->assertJsonPath('pagado_por_mdr_mes', '6.00');
    }

    public function test_al_eliminar_la_cuenta_se_pierde_el_saldo(): void
    {
        $cliente = $this->crearUsuario();
        Saldo::mover($cliente->id, 20, 'regalo', 'Para probar');
        Saldo::codigo($cliente);

        Sanctum::actingAs($cliente);
        $this->deleteJson('/api/me', ['password' => 'Secreta123'])->assertOk();

        $cliente = Usuario::withTrashed()->findOrFail($cliente->id);
        $this->assertSame('0.00', $cliente->saldo);
        $this->assertNull($cliente->codigo_invitacion);
    }

    public function test_los_terminos_explican_cupones_y_saldo(): void
    {
        $textos = collect($this->getJson('/api/terminos')->assertOk()->json('secciones'))->pluck('parrafos')->flatten()->implode(' ');
        $this->assertStringContainsString('Saldo MDR: es un saldo dentro de la aplicación', $textos);
        $this->assertStringContainsString('Los cupones y el saldo MDR que usa un cliente los paga MDR Market, no tu tienda', $textos);

        $privacidad = collect($this->getJson('/api/privacidad')->assertOk()->json('secciones'))->pluck('parrafos')->flatten()->implode(' ');
        $this->assertStringContainsString('si pusiste el código de alguien, quién te invitó', $privacidad);
    }

    // ---------- Panel ----------

    public function test_el_admin_crea_cupones_y_regala_saldo(): void
    {
        Filament::setCurrentPanel('admin');
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);

        Livewire::test(ManageCupones::class)
            ->callAction('create', data: [
                'codigo' => 'zzpanel15',
                'descripcion' => '15 % para probar',
                'tipo' => 'porcentaje',
                'valor' => 15,
                'tope' => 20,
                'compra_minima' => 0,
                'usos_por_usuario' => 1,
                'activo' => true,
            ])
            ->assertHasNoFormErrors();
        $cupon = Cupon::where('codigo', 'ZZPANEL15')->firstOrFail();
        $this->assertSame($admin->id, (int) $cupon->creado_por);
        $this->assertTrue(BitacoraAdmin::where('accion', 'cupon_creado')->where('entidad_id', $cupon->id)
            ->where('detalle', 'like', 'ZZPANEL15: 15 % de descuento (hasta Bs 20.00)%')->exists());

        // Porcentaje de más de 100: no.
        Livewire::test(ManageCupones::class)
            ->callAction('create', data: ['codigo' => 'ZZMAL', 'tipo' => 'porcentaje', 'valor' => 150, 'compra_minima' => 0, 'usos_por_usuario' => 1])
            ->assertHasFormErrors(['valor' => 'max']);

        // Uno ya usado no se borra (se desactiva).
        $this->crearPedidoConCupon('ZZPANEL15', $this->crearUsuario());
        Livewire::test(ManageCupones::class)->assertActionHidden(TestAction::make('delete')->table($cupon));

        $cliente = $this->crearUsuario(['nombre' => 'Rosa']);
        Livewire::test(ListUsuarios::class)
            ->callAction(TestAction::make('regalarSaldo')->table($cliente), data: ['monto' => 12.5, 'motivo' => 'Disculpas por la demora'])
            ->assertHasNoFormErrors()
            ->assertNotified();
        $this->assertSame('12.50', $cliente->refresh()->saldo);
        $this->assertDatabaseHas('movimiento_saldo', [
            'usuario_id' => $cliente->id, 'tipo' => 'regalo', 'monto' => 12.5, 'creado_por' => $admin->id,
            'descripcion' => 'Disculpas por la demora',
        ]);
        $this->assertTrue(BitacoraAdmin::where('accion', 'saldo_regalado')->where('entidad_id', $cliente->id)->exists());
        $this->assertTrue(Notificacion::where('usuario_id', $cliente->id)->where('titulo', 'MDR Market te regaló Bs 12.50 de saldo')->exists());

        // Más de Bs 500 de una vez: no.
        Livewire::test(ListUsuarios::class)
            ->callAction(TestAction::make('regalarSaldo')->table($cliente), data: ['monto' => 501, 'motivo' => 'Mucho'])
            ->assertHasFormErrors(['monto' => 'max']);
    }

    // ---------- Ayudas ----------

    private function crearCupon(array $datos): Cupon
    {
        return Cupon::create([
            'tipo' => 'porcentaje',
            'valor' => 10,
            'compra_minima' => 0,
            'usos_por_usuario' => 1,
            'activo' => true,
            ...$datos,
        ]);
    }

    /** Pedido en la base que ya usó ese cupón (sin pasar por la API). */
    private function crearPedidoConCupon(string $codigo, Usuario $comprador): Pedido
    {
        $pedido = $this->crearPedido($this->negocio, $this->producto, comprador: $comprador);
        $cupon = Cupon::where('codigo', $codigo)->firstOrFail();
        $pedido->forceFill(['cupon_id' => $cupon->id, 'cupon_codigo' => $cupon->codigo, 'descuento' => 2, 'descuento_cupon' => 2])->save();

        return $pedido;
    }

    private function pedir(int $cantidad = 1, array $extra = []): TestResponse
    {
        return $this->postJson('/api/pedidos', [
            'negocio_id' => $this->negocio->id,
            'direccion' => 'Calle Libertad 123',
            ...self::CASA,
            'metodo_pago' => 'efectivo',
            'items' => [['producto_id' => $this->producto->id, 'cantidad' => $cantidad]],
            ...$extra,
        ]);
    }
}
