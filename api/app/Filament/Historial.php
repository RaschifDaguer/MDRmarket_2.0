<?php

namespace App\Filament;

use App\Models\BitacoraAdmin;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Schemas\Components\Section;
use Illuminate\Database\Eloquent\Model;

/** Sección "Historial" de la ficha de un negocio o repartidor: sus líneas de la bitácora. */
class Historial
{
    public static function seccion(string $entidad): Section
    {
        return Section::make('Historial')
            ->description('Lo que hicieron los administradores con este registro.')
            ->columnSpanFull()
            ->collapsible()
            ->schema([
                RepeatableEntry::make('historial')
                    ->hiddenLabel()
                    ->placeholder('Todavía no hay movimientos.')
                    ->state(fn (Model $record) => BitacoraAdmin::with('admin')
                        ->de($entidad, $record->getKey())
                        ->latest('created_at')->latest('id')
                        ->get()
                        ->map(fn (BitacoraAdmin $linea) => [
                            'cuando' => $linea->created_at->timezone(Estados::ZONA)->format('d/m/Y H:i'),
                            'quien' => $linea->admin?->nombre_completo ?? 'Tarea automática',
                            'accion' => BitacoraAdmin::etiquetaAccion($linea->accion),
                            'detalle' => $linea->detalle,
                        ])->all())
                    ->columns(['default' => 1, 'md' => 4])
                    ->schema([
                        TextEntry::make('cuando')->label('Fecha'),
                        TextEntry::make('quien')->label('Administrador'),
                        TextEntry::make('accion')->label('Acción')->weight('bold'),
                        TextEntry::make('detalle')->label('Detalle')->placeholder('—'),
                    ]),
            ]);
    }
}
