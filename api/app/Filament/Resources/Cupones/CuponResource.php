<?php

namespace App\Filament\Resources\Cupones;

use App\Filament\Estados;
use App\Filament\Resources\Cupones\Pages\ManageCupones;
use App\Models\Cupon;
use App\Support\Bitacora;
use App\Support\Cupones;
use BackedEnum;
use Filament\Actions\DeleteAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\DateTimePicker;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Utilities\Get;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Columns\ToggleColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;
use UnitEnum;

/**
 * Cupones de descuento para los clientes. Los paga MDR Market, no la tienda
 * (se restan de la comisión de la tienda; ver App\Support\Cupones). Un cupón
 * ya usado no se borra: se desactiva.
 */
class CuponResource extends Resource
{
    protected static ?string $model = Cupon::class;

    protected static ?string $slug = 'cupones';

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedTicket;

    protected static string|UnitEnum|null $navigationGroup = 'Operación';

    protected static ?int $navigationSort = 5;

    protected static ?string $modelLabel = 'cupón';

    protected static ?string $pluralModelLabel = 'cupones';

    public static function form(Schema $schema): Schema
    {
        return $schema->columns(2)->components([
            TextInput::make('codigo')
                ->label('Código')
                ->helperText('Lo que escribe el cliente. Solo letras y números, sin espacios (ej. BIENVENIDO10).')
                ->required()
                ->minLength(3)
                ->maxLength(30)
                ->regex('/^[A-Za-z0-9]+$/')
                ->dehydrateStateUsing(fn (?string $state) => $state === null ? null : mb_strtoupper($state))
                ->unique(ignoreRecord: true),
            TextInput::make('descripcion')
                ->label('Descripción para el cliente')
                ->placeholder('10 % en tu primer pedido')
                ->maxLength(150),
            Select::make('tipo')
                ->options(['porcentaje' => 'Porcentaje (%)', 'monto' => 'Monto fijo (Bs)'])
                ->default('porcentaje')
                ->required()
                ->live(),
            TextInput::make('valor')
                ->label(fn (Get $get) => $get('tipo') === 'monto' ? 'Descuento (Bs)' : 'Descuento (%)')
                ->numeric()
                ->minValue(0.01)
                ->maxValue(fn (Get $get) => $get('tipo') === 'monto' ? 10000 : 100)
                ->required(),
            TextInput::make('tope')
                ->label('Descuento máximo (Bs)')
                ->helperText('Vacío = sin tope.')
                ->numeric()
                ->minValue(0.01)
                ->visible(fn (Get $get) => $get('tipo') !== 'monto'),
            TextInput::make('compra_minima')
                ->label('Compra mínima en productos (Bs)')
                ->numeric()
                ->minValue(0)
                ->default(0)
                ->required(),
            Select::make('negocio_id')
                ->label('Solo en la tienda')
                ->relationship('negocio', 'nombre')
                ->searchable()
                ->preload()
                ->placeholder('Todas las tiendas'),
            Toggle::make('solo_primer_pedido')->label('Solo para el primer pedido del cliente')->inline(false),
            TextInput::make('usos_maximos')
                ->label('Usos en total')
                ->helperText('Entre todos los clientes. Vacío = sin límite.')
                ->integer()
                ->minValue(1),
            TextInput::make('usos_por_usuario')
                ->label('Usos por cliente')
                ->integer()
                ->minValue(1)
                ->maxValue(1000)
                ->default(1)
                ->required(),
            DateTimePicker::make('inicia_en')->label('Vale desde')->timezone(Estados::ZONA)->seconds(false),
            DateTimePicker::make('vence_en')->label('Vence')->timezone(Estados::ZONA)->seconds(false)->after('inicia_en'),
            Toggle::make('activo')->default(true),
        ]);
    }

    /** "BIENVENIDO10: 10 % de descuento (hasta Bs 15.00), activo": lo que se anota en la bitácora. */
    public static function resumen(Cupon $cupon): string
    {
        $partes = [$cupon->codigo.': '.Cupones::texto($cupon)];
        if ($cupon->negocio_id !== null) {
            $partes[] = 'solo en '.($cupon->negocio?->nombre ?? 'la tienda '.$cupon->negocio_id);
        }
        if ($cupon->solo_primer_pedido) {
            $partes[] = 'primer pedido';
        }
        $partes[] = $cupon->usos_maximos ? "{$cupon->usos_maximos} usos" : 'usos sin límite';
        if ($cupon->vence_en) {
            $partes[] = 'vence '.$cupon->vence_en->setTimezone(Estados::ZONA)->format('d/m/Y H:i');
        }
        $partes[] = $cupon->activo ? 'activo' : 'inactivo';

        return implode(', ', $partes);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn ($query) => $query->with('negocio')->conUsos())
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('codigo')
                    ->label('Código')
                    ->weight('bold')
                    ->description(fn (Cupon $record) => $record->descripcion)
                    ->searchable()
                    ->copyable(),
                TextColumn::make('valor')
                    ->label('Descuento')
                    ->state(fn (Cupon $record) => Cupones::texto($record))
                    ->wrap(),
                TextColumn::make('negocio.nombre')->label('Tienda')->placeholder('Todas'),
                TextColumn::make('usos_count')
                    ->label('Usos')
                    ->alignCenter()
                    ->formatStateUsing(fn ($state, Cupon $record) => $record->usos_maximos ? "{$state} / {$record->usos_maximos}" : (string) $state),
                TextColumn::make('vence_en')
                    ->label('Vence')
                    ->dateTime('d/m/Y H:i')
                    ->timezone(Estados::ZONA)
                    ->placeholder('No vence')
                    ->color(fn (Cupon $record) => $record->vence_en?->isPast() ? 'danger' : null)
                    ->sortable(),
                ToggleColumn::make('activo')->updateStateUsing(function ($state, Cupon $record) {
                    DB::transaction(function () use ($state, $record) {
                        $antes = self::resumen($record);
                        $record->forceFill(['activo' => (bool) $state])->save();
                        Bitacora::anotar('cupon_editado', 'cupon', $record->id, "De: $antes. A: ".self::resumen($record));
                    });

                    return $state;
                }),
            ])
            ->filters([
                TernaryFilter::make('activo')->label('Activos'),
            ])
            ->recordActions([
                EditAction::make()->using(function (Model $record, array $data) {
                    DB::transaction(function () use ($record, $data) {
                        $antes = self::resumen($record);
                        $record->update($data);
                        $despues = self::resumen($record->refresh());
                        if ($antes !== $despues) {
                            Bitacora::anotar('cupon_editado', 'cupon', $record->id, "De: $antes. A: $despues");
                        }
                    });

                    return $record;
                }),
                // Uno ya usado queda en los pedidos: se desactiva en vez de borrarlo.
                DeleteAction::make()
                    ->hidden(fn (Cupon $record) => $record->pedidos()->exists())
                    ->using(fn (Model $record) => DB::transaction(function () use ($record) {
                        Bitacora::anotar('cupon_eliminado', 'cupon', $record->id, self::resumen($record));

                        return $record->delete();
                    })),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ManageCupones::route('/'),
        ];
    }
}
