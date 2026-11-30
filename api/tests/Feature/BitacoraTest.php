<?php

namespace Tests\Feature;

use App\Filament\Resources\Bitacora\Pages\ListBitacora;
use App\Filament\Resources\Configuraciones\Pages\ManageConfiguraciones;
use App\Filament\Resources\Documentos\Pages\ListDocumentos;
use App\Filament\Resources\Negocios\Pages\ListNegocios;
use App\Filament\Resources\TarifasEnvio\Pages\ManageTarifasEnvio;
use App\Filament\Resources\Usuarios\Pages\ListUsuarios;
use App\Models\BitacoraAdmin;
use App\Models\Configuracion;
use App\Models\Documento;
use App\Models\TarifaEnvio;
use App\Support\Bitacora;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Database\QueryException;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Livewire\Livewire;
use Tests\TestCase;

/** Bitácora del administrador y vencimiento de documentos en el panel. */
class BitacoraTest extends TestCase
{
    use DatabaseTransactions;

    protected function setUp(): void
    {
        parent::setUp();
        Filament::setCurrentPanel('admin');
    }

    public function test_aprobar_un_negocio_deja_una_linea_con_el_admin(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        $negocio = $this->crearNegocio(estado: 'pendiente');

        Livewire::test(ListNegocios::class)
            ->callAction(TestAction::make('aprobar')->table($negocio))
            ->assertNotified();

        $linea = BitacoraAdmin::where('entidad', 'negocio')->where('entidad_id', $negocio->id)->sole();
        $this->assertSame('negocio_aprobado', $linea->accion);
        $this->assertSame($admin->id, $linea->admin_id);
        $this->assertNotNull($linea->created_at);
    }

    public function test_dar_y_quitar_admin_desde_la_consola_queda_en_la_bitacora(): void
    {
        $usuario = $this->crearUsuario();

        $this->artisan('mdr:admin', ['email' => $usuario->email])->assertSuccessful();
        $this->artisan('mdr:admin', ['email' => $usuario->email, '--quitar' => true])->assertSuccessful();

        $lineas = BitacoraAdmin::where('entidad', 'usuario')->where('entidad_id', $usuario->id)->orderBy('id')->get();
        $this->assertSame(['admin_otorgado', 'admin_quitado'], $lineas->pluck('accion')->all());
        // Sin sesión en la consola: queda como "Tarea automática".
        $this->assertNull($lineas->first()->admin_id);
        $this->assertStringContainsString('mdr:admin', $lineas->first()->detalle);
    }

    public function test_rechazar_un_documento_anota_el_motivo(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        $documento = $this->crearDocumento($this->crearUsuario()->id);

        Livewire::test(ListDocumentos::class)
            ->callAction(TestAction::make('rechazar')->table($documento), data: ['motivo' => 'La foto está borrosa'])
            ->assertNotified();

        $linea = BitacoraAdmin::where('accion', 'documento_rechazado')->where('entidad_id', $documento->id)->sole();
        $this->assertSame($admin->id, $linea->admin_id);
        $this->assertStringContainsString('La foto está borrosa', $linea->detalle);
    }

    public function test_dar_y_quitar_el_permiso_de_admin_se_anota(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        $otro = $this->crearUsuario();

        Livewire::test(ListUsuarios::class)->callAction(TestAction::make('admin')->table($otro))->assertNotified();
        $this->assertTrue($otro->refresh()->es_admin);
        $linea = BitacoraAdmin::where('entidad', 'usuario')->where('entidad_id', $otro->id)->sole();
        $this->assertSame('admin_otorgado', $linea->accion);
        $this->assertSame($admin->id, $linea->admin_id);

        Livewire::test(ListUsuarios::class)->callAction(TestAction::make('admin')->table($otro))->assertNotified();
        $this->assertSame(1, BitacoraAdmin::where('accion', 'admin_quitado')->where('entidad_id', $otro->id)->count());
    }

    public function test_desactivar_una_cuenta_se_anota(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $otro = $this->crearUsuario();

        Livewire::test(ListUsuarios::class)->callAction(TestAction::make('activar')->table($otro))->assertNotified();

        $this->assertSame(1, BitacoraAdmin::where('accion', 'cuenta_desactivada')->where('entidad_id', $otro->id)->count());
    }

    public function test_un_cambio_de_configuracion_anota_el_valor_viejo_y_el_nuevo(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        DB::table('configuracion')->where('clave', 'comision_plataforma_pct')->update(['valor' => '8']);
        $comision = Configuracion::find('comision_plataforma_pct');

        Livewire::test(ManageConfiguraciones::class)
            ->callAction(TestAction::make('edit')->table($comision), data: ['valor' => '12'])
            ->assertHasNoFormErrors();

        $linea = BitacoraAdmin::where('accion', 'configuracion_cambiada')->sole();
        $this->assertSame($admin->id, $linea->admin_id);
        $this->assertStringContainsString('comision_plataforma_pct', $linea->detalle);
        $this->assertStringContainsString('8', $linea->detalle);
        $this->assertStringContainsString('12', $linea->detalle);

        // Guardar el mismo valor no ensucia la bitácora.
        Livewire::test(ManageConfiguraciones::class)
            ->callAction(TestAction::make('edit')->table($comision->refresh()), data: ['valor' => '12.0']);
        $this->assertSame(1, BitacoraAdmin::where('accion', 'configuracion_cambiada')->count());
    }

    public function test_las_tarifas_de_envio_se_anotan(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $tarifa = TarifaEnvio::create(['categoria_vehiculo_id' => 1, 'km_hasta' => 77, 'precio' => 8, 'activo' => true]);

        Livewire::test(ManageTarifasEnvio::class)
            ->callAction(TestAction::make('edit')->table($tarifa), data: ['categoria_vehiculo_id' => 1, 'km_hasta' => 77, 'precio' => 10, 'activo' => true])
            ->assertHasNoFormErrors();

        $linea = BitacoraAdmin::where('accion', 'tarifa_envio_editada')->where('entidad_id', $tarifa->id)->sole();
        $this->assertStringContainsString('8 Bs', $linea->detalle);
        $this->assertStringContainsString('10 Bs', $linea->detalle);

        Livewire::test(ManageTarifasEnvio::class)
            ->callAction(TestAction::make('delete')->table($tarifa));
        $this->assertSame(1, BitacoraAdmin::where('accion', 'tarifa_envio_eliminada')->where('entidad_id', $tarifa->id)->count());
    }

    public function test_la_bitacora_no_se_puede_cambiar_ni_borrar(): void
    {
        $linea = Bitacora::anotar('negocio_aprobado', 'negocio', 1, 'prueba');

        try {
            DB::table('bitacora_admin')->where('id', $linea->id)->update(['detalle' => 'otra cosa']);
            $this->fail('Dejó modificar una línea de la bitácora.');
        } catch (QueryException) {
            $this->assertTrue(true);
        }

        $this->expectException(QueryException::class);
        DB::table('bitacora_admin')->where('id', $linea->id)->delete();
    }

    public function test_el_modelo_tampoco_puede_cambiar_ni_borrar(): void
    {
        $linea = Bitacora::anotar('negocio_aprobado', 'negocio', 1, 'prueba');

        $this->expectException(QueryException::class);
        $linea->update(['detalle' => 'otra cosa']);
    }

    public function test_la_pagina_de_bitacora_carga_y_es_solo_lectura(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        Bitacora::anotar('negocio_aprobado', 'negocio', 7, '«Pizzería»');
        BitacoraAdmin::create(['admin_id' => null, 'accion' => 'configuracion_cambiada', 'entidad' => 'configuracion', 'detalle' => 'tarifa_servicio: de 2 a 3']);

        $this->get('/admin/bitacora')->assertOk()->assertSee('Bitácora');
        $this->get('/admin/bitacora/create')->assertNotFound();

        Livewire::test(ListBitacora::class)
            ->assertSee('Aprobó un negocio')
            ->assertSee('Negocio #7')
            ->assertSee('Tarea automática')
            ->assertTableActionDoesNotExist('edit')
            ->assertTableActionDoesNotExist('delete')
            ->assertActionDoesNotExist('create');

        // Un usuario común no entra.
        $this->actingAs($this->crearUsuario())->get('/admin/bitacora')->assertForbidden();
    }

    public function test_la_bitacora_se_filtra_por_accion_y_por_admin(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        $a = Bitacora::anotar('negocio_aprobado', 'negocio', 1);
        $b = Bitacora::anotar('negocio_rechazado', 'negocio', 2);

        Livewire::test(ListBitacora::class)
            ->filterTable('accion', 'negocio_rechazado')
            ->assertCanSeeTableRecords([$b])
            ->assertCanNotSeeTableRecords([$a]);

        Livewire::test(ListBitacora::class)
            ->filterTable('admin_id', $admin->id)
            ->assertCanSeeTableRecords([$a, $b]);
    }

    public function test_el_historial_aparece_en_la_ficha_del_negocio(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $negocio = $this->crearNegocio(estado: 'pendiente');
        Bitacora::anotar('negocio_rechazado', 'negocio', $negocio->id, 'Falta la foto de la fachada');

        $this->get("/admin/negocios/{$negocio->id}")->assertOk()
            ->assertSee('Historial')
            ->assertSee('Rechazó un negocio')
            ->assertSee('Falta la foto de la fachada');
    }

    public function test_aprobar_una_licencia_pide_la_fecha_y_la_guarda(): void
    {
        $admin = $this->crearUsuario(admin: true);
        $this->actingAs($admin);
        $licencia = $this->crearDocumento($this->crearUsuario()->id, tipo: 4);
        $futuro = now('America/La_Paz')->addYear()->toDateString();

        // Sin fecha, no se aprueba.
        Livewire::test(ListDocumentos::class)
            ->callAction(TestAction::make('aprobar')->table($licencia), data: ['vence_en' => null])
            ->assertHasFormErrors(['vence_en' => 'required']);
        // Una fecha pasada tampoco.
        Livewire::test(ListDocumentos::class)
            ->callAction(TestAction::make('aprobar')->table($licencia), data: ['vence_en' => '2020-01-01'])
            ->assertHasFormErrors(['vence_en']);
        $this->assertSame('pendiente', $licencia->refresh()->estado);

        Livewire::test(ListDocumentos::class)
            ->callAction(TestAction::make('aprobar')->table($licencia), data: ['vence_en' => $futuro])
            ->assertHasNoFormErrors()
            ->assertNotified();

        $licencia->refresh();
        $this->assertSame('aprobado', $licencia->estado);
        $this->assertSame($futuro, substr((string) $licencia->vence_en, 0, 10));
        $linea = BitacoraAdmin::where('accion', 'documento_aprobado')->where('entidad_id', $licencia->id)->sole();
        $this->assertSame($admin->id, $linea->admin_id);
        $this->assertStringContainsString(date('d/m/Y', strtotime($futuro)), $linea->detalle);
    }

    public function test_un_documento_sin_vencimiento_se_aprueba_sin_pedir_fecha(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $nit = $this->crearDocumento($this->crearUsuario()->id, tipo: 1);

        Livewire::test(ListDocumentos::class)
            ->callAction(TestAction::make('aprobar')->table($nit))
            ->assertHasNoFormErrors()
            ->assertNotified();

        $this->assertSame('aprobado', $nit->refresh()->estado);
        $this->assertNull($nit->vence_en);
    }

    public function test_los_documentos_vencidos_y_por_vencer_se_marcan_y_se_filtran(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $hoy = now('America/La_Paz');
        $vencido = $this->crearDocumento($this->crearUsuario()->id, tipo: 4, vence: $hoy->copy()->subDays(3)->toDateString());
        $pronto = $this->crearDocumento($this->crearUsuario()->id, tipo: 4, vence: $hoy->copy()->addDays(5)->toDateString());
        $lejos = $this->crearDocumento($this->crearUsuario()->id, tipo: 4, vence: $hoy->copy()->addYear()->toDateString());

        Livewire::test(ListDocumentos::class)
            ->set('activeTab', 'todos')
            ->assertCanSeeTableRecords([$vencido, $pronto, $lejos])
            ->assertSee('Vencido')
            ->assertSee('Vence pronto')
            ->assertSee($hoy->copy()->subDays(3)->format('d/m/Y'));

        Livewire::test(ListDocumentos::class)
            ->set('activeTab', 'todos')
            ->filterTable('vencimiento', 'vencido')
            ->assertCanSeeTableRecords([$vencido])
            ->assertCanNotSeeTableRecords([$pronto, $lejos]);

        Livewire::test(ListDocumentos::class)
            ->set('activeTab', 'todos')
            ->filterTable('vencimiento', 'por_vencer')
            ->assertCanSeeTableRecords([$pronto])
            ->assertCanNotSeeTableRecords([$vencido, $lejos]);

        $this->get("/admin/documentos/{$vencido->id}")->assertOk()->assertSee('Vencido');
    }

    public function test_la_edad_y_el_aviso_de_menor_se_ven_en_las_fichas(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $menor = $this->crearNegocio(
            dueno: $this->crearUsuario(['fecha_nacimiento' => now()->subYears(16)->toDateString()]),
            estado: 'pendiente');
        // crearUsuario() pone una fecha por defecto: aquí se quita a propósito.
        $sinFecha = $this->crearNegocio(dueno: $this->crearUsuario(['fecha_nacimiento' => null]), estado: 'pendiente');
        $adulto = $this->crearNegocio(
            dueno: $this->crearUsuario(['fecha_nacimiento' => now()->subYears(30)->subDay()->toDateString()]),
            estado: 'pendiente');

        $this->get("/admin/negocios/{$menor->id}")->assertOk()->assertSee('Menor de 18 años')->assertSee('(16 años)');
        $this->get("/admin/negocios/{$sinFecha->id}")->assertOk()->assertSee('Sin fecha de nacimiento');
        $this->get("/admin/negocios/{$adulto->id}")->assertOk()->assertSee('(30 años)')->assertDontSee('Menor de 18 años');

        // Aprobar sigue siendo posible aunque sea menor.
        Livewire::test(ListNegocios::class)
            ->callAction(TestAction::make('aprobar')->table($menor))
            ->assertNotified();
        $this->assertSame('aprobado', $menor->refresh()->estado_verificacion);
    }

    public function test_la_ficha_del_repartidor_muestra_la_edad(): void
    {
        $this->actingAs($this->crearUsuario(admin: true));
        $usuario = $this->crearRepartidor(estado: 'pendiente');
        // crearUsuario() pone una fecha por defecto: aquí se quita a propósito.
        $usuario->forceFill(['fecha_nacimiento' => null])->save();

        $this->get("/admin/repartidores/{$usuario->id}")->assertOk()
            ->assertSee('Sin fecha de nacimiento')
            ->assertSee('Historial');
    }

    private function crearDocumento(int $usuarioId, int $tipo = 1, ?string $vence = null): Documento
    {
        $documento = Documento::create([
            'usuario_id' => $usuarioId,
            'tipo_documento_id' => $tipo,
            'archivo_url' => "documentos/{$usuarioId}/{$tipo}.png",
        ]);
        if ($vence !== null) {
            $documento->forceFill(['vence_en' => $vence])->save();
        }

        return $documento->refresh();
    }
}
