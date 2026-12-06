<?php

namespace App\Filament\Resources\Cupones\Pages;

use App\Filament\Resources\Cupones\CuponResource;
use App\Support\Bitacora;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ManageRecords;
use Illuminate\Support\Facades\DB;

class ManageCupones extends ManageRecords
{
    protected static string $resource = CuponResource::class;

    public function getSubheading(): ?string
    {
        return 'Los descuentos los paga MDR Market, no la tienda: se restan de la comisión que la tienda debe. '
            .'Solo se aplican a los productos (el envío se cobra completo).';
    }

    protected function getHeaderActions(): array
    {
        return [
            CreateAction::make()->label('Nuevo cupón')->using(function (array $data, string $model) {
                return DB::transaction(function () use ($data, $model) {
                    $cupon = $model::create($data + ['creado_por' => auth()->id()]);
                    Bitacora::anotar('cupon_creado', 'cupon', $cupon->id, CuponResource::resumen($cupon));

                    return $cupon;
                });
            }),
        ];
    }
}
