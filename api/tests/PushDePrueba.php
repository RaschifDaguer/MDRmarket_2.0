<?php

namespace Tests;

use App\Support\PushWeb;
use GuzzleHttp\Client;
use GuzzleHttp\Handler\MockHandler;
use GuzzleHttp\HandlerStack;
use GuzzleHttp\Middleware;
use GuzzleHttp\Psr7\HttpFactory;
use Minishlink\WebPush\VAPID;
use Minishlink\WebPush\WebPush;

/**
 * Notificaciones push de mentira para las pruebas: claves del servidor, un
 * servicio de notificaciones falso (MockHandler) que anota lo que recibe y
 * navegadores falsos con claves de verdad, para descifrar lo que se les mandó.
 */
trait PushDePrueba
{
    /** Pedidos que recibió el servicio de mentira. */
    protected array $enviados = [];

    protected MockHandler $servicio;

    protected function prepararPushDePrueba(): void
    {
        $claves = VAPID::createVapidKeys();
        config([
            'services.webpush.clave_publica' => $claves['publicKey'],
            'services.webpush.clave_privada' => $claves['privateKey'],
            'services.webpush.contacto' => 'https://mdrmarket.sistemasunifranz.site',
        ]);

        $this->servicio = new MockHandler;
        $pila = HandlerStack::create($this->servicio);
        $pila->push(Middleware::history($this->enviados));
        $fabrica = new HttpFactory;
        PushWeb::usarCliente(new WebPush(['VAPID' => [
            'subject' => 'https://mdrmarket.sistemasunifranz.site',
            'publicKey' => $claves['publicKey'],
            'privateKey' => $claves['privateKey'],
        ]], [], new Client(['handler' => $pila]), $fabrica, $fabrica));
    }

    protected function soltarPushDePrueba(): void
    {
        PushWeb::usarCliente(null);
    }

    /**
     * Un navegador de mentira: sus claves de verdad (P-256), como las que da
     * `pushManager.subscribe()`, más la privada para poder descifrar.
     */
    protected function datosNavegador(): array
    {
        $privada = openssl_pkey_new(['curve_name' => 'prime256v1', 'private_key_type' => OPENSSL_KEYTYPE_EC]);
        $ec = openssl_pkey_get_details($privada)['ec'];
        $publica = "\x04".str_pad($ec['x'], 32, "\0", STR_PAD_LEFT).str_pad($ec['y'], 32, "\0", STR_PAD_LEFT);
        $auth = random_bytes(16);

        return [
            'datos' => [
                'endpoint' => 'https://fcm.googleapis.com/fcm/send/'.bin2hex(random_bytes(8)),
                'claves' => ['p256dh' => $this->base64Url($publica), 'auth' => $this->base64Url($auth)],
            ],
            'privada' => $privada,
            'publica' => $publica,
            'auth' => $auth,
        ];
    }

    /** Descifra un mensaje aes128gcm (RFC 8291 y 8188) como lo hace el navegador. */
    protected function descifrar(string $cuerpo, array $navegador): string
    {
        $sal = substr($cuerpo, 0, 16);
        $largoClave = ord($cuerpo[20]);
        $publicaServidor = substr($cuerpo, 21, $largoClave);
        $cifrado = substr($cuerpo, 21 + $largoClave);

        // La clave pública del servidor (punto P-256 sin comprimir) en formato PEM.
        $der = hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200').$publicaServidor;
        $pem = "-----BEGIN PUBLIC KEY-----\n".chunk_split(base64_encode($der), 64, "\n")."-----END PUBLIC KEY-----\n";
        $secreto = openssl_pkey_derive(openssl_pkey_get_public($pem), $navegador['privada'], 32);

        $info = "WebPush: info\0".$navegador['publica'].$publicaServidor;
        $ikm = hash_hkdf('sha256', $secreto, 32, $info, $navegador['auth']);
        $clave = hash_hkdf('sha256', $ikm, 16, "Content-Encoding: aes128gcm\0", $sal);
        $nonce = hash_hkdf('sha256', $ikm, 12, "Content-Encoding: nonce\0", $sal);

        $texto = openssl_decrypt(substr($cifrado, 0, -16), 'aes-128-gcm', $clave, OPENSSL_RAW_DATA, $nonce, substr($cifrado, -16));
        $this->assertNotFalse($texto, 'El mensaje no se pudo descifrar con las claves del navegador.');

        // Al final va un 0x02 y relleno de ceros.
        return substr($texto, 0, strrpos($texto, "\x02"));
    }

    protected function base64Url(string $bytes): string
    {
        return rtrim(strtr(base64_encode($bytes), '+/', '-_'), '=');
    }
}
