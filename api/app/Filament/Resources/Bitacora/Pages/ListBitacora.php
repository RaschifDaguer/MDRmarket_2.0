<?php

namespace App\Filament\Resources\Bitacora\Pages;

use App\Filament\Resources\Bitacora\BitacoraAdminResource;
use Filament\Resources\Pages\ListRecords;

class ListBitacora extends ListRecords
{
    protected static string $resource = BitacoraAdminResource::class;

    // Solo se lee: no hay botón de crear.
    protected function getHeaderActions(): array
    {
        return [];
    }
}
