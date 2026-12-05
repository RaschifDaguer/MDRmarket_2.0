<?php

namespace Tests\Feature;

use App\Http\Controllers\Api\FavoritoController;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Favoritos: guardar y quitar tiendas y productos con el corazón. */
class FavoritosTest extends TestCase
{
    use DatabaseTransactions;

    public function test_guarda_tiendas_y_productos_y_los_lista_del_mas_nuevo_al_mas_viejo(): void
    {
        $polleria = $this->crearNegocio(datos: ['nombre' => 'Pollería zzfav']);
        $farmacia = $this->crearNegocio(datos: ['nombre' => 'Farmacia zzfav']);
        $pollo = $this->crearProducto($polleria, ['nombre' => 'Pollo zzfav']);
        $papas = $this->crearProducto($polleria, ['nombre' => 'Papas zzfav']);
        Sanctum::actingAs($this->crearUsuario());

        $this->putJson("/api/favoritos/tiendas/{$polleria->id}")
            ->assertOk()
            ->assertExactJson(['tipo' => 'tienda', 'id' => $polleria->id, 'favorito' => true]);
        $this->travel(1)->seconds();
        $this->putJson("/api/favoritos/tiendas/{$farmacia->id}")->assertOk();
        // Guardar otra vez la misma no la repite.
        $this->putJson("/api/favoritos/tiendas/{$polleria->id}")->assertOk();
        $this->putJson("/api/favoritos/productos/{$papas->id}")->assertOk();
        $this->travel(1)->seconds();
        $this->putJson("/api/favoritos/productos/{$pollo->id}")->assertOk();

        $this->getJson('/api/favoritos')
            ->assertOk()
            ->assertJsonCount(2, 'tiendas')
            ->assertJsonPath('tiendas.0.id', $farmacia->id)
            ->assertJsonPath('tiendas.1.id', $polleria->id)
            ->assertJsonPath('tiendas.1.nombre', 'Pollería zzfav')
            // Con los mismos datos que el catálogo (la app usa la misma tarjeta).
            ->assertJsonPath('tiendas.1.total_productos', 2)
            ->assertJsonCount(2, 'productos')
            ->assertJsonPath('productos.0.id', $pollo->id)
            ->assertJsonPath('productos.1.id', $papas->id)
            ->assertJsonPath('productos.1.negocio.id', $polleria->id)
            ->assertJsonStructure(['productos' => [['precio_final', 'imagen_url', 'en_oferta']]]);
    }

    public function test_quitar_un_favorito_y_quitar_otra_vez_no_da_error(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio);
        Sanctum::actingAs($this->crearUsuario());
        $this->putJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();
        $this->putJson("/api/favoritos/productos/{$producto->id}")->assertOk();

        $this->deleteJson("/api/favoritos/tiendas/{$negocio->id}")
            ->assertOk()
            ->assertExactJson(['tipo' => 'tienda', 'id' => $negocio->id, 'favorito' => false]);
        $this->deleteJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();
        $this->deleteJson("/api/favoritos/productos/{$producto->id}")->assertOk();

        $this->getJson('/api/favoritos')->assertOk()->assertExactJson(['tiendas' => [], 'productos' => []]);
    }

    public function test_cada_uno_ve_solo_sus_favoritos(): void
    {
        $negocio = $this->crearNegocio();
        $ana = $this->crearUsuario();
        $beto = $this->crearUsuario();

        Sanctum::actingAs($ana);
        $this->putJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();

        Sanctum::actingAs($beto);
        $this->getJson('/api/favoritos')->assertOk()->assertJsonCount(0, 'tiendas');
        // Beto no puede quitarle el favorito a Ana.
        $this->deleteJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();
        $this->assertDatabaseHas('favorito', ['usuario_id' => $ana->id, 'negocio_id' => $negocio->id]);
    }

    public function test_no_se_guarda_lo_que_el_catalogo_no_muestra(): void
    {
        $pendiente = $this->crearNegocio(estado: 'pendiente');
        $aprobado = $this->crearNegocio();
        $noSeVende = $this->crearProducto($aprobado, ['disponible' => false]);
        $deLaPendiente = $this->crearProducto($pendiente);
        Sanctum::actingAs($this->crearUsuario());

        $this->putJson("/api/favoritos/tiendas/{$pendiente->id}")
            ->assertNotFound()
            ->assertJsonPath('message', 'Este negocio no está disponible.');
        $this->putJson("/api/favoritos/productos/{$noSeVende->id}")
            ->assertNotFound()
            ->assertJsonPath('message', 'Este producto ya no está disponible.');
        $this->putJson("/api/favoritos/productos/{$deLaPendiente->id}")->assertNotFound();
        $this->putJson('/api/favoritos/tiendas/999999999')->assertNotFound();
        $this->assertSame(0, DB::table('favorito')->where('negocio_id', $pendiente->id)->count());
    }

    public function test_si_deja_de_verse_no_sale_en_la_lista_pero_vuelve_al_habilitarse(): void
    {
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio);
        Sanctum::actingAs($this->crearUsuario());
        $this->putJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();
        $this->putJson("/api/favoritos/productos/{$producto->id}")->assertOk();

        // El negocio deja de vender ese producto y queda suspendido.
        $producto->update(['disponible' => false]);
        $negocio->forceFill(['estado_verificacion' => 'suspendido'])->save();
        $this->getJson('/api/favoritos')->assertOk()->assertJsonCount(0, 'tiendas')->assertJsonCount(0, 'productos');

        // Vuelve: aparecen solos, sin guardarlos otra vez.
        $producto->update(['disponible' => true]);
        $negocio->forceFill(['estado_verificacion' => 'aprobado'])->save();
        $this->getJson('/api/favoritos')->assertOk()->assertJsonCount(1, 'tiendas')->assertJsonCount(1, 'productos');
    }

    public function test_hay_un_maximo_de_favoritos(): void
    {
        $usuario = $this->crearUsuario();
        $negocio = $this->crearNegocio();
        $producto = $this->crearProducto($negocio);
        // Ya tiene el máximo de productos guardados (directo en la base, para que sea rápido).
        $otros = collect(range(1, FavoritoController::MAXIMO))
            ->map(fn ($i) => $this->crearProducto($negocio, ['nombre' => "Producto {$i}"])->id);
        DB::table('favorito')->insert($otros->map(fn ($id) => [
            'usuario_id' => $usuario->id, 'producto_id' => $id, 'created_at' => now(),
        ])->all());
        Sanctum::actingAs($usuario);

        $this->putJson("/api/favoritos/productos/{$producto->id}")
            ->assertUnprocessable()
            ->assertJsonValidationErrors(['producto' => 'Ya tienes 100 productos en favoritos']);
        // Uno que ya estaba se puede "guardar" otra vez, y las tiendas tienen su propio límite.
        $this->putJson("/api/favoritos/productos/{$otros->first()}")->assertOk();
        $this->putJson("/api/favoritos/tiendas/{$negocio->id}")->assertOk();
    }

    public function test_pide_sesion(): void
    {
        $negocio = $this->crearNegocio();

        $this->getJson('/api/favoritos')->assertUnauthorized();
        $this->putJson("/api/favoritos/tiendas/{$negocio->id}")->assertUnauthorized();
        $this->deleteJson("/api/favoritos/tiendas/{$negocio->id}")->assertUnauthorized();
    }
}
