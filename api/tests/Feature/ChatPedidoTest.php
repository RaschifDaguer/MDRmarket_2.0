<?php

namespace Tests\Feature;

use App\Jobs\EnviarAvisoChat;
use App\Models\Dispositivo;
use App\Models\MensajePedido;
use App\Models\Negocio;
use App\Models\Pedido;
use App\Models\Repartidor;
use App\Models\Usuario;
use App\Support\EliminarCuenta;
use App\Support\FlujoPedido;
use GuzzleHttp\Psr7\Response;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Queue;
use Laravel\Sanctum\Sanctum;
use Tests\PushDePrueba;
use Tests\TestCase;

/**
 * Chat del pedido (RF12): el cliente, la tienda y el repartidor se escriben
 * mientras el pedido está en curso; después queda solo para leer. Cada mensaje
 * avisa a los demás por notificación push.
 */
class ChatPedidoTest extends TestCase
{
    use DatabaseTransactions;
    use PushDePrueba;

    private Negocio $negocio;

    private Usuario $tienda;

    private Usuario $cliente;

    private Pedido $pedido;

    protected function setUp(): void
    {
        parent::setUp();
        // Sin claves de push salvo en las pruebas que las preparan (igual que en GitHub).
        config(['services.webpush.clave_publica' => null, 'services.webpush.clave_privada' => null]);
        $this->negocio = $this->crearNegocio();
        $this->tienda = $this->negocio->usuario;
        $this->cliente = $this->crearUsuario(['nombre' => 'Ana', 'apellido' => 'Pérez']);
        $this->pedido = $this->crearPedido($this->negocio, $this->crearProducto($this->negocio), comprador: $this->cliente);
    }

    protected function tearDown(): void
    {
        $this->soltarPushDePrueba();
        parent::tearDown();
    }

    // ---------- Conversar ----------

    public function test_el_cliente_y_la_tienda_conversan(): void
    {
        $primero = $this->escribir($this->cliente, '¿Pueden ponerle sin cebolla?')
            ->assertCreated()
            ->assertJsonPath('rol', 'cliente')
            ->assertJsonPath('autor', 'Ana P.')
            ->assertJsonPath('mio', true)
            ->json('id');

        Sanctum::actingAs($this->tienda);
        $this->getJson($this->url())
            ->assertOk()
            ->assertJsonPath('mi_rol', 'comerciante')
            ->assertJsonPath('abierto', true)
            ->assertJsonPath('participantes.cliente', 'Ana P.')
            ->assertJsonPath('participantes.comerciante', 'Negocio de prueba')
            ->assertJsonPath('participantes.repartidor', null)
            ->assertJsonCount(1, 'mensajes')
            ->assertJsonPath('mensajes.0.texto', '¿Pueden ponerle sin cebolla?')
            ->assertJsonPath('mensajes.0.autor', 'Ana P.')
            ->assertJsonPath('mensajes.0.mio', false);
        $this->escribir($this->tienda, 'Sí, sin cebolla.')
            ->assertCreated()
            ->assertJsonPath('rol', 'comerciante')
            ->assertJsonPath('autor', 'Negocio de prueba');

        // La tienda ya leyó el primero: el cliente ve "Visto".
        Sanctum::actingAs($this->cliente);
        $chat = $this->getJson($this->url())->assertOk()->assertJsonCount(2, 'mensajes');
        $this->assertGreaterThanOrEqual($primero, $chat->json('visto_hasta'));
        $this->assertSame(['¿Pueden ponerle sin cebolla?', 'Sí, sin cebolla.'], array_column($chat->json('mensajes'), 'texto'));
    }

    public function test_los_mensajes_sin_leer_se_ven_en_el_pedido_y_en_las_listas(): void
    {
        $this->escribir($this->cliente, 'Hola')->assertCreated();
        $this->escribir($this->cliente, '¿Tienen cambio de 100?')->assertCreated();

        Sanctum::actingAs($this->tienda);
        $this->getJson("/api/negocios/{$this->negocio->id}/pedidos?grupo=nuevos")
            ->assertOk()->assertJsonPath('data.0.id', $this->pedido->id)->assertJsonPath('data.0.chat_sin_leer', 2);
        $this->getJson("/api/negocios/{$this->negocio->id}/pedidos/{$this->pedido->id}")
            ->assertOk()->assertJsonPath('chat_sin_leer', 2)->assertJsonPath('chat_mensajes', 2)->assertJsonPath('chat_abierto', true);

        // Al abrir el chat quedan leídos.
        $this->getJson($this->url())->assertOk();
        $this->getJson("/api/negocios/{$this->negocio->id}/pedidos/{$this->pedido->id}")->assertJsonPath('chat_sin_leer', 0);

        // Los propios no cuentan; la respuesta de la tienda sí.
        Sanctum::actingAs($this->cliente);
        $this->getJson('/api/pedidos')->assertOk()->assertJsonPath('data.0.chat_sin_leer', 0);
        $this->escribir($this->tienda, 'Sí tenemos.')->assertCreated();
        Sanctum::actingAs($this->cliente);
        $this->getJson('/api/pedidos')->assertJsonPath('data.0.chat_sin_leer', 1);
        $this->getJson("/api/pedidos/{$this->pedido->id}")->assertJsonPath('chat_sin_leer', 1);
    }

    public function test_despues_trae_solo_los_mensajes_nuevos(): void
    {
        $primero = $this->escribir($this->cliente, 'Uno')->json('id');
        $this->escribir($this->tienda, 'Dos');
        $this->escribir($this->cliente, 'Tres');

        Sanctum::actingAs($this->tienda);
        $nuevos = $this->getJson($this->url()."?despues={$primero}")->assertOk()->json('mensajes');
        $this->assertSame(['Dos', 'Tres'], array_column($nuevos, 'texto'));
        $this->getJson($this->url().'?despues=-1')->assertUnprocessable();
    }

    // ---------- Quién participa ----------

    public function test_solo_participan_el_cliente_la_tienda_y_su_repartidor(): void
    {
        $this->escribir($this->cliente, 'Toquen el timbre, por favor.')->assertCreated();

        // Alguien ajeno al pedido no lo ve ni escribe.
        Sanctum::actingAs($this->crearUsuario());
        $this->getJson($this->url())->assertNotFound();
        $this->postJson($this->url(), ['texto' => 'Hola'])->assertNotFound();

        // El repartidor entra al chat recién cuando acepta el pedido (y ve lo anterior).
        $repartidor = $this->crearRepartidor();
        Sanctum::actingAs($repartidor);
        $this->getJson($this->url())->assertNotFound();
        $pedido = $this->aceptado($repartidor);
        Sanctum::actingAs($repartidor);
        $this->getJson($this->url())
            ->assertOk()
            ->assertJsonPath('mi_rol', 'repartidor')
            ->assertJsonPath('participantes.repartidor', 'Diego R.')
            ->assertJsonPath('mensajes.0.texto', 'Toquen el timbre, por favor.');
        $this->escribir($repartidor, 'Voy a la tienda.')->assertCreated()->assertJsonPath('rol', 'repartidor');

        // Si lo suelta, sale del chat (ni siquiera ve cuántos mensajes hay); los suyos
        // quedan como "Repartidor anterior".
        Sanctum::actingAs($repartidor);
        $this->postJson("/api/pedidos/{$pedido->id}/soltar")
            ->assertOk()->assertJsonPath('chat_sin_leer', 0)->assertJsonPath('chat_mensajes', 0);
        $this->getJson($this->url())->assertNotFound();
        Sanctum::actingAs($this->cliente);
        $this->getJson($this->url())
            ->assertJsonPath('participantes.repartidor', null)
            ->assertJsonPath('mensajes.1.autor', 'Repartidor anterior');
    }

    public function test_cuando_el_pedido_termina_el_chat_queda_solo_para_leer(): void
    {
        $this->escribir($this->cliente, 'Gracias')->assertCreated();
        $this->entregarPedido($this->pedido);

        $this->escribir($this->cliente, '¿Me olvidé algo?')
            ->assertUnprocessable()
            ->assertJsonValidationErrors(['texto' => 'el chat queda solo para leer']);
        Sanctum::actingAs($this->cliente);
        $this->getJson($this->url())->assertOk()->assertJsonPath('abierto', false)->assertJsonCount(1, 'mensajes');
        $this->getJson("/api/pedidos/{$this->pedido->id}")->assertJsonPath('chat_abierto', false);
    }

    // ---------- Cuidados ----------

    public function test_el_mensaje_no_puede_estar_vacio_ni_ser_muy_largo(): void
    {
        $this->escribir($this->cliente, '   ')->assertUnprocessable()->assertJsonValidationErrors('texto');
        $this->escribir($this->cliente, str_repeat('a', 501))->assertUnprocessable()->assertJsonValidationErrors('texto');
        // Sin un montón de líneas en blanco seguidas.
        $this->escribir($this->cliente, "Hola\n\n\n\n\nchau")->assertCreated()->assertJsonPath('texto', "Hola\n\nchau");
    }

    public function test_no_se_puede_llenar_el_chat_de_mensajes(): void
    {
        for ($i = 1; $i <= 20; $i++) {
            $this->escribir($this->cliente, "Mensaje $i")->assertCreated();
        }
        $this->escribir($this->cliente, 'Uno más')->assertTooManyRequests();
        $this->assertSame(20, MensajePedido::where('pedido_id', $this->pedido->id)->count());
    }

    public function test_hace_falta_iniciar_sesion(): void
    {
        $this->getJson($this->url())->assertUnauthorized();
        $this->postJson($this->url(), ['texto' => 'Hola'])->assertUnauthorized();
    }

    // ---------- Avisos push ----------

    public function test_cada_mensaje_avisa_a_los_demas_por_push(): void
    {
        $this->prepararPushDePrueba();
        Queue::fake();
        $navegadorTienda = $this->datosNavegador();
        $this->dispositivo($this->tienda, $navegadorTienda);
        $this->dispositivo($this->cliente, $this->datosNavegador());

        $id = $this->escribir($this->cliente, '¿Pueden ponerle sin cebolla?')->assertCreated()->json('id');

        // Solo a la tienda (no a quien lo escribió) y unos segundos después.
        Queue::assertPushed(EnviarAvisoChat::class, 1);
        Queue::assertPushed(EnviarAvisoChat::class, fn (EnviarAvisoChat $j) => $j->usuarioId === $this->tienda->id
            && $j->mensajeId === $id && $j->delay !== null);

        $this->servicio->append(new Response(201));
        (new EnviarAvisoChat($id, $this->tienda->id))->handle();

        $this->assertCount(1, $this->enviados);
        $envio = $this->enviados[0]['request'];
        $this->assertSame($navegadorTienda['datos']['endpoint'], (string) $envio->getUri());
        $this->assertSame('chat'.$this->pedido->id, $envio->getHeaderLine('Topic'));
        $this->assertSame('high', $envio->getHeaderLine('Urgency'));
        $aviso = json_decode($this->descifrar((string) $envio->getBody(), $navegadorTienda), true);
        $this->assertSame('chat_mensaje', $aviso['tipo']);
        $this->assertSame('Ana P. · Pedido #'.$this->pedido->id, $aviso['titulo']);
        $this->assertSame('¿Pueden ponerle sin cebolla?', $aviso['cuerpo']);
        $this->assertSame('/chat/'.$this->pedido->id, $aviso['ruta']);
        $this->assertSame('chat-'.$this->pedido->id, $aviso['tag']);
    }

    public function test_no_avisa_si_ya_lo_leyo_si_hay_uno_mas_nuevo_o_si_es_viejo(): void
    {
        $this->prepararPushDePrueba();
        Queue::fake();
        $this->dispositivo($this->tienda, $this->datosNavegador());

        $primero = $this->escribir($this->cliente, 'Hola')->json('id');
        $segundo = $this->escribir($this->cliente, '¿Siguen abiertos?')->json('id');
        // Del primero no: ya hay uno más nuevo, que es el que se avisa.
        (new EnviarAvisoChat($primero, $this->tienda->id))->handle();
        // La tienda tenía el chat abierto y ya los leyó.
        Sanctum::actingAs($this->tienda);
        $this->getJson($this->url())->assertOk();
        (new EnviarAvisoChat($segundo, $this->tienda->id))->handle();
        // Uno de hace más de 10 minutos (ej. la cola estuvo parada) tampoco.
        $viejo = $this->escribir($this->cliente, '¿Hola?')->json('id');
        $this->travel(11)->minutes();
        (new EnviarAvisoChat($viejo, $this->tienda->id))->handle();

        $this->assertCount(0, $this->enviados);
    }

    public function test_sin_claves_de_push_no_se_encola_nada(): void
    {
        Queue::fake();
        $this->dispositivo($this->tienda, $this->datosNavegador());

        $this->escribir($this->cliente, 'Hola')->assertCreated();

        Queue::assertNothingPushed();
    }

    // ---------- Privacidad ----------

    public function test_al_eliminar_la_cuenta_se_borran_sus_chats(): void
    {
        $this->escribir($this->cliente, 'Mi casa es la del portón verde.')->assertCreated();
        $this->escribir($this->tienda, 'Perfecto.')->assertCreated();
        $this->entregarPedido($this->pedido);
        // Otro cliente de la misma tienda: su chat no se toca.
        $otro = $this->crearPedido($this->negocio, $this->crearProducto($this->negocio, ['nombre' => 'Otro']));
        Sanctum::actingAs($this->tienda);
        $this->postJson("/api/pedidos/{$otro->id}/mensajes", ['texto' => 'Ya sale.'])->assertCreated();

        EliminarCuenta::eliminar($this->cliente, 'Secreta123');

        $this->assertSame(0, MensajePedido::where('pedido_id', $this->pedido->id)->count());
        $this->assertSame(0, DB::table('chat_lectura')->where('usuario_id', $this->cliente->id)->count());
        $this->assertSame(1, MensajePedido::where('pedido_id', $otro->id)->count());
    }

    public function test_el_admin_ve_el_chat_en_el_panel(): void
    {
        $this->escribir($this->cliente, 'Toquen el timbre, por favor.')->assertCreated();

        // El panel usa la sesión web (las llamadas de arriba dejaron activa la de Sanctum).
        $this->actingAs($this->crearUsuario(admin: true), 'web')
            ->get("/admin/pedidos/{$this->pedido->id}")
            ->assertOk()
            ->assertSee('Chat del pedido')
            ->assertSee('Toquen el timbre, por favor.');
    }

    // ---------- Ayudas ----------

    private function url(): string
    {
        return "/api/pedidos/{$this->pedido->id}/mensajes";
    }

    private function escribir(Usuario $quien, string $texto)
    {
        Sanctum::actingAs($quien);

        return $this->postJson($this->url(), ['texto' => $texto]);
    }

    /** El negocio lo deja listo y el repartidor lo acepta. */
    private function aceptado(Usuario $repartidor): Pedido
    {
        $pedido = $this->pedido;
        foreach (['confirmado', 'preparando', 'listo'] as $estado) {
            $pedido = FlujoPedido::cambiar($pedido, $estado, $this->tienda, 'comerciante');
        }
        $perfil = Repartidor::find($repartidor->id);

        return FlujoPedido::aceptar($pedido, $perfil, $perfil->vehiculoAprobado());
    }

    private function dispositivo(Usuario $usuario, array $navegador): Dispositivo
    {
        return Dispositivo::create([
            'usuario_id' => $usuario->id,
            'token' => $navegador['datos']['endpoint'],
            'plataforma' => 'web',
            'clave_p256dh' => $navegador['datos']['claves']['p256dh'],
            'clave_auth' => $navegador['datos']['claves']['auth'],
        ]);
    }
}
