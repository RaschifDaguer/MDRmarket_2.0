<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Aparato donde el usuario activó las notificaciones push. Por ahora solo
 * navegadores (Web Push: la app web, Chrome en Android y el iPhone con la app
 * en la pantalla de inicio); ahí `token` es la dirección (endpoint) que dio el
 * navegador y las dos claves sirven para cifrar cada aviso (ver PushWeb).
 */
class Dispositivo extends Model
{
    protected $table = 'dispositivo';

    protected $fillable = ['usuario_id', 'token', 'plataforma', 'clave_p256dh', 'clave_auth', 'navegador', 'ultimo_uso_en'];

    // Las claves no se muestran nunca en una respuesta de la API.
    protected $hidden = ['token', 'clave_p256dh', 'clave_auth'];

    protected function casts(): array
    {
        return [
            'ultimo_uso_en' => 'datetime',
        ];
    }

    public function usuario(): BelongsTo
    {
        return $this->belongsTo(Usuario::class);
    }
}
