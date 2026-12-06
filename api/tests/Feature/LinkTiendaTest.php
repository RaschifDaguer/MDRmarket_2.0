<?php

namespace Tests\Feature;

use App\Models\Configuracion;
use App\Models\Negocio;
use App\Models\Pedido;
use App\Models\Producto;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/**
 * Link propio de cada tienda (/t/slug): su afiche con QR y la comisión de los
 * pedidos de clientes que entran por ahí (ver App\Support\LinkTienda).
 */
class LinkTiendaTest extends TestCase
{
    use DatabaseTransactions;

    private const CASA = ['latitud' => -17.7895, 'longitud' => -63.1803];

    protected function setUp(): void
    {
        parent::setUp();
        // Valores fijos para las cuentas (la base de prueba podría tener otros).
        Configuracion::whereKey('comision_plataforma_pct')->update(['valor' => '10']);
        Configuracion::whereKey('comision_link_propio_pct')->update(['valor' => '0']);
        Configuracion::whereKey('dias_cliente_por_link')->update(['valor' => '30']);
    }

    public function test_el_link_se_arma_con_el_nombre_de_la_tienda_y_no_se_repite(): void
    {
        $negocio = $this->crearNegocio(datos: ['nombre' => 'Pollería Doña Zzlink']);
        $otra = $this->crearNegocio(datos: ['nombre' => 'Pollería Doña Zzlink']);

        Sanctum::actingAs($negocio->usuario);
        $this->getJson("/api/negocios/{$negocio->id}/link")
            ->assertOk()
            ->assertJsonPath('slug', 'polleria-dona-zzlink')
            ->assertJsonPath('url', url('/t/polleria-dona-zzlink'))
            ->assertJsonPath('url_afiche', url('/t/polleria-dona-zzlink/afiche'))
            ->assertJsonPath('disponible', true)
            ->assertJsonPath('comision_pct', 10)
            ->assertJsonPath('comision_link_pct', 0)
            ->assertJsonPath('dias', 30)
            ->assertJsonPath('este_mes', ['pedidos' => 0, 'ventas' => '0.00', 'ahorro' => '0.00']);
        // La segunda vez es el mismo (queda guardado).
        $this->getJson("/api/negocios/{$negocio->id}/link")->assertJsonPath('slug', 'polleria-dona-zzlink');

        // Otra tienda con el mismo nombre recibe otro.
        Sanctum::actingAs($otra->usuario);
        $this->getJson("/api/negocios/{$otra->id}/link")->assertOk()->assertJsonPath('slug', 'polleria-dona-zzlink-2');
    }

    public function test_solo_el_dueno_ve_y_cambia_el_link_de_su_tienda(): void
    {
        $negocio = $this->crearNegocio();
        Sanctum::actingAs($this->crearUsuario());

        $this->getJson("/api/negocios/{$negocio->id}/link")->assertNotFound();
        $this->putJson("/api/negocios/{$negocio->id}/link", ['slug' => 'mio-zzlink'])->assertNotFound();
        $this->assertNull($negocio->refresh()->slug);
    }

    public function test_la_tienda_cambia_su_link_y_el_anterior_deja_de_funcionar(): void
    {
        $negocio = $this->crearNegocio(datos: ['nombre' => 'Salteñas Zzlink']);
        $this->crearNegocio()->forceFill(['slug' => 'ocupado-zzlink'])->save();
        Sanctum::actingAs($negocio->usuario);
        $this->getJson("/api/negocios/{$negocio->id}/link")->assertJsonPath('slug', 'saltenas-zzlink');

        $errores = [
            'ab' => 'Usa al menos 3 letras o números.',
            str_repeat('a', 31) => 'Usa 30 caracteres o menos.',
            'con espacio' => 'Usa solo letras sin tilde, números y guiones (ej. pollos-marta).',
            'salteñas' => 'Usa solo letras sin tilde, números y guiones (ej. pollos-marta).',
            '-guion' => 'Usa solo letras sin tilde, números y guiones (ej. pollos-marta).',
            'admin' => 'Ese nombre está reservado. Elige otro.',
            'ocupado-zzlink' => 'Otra tienda ya usa ese link. Prueba con otro.',
        ];
        foreach ($errores as $slug => $mensaje) {
            $this->putJson("/api/negocios/{$negocio->id}/link", ['slug' => $slug])
                ->assertUnprocessable()
                ->assertJsonValidationErrors(['slug' => $mensaje]);
        }

        // Mayúsculas y espacios alrededor se arreglan solos.
        $this->putJson("/api/negocios/{$negocio->id}/link", ['slug' => ' Saltenas-Del-Centro-Zz '])
            ->assertOk()
            ->assertJsonPath('slug', 'saltenas-del-centro-zz')
            ->assertJsonPath('url', url('/t/saltenas-del-centro-zz'));

        $this->get('/t/saltenas-zzlink')->assertNotFound();
        $this->get('/t/saltenas-del-centro-zz')->assertOk();
    }

    public function test_la_pagina_del_link_lleva_a_la_tienda_en_la_app_con_vista_previa(): void
    {
        $negocio = $this->conLink($this->crearNegocio(datos: [
            'nombre' => 'Jugos <Zzlink>',
            'descripcion' => 'Jugos naturales de la casa',
        ]), 'jugos-zzlink');

        $this->get('/t/jugos-zzlink')
            ->assertOk()
            ->assertSee('<meta property="og:title" content="Jugos &lt;Zzlink&gt; en MDR Market">', false)
            ->assertSee('<meta property="og:description" content="Jugos naturales de la casa">', false)
            ->assertSee('<meta property="og:url" content="'.url('/t/jugos-zzlink').'">', false)
            ->assertSee('property="og:image"', false)
            ->assertSee('href="'.url('/app').'/?tienda='.$negocio->id.'"', false);
        // Sin importar las mayúsculas (ej. si alguien lo escribe a mano).
        $this->get('/t/Jugos-ZZLINK')->assertOk();
    }

    public function test_el_link_de_una_tienda_que_no_esta_en_el_catalogo_no_abre_nada(): void
    {
        $this->conLink($this->crearNegocio(estado: 'pendiente'), 'revision-zzlink');
        $this->conLink($this->crearNegocio(estado: 'suspendido'), 'suspendida-zzlink');

        foreach (['/t/revision-zzlink', '/t/suspendida-zzlink', '/t/no-existe-zzlink', '/t/revision-zzlink/afiche'] as $ruta) {
            $this->get($ruta)->assertNotFound()->assertSee('Esta tienda no está disponible');
        }
    }

    public function test_el_afiche_trae_el_qr_del_link(): void
    {
        $negocio = $this->conLink($this->crearNegocio(datos: ['nombre' => 'Panadería Zzlink']), 'pan-zzlink');

        $respuesta = $this->get('/t/pan-zzlink/afiche')
            ->assertOk()
            ->assertSee('Panadería Zzlink')
            ->assertSee(preg_replace('#^https?://#', '', url('/t/pan-zzlink')))
            ->assertSee('Pagas en efectivo al recibir')
            ->assertSee('src="data:image/svg+xml;base64,', false);

        // Con QR de cobro, el afiche lo dice.
        $this->darQrDeCobro($negocio);
        $this->get('/t/pan-zzlink/afiche')->assertSee('Pagas con QR o en efectivo');
        $this->assertStringContainsString('Imprimir afiche', $respuesta->getContent());
    }

    public function test_el_cliente_que_entra_por_el_link_no_le_cuesta_comision_a_la_tienda(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio, ['precio' => 50]);
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);

        // Sin entrar por el link: comisión normal (10 % de Bs 100).
        $this->pedir($negocio, $producto)->assertCreated()->assertJsonPath('origen', 'app');
        $this->assertSame('10.00', Pedido::latest('id')->first()->comision_plataforma);

        $this->postJson("/api/tiendas/{$negocio->id}/llegada-link")
            ->assertOk()
            ->assertExactJson(['tienda_id' => $negocio->id, 'dias' => 30]);
        $this->pedir($negocio, $producto)->assertCreated()->assertJsonPath('origen', 'link_tienda');
        $pedido = Pedido::latest('id')->first();
        $this->assertSame('link_tienda', $pedido->origen);
        $this->assertSame('0.00', $pedido->comision_plataforma);
    }

    public function test_la_comision_del_link_la_fija_el_administrador(): void
    {
        Configuracion::whereKey('comision_link_propio_pct')->update(['valor' => '2.5']);
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio, ['precio' => 50]);
        Sanctum::actingAs($this->crearUsuario());

        $this->postJson("/api/tiendas/{$negocio->id}/llegada-link")->assertOk();
        $this->pedir($negocio, $producto)->assertCreated();
        $this->assertSame('2.50', Pedido::latest('id')->first()->comision_plataforma);
    }

    public function test_el_link_cuenta_solo_para_esa_tienda_y_durante_el_plazo(): void
    {
        $tienda = $this->crearNegocio();
        $otra = $this->crearNegocio();
        $deTienda = $this->crearProducto($tienda);
        $deOtra = $this->crearProducto($otra);
        Sanctum::actingAs($this->crearUsuario());

        $this->postJson("/api/tiendas/{$tienda->id}/llegada-link")->assertOk();
        $this->pedir($otra, $deOtra)->assertCreated()->assertJsonPath('origen', 'app');

        // A los 29 días todavía cuenta; a los 31, ya no.
        $this->travel(29)->days();
        $this->pedir($tienda, $deTienda)->assertCreated()->assertJsonPath('origen', 'link_tienda');
        $this->travel(2)->days();
        $this->pedir($tienda, $deTienda)->assertCreated()->assertJsonPath('origen', 'app');

        // Volver a entrar por el link empieza el plazo de nuevo.
        $this->postJson("/api/tiendas/{$tienda->id}/llegada-link")->assertOk();
        $this->pedir($tienda, $deTienda)->assertCreated()->assertJsonPath('origen', 'link_tienda');
    }

    public function test_no_se_anota_la_llegada_a_una_tienda_fuera_del_catalogo_ni_a_la_propia(): void
    {
        $pendiente = $this->crearNegocio(estado: 'pendiente');
        $propia = $this->crearNegocio();
        Sanctum::actingAs($propia->usuario);

        $this->postJson("/api/tiendas/{$pendiente->id}/llegada-link")->assertNotFound();
        $this->postJson("/api/tiendas/{$propia->id}/llegada-link")->assertOk();
        $this->assertSame(0, DB::table('llegada_link')->where('usuario_id', $propia->usuario_id)->count());

        // Pide sesión.
        $this->app['auth']->forgetGuards();
        $this->postJson("/api/tiendas/{$propia->id}/llegada-link", [], ['Authorization' => ''])->assertUnauthorized();
    }

    public function test_la_tienda_ve_lo_que_le_trajo_su_link_este_mes(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio, ['precio' => 40, 'stock' => 20]);
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);
        $this->postJson("/api/tiendas/{$negocio->id}/llegada-link")->assertOk();

        // Dos por el link (uno entregado) y uno por la app (entregado).
        $porLink = Pedido::findOrFail($this->pedir($negocio, $producto, 2)->assertCreated()->json('id'));
        $this->pedir($negocio, $producto)->assertCreated();
        DB::table('llegada_link')->delete();
        $porApp = Pedido::findOrFail($this->pedir($negocio, $producto, 1)->assertCreated()->json('id'));
        $this->entregarPedido($porLink);
        $this->entregarPedido($porApp);

        Sanctum::actingAs($negocio->usuario);
        $this->getJson("/api/negocios/{$negocio->id}/link")
            ->assertOk()
            // Vendió Bs 80 por el link: con el 10 % de comisión normal habría pagado Bs 8.
            ->assertJsonPath('este_mes', ['pedidos' => 1, 'ventas' => '80.00', 'ahorro' => '8.00']);

        // En el pedido la tienda ve que llegó por su link y cuánto le cobran.
        $this->getJson("/api/negocios/{$negocio->id}/pedidos/{$porLink->id}")
            ->assertOk()
            ->assertJsonPath('origen', 'link_tienda')
            ->assertJsonPath('comision', '0.00');
        $this->getJson("/api/negocios/{$negocio->id}/pedidos/{$porApp->id}")
            ->assertJsonPath('origen', 'app')
            ->assertJsonPath('comision', '4.00');
    }

    public function test_al_eliminar_la_cuenta_se_borran_sus_llegadas_por_link(): void
    {
        $negocio = $this->crearNegocio();
        $cliente = $this->crearUsuario();
        Sanctum::actingAs($cliente);
        $this->postJson("/api/tiendas/{$negocio->id}/llegada-link")->assertOk();
        $this->assertSame(1, DB::table('llegada_link')->where('usuario_id', $cliente->id)->count());

        $this->deleteJson('/api/me', ['password' => 'Secreta123'])->assertSuccessful();
        $this->assertSame(0, DB::table('llegada_link')->where('usuario_id', $cliente->id)->count());
    }

    public function test_los_terminos_explican_la_comision_del_link(): void
    {
        $texto = fn () => collect($this->getJson('/api/terminos')->assertOk()->json('secciones'))
            ->pluck('parrafos')->flatten()->implode(' ');

        $this->assertStringContainsString('sus pedidos a tu tienda no pagan comisión durante 30 días', $texto());

        Configuracion::whereKey('comision_link_propio_pct')->update(['valor' => '3']);
        $this->assertStringContainsString('sus pedidos a tu tienda pagan una comisión del 3 % durante 30 días', $texto());
    }

    private function conLink(Negocio $negocio, string $slug): Negocio
    {
        $negocio->forceFill(['slug' => $slug])->save();

        return $negocio;
    }

    private function pedir(Negocio $negocio, Producto $producto, int $cantidad = 2)
    {
        return $this->postJson('/api/pedidos', [
            'negocio_id' => $negocio->id,
            'direccion' => 'Calle Libertad 123',
            ...self::CASA,
            'metodo_pago' => 'efectivo',
            'items' => [['producto_id' => $producto->id, 'cantidad' => $cantidad]],
        ]);
    }
}
