<?php

namespace Tests\Feature;

use App\Models\Documento;
use App\Models\Negocio;
use App\Models\Notificacion;
use App\Models\Pedido;
use App\Models\Repartidor;
use App\Models\TipoDocumento;
use App\Models\Usuario;
use App\Support\PermisosNegocio;
use App\Support\Vencimientos;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Vencimiento de documentos: fecha al subirlos, faltantes, repartidores, permisos de negocio y aviso diario. */
class VencimientosTest extends TestCase
{
    use DatabaseTransactions;

    private const CASA = ['latitud' => -17.7895, 'longitud' => -63.1803];

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
    }

    // ---------- Subir documentos ----------

    public function test_la_licencia_pide_hasta_cuando_vale(): void
    {
        Sanctum::actingAs($this->crearUsuario());

        $this->subir('licencia_conducir')
            ->assertUnprocessable()
            ->assertJsonPath('errors.vence_en.0', 'Escribe hasta cuándo vale el documento.');
        $this->subir('licencia_conducir', ['vence_en' => $this->dia(-1)])
            ->assertUnprocessable()
            ->assertJsonPath('errors.vence_en.0', 'Ese documento ya venció: sube uno vigente.');
        // Vence hoy: "después de hoy", todavía no vale.
        $this->subir('licencia_conducir', ['vence_en' => $this->dia(0)])->assertJsonValidationErrors('vence_en');
        $this->subir('licencia_conducir', ['vence_en' => $this->dia(0, anios: 16)])->assertJsonValidationErrors('vence_en');
        $this->subir('licencia_conducir', ['vence_en' => '12/12/2030'])->assertJsonValidationErrors('vence_en');

        $this->subir('licencia_conducir', ['vence_en' => $this->dia(1)])
            ->assertCreated()
            ->assertJsonPath('vence_en', $this->dia(1))
            ->assertJsonPath('vencido', false);
        $this->subir('licencia_conducir', ['vence_en' => $this->dia(0, anios: 15)])->assertCreated();
    }

    public function test_los_documentos_sin_vencimiento_ignoran_la_fecha(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario());

        $this->subir('ci_anverso')->assertCreated()->assertJsonPath('vence_en', null);
        // Si la mandan igual (aunque sea pasada), se ignora.
        $this->subir('ci_reverso', ['vence_en' => $this->dia(-30)])->assertCreated()->assertJsonPath('vence_en', null);
        $this->assertNull(Documento::where('usuario_id', $usuario->id)->whereNotNull('vence_en')->first());
    }

    public function test_subir_otra_vez_borra_los_avisos_de_vencimiento(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario());
        $documento = $this->documento($usuario, 'licencia_conducir', 'pendiente', $this->dia(10));
        $documento->forceFill(['aviso_vencimiento_en' => now(), 'aviso_vencido_en' => now()])->save();

        $this->subir('licencia_conducir', ['vence_en' => $this->dia(400)])->assertCreated()->assertJsonPath('id', $documento->id);

        $documento->refresh();
        $this->assertSame($this->dia(400), $documento->vence_en->toDateString());
        $this->assertNull($documento->aviso_vencimiento_en);
        $this->assertNull($documento->aviso_vencido_en);
    }

    public function test_los_documentos_dicen_si_vencieron_o_vencen_pronto(): void
    {
        Sanctum::actingAs($usuario = $this->crearUsuario());
        $this->documento($usuario, 'ci_anverso', 'aprobado');
        $vigente = $this->documento($usuario, 'licencia_conducir', 'aprobado', $this->dia(400));
        $pronto = $this->documento($usuario, 'autorizacion_alcohol', 'aprobado', $this->dia(15), negocio: $this->crearNegocio($usuario));
        $vencido = $this->documento($usuario, 'licencia_conducir', 'aprobado', $this->dia(-3));
        // Un día más allá del plazo de aviso (15 días): todavía no es "pronto".
        $lejos = $this->documento($usuario, 'licencia_conducir', 'aprobado', $this->dia(16));

        $lista = collect($this->getJson('/api/documentos')->assertOk()->json())->keyBy('id');

        $this->assertSame(['vence_en' => null, 'vencido' => false, 'vence_pronto' => false],
            collect($lista->firstWhere('tipo', 'ci_anverso'))->only(['vence_en', 'vencido', 'vence_pronto'])->all());
        $this->assertSame([$this->dia(400), false, false], $this->banderas($lista[$vigente->id]));
        $this->assertSame([$this->dia(15), false, true], $this->banderas($lista[$pronto->id]));
        $this->assertSame([$this->dia(-3), true, false], $this->banderas($lista[$vencido->id]));
        $this->assertSame([$this->dia(16), false, false], $this->banderas($lista[$lejos->id]));
    }

    // ---------- Faltantes ----------

    public function test_faltantes_dice_que_documentos_piden_vencimiento(): void
    {
        $repartidor = $this->crearRepartidor(estado: 'pendiente', disponible: false);
        Sanctum::actingAs($repartidor);

        $faltantes = collect($this->getJson('/api/me/faltantes/repartidor')->assertOk()->json('faltantes'));
        $licencia = $faltantes->firstWhere('codigo', 'documento.licencia_conducir');
        $carnet = $faltantes->firstWhere('codigo', 'documento.ci_anverso');

        $this->assertTrue($licencia['pide_vencimiento']);
        $this->assertFalse($licencia['vencido']);
        $this->assertFalse($carnet['pide_vencimiento']);
    }

    public function test_un_documento_vencido_vuelve_a_faltar(): void
    {
        $repartidor = $this->crearRepartidor();
        $vehiculo = Repartidor::find($repartidor->id)->vehiculoAprobado();
        $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(-10));
        $this->documento($repartidor, 'ruat', 'aprobado', $this->dia(-10), vehiculo: $vehiculo->id);
        Sanctum::actingAs($repartidor);

        $faltantes = collect($this->getJson('/api/me/faltantes/repartidor')->assertOk()->json('faltantes'));
        $fecha = now(Vencimientos::ZONA)->subDays(10)->format('d/m/Y');
        $licencia = $faltantes->firstWhere('codigo', 'documento.licencia_conducir');

        $this->assertNotNull($licencia);
        $this->assertSame('documento', $licencia['tipo']);
        $this->assertSame('licencia_conducir', $licencia['documento']);
        $this->assertTrue($licencia['vencido']);
        $this->assertTrue($licencia['pide_vencimiento']);
        $this->assertNull($licencia['vehiculo_id']);
        $this->assertSame("Foto: Licencia de conducir (venció el $fecha)", $licencia['texto']);
        // El RUAT no pide vencimiento: aprobado, no falta.
        $this->assertNull($faltantes->firstWhere('codigo', "documento.ruat:vehiculo{$vehiculo->id}"));
    }

    public function test_no_falta_si_ya_subio_el_nuevo_o_si_todavia_vale(): void
    {
        $repartidor = $this->crearRepartidor();
        Sanctum::actingAs($repartidor);
        $viejo = $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(-10));

        $codigos = fn () => $this->getJson('/api/me/faltantes/repartidor')->json('faltantes.*.codigo');
        $this->assertContains('documento.licencia_conducir', $codigos());

        // Subió el nuevo y está en revisión: ya no se pide otra vez.
        $nuevo = $this->documento($repartidor, 'licencia_conducir', 'pendiente', $this->dia(700));
        $this->assertNotContains('documento.licencia_conducir', $codigos());

        // Aprobado el nuevo, el viejo vencido ya no importa.
        $nuevo->forceFill(['estado' => 'aprobado'])->save();
        $this->assertNotContains('documento.licencia_conducir', $codigos());
        $this->assertTrue($viejo->refresh()->vencido());
    }

    public function test_un_permiso_vencido_del_negocio_vuelve_a_faltar(): void
    {
        $licoreria = $this->licoreria();
        $this->vencer($licoreria, 'autorizacion_alcohol');
        Sanctum::actingAs($licoreria->usuario);

        $faltantes = collect($this->getJson('/api/me/faltantes/comerciante')->assertOk()->json('faltantes'));
        $item = $faltantes->firstWhere('codigo', "documento.autorizacion_alcohol:negocio{$licoreria->id}");

        $this->assertNotNull($item);
        $this->assertTrue($item['vencido']);
        $this->assertSame($licoreria->id, $item['negocio_id']);
        $this->assertStringContainsString('(venció el ', $item['texto']);
        // La licencia de funcionamiento sigue vigente.
        $this->assertNull($faltantes->firstWhere('codigo', "documento.licencia_funcionamiento:negocio{$licoreria->id}"));
    }

    // ---------- Repartidor ----------

    public function test_con_la_licencia_vencida_no_se_puede_conectar_ni_aceptar(): void
    {
        $repartidor = $this->crearRepartidor(disponible: false);
        $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(-5));
        $fecha = now(Vencimientos::ZONA)->subDays(5)->format('d/m/Y');
        Sanctum::actingAs($repartidor);

        $this->putJson('/api/repartidor/disponible', ['disponible' => true])
            ->assertUnprocessable()
            ->assertJsonPath('message', "Tu licencia de conducir venció el $fecha. Sube la nueva para seguir repartiendo.");
        $this->assertFalse((bool) Repartidor::find($repartidor->id)->disponible);

        // Ya en línea (se conectó antes de que venciera): tampoco puede aceptar.
        Repartidor::where('usuario_id', $repartidor->id)->update(['disponible' => true]);
        $pedido = $this->pedidoListo();
        $this->postJson("/api/pedidos/{$pedido->id}/aceptar")
            ->assertUnprocessable()
            ->assertJsonPath('message', "Tu licencia de conducir venció el $fecha. Sube la nueva para seguir repartiendo.");
        $this->assertNull($pedido->refresh()->repartidor_id);

        // Desconectarse siempre se puede.
        $this->putJson('/api/repartidor/disponible', ['disponible' => false])->assertOk()->assertJsonPath('disponible', false);
    }

    public function test_con_un_documento_nuevo_en_revision_sigue_sin_poder_conectarse(): void
    {
        $repartidor = $this->crearRepartidor(disponible: false);
        $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(-5));
        $nuevo = $this->documento($repartidor, 'licencia_conducir', 'pendiente', $this->dia(700));
        Sanctum::actingAs($repartidor);

        $this->putJson('/api/repartidor/disponible', ['disponible' => true])
            ->assertUnprocessable()
            ->assertJsonPath('message', fn ($m) => str_contains($m, 'venció el') && str_contains($m, 'aprobemos el documento nuevo'));

        // Aprobado el nuevo, vuelve a repartir.
        $nuevo->forceFill(['estado' => 'aprobado'])->save();
        $this->putJson('/api/repartidor/disponible', ['disponible' => true])->assertOk()->assertJsonPath('disponible', true);
    }

    public function test_con_la_licencia_vigente_reparte_normal(): void
    {
        $repartidor = $this->crearRepartidor(disponible: false);
        $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(1));
        // Hoy todavía vale (vencido es "antes de hoy").
        $this->documento($repartidor, 'ci_anverso', 'aprobado');
        Sanctum::actingAs($repartidor);

        $this->putJson('/api/repartidor/disponible', ['disponible' => true])->assertOk();
        $pedido = $this->pedidoListo();
        $this->postJson("/api/pedidos/{$pedido->id}/aceptar")->assertOk();
    }

    // ---------- Permisos del negocio ----------

    public function test_un_permiso_vencido_saca_el_alcohol_del_catalogo_y_de_los_pedidos(): void
    {
        $licoreria = $this->licoreria();
        $cerveza = $this->crearProducto($licoreria, ['categoria_id' => 1401, 'nombre' => 'Cerveza Paceña 620 ml']);
        $refresco = $this->crearProducto($licoreria, ['categoria_id' => 103, 'nombre' => 'Refresco de mocochinchi']);
        Sanctum::actingAs($this->crearUsuario());

        // Vigente: se ve y se compra.
        $this->getJson("/api/productos/{$cerveza->id}")->assertOk();
        $this->assertContains($cerveza->id, $this->getJson('/api/productos?negocio='.$licoreria->id)->json('data.*.id'));

        $this->vencer($licoreria, 'licencia_funcionamiento');

        // Vencido: igual que sin permiso. La cerveza desaparece; el refresco sigue.
        $this->getJson("/api/productos/{$cerveza->id}")->assertNotFound();
        $ids = $this->getJson('/api/productos?negocio='.$licoreria->id)->assertOk()->json('data.*.id');
        $this->assertNotContains($cerveza->id, $ids);
        $this->assertContains($refresco->id, $ids);
        $tienda = $this->getJson("/api/tiendas/{$licoreria->id}")->assertOk()->json('productos.*.id');
        $this->assertNotContains($cerveza->id, $tienda);
        $this->assertContains($refresco->id, $tienda);

        $this->pedir($licoreria, [[$cerveza, 1]], ['confirma_mayor_edad' => true, 'acepta_declaracion' => true])
            ->assertUnprocessable()
            ->assertJsonValidationErrors('items.0.producto_id');
        $this->pedir($licoreria, [[$refresco, 1]])->assertCreated();
    }

    public function test_un_permiso_vencido_no_afecta_a_otros_negocios_ni_a_otros_permisos(): void
    {
        $licoreria = $this->licoreria();
        $otra = $this->licoreria();
        $cervezaOtra = $this->crearProducto($otra, ['categoria_id' => 1401]);
        $this->vencer($licoreria, 'autorizacion_alcohol');
        Sanctum::actingAs($this->crearUsuario());

        $this->getJson("/api/productos/{$cervezaOtra->id}")->assertOk();
        $this->assertSame([$licoreria->id], $this->negociosConPermisoVencido()['alcohol']);

        // Si suben uno nuevo aprobado, vuelve a vender.
        $this->documento($licoreria->usuario, 'autorizacion_alcohol', 'aprobado', $this->dia(300), negocio: $licoreria);
        $this->assertArrayNotHasKey('alcohol', $this->negociosConPermisoVencido());
    }

    public function test_un_permiso_vencido_cuenta_como_permiso_que_falta_al_publicar(): void
    {
        $licoreria = $this->licoreria();
        $this->vencer($licoreria, 'licencia_funcionamiento');

        $this->assertSame(['licencia_funcionamiento'], PermisosNegocio::sinAprobar($licoreria, 'alcohol')->pluck('codigo')->all());

        Sanctum::actingAs($licoreria->usuario);
        $this->post("/api/negocios/{$licoreria->id}/productos",
            ['nombre' => 'Cerveza Huari', 'categoria_id' => 1401, 'precio' => '15', 'stock' => '24'], ['Accept' => 'application/json'])
            ->assertJsonValidationErrors(['categoria_id' => 'Licencia de funcionamiento']);
    }

    // ---------- Aviso automático ----------

    public function test_el_comando_avisa_una_sola_vez(): void
    {
        $repartidor = $this->crearRepartidor(disponible: false);
        $pronto = $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(10));
        $otro = $this->crearUsuario();
        $vencido = $this->documento($otro, 'licencia_conducir', 'aprobado', $this->dia(-2));
        $lejos = $this->documento($this->crearUsuario(), 'licencia_conducir', 'aprobado', $this->dia(200));
        $pendiente = $this->documento($this->crearUsuario(), 'licencia_conducir', 'pendiente', $this->dia(5));

        $this->artisan('documentos:vencimientos')->assertSuccessful();

        $fechaPronto = now(Vencimientos::ZONA)->addDays(10)->format('d/m/Y');
        $aviso = Notificacion::where('usuario_id', $repartidor->id)->where('tipo', 'documento_por_vencer')->sole();
        $this->assertSame("Tu licencia de conducir vence el $fechaPronto", $aviso->titulo);
        $this->assertStringContainsString('Sube la nueva antes de esa fecha', $aviso->cuerpo);
        $this->assertNotNull($pronto->refresh()->aviso_vencimiento_en);
        $this->assertNull($pronto->aviso_vencido_en);

        $fechaVencido = now(Vencimientos::ZONA)->subDays(2)->format('d/m/Y');
        $aviso = Notificacion::where('usuario_id', $otro->id)->where('tipo', 'documento_vencido')->sole();
        $this->assertSame("Tu licencia de conducir venció el $fechaVencido", $aviso->titulo);
        $this->assertNotNull($vencido->refresh()->aviso_vencido_en);

        $this->assertSame(0, Notificacion::where('usuario_id', $lejos->usuario_id)->count());
        $this->assertSame(0, Notificacion::where('usuario_id', $pendiente->usuario_id)->count());

        // Segunda corrida: nada nuevo.
        $total = Notificacion::count();
        $this->artisan('documentos:vencimientos')->assertSuccessful();
        $this->assertSame($total, Notificacion::count());
    }

    public function test_el_comando_avisa_a_las_licorerias_con_el_permiso_vencido(): void
    {
        $licoreria = $this->licoreria();
        $this->vencer($licoreria, 'autorizacion_alcohol');

        $this->artisan('documentos:vencimientos')->assertSuccessful();

        $aviso = Notificacion::where('usuario_id', $licoreria->usuario_id)->where('tipo', 'documento_vencido')->sole();
        $this->assertStringStartsWith('Tu autorización de expendio de bebidas alcohólicas venció el ', $aviso->titulo);
        $this->assertStringContainsString('seguir vendiendo', $aviso->cuerpo);
    }

    public function test_el_comando_desconecta_al_repartidor_con_la_licencia_vencida(): void
    {
        $repartidor = $this->crearRepartidor(disponible: true);
        $vigente = $this->crearRepartidor(placa: '8888-MDR', disponible: true);
        $this->documento($repartidor, 'licencia_conducir', 'aprobado', $this->dia(-1));
        $this->documento($vigente, 'licencia_conducir', 'aprobado', $this->dia(100));

        $this->artisan('documentos:vencimientos')->assertSuccessful();

        $this->assertFalse((bool) Repartidor::find($repartidor->id)->disponible);
        $this->assertTrue((bool) Repartidor::find($vigente->id)->disponible);
        $aviso = Notificacion::where('usuario_id', $repartidor->id)->where('tipo', 'documento_vencido')->sole();
        $this->assertStringContainsString('fuera de línea', $aviso->cuerpo);

        // Aunque ya estuviera avisado, si vuelve a estar en línea con el documento vencido se desconecta de nuevo.
        Repartidor::where('usuario_id', $repartidor->id)->update(['disponible' => true]);
        $this->artisan('documentos:vencimientos')->assertSuccessful();
        $this->assertFalse((bool) Repartidor::find($repartidor->id)->disponible);
        $this->assertSame(2, Notificacion::where('usuario_id', $repartidor->id)->where('tipo', 'documento_vencido')->count());
    }

    public function test_el_comando_esta_programado_todos_los_dias_a_las_12_utc(): void
    {
        Artisan::call('schedule:list');
        $lista = Artisan::output();

        $this->assertStringContainsString('documentos:vencimientos', $lista);
        $this->assertMatchesRegularExpression('/0\s+12\s+\*\s+\*\s+\*\s+php artisan documentos:vencimientos/', $lista);
    }

    // ---------- Ayudantes ----------

    /** "aaaa-mm-dd" de hoy (en Bolivia) más esos días y años. */
    private function dia(int $dias, int $anios = 0): string
    {
        return Vencimientos::hoy()->addYears($anios)->addDays($dias)->toDateString();
    }

    private function subir(string $tipo, array $extra = [])
    {
        return $this->post('/api/documentos', [
            'tipo' => $tipo,
            'archivo' => UploadedFile::fake()->image("$tipo.jpg"),
            ...$extra,
        ], ['Accept' => 'application/json']);
    }

    /** @return array{0: ?string, 1: bool, 2: bool} */
    private function banderas(array $documento): array
    {
        return [$documento['vence_en'], $documento['vencido'], $documento['vence_pronto']];
    }

    private function documento(Usuario $usuario, string $codigo, string $estado, ?string $venceEn = null, ?Negocio $negocio = null, ?int $vehiculo = null): Documento
    {
        $documento = Documento::create([
            'usuario_id' => $usuario->id,
            'tipo_documento_id' => TipoDocumento::where('codigo', $codigo)->value('id'),
            'negocio_id' => $negocio?->id,
            'vehiculo_id' => $vehiculo,
            'archivo_url' => "documentos/{$usuario->id}/$codigo.jpg",
            'vence_en' => $venceEn,
        ]);
        $documento->forceFill(['estado' => $estado])->save();

        return $documento->refresh();
    }

    /** Licorería aprobada, con sus dos permisos aprobados y vigentes. */
    private function licoreria(): Negocio
    {
        $negocio = $this->crearNegocio(datos: ['categoria_id' => 14, 'vende_alcohol' => true]);
        foreach (PermisosNegocio::documentos('alcohol') as $tipo) {
            $this->documento($negocio->usuario, $tipo->codigo, 'aprobado', $this->dia(300), $negocio);
        }

        return $negocio;
    }

    /** Deja vencido (hace una semana) el permiso aprobado de ese tipo. */
    private function vencer(Negocio $negocio, string $codigo): void
    {
        Documento::where('negocio_id', $negocio->id)
            ->where('tipo_documento_id', TipoDocumento::where('codigo', $codigo)->value('id'))
            ->update(['vence_en' => $this->dia(-7)]);
    }

    /** @return array<string, list<int>> */
    private function negociosConPermisoVencido(): array
    {
        return PermisosNegocio::negociosConPermisoVencido();
    }

    private function pedidoListo(): Pedido
    {
        $negocio = $this->crearNegocio();
        $pedido = $this->crearPedido($negocio, $this->crearProducto($negocio));
        $pedido->forceFill(['estado' => 'listo', 'categoria_vehiculo_requerida_id' => 1])->save();

        return $pedido->refresh();
    }

    private function pedir(Negocio $negocio, array $items, array $extra = [])
    {
        return $this->postJson('/api/pedidos', [
            'negocio_id' => $negocio->id,
            'direccion' => 'Calle Libertad 123',
            ...self::CASA,
            'metodo_pago' => 'efectivo',
            'items' => array_map(fn ($i) => ['producto_id' => $i[0]->id, 'cantidad' => $i[1]], $items),
            ...$extra,
        ]);
    }
}
