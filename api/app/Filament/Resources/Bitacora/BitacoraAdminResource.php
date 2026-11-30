<?php

namespace App\Filament\Resources\Bitacora;

use App\Filament\Estados;
use App\Filament\Resources\Bitacora\Pages\ListBitacora;
use App\Models\BitacoraAdmin;
use App\Models\Usuario;
use BackedEnum;
use Carbon\Carbon;
use Filament\Forms\Components\DatePicker;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\Filter;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use UnitEnum;

/**
 * Bitácora de lo que hacen los administradores (aprobar, rechazar, cambiar
 * configuración…). Es solo de lectura: no se crea, edita ni borra desde aquí
 * (y la base de datos tampoco deja cambiar las líneas ya guardadas).
 */
class BitacoraAdminResource extends Resource
{
    protected static ?string $model = BitacoraAdmin::class;

    protected static ?string $slug = 'bitacora';

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedClipboardDocumentList;

    protected static string|UnitEnum|null $navigationGroup = 'Seguridad';

    protected static ?int $navigationSort = 1;

    protected static ?string $navigationLabel = 'Bitácora';

    protected static ?string $modelLabel = 'registro';

    protected static ?string $pluralModelLabel = 'bitácora';

    public static function canCreate(): bool
    {
        return false;
    }

    public static function canEdit(Model $record): bool
    {
        return false;
    }

    public static function canDelete(Model $record): bool
    {
        return false;
    }

    public static function canDeleteAny(): bool
    {
        return false;
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn (Builder $query) => $query->with('admin'))
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('created_at')
                    ->label('Fecha')
                    ->dateTime('d/m/Y H:i')
                    ->timezone(Estados::ZONA)
                    ->sortable(),
                TextColumn::make('admin_id')
                    ->label('Administrador')
                    ->state(fn (BitacoraAdmin $record) => $record->admin?->nombre_completo ?? 'Tarea automática')
                    ->description(fn (BitacoraAdmin $record) => $record->admin?->email),
                TextColumn::make('accion')
                    ->label('Acción')
                    ->badge()
                    ->color('gray')
                    ->formatStateUsing(fn (string $state) => BitacoraAdmin::etiquetaAccion($state)),
                TextColumn::make('entidad')
                    ->label('Qué')
                    ->formatStateUsing(fn (string $state, BitacoraAdmin $record) => BitacoraAdmin::etiquetaEntidad($state)
                        .($record->entidad_id ? " #{$record->entidad_id}" : '')),
                TextColumn::make('detalle')
                    ->searchable()
                    ->wrap()
                    ->placeholder('—'),
            ])
            ->filters([
                SelectFilter::make('admin_id')
                    ->label('Administrador')
                    ->searchable()
                    ->options(fn () => Usuario::whereIn('id', BitacoraAdmin::query()->whereNotNull('admin_id')->select('admin_id'))
                        ->get()
                        ->mapWithKeys(fn (Usuario $u) => [$u->id => "{$u->nombre_completo} ({$u->email})"])
                        ->all()),
                SelectFilter::make('accion')
                    ->label('Acción')
                    ->options(BitacoraAdmin::ACCIONES),
                Filter::make('fechas')
                    ->label('Fechas')
                    ->schema([
                        DatePicker::make('desde')->label('Desde')->native(false)->displayFormat('d/m/Y'),
                        DatePicker::make('hasta')->label('Hasta')->native(false)->displayFormat('d/m/Y'),
                    ])
                    ->columns(2)
                    // Los días se cuentan en hora de Bolivia; en la base están en UTC.
                    ->query(fn (Builder $query, array $data) => $query
                        ->when($data['desde'] ?? null, fn (Builder $q, $desde) => $q->where('created_at', '>=',
                            Carbon::parse($desde, Estados::ZONA)->startOfDay()->utc()))
                        ->when($data['hasta'] ?? null, fn (Builder $q, $hasta) => $q->where('created_at', '<',
                            Carbon::parse($hasta, Estados::ZONA)->addDay()->startOfDay()->utc())))
                    ->indicateUsing(function (array $data): array {
                        $indicadores = [];
                        if ($data['desde'] ?? null) {
                            $indicadores[] = 'Desde '.Carbon::parse($data['desde'])->format('d/m/Y');
                        }
                        if ($data['hasta'] ?? null) {
                            $indicadores[] = 'Hasta '.Carbon::parse($data['hasta'])->format('d/m/Y');
                        }

                        return $indicadores;
                    }),
            ])
            ->emptyStateHeading('Todavía no hay movimientos');
    }

    public static function getPages(): array
    {
        return [
            'index' => ListBitacora::route('/'),
        ];
    }
}
