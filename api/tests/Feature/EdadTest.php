<?php

namespace Tests\Feature;

use App\Support\Vencimientos;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Fecha de nacimiento y edad mínima (18 años) para ser repartidor o registrar un negocio. */
class EdadTest extends TestCase
{
    use DatabaseTransactions;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        Storage::fake('local');
    }

    // ---------- Fecha de nacimiento ----------

    public function test_la_fecha_de_nacimiento_se_escribe_una_sola_vez(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario(['fecha_nacimiento' => null]));
        $this->getJson('/api/me')->assertJsonPath('fecha_nacimiento', null);

        $this->putJson('/api/me', ['fecha_nacimiento' => '1998-03-14'])
            ->assertOk()
            ->assertJsonPath('fecha_nacimiento', '1998-03-14');
        $this->assertSame('1998-03-14', $usuario->refresh()->fecha_nacimiento->toDateString());
        $this->getJson('/api/me')->assertJsonPath('fecha_nacimiento', '1998-03-14');

        // Cambiarla no se puede; mandar la misma (la app manda todo el perfil) sí.
        $this->putJson('/api/me', ['fecha_nacimiento' => '1990-01-01'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.fecha_nacimiento.0', 'Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos.');
        $this->putJson('/api/me', ['fecha_nacimiento' => null])->assertJsonValidationErrors('fecha_nacimiento');
        $this->putJson('/api/me', ['nombre' => 'Lucía', 'fecha_nacimiento' => '1998-03-14'])->assertOk();
        $this->assertSame('1998-03-14', $usuario->refresh()->fecha_nacimiento->toDateString());
    }

    public function test_la_fecha_de_nacimiento_tiene_que_ser_real(): void
    {
        Sanctum::actingAs($this->crearUsuario(['fecha_nacimiento' => null]));

        $this->putJson('/api/me', ['fecha_nacimiento' => now()->addDay()->toDateString()])->assertJsonValidationErrors('fecha_nacimiento');
        $this->putJson('/api/me', ['fecha_nacimiento' => now()->toDateString()])->assertJsonValidationErrors('fecha_nacimiento');
        $this->putJson('/api/me', ['fecha_nacimiento' => '1899-12-31'])->assertJsonValidationErrors('fecha_nacimiento');
        $this->putJson('/api/me', ['fecha_nacimiento' => '14/03/1998'])->assertJsonValidationErrors('fecha_nacimiento');
        $this->putJson('/api/me', ['fecha_nacimiento' => '1900-01-02'])->assertOk();
    }

    public function test_faltantes_pide_la_fecha_de_nacimiento_a_repartidores_y_comerciantes(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario(['fecha_nacimiento' => null]));

        foreach (['repartidor', 'comerciante'] as $rol) {
            $this->getJson("/api/me/faltantes/$rol")
                ->assertOk()
                ->assertJsonPath('completo', false)
                ->assertJsonFragment([
                    'codigo' => 'fecha_nacimiento', 'tipo' => 'dato', 'documento' => null,
                    'texto' => 'Tu fecha de nacimiento', 'ayuda' => null, 'vehiculo_id' => null, 'negocio_id' => null,
                ]);
        }
        // Al cliente no se la piden.
        $this->assertNotContains('fecha_nacimiento', $this->getJson('/api/me/faltantes/cliente')->json('faltantes.*.codigo'));

        $this->putJson('/api/me', ['fecha_nacimiento' => '1995-06-01'])->assertOk();
        $this->assertNotContains('fecha_nacimiento', $this->getJson('/api/me/faltantes/repartidor')->json('faltantes.*.codigo'));
    }

    // ---------- Repartidor ----------

    public function test_un_menor_de_18_no_se_registra_como_repartidor(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario(['fecha_nacimiento' => $this->hace(18, 1)]));

        $this->postJson('/api/repartidor')
            ->assertUnprocessable()
            ->assertJsonPath('errors.fecha_nacimiento.0', 'Para ser repartidor tienes que tener 18 años o más.');
        $this->assertNull($usuario->repartidor()->first());
    }

    public function test_sin_fecha_de_nacimiento_no_se_registra_como_repartidor(): void
    {
        Sanctum::actingAs($this->crearUsuario(['fecha_nacimiento' => null]));

        $this->postJson('/api/repartidor')
            ->assertUnprocessable()
            ->assertJsonPath('errors.fecha_nacimiento.0', 'Escribe tu fecha de nacimiento.');
    }

    public function test_un_mayor_de_18_se_registra_como_repartidor(): void
    {
        // Cumple 18 hoy.
        Sanctum::actingAs($this->crearUsuario(['fecha_nacimiento' => $this->hace(18)]));
        $this->postJson('/api/repartidor')->assertCreated();
    }

    public function test_un_repartidor_ya_registrado_no_se_bloquea_aunque_sea_menor(): void
    {
        $repartidor = $this->crearRepartidor(disponible: false);
        $repartidor->forceFill(['fecha_nacimiento' => $this->hace(16)])->save();
        Sanctum::actingAs($repartidor);

        // Sigue pudiendo ver su perfil y conectarse: solo se le pide la fecha en "faltantes" si no la tiene.
        $this->getJson('/api/repartidor')->assertOk();
        $this->putJson('/api/repartidor/disponible', ['disponible' => true])->assertOk();
    }

    // ---------- Negocio ----------

    public function test_un_menor_de_18_no_registra_un_negocio(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario(['fecha_nacimiento' => $this->hace(17, 1)]));

        $this->registrarNegocio()
            ->assertUnprocessable()
            ->assertJsonPath('errors.fecha_nacimiento.0', 'Para registrar un negocio tienes que tener 18 años o más.');
        $this->assertSame(0, $usuario->negocios()->count());
    }

    public function test_sin_fecha_de_nacimiento_no_se_registra_un_negocio(): void
    {
        Sanctum::actingAs($this->crearUsuario(['fecha_nacimiento' => null]));

        $this->registrarNegocio()
            ->assertUnprocessable()
            ->assertJsonPath('errors.fecha_nacimiento.0', 'Escribe tu fecha de nacimiento.');
    }

    public function test_un_mayor_de_18_registra_un_negocio(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario(['fecha_nacimiento' => $this->hace(18)]));

        $this->registrarNegocio()->assertCreated();
        $this->assertSame(1, $usuario->negocios()->count());
    }

    // ---------- Ayudantes ----------

    /** Fecha de hace esos años (y esos días de menos): "aaaa-mm-dd" en Bolivia. */
    private function hace(int $anios, int $diasMas = 0): string
    {
        return Vencimientos::hoy()->subYears($anios)->addDays($diasMas)->toDateString();
    }

    private function registrarNegocio()
    {
        return $this->post('/api/negocios', [
            'nombre' => 'Tienda de Lucía', 'categoria_id' => 1, 'direccion' => 'Av. Busch 1234',
            'latitud' => -17.7745, 'longitud' => -63.1935, 'foto' => UploadedFile::fake()->image('local.jpg'),
        ], ['Accept' => 'application/json']);
    }
}
