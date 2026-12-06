<?php

namespace App\Filament\Resources\Usuarios;

use App\Filament\Edad;
use App\Filament\Estados;
use App\Filament\Resources\Usuarios\Pages\ListUsuarios;
use App\Models\Notificacion;
use App\Models\Usuario;
use App\Support\Bitacora;
use App\Support\Saldo;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Forms\Components\TextInput;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Support\Facades\DB;
use UnitEnum;

/** Cuentas de la app: activar/desactivar, dar o quitar permiso de administrador y regalar saldo MDR. */
class UsuarioResource extends Resource
{
    protected static ?string $model = Usuario::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedUsers;

    protected static string|UnitEnum|null $navigationGroup = 'Operación';

    protected static ?int $navigationSort = 2;

    protected static ?string $modelLabel = 'usuario';

    protected static ?string $pluralModelLabel = 'usuarios';

    public static function canCreate(): bool
    {
        return false;
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn ($query) => $query->withCount(['negocios', 'pedidos']))
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('nombre')
                    ->label('Nombre')
                    ->formatStateUsing(fn (Usuario $record) => $record->nombre_completo)
                    ->description(fn (Usuario $record) => $record->email)
                    ->searchable(['nombre', 'apellido', 'email', 'ci_numero']),
                TextColumn::make('ci_numero')->label('Carnet')->placeholder('—')->toggleable(),
                TextColumn::make('telefono')->label('Teléfono')->placeholder('—')->toggleable(),
                TextColumn::make('fecha_nacimiento')
                    ->label('Nacimiento')
                    ->state(fn (Usuario $record) => Edad::texto($record))
                    ->description(fn (Usuario $record) => Edad::aviso($record))
                    ->color(fn (Usuario $record) => Edad::aviso($record) ? 'danger' : null)
                    ->sortable()
                    ->toggleable(),
                TextColumn::make('negocios_count')->label('Negocios')->alignCenter(),
                TextColumn::make('pedidos_count')->label('Pedidos')->alignCenter(),
                TextColumn::make('saldo')->label('Saldo MDR')->money('BOB')->alignEnd()->sortable()->toggleable(),
                IconColumn::make('es_admin')->label('Admin')->boolean()->alignCenter(),
                IconColumn::make('activo')->label('Activa')->boolean()->alignCenter(),
                TextColumn::make('created_at')
                    ->label('Registro')
                    ->date('d/m/Y')
                    ->timezone(Estados::ZONA)
                    ->sortable(),
            ])
            ->filters([
                TernaryFilter::make('es_admin')->label('Administradores'),
                TernaryFilter::make('activo')->label('Cuenta activa'),
            ])
            ->recordActions([
                ActionGroup::make([
                    static::accionActivar(),
                    static::accionAdmin(),
                    static::accionRegalarSaldo(),
                ]),
            ]);
    }

    private static function accionActivar(): Action
    {
        return Action::make('activar')
            ->label(fn (Usuario $record) => $record->activo ? 'Desactivar cuenta' : 'Activar cuenta')
            ->icon(fn (Usuario $record) => $record->activo ? Heroicon::OutlinedNoSymbol : Heroicon::OutlinedCheckCircle)
            ->color(fn (Usuario $record) => $record->activo ? 'danger' : 'success')
            // Nadie se desactiva a sí mismo (se quedaría fuera del panel).
            ->hidden(fn (Usuario $record) => $record->is(auth()->user()))
            ->requiresConfirmation()
            ->modalDescription(fn (Usuario $record) => $record->activo
                ? 'No podrá iniciar sesión y se cerrarán sus sesiones abiertas.'
                : 'Podrá volver a iniciar sesión.')
            ->action(function (Usuario $record) {
                DB::transaction(function () use ($record) {
                    $record->forceFill(['activo' => ! $record->activo])->save();
                    if (! $record->activo) {
                        $record->tokens()->delete();
                    }
                    Bitacora::anotar($record->activo ? 'cuenta_activada' : 'cuenta_desactivada', 'usuario', $record->id,
                        "{$record->nombre_completo} ({$record->email})");
                });
                Notification::make()->title($record->activo ? 'Cuenta activada' : 'Cuenta desactivada')->success()->send();
            });
    }

    private static function accionAdmin(): Action
    {
        return Action::make('admin')
            ->label(fn (Usuario $record) => $record->es_admin ? 'Quitar administrador' : 'Hacer administrador')
            ->icon(Heroicon::OutlinedShieldCheck)
            ->color('warning')
            ->hidden(fn (Usuario $record) => $record->is(auth()->user()))
            ->requiresConfirmation()
            ->modalDescription(fn (Usuario $record) => $record->es_admin
                ? 'Ya no podrá entrar a este panel.'
                : 'Podrá entrar a este panel, aprobar negocios y documentos y cambiar la configuración.')
            ->action(function (Usuario $record) {
                DB::transaction(function () use ($record) {
                    $record->forceFill(['es_admin' => ! $record->es_admin])->save();
                    Bitacora::anotar($record->es_admin ? 'admin_otorgado' : 'admin_quitado', 'usuario', $record->id,
                        "{$record->nombre_completo} ({$record->email})");
                });
                Notification::make()->title('Permiso actualizado')->success()->send();
            });
    }

    /** Regalo de saldo MDR (lo paga MDR Market): queda en sus movimientos y en la bitácora. */
    private static function accionRegalarSaldo(): Action
    {
        return Action::make('regalarSaldo')
            ->label('Regalar saldo')
            ->icon(Heroicon::OutlinedGift)
            ->color('success')
            ->hidden(fn (Usuario $record) => ! $record->activo)
            ->modalHeading(fn (Usuario $record) => "Regalar saldo MDR a {$record->nombre_completo}")
            ->modalDescription('Lo paga MDR Market. El cliente lo usa para pagar productos y recibe un aviso.')
            ->schema([
                TextInput::make('monto')->label('Monto (Bs)')->numeric()->minValue(0.5)->maxValue(500)->required(),
                TextInput::make('motivo')
                    ->label('Motivo (lo ve el cliente)')
                    ->placeholder('Disculpas por el retraso de tu pedido #120')
                    ->required()
                    ->maxLength(150),
            ])
            ->action(function (Usuario $record, array $data) {
                $monto = round((float) $data['monto'], 2);
                DB::transaction(function () use ($record, $data, $monto) {
                    Saldo::mover($record->id, $monto, 'regalo', $data['motivo'], ['creado_por' => auth()->id()]);
                    Bitacora::anotar('saldo_regalado', 'usuario', $record->id,
                        "Bs {$monto} a {$record->nombre_completo} ({$record->email}). Motivo: {$data['motivo']}");
                    Notificacion::avisar($record->id, 'saldo_ganado', 'MDR Market te regaló Bs '.number_format($monto, 2).' de saldo',
                        $data['motivo']);
                });
                Notification::make()->title('Saldo regalado')->success()->send();
            });
    }

    public static function getPages(): array
    {
        return [
            'index' => ListUsuarios::route('/'),
        ];
    }
}
