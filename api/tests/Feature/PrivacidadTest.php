<?php

namespace Tests\Feature;

use App\Support\Privacidad;
use Tests\TestCase;

class PrivacidadTest extends TestCase
{
    public function test_la_politica_de_privacidad_se_ve_en_la_web_sin_sesion(): void
    {
        $this->get('/privacidad')
            ->assertOk()
            ->assertSee('Política de privacidad')
            ->assertSee('Tu ubicación')
            ->assertSee('/eliminar-cuenta')
            ->assertSee(Privacidad::VERSION);
    }

    public function test_la_app_recibe_la_politica_en_json(): void
    {
        $this->getJson('/api/privacidad')
            ->assertOk()
            ->assertJsonPath('version', Privacidad::VERSION)
            ->assertJsonStructure(['version', 'actualizado', 'resumen', 'secciones' => [['titulo', 'parrafos']]]);
    }

    public function test_dice_cuantos_dias_se_guarda_el_gps_segun_la_configuracion(): void
    {
        $textos = collect(Privacidad::secciones())->pluck('parrafos')->flatten()->implode(' ');

        $this->assertStringContainsString('después de 30 días', $textos);
    }

    public function test_el_correo_de_contacto_sale_de_la_configuracion(): void
    {
        config(['app.correo_contacto' => 'contacto@mdrmarket.test']);

        $this->getJson('/api/privacidad')->assertOk()->assertSee('contacto@mdrmarket.test');
    }

    public function test_si_el_correo_de_contacto_esta_vacio_usa_el_que_envia_los_correos(): void
    {
        // Como queda al copiar .env.example (CORREO_CONTACTO= sin nada).
        config(['app.correo_contacto' => '', 'mail.from.address' => 'envios@mdrmarket.test']);

        $texto = collect(Privacidad::secciones())->pluck('parrafos')->flatten()->implode(' ');
        $this->assertStringContainsString('escríbenos a envios@mdrmarket.test.', $texto);
        $this->assertStringNotContainsString('escríbenos a .', $texto);
    }
}
