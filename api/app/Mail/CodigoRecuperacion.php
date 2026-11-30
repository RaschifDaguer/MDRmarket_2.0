<?php

namespace App\Mail;

use Illuminate\Mail\Mailable;
use Illuminate\Mail\Mailables\Content;
use Illuminate\Mail\Mailables\Envelope;

/** Correo con el código de 6 dígitos para cambiar la contraseña (se envía al momento, sin cola). */
class CodigoRecuperacion extends Mailable
{
    public function __construct(
        public string $nombre,
        public string $codigo,
        public int $minutos,
    ) {}

    public function envelope(): Envelope
    {
        return new Envelope(subject: 'Tu código para cambiar la contraseña · MDR Market');
    }

    public function content(): Content
    {
        // Con versión en texto además del HTML: los correos solo en HTML caen
        // más seguido en spam.
        return new Content(view: 'correos.recuperar', text: 'correos.recuperar_texto');
    }
}
