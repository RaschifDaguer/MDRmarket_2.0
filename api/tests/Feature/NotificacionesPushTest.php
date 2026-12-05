<?php

namespace Tests\Feature;

use App\Jobs\EnviarPush;
use App\Models\Dispositivo;
use App\Models\Notificacion;
use App\Models\Usuario;
use App\Support\PushWeb;
use GuzzleHttp\Client;
use GuzzleHttp\Handler\MockHandler;
use GuzzleHttp\HandlerStack;
use GuzzleHttp\Middleware;
use GuzzleHttp\Psr7\HttpFactory;
use GuzzleHttp\Psr7\Response;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Minishlink\WebPush\VAPID;
use Minishlink\WebPush\WebPush;
use Psr\Http\Message\RequestInterface;
use Tests\TestCase;

/**
 * Notificaciones push en el navegador: activarlas y desactivarlas desde la app,
 * y que cada aviso nuevo salga cifrado al servicio del navegador. El servicio
 * es de mentira (MockHandler): se revisa qué se le mandó y se descifra el
 * mensaje como lo haría el navegador.
 */
class NotificacionesPushTest extends TestCase
{
    use DatabaseTransactions;

    private const FCM = 'https://fcm.googleapis.com/fcm/send/';

    /** Pedidos que recibió el servicio de mentira. */
    private array $enviados = [];

    private MockHandler $servicio;

    protected function setUp(): void
    {
        parent::setUp();
        $claves = VAPID::createVapidKeys();
        config([
            'services.webpush.clave_publica' => $claves['publicKey'],
            'services.webpush.clave_privada' => $claves['privateKey'],
            'services.webpush.contacto' => 'https://mdrmarket.sistemasunifranz.site',
        ]);

        $this->servicio = new MockHandler;
        $pila = HandlerStack::create($this->servicio);
        $pila->push(Middleware::history($this->enviados));
        $fabrica = new HttpFactory;
        PushWeb::usarCliente(new WebPush(['VAPID' => [
            'subject' => 'https://mdrmarket.sistemasunifranz.site',
            'publicKey' => $claves['publicKey'],
            'privateKey' => $claves['privateKey'],
        ]], [], new Client(['handler' => $pila]), $fabrica, $fabrica));
    }

    protected function tearDown(): void
    {
        PushWeb::usarCliente(null);
        parent::tearDown();
    }

    // ---------- Clave del servidor ----------

    public function test_la_app_recibe_la_clave_publica(): void
    {
        $this->withToken($this->token($this->crearUsuario()))
            ->getJson('/api/push/clave')
            ->assertOk()
            ->assertJsonPath('activo', true)
            ->assertJsonPath('clave_publica', config('services.webpush.clave_publica'));
    }

    public function test_sin_claves_en_el_servidor_no_hay_notificaciones_push(): void
    {
        config(['services.webpush.clave_publica' => null, 'services.webpush.clave_privada' => null]);
        $usuario = $this->crearUsuario();

        $this->withToken($this->token($usuario))->getJson('/api/push/clave')
            ->assertOk()->assertJsonPath('activo', false)->assertJsonPath('clave_publica', null);
        $this->withToken($this->token($usuario))->postJson('/api/push/dispositivos', $this->datosNavegador()['datos'])
            ->assertStatus(503);
    }

    public function test_hace_falta_iniciar_sesion(): void
    {
        $this->getJson('/api/push/clave')->assertUnauthorized();
        $this->postJson('/api/push/dispositivos', [])->assertUnauthorized();
        $this->deleteJson('/api/push/dispositivos', [])->assertUnauthorized();
    }

    // ---------- Activar y desactivar ----------

    public function test_activar_guarda_el_navegador_de_la_persona(): void
    {
        $usuario = $this->crearUsuario();
        $navegador = $this->datosNavegador();

        $this->withToken($this->token($usuario))
            ->postJson('/api/push/dispositivos', [...$navegador['datos'], 'navegador' => 'Chrome en Android'])
            ->assertCreated()
            ->assertJsonPath('dispositivos', 1);

        $guardado = Dispositivo::where('usuario_id', $usuario->id)->sole();
        $this->assertSame('web', $guardado->plataforma);
        $this->assertSame($navegador['datos']['endpoint'], $guardado->token);
        $this->assertSame('Chrome en Android', $guardado->navegador);
        $this->assertNotNull($guardado->ultimo_uso_en);
    }

    public function test_solo_acepta_servicios_de_notificaciones_conocidos(): void
    {
        $token = $this->token($this->crearUsuario());
        $claves = $this->datosNavegador()['datos']['claves'];

        foreach ([
            'http://fcm.googleapis.com/fcm/send/abc',   // sin https
            'https://api:8080/api/me',                   // una máquina de adentro del servidor
            'https://169.254.169.254/latest/meta-data',  // datos internos de la nube
            'https://fcm.googleapis.com.malo.com/x',     // se hace pasar por Google
            'https://fcm.googleapis.com:8443/x',         // otro puerto
            'https://cualquiera.com/push',
        ] as $endpoint) {
            $this->withToken($token)
                ->postJson('/api/push/dispositivos', ['endpoint' => $endpoint, 'claves' => $claves])
                ->assertUnprocessable()
                ->assertJsonValidationErrors('endpoint');
        }
        $this->assertSame(0, Dispositivo::count());

        foreach ([
            self::FCM.'abc',
            'https://updates.push.services.mozilla.com/wpush/v2/abc',
            'https://web.push.apple.com/QGt2abc',
            'https://wns2-par02p.notify.windows.com/w/?token=abc',
        ] as $endpoint) {
            $this->withToken($token)
                ->postJson('/api/push/dispositivos', ['endpoint' => $endpoint, 'claves' => $claves])
                ->assertCreated();
        }
    }

    public function test_el_mismo_navegador_pasa_a_la_cuenta_que_lo_activa(): void
    {
        $navegador = $this->datosNavegador()['datos'];
        $ana = $this->crearUsuario();
        $beto = $this->crearUsuario();

        $this->withToken($this->token($ana))->postJson('/api/push/dispositivos', $navegador)->assertCreated();
        $this->app['auth']->forgetGuards(); // otra persona en el mismo navegador
        $this->withToken($this->token($beto))->postJson('/api/push/dispositivos', $navegador)->assertCreated();

        $this->assertSame(0, Dispositivo::where('usuario_id', $ana->id)->count());
        $this->assertSame(1, Dispositivo::where('usuario_id', $beto->id)->count());
    }

    public function test_guarda_como_mucho_los_ultimos_aparatos(): void
    {
        $usuario = $this->crearUsuario();
        $token = $this->token($usuario);

        for ($i = 1; $i <= PushWeb::MAXIMO_POR_USUARIO + 2; $i++) {
            $this->travel(1)->minutes();
            $this->withToken($token)->postJson('/api/push/dispositivos', [
                ...$this->datosNavegador()['datos'],
                'endpoint' => self::FCM.'aparato-'.$i,
            ])->assertCreated();
        }

        $quedan = Dispositivo::where('usuario_id', $usuario->id)->pluck('token');
        $this->assertCount(PushWeb::MAXIMO_POR_USUARIO, $quedan);
        $this->assertNotContains(self::FCM.'aparato-1', $quedan);
        $this->assertContains(self::FCM.'aparato-7', $quedan);
    }

    public function test_desactivar_borra_solo_su_navegador(): void
    {
        $usuario = $this->crearUsuario();
        $otro = $this->crearUsuario();
        $suyo = $this->dispositivo($usuario, self::FCM.'suyo');
        $ajeno = $this->dispositivo($otro, self::FCM.'ajeno');

        // No puede borrar el de otra persona aunque sepa su dirección.
        $this->withToken($this->token($usuario))
            ->deleteJson('/api/push/dispositivos', ['endpoint' => $ajeno->token])
            ->assertOk()->assertJsonPath('borrados', 0);
        $this->withToken($this->token($usuario))
            ->deleteJson('/api/push/dispositivos', ['endpoint' => $suyo->token])
            ->assertOk()->assertJsonPath('borrados', 1);

        $this->assertModelMissing($suyo);
        $this->assertModelExists($ajeno);
    }

    public function test_las_claves_no_salen_en_ninguna_respuesta(): void
    {
        $dispositivo = $this->dispositivo($this->crearUsuario(), self::FCM.'x');

        $this->assertSame([], array_intersect(['token', 'clave_p256dh', 'clave_auth'], array_keys($dispositivo->toArray())));
    }

    // ---------- Mandar los avisos ----------

    public function test_cada_aviso_nuevo_sale_cifrado_a_sus_navegadores(): void
    {
        $usuario = $this->crearUsuario();
        $navegador = $this->datosNavegador();
        $this->dispositivo($usuario, $navegador['datos']['endpoint'], $navegador['datos']['claves']);
        $this->servicio->append(new Response(201));

        Notificacion::avisar($usuario->id, 'negocio_aprobado', '¡Tu negocio fue aprobado!', 'Ya aparece en el catálogo.');

        $this->assertCount(1, $this->enviados);
        /** @var RequestInterface $pedido */
        $pedido = $this->enviados[0]['request'];
        $this->assertSame('POST', $pedido->getMethod());
        $this->assertSame($navegador['datos']['endpoint'], (string) $pedido->getUri());
        $this->assertSame('aes128gcm', $pedido->getHeaderLine('Content-Encoding'));
        $this->assertSame('3600', $pedido->getHeaderLine('TTL'));
        $this->assertStringStartsWith('vapid t=', $pedido->getHeaderLine('Authorization'));

        // El navegador lo descifra con sus claves: llega lo mismo que se ve en la app.
        $mensaje = json_decode($this->descifrar((string) $pedido->getBody(), $navegador), true);
        $this->assertSame('¡Tu negocio fue aprobado!', $mensaje['titulo']);
        $this->assertSame('Ya aparece en el catálogo.', $mensaje['cuerpo']);
        $this->assertSame('negocio_aprobado', $mensaje['tipo']);
        $this->assertSame('/notificaciones', $mensaje['ruta']);
    }

    public function test_pedido_nuevo_es_urgente_y_abre_el_pedido_en_el_negocio(): void
    {
        $negocio = $this->crearNegocio();
        $comprador = $this->crearUsuario();
        $pedido = $this->crearPedido($negocio, $this->crearProducto($negocio), 1, $comprador);
        $navegadorTienda = $this->datosNavegador();
        $navegadorCliente = $this->datosNavegador();
        $this->dispositivo($negocio->usuario, $navegadorTienda['datos']['endpoint'], $navegadorTienda['datos']['claves']);
        $this->dispositivo($comprador, $navegadorCliente['datos']['endpoint'], $navegadorCliente['datos']['claves']);
        $this->servicio->append(new Response(201), new Response(201));

        Notificacion::avisar($negocio->usuario_id, 'pedido_nuevo', "¡Nuevo pedido #{$pedido->id}!", null, $pedido->id);
        Notificacion::avisar($comprador->id, 'pedido_aceptado', 'Tu pedido fue aceptado', null, $pedido->id);

        $this->assertCount(2, $this->enviados);
        $aTienda = $this->enviados[0]['request'];
        $this->assertSame('high', $aTienda->getHeaderLine('Urgency'));
        $this->assertSame('120', $aTienda->getHeaderLine('TTL'));
        $this->assertSame('pedido'.$pedido->id, $aTienda->getHeaderLine('Topic'));
        $this->assertSame("/negocio/pedido/{$pedido->id}", json_decode($this->descifrar((string) $aTienda->getBody(), $navegadorTienda), true)['ruta']);

        $aCliente = $this->enviados[1]['request'];
        $this->assertSame("/pedido/{$pedido->id}", json_decode($this->descifrar((string) $aCliente->getBody(), $navegadorCliente), true)['ruta']);
    }

    public function test_si_el_navegador_ya_no_existe_se_borra(): void
    {
        $usuario = $this->crearUsuario();
        $vencido = $this->dispositivo($usuario, self::FCM.'vencido');
        $activo = $this->dispositivo($usuario, self::FCM.'activo');
        $this->servicio->append(new Response(410), new Response(201));

        Notificacion::avisar($usuario->id, 'documento_por_vencer', 'Tu licencia vence pronto');

        $this->assertCount(2, $this->enviados);
        $this->assertModelMissing($vencido);
        $this->assertModelExists($activo);
        $this->assertNotNull($activo->refresh()->ultimo_uso_en);
    }

    public function test_si_el_servicio_falla_el_navegador_se_queda(): void
    {
        $usuario = $this->crearUsuario();
        $dispositivo = $this->dispositivo($usuario, self::FCM.'ocupado');
        // Una falla pasajera del servicio: el aparato sigue sirviendo.
        $this->servicio->append(new Response(500));

        Notificacion::avisar($usuario->id, 'pedido_entregado', 'Tu pedido llegó');

        $this->assertModelExists($dispositivo);
    }

    public function test_no_sale_nada_si_el_cambio_se_deshace(): void
    {
        $usuario = $this->crearUsuario();
        $this->dispositivo($usuario, self::FCM.'x');

        try {
            DB::transaction(function () use ($usuario) {
                Notificacion::avisar($usuario->id, 'pedido_nuevo', 'Pedido que al final falló');
                throw new \RuntimeException('falló el pedido');
            });
        } catch (\RuntimeException) {
        }

        $this->assertCount(0, $this->enviados);
    }

    public function test_sin_navegadores_no_se_encola_nada(): void
    {
        $usuario = $this->crearUsuario();

        Notificacion::avisar($usuario->id, 'pedido_entregado', 'Tu pedido llegó');

        $this->assertCount(0, $this->enviados);
    }

    public function test_un_aviso_viejo_o_ya_leido_no_se_manda(): void
    {
        $usuario = $this->crearUsuario();
        $viejo = Notificacion::create(['usuario_id' => $usuario->id, 'tipo' => 'x', 'titulo' => 'Viejo']);
        $viejo->forceFill(['created_at' => now()->subMinutes(30)])->save();
        $leido = Notificacion::create(['usuario_id' => $usuario->id, 'tipo' => 'x', 'titulo' => 'Leído', 'leida_en' => now()]);
        $this->dispositivo($usuario, self::FCM.'x');

        (new EnviarPush($viejo->id))->handle();
        (new EnviarPush($leido->id))->handle();

        $this->assertCount(0, $this->enviados);
    }

    // ---------- Ayudas ----------

    private function token(Usuario $usuario): string
    {
        return $usuario->createToken('app')->plainTextToken;
    }

    private function dispositivo(Usuario $usuario, string $endpoint, ?array $claves = null): Dispositivo
    {
        $claves ??= $this->datosNavegador()['datos']['claves'];

        return Dispositivo::create([
            'usuario_id' => $usuario->id,
            'token' => $endpoint,
            'plataforma' => 'web',
            'clave_p256dh' => $claves['p256dh'],
            'clave_auth' => $claves['auth'],
        ]);
    }

    /**
     * Un navegador de mentira: sus claves de verdad (P-256), como las que da
     * `pushManager.subscribe()`, más la privada para poder descifrar.
     */
    private function datosNavegador(): array
    {
        $privada = openssl_pkey_new(['curve_name' => 'prime256v1', 'private_key_type' => OPENSSL_KEYTYPE_EC]);
        $ec = openssl_pkey_get_details($privada)['ec'];
        $publica = "\x04".str_pad($ec['x'], 32, "\0", STR_PAD_LEFT).str_pad($ec['y'], 32, "\0", STR_PAD_LEFT);
        $auth = random_bytes(16);

        return [
            'datos' => [
                'endpoint' => self::FCM.bin2hex(random_bytes(8)),
                'claves' => ['p256dh' => $this->base64Url($publica), 'auth' => $this->base64Url($auth)],
            ],
            'privada' => $privada,
            'publica' => $publica,
            'auth' => $auth,
        ];
    }

    /** Descifra un mensaje aes128gcm (RFC 8291 y 8188) como lo hace el navegador. */
    private function descifrar(string $cuerpo, array $navegador): string
    {
        $sal = substr($cuerpo, 0, 16);
        $largoClave = ord($cuerpo[20]);
        $publicaServidor = substr($cuerpo, 21, $largoClave);
        $cifrado = substr($cuerpo, 21 + $largoClave);

        // La clave pública del servidor (punto P-256 sin comprimir) en formato PEM.
        $der = hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200').$publicaServidor;
        $pem = "-----BEGIN PUBLIC KEY-----\n".chunk_split(base64_encode($der), 64, "\n")."-----END PUBLIC KEY-----\n";
        $secreto = openssl_pkey_derive(openssl_pkey_get_public($pem), $navegador['privada'], 32);

        $info = "WebPush: info\0".$navegador['publica'].$publicaServidor;
        $ikm = hash_hkdf('sha256', $secreto, 32, $info, $navegador['auth']);
        $clave = hash_hkdf('sha256', $ikm, 16, "Content-Encoding: aes128gcm\0", $sal);
        $nonce = hash_hkdf('sha256', $ikm, 12, "Content-Encoding: nonce\0", $sal);

        $texto = openssl_decrypt(substr($cifrado, 0, -16), 'aes-128-gcm', $clave, OPENSSL_RAW_DATA, $nonce, substr($cifrado, -16));
        $this->assertNotFalse($texto, 'El mensaje no se pudo descifrar con las claves del navegador.');

        // Al final va un 0x02 y relleno de ceros.
        return substr($texto, 0, strrpos($texto, "\x02"));
    }

    private function base64Url(string $bytes): string
    {
        return rtrim(strtr(base64_encode($bytes), '+/', '-_'), '=');
    }
}
