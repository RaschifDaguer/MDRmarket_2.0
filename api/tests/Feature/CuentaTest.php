<?php

namespace Tests\Feature;

use App\Mail\CodigoRecuperacion;
use App\Models\Direccion;
use App\Models\Documento;
use App\Models\Negocio;
use App\Models\TipoDocumento;
use App\Models\Usuario;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Routing\Middleware\ThrottleRequests;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** Recuperar contraseña con código, cambiar contraseña y eliminar la cuenta (API y página web). */
class CuentaTest extends TestCase
{
    use DatabaseTransactions;

    private const NUEVA = 'Nueva12345';

    protected function setUp(): void
    {
        parent::setUp();
        Mail::fake();
        Storage::fake('public');
        Storage::fake('local');
    }

    // ---------- Recuperar contraseña ----------

    public function test_recuperar_manda_el_codigo_al_correo_de_una_cuenta(): void
    {
        $usuario = $this->crearUsuario();

        $this->postJson('/api/auth/recuperar', ['email' => $usuario->email])
            ->assertOk()
            ->assertJsonPath('message', 'Si el correo está registrado, te enviamos un código para cambiar tu contraseña.');

        $codigo = $this->codigoEnviado($usuario);
        $this->assertMatchesRegularExpression('/^\d{6}$/', $codigo);
        // En la base se guarda el código cifrado, nunca tal cual.
        $guardado = DB::table('password_reset_tokens')->where('email', $usuario->email)->value('token');
        $this->assertNotSame($codigo, $guardado);
        $this->assertTrue(Hash::check($codigo, $guardado));
    }

    public function test_recuperar_responde_igual_si_el_correo_no_existe(): void
    {
        $existente = $this->postJson('/api/auth/recuperar', ['email' => $this->crearUsuario()->email]);
        $desconocido = $this->postJson('/api/auth/recuperar', ['email' => 'nadie.zz@mdrmarket.local']);

        $desconocido->assertOk();
        $this->assertSame($existente->json(), $desconocido->json());
        Mail::assertSent(CodigoRecuperacion::class, 1);
        $this->assertDatabaseMissing('password_reset_tokens', ['email' => 'nadie.zz@mdrmarket.local']);
    }

    public function test_recuperar_no_manda_nada_a_una_cuenta_desactivada(): void
    {
        $usuario = $this->crearUsuario();
        $usuario->forceFill(['activo' => false])->save();

        $this->postJson('/api/auth/recuperar', ['email' => $usuario->email])->assertOk();

        Mail::assertNothingSent();
    }

    public function test_restablecer_con_un_codigo_equivocado_no_cambia_nada(): void
    {
        $usuario = $this->crearUsuario();
        $this->pedirCodigo($usuario);

        $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, '000000'))
            ->assertStatus(422)
            ->assertJsonPath('errors.codigo.0', 'El código no es válido o ya venció.');

        $this->assertTrue(Hash::check('Secreta123', $usuario->refresh()->password));
    }

    public function test_restablecer_con_un_codigo_vencido(): void
    {
        $usuario = $this->crearUsuario();
        $codigo = $this->pedirCodigo($usuario);
        DB::table('password_reset_tokens')->where('email', $usuario->email)->update(['created_at' => now()->subMinutes(16)]);

        $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, $codigo))
            ->assertStatus(422)
            ->assertJsonPath('errors.codigo.0', 'El código no es válido o ya venció.');

        $this->assertTrue(Hash::check('Secreta123', $usuario->refresh()->password));
        $this->assertDatabaseMissing('password_reset_tokens', ['email' => $usuario->email]);
    }

    public function test_a_los_cinco_codigos_equivocados_se_invalida_el_codigo(): void
    {
        $usuario = $this->crearUsuario();
        $this->pedirCodigo($usuario);
        Cache::forget('restablecer-intentos:'.$usuario->email);

        foreach (range(1, 4) as $_) {
            $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, '000000'))
                ->assertStatus(422)
                ->assertJsonPath('errors.codigo.0', 'El código no es válido o ya venció.');
        }
        $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, '000000'))
            ->assertStatus(422)
            ->assertJsonPath('errors.codigo.0', 'Te equivocaste demasiadas veces. Pide un código nuevo.');

        $this->assertDatabaseMissing('password_reset_tokens', ['email' => $usuario->email]);
        $this->assertTrue(Hash::check('Secreta123', $usuario->refresh()->password));
    }

    public function test_restablecer_cambia_la_contrasena_y_cierra_todas_las_sesiones(): void
    {
        $usuario = $this->crearUsuario();
        $token = $usuario->createToken('celular')->plainTextToken;
        $codigo = $this->pedirCodigo($usuario);

        $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, $codigo))
            ->assertOk()
            ->assertJsonStructure(['message']);

        $this->assertSame(0, $usuario->tokens()->count());
        $this->assertDatabaseMissing('password_reset_tokens', ['email' => $usuario->email]);
        // El código ya se usó.
        $this->postJson('/api/auth/restablecer', $this->datosRestablecer($usuario, $codigo))->assertStatus(422);

        $this->postJson('/api/auth/login', ['email' => $usuario->email, 'password' => 'Secreta123'])->assertStatus(422);
        $this->postJson('/api/auth/login', ['email' => $usuario->email, 'password' => self::NUEVA])
            ->assertOk()
            ->assertJsonStructure(['token']);

        $this->assertNotEmpty($token);
    }

    public function test_restablecer_pide_una_contrasena_segura(): void
    {
        $usuario = $this->crearUsuario();
        $codigo = $this->pedirCodigo($usuario);

        $this->postJson('/api/auth/restablecer', [...$this->datosRestablecer($usuario, $codigo), 'password' => 'abc', 'password_confirmation' => 'abc'])
            ->assertStatus(422)
            ->assertJsonValidationErrors('password');
        $this->assertTrue(Hash::check('Secreta123', $usuario->refresh()->password));
    }

    // ---------- Cambiar contraseña ----------

    public function test_cambiar_contrasena_con_la_actual_equivocada(): void
    {
        $usuario = $this->crearUsuario();

        $this->withToken($usuario->createToken('app')->plainTextToken)
            ->putJson('/api/me/password', ['password_actual' => 'Otra12345', 'password' => self::NUEVA, 'password_confirmation' => self::NUEVA])
            ->assertStatus(422)
            ->assertJsonValidationErrors('password_actual');

        $this->assertTrue(Hash::check('Secreta123', $usuario->refresh()->password));
    }

    public function test_la_contrasena_nueva_tiene_que_ser_distinta(): void
    {
        $usuario = $this->crearUsuario();

        $this->withToken($usuario->createToken('app')->plainTextToken)
            ->putJson('/api/me/password', ['password_actual' => 'Secreta123', 'password' => 'Secreta123', 'password_confirmation' => 'Secreta123'])
            ->assertStatus(422)
            ->assertJsonValidationErrors('password');
    }

    public function test_cambiar_contrasena_cierra_las_otras_sesiones_y_deja_la_actual(): void
    {
        $usuario = $this->crearUsuario();
        $usuario->createToken('otro-celular');
        $actual = $usuario->createToken('este-celular');

        $this->withToken($actual->plainTextToken)
            ->putJson('/api/me/password', ['password_actual' => 'Secreta123', 'password' => self::NUEVA, 'password_confirmation' => self::NUEVA])
            ->assertOk();

        $this->assertTrue(Hash::check(self::NUEVA, $usuario->refresh()->password));
        $this->assertSame([$actual->accessToken->id], $usuario->tokens()->pluck('id')->all());
    }

    // ---------- Eliminar la cuenta ----------

    public function test_no_se_elimina_con_un_pedido_en_curso(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio);
        $cliente = $this->crearUsuario();
        $this->crearPedido($negocio, $producto, 1, $cliente);

        // Como cliente.
        $this->withToken($cliente->createToken('app')->plainTextToken)
            ->deleteJson('/api/me', ['password' => 'Secreta123'])
            ->assertStatus(422)
            ->assertJsonValidationErrors('cuenta');
        $this->assertNull($cliente->refresh()->deleted_at);

        // Como dueño del negocio.
        $this->app['auth']->forgetGuards();
        $this->withToken($negocio->usuario->createToken('app')->plainTextToken)
            ->deleteJson('/api/me', ['password' => 'Secreta123'])
            ->assertStatus(422)
            ->assertJsonValidationErrors('cuenta');
        $this->assertNull($negocio->usuario->refresh()->deleted_at);
    }

    public function test_eliminar_con_la_contrasena_equivocada(): void
    {
        $usuario = $this->crearUsuario();

        $this->withToken($usuario->createToken('app')->plainTextToken)
            ->deleteJson('/api/me', ['password' => 'Otra12345'])
            ->assertStatus(422)
            ->assertJsonValidationErrors('password');

        $this->assertNull($usuario->refresh()->deleted_at);
    }

    public function test_eliminar_anonimiza_la_cuenta_y_borra_lo_personal(): void
    {
        $usuario = $this->crearUsuario(['telefono' => '70000000', 'ci_expedido' => 'SC', 'foto_perfil_url' => 'perfiles/foto.png']);
        $email = $usuario->email;
        $otroToken = $usuario->createToken('otro');
        Direccion::create(['usuario_id' => $usuario->id, 'direccion' => 'Calle Libertad 123']);
        $negocio = $this->crearNegocio($usuario);
        $producto = $this->crearProducto($negocio);
        $entregado = $this->entregarPedido($this->crearPedido($negocio, $producto, 1, $this->crearUsuario()));
        $this->pedirCodigo($usuario);

        Storage::disk('local')->put("documentos/{$usuario->id}/carnet.jpg", 'x');
        Storage::disk('public')->put('perfiles/foto.png', 'x');
        Storage::disk('public')->put("multimedia/u{$usuario->id}/video.mp4", 'x');
        $documento = Documento::create([
            'usuario_id' => $usuario->id,
            'tipo_documento_id' => TipoDocumento::first()->id,
            'archivo_url' => "documentos/{$usuario->id}/carnet.jpg",
        ]);

        $this->withToken($usuario->createToken('app')->plainTextToken)
            ->deleteJson('/api/me', ['password' => 'Secreta123'])
            ->assertOk()
            ->assertJsonPath('message', 'Tu cuenta fue eliminada.');

        $borrado = Usuario::withTrashed()->find($usuario->id);
        $this->assertNotNull($borrado->deleted_at);
        $this->assertSame('Cuenta', $borrado->nombre);
        $this->assertSame('eliminada', $borrado->apellido);
        $this->assertSame("eliminada-{$usuario->id}@mdrmarket.invalid", $borrado->email);
        $this->assertNull($borrado->telefono);
        $this->assertNull($borrado->ci_numero);
        $this->assertNull($borrado->ci_expedido);
        $this->assertNull($borrado->foto_perfil_url);
        $this->assertFalse($borrado->activo);

        $this->assertSame(0, Direccion::where('usuario_id', $usuario->id)->count());
        $this->assertSame(0, Documento::where('id', $documento->id)->count());
        Storage::disk('local')->assertMissing("documentos/{$usuario->id}/carnet.jpg");
        Storage::disk('public')->assertMissing('perfiles/foto.png');
        Storage::disk('public')->assertMissing("multimedia/u{$usuario->id}/video.mp4");
        $this->assertSame(0, DB::table('personal_access_tokens')->where('tokenable_id', $usuario->id)->count());
        $this->assertDatabaseMissing('password_reset_tokens', ['email' => $email]);

        // El negocio sale del catálogo y su historial se conserva.
        $this->getJson("/api/tiendas/{$negocio->id}")->assertNotFound();
        $this->assertSame('suspendido', Negocio::find($negocio->id)->estado_verificacion);
        $this->assertFalse(Negocio::find($negocio->id)->abierto);
        $this->assertDatabaseHas('pedido', ['id' => $entregado->id, 'estado' => 'entregado']);

        // No puede volver a entrar ni con la contraseña ni con el token viejo.
        $this->postJson('/api/auth/login', ['email' => $email, 'password' => 'Secreta123'])->assertStatus(422);
        $this->app['auth']->forgetGuards();
        $this->withToken($otroToken->plainTextToken)->getJson('/api/me')->assertUnauthorized();
    }

    public function test_sus_pedidos_viejos_quedan_sin_la_direccion_exacta(): void
    {
        $negocio = $this->crearNegocio();
        $cliente = $this->crearUsuario();
        $pedido = $this->entregarPedido($this->crearPedido($negocio, $this->crearProducto($negocio), 1, $cliente));
        DB::table('pedido')->where('id', $pedido->id)->update([
            'referencia_entrega' => 'Casa verde, portón negro', 'notas' => 'Tocar el timbre',
            'latitud_entrega' => -17.789512, 'longitud_entrega' => -63.180345,
        ]);

        $this->withToken($cliente->createToken('app')->plainTextToken)
            ->deleteJson('/api/me', ['password' => 'Secreta123'])
            ->assertOk();

        $fila = DB::table('pedido')->where('id', $pedido->id)->first();
        $this->assertSame('entregado', $fila->estado);
        $this->assertSame('Dirección eliminada', $fila->direccion_entrega);
        $this->assertNull($fila->referencia_entrega);
        $this->assertNull($fila->notas);
        $this->assertEqualsWithDelta(-17.79, (float) $fila->latitud_entrega, 0.0001);
        $this->assertEqualsWithDelta(-63.18, (float) $fila->longitud_entrega, 0.0001);
    }

    public function test_si_el_correo_falla_responde_igual_que_si_la_cuenta_no_existe(): void
    {
        $usuario = $this->crearUsuario();
        Mail::shouldReceive('to')->andThrow(new \RuntimeException('El servidor de correo no responde'));

        $this->postJson('/api/auth/recuperar', ['email' => $usuario->email])
            ->assertOk()
            ->assertJsonPath('message', 'Si el correo está registrado, te enviamos un código para cambiar tu contraseña.');
    }

    // ---------- Página web ----------

    public function test_la_pagina_web_explica_que_se_borra_y_pide_los_datos(): void
    {
        $this->get('/eliminar-cuenta')
            ->assertOk()
            ->assertSee('Qué se borra')
            ->assertSee('Qué se conserva')
            ->assertSee('Entiendo que no se puede deshacer');

        $this->assertSame(url('/eliminar-cuenta'), route('cuenta.eliminar.formulario'));
    }

    public function test_la_pagina_web_elimina_la_cuenta(): void
    {
        $usuario = $this->crearUsuario();

        $this->withoutMiddleware(ThrottleRequests::class)
            ->post(route('cuenta.eliminar'), ['email' => $usuario->email, 'password' => 'Secreta123', 'entiendo' => '1'])
            ->assertOk()
            ->assertSee('Tu cuenta fue eliminada');

        $this->assertNotNull(Usuario::withTrashed()->find($usuario->id)->deleted_at);
    }

    public function test_la_pagina_web_con_contrasena_equivocada_no_elimina(): void
    {
        $usuario = $this->crearUsuario();

        $this->post(route('cuenta.eliminar'), ['email' => $usuario->email, 'password' => 'Otra12345', 'entiendo' => '1'])
            ->assertOk()
            ->assertSee('Correo o contraseña incorrectos.');

        $this->assertNull($usuario->refresh()->deleted_at);
    }

    public function test_la_pagina_web_avisa_si_hay_pedidos_en_curso(): void
    {
        $negocio = $this->crearNegocio();
        $cliente = $this->crearUsuario();
        $this->crearPedido($negocio, $this->crearProducto($negocio), 1, $cliente);

        $this->post(route('cuenta.eliminar'), ['email' => $cliente->email, 'password' => 'Secreta123', 'entiendo' => '1'])
            ->assertOk()
            ->assertSee('Tienes pedidos en curso');

        $this->assertNull($cliente->refresh()->deleted_at);
    }

    // ---------- Ayudas ----------

    /** Pide el código por la API y devuelve el que llegó al correo. */
    private function pedirCodigo(Usuario $usuario): string
    {
        $this->postJson('/api/auth/recuperar', ['email' => $usuario->email])->assertOk();

        return $this->codigoEnviado($usuario);
    }

    private function codigoEnviado(Usuario $usuario): string
    {
        $codigo = null;
        Mail::assertSent(CodigoRecuperacion::class, function (CodigoRecuperacion $correo) use ($usuario, &$codigo) {
            if ($correo->hasTo($usuario->email)) {
                $codigo = $correo->codigo;

                return true;
            }

            return false;
        });

        return $codigo;
    }

    public function test_el_correo_del_codigo_va_en_html_y_en_texto(): void
    {
        $correo = new CodigoRecuperacion('Marta', '482913', 15);

        // Los correos solo en HTML caen más seguido en spam: va también en texto.
        $correo->assertSeeInHtml('482913')->assertSeeInHtml('Hola Marta');
        $correo->assertSeeInText('482913')->assertSeeInText('Vale por 15 minutos');
        $correo->assertDontSeeInText('<p>', false);
    }

    private function datosRestablecer(Usuario $usuario, string $codigo): array
    {
        return [
            'email' => $usuario->email,
            'codigo' => $codigo,
            'password' => self::NUEVA,
            'password_confirmation' => self::NUEVA,
        ];
    }
}
