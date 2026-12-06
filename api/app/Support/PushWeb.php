<?php

namespace App\Support;

use App\Models\Dispositivo;
use App\Models\Notificacion;
use App\Models\Pedido;
use GuzzleHttp\Client;
use GuzzleHttp\Psr7\HttpFactory;
use Illuminate\Support\Facades\Log;
use Minishlink\WebPush\MessageSentReport;
use Minishlink\WebPush\Subscription;
use Minishlink\WebPush\WebPush;

/**
 * Notificaciones push en el navegador (Web Push, estándar de la web): la app
 * web, el celular con Chrome y el iPhone con la app en la pantalla de inicio
 * (iOS 16.4 o más nuevo). No hace falta cuenta de Google ni de Apple: el
 * servidor firma cada aviso con sus propias claves (VAPID) y lo manda cifrado
 * al servicio de notificaciones de cada navegador, que lo entrega aunque la
 * app esté cerrada.
 *
 * Las claves se crean con `php artisan push:claves` y van en el .env
 * (VAPID_PUBLIC_KEY y VAPID_PRIVATE_KEY). Sin ellas todo funciona igual, pero
 * sin notificaciones push (solo los avisos dentro de la app).
 */
class PushWeb
{
    /** Aparatos guardados por persona como mucho (celular, compu, tablet…). */
    public const MAXIMO_POR_USUARIO = 5;

    /**
     * Servicios de notificaciones de los navegadores. El servidor solo manda a
     * estos: si aceptara cualquier dirección, alguien podría usarlo para hacer
     * pedidos a otras máquinas (incluso a las de adentro del servidor).
     */
    private const SERVICIOS = [
        'fcm.googleapis.com',               // Chrome, Edge en Android, Opera, Samsung Internet
        'updates.push.services.mozilla.com', // Firefox
        'web.push.apple.com',               // Safari y el iPhone
        '.push.apple.com',
        '.notify.windows.com',              // Edge en Windows
    ];

    /** Cliente de prueba (ver PushWebTest): reemplaza al real. */
    private static ?WebPush $cliente = null;

    public static function activo(): bool
    {
        return filled(config('services.webpush.clave_publica')) && filled(config('services.webpush.clave_privada'));
    }

    public static function clavePublica(): ?string
    {
        return config('services.webpush.clave_publica');
    }

    /** ¿La dirección es de un servicio de notificaciones conocido (y con https)? */
    public static function endpointPermitido(string $endpoint): bool
    {
        $partes = parse_url($endpoint);
        if (($partes['scheme'] ?? null) !== 'https' || isset($partes['port']) || isset($partes['user'])) {
            return false;
        }
        $host = mb_strtolower($partes['host'] ?? '');

        foreach (self::SERVICIOS as $servicio) {
            $coincide = str_starts_with($servicio, '.') ? str_ends_with($host, $servicio) : $host === $servicio;
            if ($coincide) {
                return true;
            }
        }

        return false;
    }

    /**
     * Manda la notificación a todos los navegadores donde la persona activó
     * los avisos (ver enviarA). Devuelve a cuántos llegó.
     */
    public static function enviar(Notificacion $notificacion): int
    {
        $urgente = $notificacion->tipo === 'pedido_nuevo';
        $opciones = [
            // Un pedido nuevo se rechaza solo si la tienda no responde a tiempo:
            // si el celular está apagado más que eso, ya no tiene sentido avisar.
            'TTL' => $urgente ? 120 : 3600,
            'urgency' => $urgente || str_starts_with($notificacion->tipo, 'pedido_') ? 'high' : 'normal',
        ];
        if ($notificacion->pedido_id) {
            // Si hay varios avisos del mismo pedido sin entregar, solo llega el último.
            $opciones['topic'] = 'pedido'.$notificacion->pedido_id;
        }

        return self::enviarA((int) $notificacion->usuario_id, self::mensaje($notificacion), $opciones);
    }

    /**
     * Manda un aviso ya armado (titulo, cuerpo, ruta, tag…, ver mensaje()) a
     * todos los navegadores donde el usuario activó las notificaciones. Los
     * que el servicio dice que ya no existen se borran. $opciones: TTL,
     * urgency y topic de Web Push. Devuelve a cuántos llegó.
     */
    public static function enviarA(int $usuarioId, array $mensaje, array $opciones = []): int
    {
        if (! self::activo()) {
            return 0;
        }

        $dispositivos = Dispositivo::where('usuario_id', $usuarioId)
            ->where('plataforma', 'web')
            ->whereNotNull('clave_p256dh')
            ->whereNotNull('clave_auth')
            ->get()
            ->filter(fn (Dispositivo $d) => self::endpointPermitido($d->token))
            ->keyBy('token');
        if ($dispositivos->isEmpty()) {
            return 0;
        }

        $cliente = self::cliente();
        $mensaje = json_encode($mensaje, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);

        foreach ($dispositivos as $dispositivo) {
            $cliente->queueNotification(Subscription::create([
                'endpoint' => $dispositivo->token,
                'publicKey' => $dispositivo->clave_p256dh,
                'authToken' => $dispositivo->clave_auth,
                'contentEncoding' => 'aes128gcm',
            ]), $mensaje, $opciones);
        }

        $entregados = 0;
        /** @var MessageSentReport $reporte */
        foreach ($cliente->flush() as $reporte) {
            $dispositivo = $dispositivos->get($reporte->getEndpoint());
            if ($reporte->isSuccess()) {
                $entregados++;
                $dispositivo?->forceFill(['ultimo_uso_en' => now()])->saveQuietly();
            } elseif ($reporte->isSubscriptionExpired()) {
                // La persona desactivó los avisos o desinstaló la app en ese navegador.
                $dispositivo?->delete();
            } else {
                Log::warning('No se pudo mandar una notificación push.', [
                    'servicio' => parse_url($reporte->getEndpoint(), PHP_URL_HOST),
                    'motivo' => $reporte->getReason(),
                ]);
            }
        }

        return $entregados;
    }

    /** Lo que recibe el navegador (ver web/push-sw.js en la app). */
    public static function mensaje(Notificacion $notificacion): array
    {
        return [
            'id' => $notificacion->id,
            'tipo' => $notificacion->tipo,
            'titulo' => $notificacion->titulo,
            'cuerpo' => $notificacion->cuerpo,
            'ruta' => self::ruta($notificacion),
            'tag' => $notificacion->pedido_id ? 'pedido-'.$notificacion->pedido_id : 'aviso-'.$notificacion->id,
            'fecha' => $notificacion->created_at?->toIso8601String(),
        ];
    }

    /**
     * Pantalla de la app que se abre al tocar la notificación (también en la
     * lista de avisos). $pedido: el del aviso, si ya se buscó.
     */
    public static function ruta(Notificacion $notificacion, ?Pedido $pedido = null): string
    {
        // Ganó saldo MDR (vuelto, invitación o regalo): abre su saldo, no el pedido.
        if ($notificacion->tipo === 'saldo_ganado') {
            return '/saldo';
        }
        $pedido ??= $notificacion->pedido_id
            ? Pedido::with('negocio:id,usuario_id')->find($notificacion->pedido_id, ['id', 'comprador_id', 'negocio_id', 'repartidor_id'])
            : null;

        return match (true) {
            $pedido === null => '/notificaciones',
            (int) $pedido->comprador_id === (int) $notificacion->usuario_id => '/pedido/'.$pedido->id,
            (int) $pedido->negocio?->usuario_id === (int) $notificacion->usuario_id => '/negocio/pedido/'.$pedido->id,
            (int) $pedido->repartidor_id === (int) $notificacion->usuario_id => '/repartidor/pedido',
            default => '/notificaciones',
        };
    }

    /** Para las pruebas: usar este cliente en vez del real (null vuelve al real). */
    public static function usarCliente(?WebPush $cliente): void
    {
        self::$cliente = $cliente;
    }

    private static function cliente(): WebPush
    {
        if (self::$cliente) {
            return self::$cliente;
        }

        $http = new Client([
            'connect_timeout' => 5,
            'timeout' => 10,
            // Nunca seguir una redirección: solo se habla con el servicio de la lista.
            'allow_redirects' => false,
        ]);
        $fabrica = new HttpFactory;

        $cliente = new WebPush([
            'VAPID' => [
                'subject' => config('services.webpush.contacto'),
                'publicKey' => config('services.webpush.clave_publica'),
                'privateKey' => config('services.webpush.clave_privada'),
            ],
        ], [], $http, $fabrica, $fabrica);
        // La misma firma sirve para varios avisos seguidos (ahorra cálculos).
        $cliente->setReuseVAPIDHeaders(true);

        return $cliente;
    }
}
