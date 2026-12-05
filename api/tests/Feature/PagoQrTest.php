<?php

namespace Tests\Feature;

use App\Models\Negocio;
use App\Models\Pedido;
use App\Models\Usuario;
use App\Support\FlujoPedido;
use App\Support\PagoQr;
use Illuminate\Contracts\Filesystem\Filesystem;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/**
 * Pago con QR de verdad (ver App\Support\PagoQr): la tienda sube el QR de su
 * banco, el cliente paga y envía el comprobante y la tienda lo confirma.
 */
class PagoQrTest extends TestCase
{
    use DatabaseTransactions;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake(config('filesystems.privado_disk'));
    }

    private function disco(): Filesystem
    {
        return Storage::disk(config('filesystems.privado_disk'));
    }

    public function test_solo_se_paga_en_efectivo_o_con_qr_si_la_tienda_tiene_su_qr(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio);
        Sanctum::actingAs($this->crearUsuario());

        foreach (['tarjeta', 'transferencia', 'bitcoin'] as $metodo) {
            $this->postJson('/api/pedidos', $this->datosPedido($negocio, $producto->id, $metodo))
                ->assertUnprocessable()
                ->assertJsonPath('errors.metodo_pago.0', 'Elige pagar en efectivo o con QR.');
        }
        // Sin QR de cobro, la tienda no recibe pagos con QR (y el checkout lo sabe al cotizar).
        $this->postJson('/api/envio/cotizar', ['negocio_id' => $negocio->id, 'latitud' => -17.7895, 'longitud' => -63.1803])
            ->assertOk()->assertJsonPath('acepta_qr', false);
        $this->postJson('/api/pedidos', $this->datosPedido($negocio, $producto->id, 'qr'))
            ->assertUnprocessable()
            ->assertJsonPath('errors.metodo_pago.0', 'Esta tienda todavía no recibe pagos con QR. Elige pagar en efectivo.');
        $this->postJson('/api/pedidos', $this->datosPedido($negocio, $producto->id, 'efectivo'))
            ->assertCreated()
            ->assertJsonPath('estado_pago', 'pendiente')
            ->assertJsonMissingPath('pago_qr');

        $this->darQrDeCobro($negocio);
        $this->postJson('/api/envio/cotizar', ['negocio_id' => $negocio->id, 'latitud' => -17.7895, 'longitud' => -63.1803])
            ->assertJsonPath('acepta_qr', true);
        $this->getJson("/api/tiendas/{$negocio->id}")->assertJsonPath('acepta_qr', true);
    }

    public function test_la_tienda_sube_su_qr_de_cobro_y_se_comprueba_que_sea_un_qr(): void
    {
        $negocio = $this->crearNegocio();
        $url = "/api/negocios/{$negocio->id}/qr-cobro";

        // Solo el dueño.
        Sanctum::actingAs($this->crearUsuario());
        $this->post($url, ['imagen' => $this->imagenConQr(), 'titular' => 'Juan Pérez'], ['Accept' => 'application/json'])->assertNotFound();
        $this->getJson($url)->assertNotFound();

        Sanctum::actingAs($negocio->usuario);
        $this->getJson($url)->assertNotFound();

        // Una foto sin QR (o algo que no es una imagen) no sirve.
        $sinQr = imagecreatetruecolor(600, 800);
        imagefill($sinQr, 0, 0, imagecolorallocate($sinQr, 200, 180, 50));
        $this->post($url, ['imagen' => UploadedFile::fake()->createWithContent('foto.png', $this->png($sinQr)), 'titular' => 'Juan Pérez'],
            ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.imagen.0', 'No encontramos un código QR en esa imagen. Sube la captura del QR que te da la app de tu '
                .'banco, completa y sin recortar.');
        $this->post($url, ['imagen' => UploadedFile::fake()->createWithContent('qr.png', '<?php echo 1;'), 'titular' => 'Juan Pérez'],
            ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.imagen.0', 'No pudimos abrir esa imagen. Sube una foto JPG, PNG o WEBP.');
        $this->post($url, ['imagen' => UploadedFile::fake()->create('qr.pdf', 10, 'application/pdf'), 'titular' => 'Juan Pérez'],
            ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.imagen.0', 'Sube una imagen JPG, PNG o WEBP.');
        $this->post($url, ['imagen' => $this->imagenConQr()], ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.titular.0', 'Escribe a nombre de quién sale el QR (como lo muestra tu banco).');
        $this->assertNull($negocio->refresh()->qr_cobro_url);

        $this->post($url, ['imagen' => $this->imagenConQr(), 'titular' => ' Juan Pérez ', 'banco' => 'BNB'], ['Accept' => 'application/json'])
            ->assertOk()
            ->assertJsonPath('qr_cobro.titular', 'Juan Pérez')
            ->assertJsonPath('qr_cobro.banco', 'BNB')
            ->assertJsonMissingPath('qr_cobro_url');
        $ruta = $negocio->refresh()->qr_cobro_url;
        $this->assertStringStartsWith("cobros/negocio-{$negocio->id}/", $ruta);
        $this->disco()->assertExists($ruta);
        // Se guarda vuelto a dibujar, en PNG (nítido para escanearlo).
        $this->assertSame("\x89PNG", substr($this->disco()->get($ruta), 0, 4));
        $this->get($url)->assertOk()->assertHeader('Content-Type', 'image/png');

        // Al cambiarlo se borra el anterior.
        $this->post($url, ['imagen' => $this->imagenConQr('otro-qr'), 'titular' => 'Juan Pérez'], ['Accept' => 'application/json'])->assertOk();
        $this->disco()->assertMissing($ruta);
        $this->getJson("/api/tiendas/{$negocio->id}")->assertJsonPath('acepta_qr', true);
    }

    public function test_pago_completo_con_comprobante_rechazado_y_luego_confirmado(): void
    {
        [$cliente, $negocio, $pedido] = $this->pedidoConQr();
        $id = $pedido['id'];
        $this->assertSame('Juan Pérez', $pedido['pago_qr']['titular']);
        $this->assertFalse($pedido['pago_qr']['tiene_comprobante']);
        $this->assertNotNull($pedido['pago_qr']['pagar_antes']);
        $this->assertSame(3, $pedido['pago_qr']['maximo_comprobantes']);

        // La tienda no puede aceptarlo mientras el cliente no pague.
        Sanctum::actingAs($negocio->usuario);
        $tienda = "/api/negocios/{$negocio->id}/pedidos/{$id}";
        $this->getJson($tienda)->assertOk()->assertJsonPath('acciones', ['rechazado'])->assertJsonPath('aceptar_antes', null);
        $this->putJson("$tienda/estado", ['estado' => 'confirmado'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.estado.0', 'El cliente todavía no pagó con QR. Podrás aceptarlo cuando envíe el comprobante.');
        $this->postJson("$tienda/pago", ['llego' => true])
            ->assertUnprocessable()
            ->assertJsonPath('errors.pago.0', 'El cliente todavía no envió el comprobante.');

        // El cliente ve el QR de la tienda; nadie más.
        Sanctum::actingAs($this->crearUsuario());
        $this->get("/api/pedidos/$id/qr-cobro")->assertNotFound();
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])->assertNotFound();
        Sanctum::actingAs($cliente);
        $this->get("/api/pedidos/$id/qr-cobro")->assertOk()->assertHeader('Content-Type', 'image/png');

        // Envía el comprobante con el número de operación (se guarda sin espacios ni guiones).
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante('primero'), 'numero_operacion' => ' 123 456-7 '],
            ['Accept' => 'application/json'])
            ->assertOk()
            ->assertJsonPath('estado_pago', 'en_revision')
            ->assertJsonPath('pago_qr.tiene_comprobante', true)
            ->assertJsonPath('pago_qr.numero_operacion', '1234567')
            ->assertJsonPath('pago_qr.comprobantes_enviados', 1)
            ->assertJsonPath('pago_qr.pagar_antes', null);
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $negocio->usuario_id, 'tipo' => 'pago_por_revisar', 'pedido_id' => $id]);
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.comprobante.0', 'La tienda está revisando tu comprobante. Espera su respuesta.');
        $this->get("/api/pedidos/$id/comprobante")->assertOk()->assertHeader('Content-Type', 'image/jpeg');

        // La tienda lo ve, con su plazo para revisarlo (15 minutos).
        Sanctum::actingAs($negocio->usuario);
        $subido = Pedido::find($id)->comprobante_subido_en;
        $this->getJson($tienda)
            ->assertJsonPath('estado_pago', 'en_revision')
            ->assertJsonPath('aceptar_antes', $subido->copy()->addMinutes(15)->toJSON());
        $this->get("/api/pedidos/$id/comprobante")->assertOk();
        $this->putJson("$tienda/estado", ['estado' => 'confirmado'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.estado.0', 'Revisa el comprobante del cliente: al confirmar el pago, el pedido queda aceptado.');

        // No llegó: lo rechaza con un motivo.
        $this->postJson("$tienda/pago", ['llego' => false])
            ->assertUnprocessable()
            ->assertJsonPath('errors.motivo.0', 'Cuéntale al cliente por qué no lo confirmas (ej. "No llegó a mi cuenta").');
        $this->postJson("$tienda/pago", ['llego' => false, 'motivo' => 'No llegó a mi cuenta.'])
            ->assertOk()
            ->assertJsonPath('estado', 'pendiente')
            ->assertJsonPath('estado_pago', 'pendiente')
            ->assertJsonPath('pago_qr.motivo_rechazo', 'No llegó a mi cuenta.');
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $cliente->id, 'tipo' => 'pago_rechazado', 'pedido_id' => $id]);

        // El cliente envía el correcto y la tienda confirma: el pedido queda aceptado.
        Sanctum::actingAs($cliente);
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante('segundo')], ['Accept' => 'application/json'])
            ->assertOk()
            ->assertJsonPath('pago_qr.comprobantes_enviados', 2)
            ->assertJsonPath('pago_qr.motivo_rechazo', null)
            ->assertJsonPath('pago_qr.numero_operacion', null);
        Sanctum::actingAs($negocio->usuario);
        $this->postJson("$tienda/pago", ['llego' => true])
            ->assertOk()
            ->assertJsonPath('estado', 'confirmado')
            ->assertJsonPath('estado_pago', 'pagado')
            ->assertJsonPath('acciones', ['preparando']);
        $this->assertDatabaseHas('notificacion', [
            'usuario_id' => $cliente->id, 'tipo' => 'pedido_confirmado', 'cuerpo' => 'Recibió tu pago con QR.', 'pedido_id' => $id,
        ]);
        $this->postJson("$tienda/pago", ['llego' => true])
            ->assertUnprocessable()
            ->assertJsonPath('errors.pago.0', 'Este pago ya no está esperando revisión.');

        // Sigue su curso normal hasta entregarse.
        $entregado = $this->entregarPedido(Pedido::find($id));
        $this->assertSame('entregado', $entregado->estado);
        $this->assertSame('pagado', $entregado->estado_pago);
    }

    public function test_el_mismo_comprobante_no_sirve_para_dos_pedidos(): void
    {
        [$cliente, $negocio, $primero] = $this->pedidoConQr();
        $bytes = $this->imagenComprobante()->getContent();

        $this->post("/api/pedidos/{$primero['id']}/comprobante",
            ['imagen' => UploadedFile::fake()->createWithContent('c.jpg', $bytes), 'numero_operacion' => '555'], ['Accept' => 'application/json'])
            ->assertOk();

        $producto = $this->crearProducto($negocio);
        $segundo = $this->postJson('/api/pedidos', $this->datosPedido($negocio, $producto->id, 'qr'))->assertCreated()->json('id');
        $error = 'Ese comprobante ya se usó para pagar otro pedido. Envía el de este pago.';
        // El mismo archivo…
        $this->post("/api/pedidos/$segundo/comprobante", ['imagen' => UploadedFile::fake()->createWithContent('c.jpg', $bytes)],
            ['Accept' => 'application/json'])
            ->assertUnprocessable()->assertJsonPath('errors.comprobante.0', $error);
        // …o el mismo número de operación en la misma tienda.
        $this->post("/api/pedidos/$segundo/comprobante", ['imagen' => $this->imagenComprobante(), 'numero_operacion' => '5-5-5'],
            ['Accept' => 'application/json'])
            ->assertUnprocessable()->assertJsonPath('errors.comprobante.0', $error);
        $this->assertSame('pendiente', Pedido::find($segundo)->estado_pago);

        // En otra tienda ese número puede repetirse (cada banco tiene los suyos).
        [, , $otro] = $this->pedidoConQr($cliente);
        $this->post("/api/pedidos/{$otro['id']}/comprobante", ['imagen' => $this->imagenComprobante(), 'numero_operacion' => '555'],
            ['Accept' => 'application/json'])
            ->assertOk();
    }

    public function test_se_puede_enviar_el_comprobante_hasta_tres_veces(): void
    {
        [$cliente, $negocio, $pedido] = $this->pedidoConQr();
        foreach (range(1, PagoQr::MAX_COMPROBANTES) as $vez) {
            Sanctum::actingAs($cliente);
            $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => $this->imagenComprobante("vez $vez")], ['Accept' => 'application/json'])
                ->assertOk();
            Sanctum::actingAs($negocio->usuario);
            $this->postJson("/api/negocios/{$negocio->id}/pedidos/{$pedido['id']}/pago", ['llego' => false, 'motivo' => 'No llegó.'])->assertOk();
        }
        $this->assertDatabaseHas('notificacion', [
            'usuario_id' => $cliente->id, 'tipo' => 'pago_rechazado', 'cuerpo' => 'No llegó. Escríbele a la tienda por el chat del pedido.',
        ]);

        Sanctum::actingAs($cliente);
        $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.comprobante.0', 'Ya enviaste el comprobante 3 veces. Si pagaste, escríbele a la tienda por el chat del '
                .'pedido o cancélalo.');
    }

    public function test_las_fotos_se_vuelven_a_dibujar_sin_nada_escondido(): void
    {
        [, , $pedido] = $this->pedidoConQr();
        // Una foto con algo pegado al final (como un programa escondido).
        $foto = $this->imagenComprobante()->getContent().'<?php system($_GET["c"]); ?>';

        $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => UploadedFile::fake()->createWithContent('c.jpg', $foto)],
            ['Accept' => 'application/json'])
            ->assertOk();
        $guardado = $this->disco()->get(Pedido::find($pedido['id'])->comprobante_url);
        $this->assertStringNotContainsString('<?php', $guardado);
        $this->assertNotFalse(imagecreatefromstring($guardado));
        $this->assertSame("\xFF\xD8", substr($guardado, 0, 2));
    }

    public function test_si_se_cancela_con_el_pago_enviado_la_tienda_lo_devuelve(): void
    {
        [$cliente, $negocio, $pedido] = $this->pedidoConQr();
        $id = $pedido['id'];
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])->assertOk();

        $this->postJson("/api/pedidos/$id/cancelar")
            ->assertOk()
            ->assertJsonPath('estado', 'cancelado')
            ->assertJsonPath('estado_pago', 'por_devolver')
            // El chat sigue abierto para acordar la devolución.
            ->assertJsonPath('chat_abierto', true);
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $cliente->id, 'tipo' => 'pago_por_devolver', 'pedido_id' => $id]);
        $this->assertDatabaseHas('notificacion', [
            'usuario_id' => $negocio->usuario_id, 'tipo' => 'pago_por_devolver', 'titulo' => "Devuelve el pago del pedido #$id",
        ]);
        // Cancelado: ya no se paga ni se ve el QR.
        $this->get("/api/pedidos/$id/qr-cobro")->assertNotFound();
        $this->post("/api/pedidos/$id/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.comprobante.0', 'Este pedido ya fue cancelado: no se puede pagar.');

        // Con un pago por devolver, la tienda no puede eliminar su cuenta.
        Sanctum::actingAs($negocio->usuario);
        $this->deleteJson('/api/me', ['password' => 'Secreta123'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.cuenta.0', 'Tu negocio tiene pagos con QR por devolver. Devuélvelos y márcalos en la app antes de '
                .'eliminar tu cuenta.');

        // En la lista de avisos, los de la tienda abren su pantalla del pedido.
        $this->assertSame(["/negocio/pedido/$id"], collect($this->getJson('/api/notificaciones')->json('data'))
            ->where('pedido_id', $id)->pluck('ruta')->unique()->values()->all());

        $url = "/api/negocios/{$negocio->id}/pedidos/$id/devolucion";
        $this->postJson($url, ['devuelto' => true])
            ->assertOk()
            ->assertJsonPath('estado_pago', 'reembolsado')
            ->assertJsonPath('chat_abierto', false);
        $this->assertNotNull(Pedido::find($id)->devuelto_en);
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $cliente->id, 'tipo' => 'pago_devuelto', 'pedido_id' => $id]);
        $this->postJson($url, ['devuelto' => true])
            ->assertUnprocessable()
            ->assertJsonPath('errors.pago.0', 'Este pedido no tiene un pago por devolver.');
    }

    public function test_si_el_admin_cancela_un_pedido_pagado_la_tienda_tiene_que_devolverlo(): void
    {
        [, $negocio, $pedido] = $this->pedidoConQr();
        $pagado = $this->pagarConQr(Pedido::find($pedido['id']));
        $this->assertSame('confirmado', $pagado->estado);

        FlujoPedido::cambiar($pagado, 'cancelado', $this->crearUsuario(admin: true), 'admin', 'Reclamo del cliente');
        $this->assertSame('por_devolver', $pagado->refresh()->estado_pago);

        Sanctum::actingAs($negocio->usuario);
        $this->getJson("/api/negocios/{$negocio->id}/pedidos/{$pagado->id}")->assertJsonPath('pago_qr.confirmado_en', fn ($f) => $f !== null);
        // Ya confirmó que el pago le llegó: no puede decir después que no llegó.
        $url = "/api/negocios/{$negocio->id}/pedidos/{$pagado->id}/devolucion";
        $this->postJson($url, ['devuelto' => false])
            ->assertUnprocessable()
            ->assertJsonPath('errors.pago.0', 'Ya confirmaste que este pago llegó: devuélvelo al cliente.');
        $this->postJson($url, ['devuelto' => true])->assertOk()->assertJsonPath('estado_pago', 'reembolsado');
    }

    public function test_si_se_cancela_sin_revisar_el_pago_la_tienda_puede_decir_que_no_llego(): void
    {
        [$cliente, $negocio, $pedido] = $this->pedidoConQr();
        $this->comprobanteEnviado(Pedido::find($pedido['id']));
        $this->postJson("/api/pedidos/{$pedido['id']}/cancelar")->assertOk()->assertJsonPath('estado_pago', 'por_devolver');

        Sanctum::actingAs($negocio->usuario);
        $this->postJson("/api/negocios/{$negocio->id}/pedidos/{$pedido['id']}/devolucion", ['devuelto' => false])
            ->assertOk()
            ->assertJsonPath('estado_pago', 'fallido');
        $this->assertDatabaseHas('notificacion', ['usuario_id' => $cliente->id, 'tipo' => 'pago_no_recibido', 'pedido_id' => $pedido['id']]);
    }

    public function test_quitar_el_qr_solo_sin_pedidos_esperando_el_pago(): void
    {
        [, $negocio, $pedido] = $this->pedidoConQr();
        $ruta = $negocio->refresh()->qr_cobro_url;

        Sanctum::actingAs($negocio->usuario);
        $this->deleteJson("/api/negocios/{$negocio->id}/qr-cobro")
            ->assertUnprocessable()
            ->assertJsonPath('errors.imagen.0', 'Tienes pedidos esperando un pago con QR. Atiéndelos antes de quitar tu QR.');

        $this->putJson("/api/negocios/{$negocio->id}/pedidos/{$pedido['id']}/estado", ['estado' => 'rechazado', 'motivo' => 'Sin stock'])
            ->assertOk();
        $this->deleteJson("/api/negocios/{$negocio->id}/qr-cobro")->assertOk()->assertJsonPath('qr_cobro', null);
        $this->disco()->assertMissing($ruta);
        $this->getJson("/api/tiendas/{$negocio->id}")->assertJsonPath('acepta_qr', false);
    }

    public function test_los_comprobantes_se_borran_a_los_dias_de_terminar_el_pedido(): void
    {
        [, , $pedido] = $this->pedidoConQr();
        $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])->assertOk();
        $entregado = $this->entregarPedido($this->pagarConQr(Pedido::find($pedido['id'])));
        $ruta = $entregado->comprobante_url;

        // Otro, cancelado con el pago por devolver: se guarda hasta que se resuelva.
        [, , $otro] = $this->pedidoConQr();
        $this->post("/api/pedidos/{$otro['id']}/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])->assertOk();
        $this->postJson("/api/pedidos/{$otro['id']}/cancelar")->assertOk();
        $rutaOtro = Pedido::find($otro['id'])->comprobante_url;

        $this->travel(29)->days();
        $this->artisan('pagos:comprobantes')->assertSuccessful();
        $this->disco()->assertExists($ruta);

        $this->travel(2)->days();
        $this->artisan('pagos:comprobantes')->expectsOutput('Comprobantes borrados: 1.')->assertSuccessful();
        $this->disco()->assertMissing($ruta);
        $this->assertNull($entregado->refresh()->comprobante_url);
        $this->disco()->assertExists($rutaOtro);
    }

    public function test_al_eliminar_la_cuenta_se_borran_sus_comprobantes_y_el_qr_de_su_negocio(): void
    {
        [$cliente, $negocio, $pedido] = $this->pedidoConQr();
        $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => $this->imagenComprobante()], ['Accept' => 'application/json'])->assertOk();
        $entregado = $this->entregarPedido($this->pagarConQr(Pedido::find($pedido['id'])));
        $comprobante = $entregado->comprobante_url;
        $qr = $negocio->refresh()->qr_cobro_url;

        Sanctum::actingAs($cliente);
        $this->deleteJson('/api/me', ['password' => 'Secreta123'])->assertOk();
        $this->disco()->assertMissing($comprobante);
        $this->assertNull($entregado->refresh()->comprobante_url);

        Sanctum::actingAs($negocio->usuario);
        $this->deleteJson('/api/me', ['password' => 'Secreta123'])->assertOk();
        $this->disco()->assertMissing($qr);
        $this->assertNull($negocio->refresh()->qr_cobro_url);
    }

    public function test_el_admin_ve_el_comprobante_y_el_qr_en_el_panel(): void
    {
        [, $negocio, $pedido] = $this->pedidoConQr();
        $this->post("/api/pedidos/{$pedido['id']}/comprobante", ['imagen' => $this->imagenComprobante(), 'numero_operacion' => '98765'],
            ['Accept' => 'application/json'])->assertOk();

        $this->actingAs($this->crearUsuario(), 'web')->get("/panel/pedidos/{$pedido['id']}/comprobante")->assertForbidden();
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin, 'web')->get("/panel/pedidos/{$pedido['id']}/comprobante")->assertOk();
        $this->actingAs($admin, 'web')->get("/panel/negocios/{$negocio->id}/qr-cobro")->assertOk();
        $this->actingAs($admin, 'web')
            ->get("/admin/pedidos/{$pedido['id']}")
            ->assertOk()
            ->assertSee('Pago con QR')
            ->assertSee('Comprobante en revisión')
            ->assertSee('98765');
    }

    /**
     * Cliente, negocio (con su QR de cobro subido de verdad) y el pedido con QR
     * recién hecho (JSON). Queda con la sesión del cliente.
     *
     * @return array{0: Usuario, 1: Negocio, 2: array}
     */
    private function pedidoConQr(?Usuario $cliente = null): array
    {
        $negocio = $this->crearNegocio();
        PagoQr::guardarQr($negocio, $this->imagenConQr('qr-'.$negocio->id), 'Banco de prueba', 'Juan Pérez');
        $producto = $this->crearProducto($negocio);
        $cliente ??= $this->crearUsuario();
        Sanctum::actingAs($cliente);

        $pedido = $this->postJson('/api/pedidos', $this->datosPedido($negocio, $producto->id, 'qr'))
            ->assertCreated()
            ->assertJsonPath('metodo_pago', 'qr')
            ->assertJsonPath('estado_pago', 'pendiente')
            ->json();

        return [$cliente, $negocio, $pedido];
    }

    private function datosPedido(Negocio $negocio, int $productoId, string $metodo): array
    {
        return [
            'negocio_id' => $negocio->id,
            'direccion' => 'Calle Libertad 123',
            'latitud' => -17.7895,
            'longitud' => -63.1803,
            'metodo_pago' => $metodo,
            'items' => [['producto_id' => $productoId, 'cantidad' => 1]],
        ];
    }
}
