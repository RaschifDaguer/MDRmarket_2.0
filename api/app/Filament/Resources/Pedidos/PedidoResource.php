<?php

namespace App\Filament\Resources\Pedidos;

use App\Filament\Estados;
use App\Filament\Resources\Pedidos\Pages\ListPedidos;
use App\Filament\Resources\Pedidos\Pages\ViewPedido;
use App\Models\Pedido;
use App\Support\Bitacora;
use App\Support\FlujoPedido;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Textarea;
use Filament\Infolists\Components\ImageEntry;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Support\Facades\DB;
use UnitEnum;

/** Todos los pedidos: para seguirlos y, si hace falta, cancelarlos. */
class PedidoResource extends Resource
{
    /** Cómo se muestra el método de pago (tarjeta y transferencia solo en pedidos antiguos). */
    public const PAGOS = ['efectivo' => 'Efectivo', 'qr' => 'QR', 'transferencia' => 'Transferencia', 'tarjeta' => 'Tarjeta'];

    public const ROLES_CHAT = ['cliente' => 'Cliente', 'comerciante' => 'Tienda', 'repartidor' => 'Repartidor'];

    /** Estados del pago (ver App\Support\PagoQr). "Por devolver": pedido cancelado con el pago ya enviado. */
    public const ESTADOS_PAGO = [
        'pendiente' => 'Pendiente',
        'en_revision' => 'Comprobante en revisión',
        'pagado' => 'Pagado',
        'por_devolver' => 'Por devolver',
        'reembolsado' => 'Devuelto',
        'fallido' => 'No llegó',
    ];

    protected static ?string $model = Pedido::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedShoppingBag;

    protected static string|UnitEnum|null $navigationGroup = 'Operación';

    protected static ?int $navigationSort = 1;

    protected static ?string $modelLabel = 'pedido';

    protected static ?string $pluralModelLabel = 'pedidos';

    public static function canCreate(): bool
    {
        return false;
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn ($query) => $query->with(['negocio', 'comprador']))
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('id')->label('#')->sortable(),
                TextColumn::make('negocio.nombre')->label('Negocio')->searchable(),
                TextColumn::make('comprador.nombre')
                    ->label('Cliente')
                    ->formatStateUsing(fn (Pedido $record) => $record->comprador?->nombre_completo)
                    ->searchable(['nombre', 'apellido', 'email']),
                TextColumn::make('estado')
                    ->badge()
                    ->formatStateUsing(fn (string $state) => Estados::PEDIDO[$state] ?? $state)
                    ->color(fn (string $state) => Estados::color($state)),
                TextColumn::make('total')->money('BOB')->alignEnd(),
                TextColumn::make('metodo_pago')->label('Pago')->formatStateUsing(fn (string $state) => static::PAGOS[$state] ?? ucfirst($state)),
                TextColumn::make('estado_pago')
                    ->label('Estado del pago')
                    ->badge()
                    ->formatStateUsing(fn (string $state) => static::ESTADOS_PAGO[$state] ?? $state)
                    ->color(fn (string $state) => match ($state) {
                        'pagado', 'reembolsado' => 'success',
                        'en_revision' => 'info',
                        'por_devolver', 'fallido' => 'danger',
                        default => 'gray',
                    })
                    ->toggleable(),
                TextColumn::make('created_at')
                    ->label('Fecha')
                    ->dateTime('d/m/Y H:i')
                    ->timezone(Estados::ZONA)
                    ->sortable(),
            ])
            ->filters([
                // Para encontrar los pagos con QR con problemas (por devolver o que no llegaron).
                SelectFilter::make('estado_pago')->label('Estado del pago')->options(static::ESTADOS_PAGO),
                SelectFilter::make('metodo_pago')->label('Pago')->options(['efectivo' => 'Efectivo', 'qr' => 'QR']),
            ])
            ->recordActions([
                ViewAction::make()->label('Ver'),
                static::accionCancelar(),
            ]);
    }

    public static function accionCancelar(): Action
    {
        return Action::make('cancelar')
            ->label('Cancelar')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (Pedido $record) => FlujoPedido::siguientes($record, 'admin') !== [])
            ->modalHeading(fn (Pedido $record) => "Cancelar el pedido #{$record->id}")
            ->modalDescription('Se avisará al cliente, se devolverá el stock al negocio y, si usó saldo MDR, se le devuelve.')
            ->schema([Textarea::make('motivo')->label('Motivo')->required()->maxLength(255)])
            ->modalSubmitActionLabel('Cancelar pedido')
            ->action(function (Pedido $record, array $data) {
                DB::transaction(function () use ($record, $data) {
                    FlujoPedido::cambiar($record, 'cancelado', auth()->user(), 'admin', $data['motivo']);
                    Bitacora::anotar('pedido_cancelado', 'pedido', $record->id, 'Motivo: '.$data['motivo']);
                });
                Notification::make()->title('Pedido cancelado')->success()->send();
            });
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('Pedido')
                ->columns(2)
                ->schema([
                    TextEntry::make('estado')
                        ->badge()
                        ->formatStateUsing(fn (string $state) => Estados::PEDIDO[$state] ?? $state)
                        ->color(fn (string $state) => Estados::color($state)),
                    TextEntry::make('created_at')->label('Fecha')->dateTime('d/m/Y H:i')->timezone(Estados::ZONA),
                    TextEntry::make('negocio.nombre')->label('Negocio'),
                    TextEntry::make('comprador.nombre_completo')->label('Cliente'),
                    TextEntry::make('direccion_entrega')->label('Entregar en')->columnSpanFull(),
                    TextEntry::make('referencia_entrega')->label('Referencia')->placeholder('—'),
                    TextEntry::make('notas')->placeholder('—'),
                    TextEntry::make('metodo_pago')->label('Pago')->formatStateUsing(fn (string $state) => static::PAGOS[$state] ?? ucfirst($state)),
                    TextEntry::make('estado_pago')->label('Estado del pago')
                        ->formatStateUsing(fn (string $state) => static::ESTADOS_PAGO[$state] ?? $state),
                    TextEntry::make('motivo_cancelacion')->label('Motivo de cancelación')
                        ->visible(fn ($state) => filled($state))->columnSpanFull(),
                ]),
            // Pago con QR (ver App\Support\PagoQr): el comprobante que envió el cliente y qué hizo la tienda.
            Section::make('Pago con QR')
                ->visible(fn (?Pedido $record) => $record?->metodo_pago === 'qr')
                ->columns(2)
                ->schema([
                    TextEntry::make('negocio.qr_cobro_titular')->label('Se paga a')->placeholder('—'),
                    TextEntry::make('referencia_pago')->label('Número de operación')->placeholder('El cliente no lo escribió')->copyable(),
                    TextEntry::make('comprobante_subido_en')->label('Comprobante enviado')
                        ->dateTime('d/m/Y H:i')->timezone(Estados::ZONA)->placeholder('Todavía no'),
                    TextEntry::make('comprobantes_enviados')->label('Veces que lo envió'),
                    TextEntry::make('pago_revisado_en')->label('La tienda lo revisó')
                        ->dateTime('d/m/Y H:i')->timezone(Estados::ZONA)->placeholder('Todavía no'),
                    TextEntry::make('pago_motivo_rechazo')->label('Por qué lo rechazó la tienda')->placeholder('—'),
                    TextEntry::make('devuelto_en')->label('Devolución marcada')
                        ->dateTime('d/m/Y H:i')->timezone(Estados::ZONA)
                        ->visible(fn ($state) => filled($state)),
                    ImageEntry::make('comprobante')
                        ->label('Comprobante')
                        ->state(fn (Pedido $record) => $record->comprobante_url ? route('panel.pedido.comprobante', $record) : null)
                        ->url(fn (Pedido $record) => $record->comprobante_url ? route('panel.pedido.comprobante', $record) : null)
                        ->openUrlInNewTab()
                        ->imageHeight(320)
                        ->placeholder('Sin comprobante (o ya se borró: se guardan unos días después de terminar el pedido).')
                        ->columnSpanFull(),
                ]),
            Section::make('Montos')
                ->columns(2)
                ->schema([
                    TextEntry::make('subtotal')->money('BOB'),
                    TextEntry::make('costo_envio')->label('Envío')->money('BOB'),
                    TextEntry::make('tarifa_servicio')->label('Servicio')->money('BOB'),
                    // Descuentos que paga MDR Market (se restan de la comisión de la tienda).
                    TextEntry::make('descuento_cupon')->label('Cupón')->money('BOB')
                        ->prefix('− ')
                        ->helperText(fn (Pedido $record) => $record->cupon_codigo)
                        ->visible(fn (Pedido $record) => (float) $record->descuento_cupon > 0),
                    TextEntry::make('saldo_usado')->label('Saldo MDR')->money('BOB')
                        ->prefix('− ')
                        ->visible(fn (Pedido $record) => (float) $record->saldo_usado > 0),
                    TextEntry::make('total')->money('BOB')->weight('bold'),
                    TextEntry::make('comision_plataforma')->label('Comisión (al negocio)')->money('BOB'),
                    // link_tienda: el cliente entró por el link propio de la tienda (paga la comisión del link).
                    TextEntry::make('origen')->label('Llegó por')
                        ->formatStateUsing(fn (?string $state) => $state === 'link_tienda' ? 'El link de la tienda' : 'La app'),
                    TextEntry::make('distancia_km')->label('Distancia')->suffix(' km')->placeholder('—'),
                ]),
            Section::make('Productos')
                ->columnSpanFull()
                ->schema([
                    RepeatableEntry::make('items')
                        ->hiddenLabel()
                        ->columns(4)
                        ->schema([
                            TextEntry::make('producto_nombre')->label('Producto')->columnSpan(2),
                            TextEntry::make('cantidad'),
                            TextEntry::make('subtotal')->money('BOB'),
                        ]),
                ]),
            Section::make('Historial')
                ->columnSpanFull()
                ->collapsed()
                ->schema([
                    RepeatableEntry::make('historial')
                        ->hiddenLabel()
                        ->columns(3)
                        ->schema([
                            TextEntry::make('estado_nuevo')
                                ->label('Estado')
                                ->formatStateUsing(fn (string $state) => Estados::PEDIDO[$state] ?? $state),
                            TextEntry::make('rol')->label('Quién'),
                            TextEntry::make('created_at')->label('Cuándo')->dateTime('d/m/Y H:i')->timezone(Estados::ZONA),
                        ]),
                ]),
            // Chat entre el cliente, la tienda y el repartidor (cerrado: se abre solo si hace falta).
            Section::make('Chat del pedido')
                ->description('Ábrelo solo si hay un reporte o un problema con este pedido: son mensajes privados.')
                ->columnSpanFull()
                ->collapsed()
                ->visible(fn (?Pedido $record) => $record?->mensajes()->exists() ?? false)
                ->schema([
                    RepeatableEntry::make('mensajes')
                        ->hiddenLabel()
                        ->columns(4)
                        ->schema([
                            TextEntry::make('rol')
                                ->label('Quién')
                                ->formatStateUsing(fn (string $state) => static::ROLES_CHAT[$state] ?? $state),
                            TextEntry::make('texto')->label('Mensaje')->columnSpan(2),
                            TextEntry::make('created_at')->label('Cuándo')->dateTime('d/m/Y H:i')->timezone(Estados::ZONA),
                        ]),
                ]),
        ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListPedidos::route('/'),
            'view' => ViewPedido::route('/{record}'),
        ];
    }
}
