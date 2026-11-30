<?php

namespace App\Filament\Resources\TarifasEnvio\Pages;

use App\Filament\Resources\TarifasEnvio\TarifaEnvioResource;
use App\Support\Bitacora;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ManageRecords;
use Illuminate\Support\Facades\DB;

class ManageTarifasEnvio extends ManageRecords
{
    protected static string $resource = TarifaEnvioResource::class;

    protected function getHeaderActions(): array
    {
        return [
            CreateAction::make()->label('Nueva tarifa')->using(function (array $data, string $model) {
                return DB::transaction(function () use ($data, $model) {
                    $tarifa = $model::create($data);
                    Bitacora::anotar('tarifa_envio_creada', 'tarifa_envio', $tarifa->id, TarifaEnvioResource::resumen($tarifa));

                    return $tarifa;
                });
            }),
        ];
    }
}
