<?php

namespace App\Support;

use App\Models\Configuracion;

/**
 * Política de privacidad de MDR Market. Un solo texto para la app
 * (GET /api/privacidad) y la página web (/privacidad), como los Términos.
 *
 * Google Play pide una dirección web pública con este texto. Si cambia qué
 * datos se guardan o con quién se comparten, hay que actualizarlo aquí y
 * subir VERSION.
 */
class Privacidad
{
    public const VERSION = '2026-12-06';

    public const ACTUALIZADO = '6 de diciembre de 2026';

    public static function datos(): array
    {
        return [
            'version' => self::VERSION,
            'actualizado' => self::ACTUALIZADO,
            'resumen' => 'Usamos tus datos solo para que los pedidos lleguen, para verificar a comerciantes y repartidores '
                .'y para cuidar la seguridad de todos. No vendemos tus datos. Puedes eliminar tu cuenta cuando quieras.',
            'secciones' => self::secciones(),
        ];
    }

    /** @return list<array{titulo: string, parrafos: list<string>}> */
    public static function secciones(): array
    {
        // Nunca vacío: si no hay correo de contacto, el mismo que envía los correos.
        $contacto = (string) (config('app.correo_contacto') ?: config('mail.from.address'));
        $diasGps = (int) Configuracion::valor('dias_historial_gps', 30);
        $diasChat = (int) Configuracion::valor('dias_historial_chat', 90);
        $diasComprobantes = (int) Configuracion::valor('dias_guardar_comprobantes', 30);
        $diasLink = LinkTienda::diasCliente();
        $eliminar = url('/eliminar-cuenta');
        $terminos = url('/terminos');

        return [
            [
                'titulo' => '1. Quiénes somos',
                'parrafos' => [
                    'MDR Market es una aplicación que conecta a clientes con negocios y repartidores de Santa Cruz de la '
                    .'Sierra. La desarrolla un equipo de estudiantes de Ingeniería de Sistemas de la Universidad Privada '
                    .'Franz Tamayo (Unifranz).',
                    "Para cualquier consulta sobre tus datos, escríbenos a {$contacto}.",
                ],
            ],
            [
                'titulo' => '2. Qué datos guardamos',
                'parrafos' => [
                    'De tu cuenta: nombre, apellido, correo, teléfono (si lo das), número de carnet de identidad con su '
                    .'complemento y lugar de expedición, y tu contraseña cifrada (nadie puede leerla, ni nosotros).',
                    'De tus pedidos: los productos, los montos, la forma de pago (efectivo o QR), la dirección de entrega '
                    .'con su punto en el mapa, los mensajes del chat del pedido, tus calificaciones, los reportes que hagas '
                    .'y los avisos que te enviamos. Si pagas con QR, la foto del comprobante que envías y su número de '
                    .'operación (si lo escribes). '
                    .'No guardamos datos de tarjetas.',
                    'Si entras a MDR Market por el link o el afiche de una tienda, anotamos a qué tienda y cuándo, para '
                    ."cobrarle a esa tienda la comisión del link en tus pedidos. Ese dato se borra solo a los {$diasLink} "
                    .'días.',
                    'Saldo MDR y cupones: tu saldo, sus movimientos (qué ganaste, qué usaste y en qué pedido), el cupón '
                    .'que usaste en cada pedido, tu código para invitar y, si pusiste el código de alguien, quién te '
                    .'invitó.',
                    'Si eres comerciante: los datos de tu negocio (nombre, rubro, NIT si lo das, ubicación, horario, fotos '
                    .'y productos), las fotos de tu carnet (los dos lados), una selfie y los permisos de tu negocio '
                    .'(licencia de funcionamiento y, si corresponde, la autorización de expendio de bebidas o la '
                    .'resolución del SEDES). Si recibes pagos con QR, la imagen del QR de cobro de tu banco y el nombre '
                    .'a quien sale.',
                    'Si eres repartidor: tu vehículo (tipo, placa y RUAT si los necesita), fotos del vehículo, las fotos '
                    .'de tu carnet, una selfie, tu licencia de conducir y el SOAT si tu vehículo lo necesita.',
                    'Datos técnicos: la dirección IP de cada solicitud (para frenar ataques y abusos) y el nombre del '
                    .'dispositivo con el que abriste tu sesión. Si activas las notificaciones en un navegador, también '
                    .'la dirección que ese navegador nos da para enviárselas y el nombre del navegador (ej. "Chrome en '
                    .'Android"); se borran al desactivarlas, al cerrar sesión o al eliminar tu cuenta.',
                ],
            ],
            [
                'titulo' => '3. Tu ubicación',
                'parrafos' => [
                    'Como cliente, usamos el punto que marcas en el mapa (o el GPS, si lo permites) para saber si tu '
                    .'dirección está dentro de la zona de entrega y calcular el costo del envío.',
                    'Como repartidor, al ponerte "En línea" la app usa tu ubicación para mostrarte los pedidos cercanos. '
                    .'Mientras llevas un pedido, envía tu ubicación cada pocos segundos para que '
                    .'el cliente y el negocio vean el recorrido. Sigue enviándola con la pantalla apagada, y en ese caso '
                    .'el teléfono muestra el aviso "Llevando un pedido". Cuando terminas la entrega, deja de enviarla.',
                    "El recorrido del GPS se borra solo después de {$diasGps} días.",
                    'Puedes quitar el permiso de ubicación en cualquier momento desde los ajustes de tu teléfono. Sin '
                    .'él, igual puedes marcar tu dirección a mano en el mapa.',
                ],
            ],
            [
                'titulo' => '4. Para qué los usamos',
                'parrafos' => [
                    'Para procesar tus pedidos, calcular el envío y mostrar el seguimiento en el mapa.',
                    'Para verificar la identidad de comerciantes y repartidores antes de aprobarlos: el equipo compara la '
                    .'selfie con la foto del carnet y revisa que los permisos estén vigentes.',
                    'Para cumplir la ley: las bebidas alcohólicas y el tabaco solo se venden a mayores de 18 años, y el '
                    .'repartidor pide el carnet al entregarlos.',
                    'Para la seguridad de todos: limitar los intentos de inicio de sesión, evitar pedidos falsos y revisar '
                    .'los reportes.',
                    'Para enviarte avisos sobre tus pedidos y tu cuenta (dentro de la app y, si las activas, como '
                    .'notificaciones en tu celular o computadora), y el código para recuperar tu contraseña.',
                ],
            ],
            [
                'titulo' => '5. Quién ve tus datos',
                'parrafos' => [
                    'El negocio y el repartidor de cada pedido ven tu nombre, tu teléfono y la dirección de entrega, solo '
                    .'para ese pedido.',
                    'El cliente ve el nombre del repartidor, su vehículo y su placa, y su ubicación solo mientras lleva el '
                    .'pedido.',
                    'Invitaciones: si usas el código de alguien, esa persona ve solo tu nombre (sin apellido) cuando ganan el '
                    .'bono, y tú ves solo el suyo.',
                    'El chat de cada pedido lo ven solo el cliente, la tienda y el repartidor que lo lleva (en el chat '
                    .'aparece tu nombre y la inicial de tu apellido). El equipo de MDR Market lo revisa solo si hay un '
                    .'reporte o un problema con ese pedido.',
                    'Pago con QR: el comprobante que envías lo ven solo la tienda de ese pedido y, si hay un reclamo, los '
                    .'administradores. El QR de cobro de una tienda se muestra solo a quien tiene que pagarle un pedido. '
                    .'MDR Market no recibe el dinero ni ve tu cuenta de banco: el pago lo haces en la app de tu banco.',
                    'Las fotos de carnets, selfies, licencias y permisos son privadas: solo las ven los administradores '
                    .'de MDR Market dentro del panel, que pide contraseña y un código del celular.',
                    'Servicios que usamos para que la app funcione: Cloudflare (lleva las conexiones al servidor), los '
                    .'mapas de Google Maps u OpenStreetMap, el cálculo de rutas y direcciones de OpenStreetMap (OSRM y '
                    .'Nominatim, que reciben solo coordenadas, no tu nombre) y el servicio de correo que envía el código '
                    .'para recuperar la contraseña.',
                    'Si activas las notificaciones, cada aviso viaja cifrado por el servicio de notificaciones de tu '
                    .'navegador (Google, Apple, Mozilla o Microsoft, según cuál uses): ese servicio lo entrega, pero no '
                    .'puede leerlo.',
                    'No vendemos ni alquilamos tus datos a nadie. Solo los entregaríamos a una autoridad si una ley o una '
                    .'orden judicial nos obliga.',
                ],
            ],
            [
                'titulo' => '6. Dónde se guardan y cuánto tiempo',
                'parrafos' => [
                    'Los datos y las fotos se guardan en el servidor del proyecto en la Universidad Privada Franz Tamayo, '
                    .'en Bolivia. Las copias de seguridad de la base se guardan 14 días.',
                    'Los guardamos mientras tengas tu cuenta. Si la eliminas, borramos o hacemos anónimos tus datos '
                    .'personales y las fotos de tus documentos.',
                    'Los pedidos ya hechos se conservan sin tus datos personales, porque son el historial de ventas de los '
                    .'negocios.',
                    "Las fotos de los comprobantes de pago con QR se borran solas {$diasComprobantes} días después de "
                    .'que el pedido termina (si hay un pago por devolver, cuando se resuelve), y también al eliminar tu '
                    .'cuenta.',
                    "Los mensajes del chat de los pedidos se borran solos después de {$diasChat} días, y también al "
                    .'eliminar tu cuenta.',
                ],
            ],
            [
                'titulo' => '7. Tus derechos',
                'parrafos' => [
                    "Puedes ver tus datos en la app y pedirnos que los corrijamos escribiendo a {$contacto}.",
                    "Puedes eliminar tu cuenta en {$eliminar}.",
                    'Si crees que usamos mal tus datos, puedes escribirnos. También tienes la Acción de Protección de '
                    .'Privacidad de la Constitución Política del Estado (artículo 130).',
                ],
            ],
            [
                'titulo' => '8. Cómo los cuidamos',
                'parrafos' => [
                    'Las contraseñas se guardan cifradas, todas las conexiones van por https y el panel de administración '
                    .'pide verificación en dos pasos.',
                    'Las fotos de documentos no tienen una dirección pública: solo se abren dentro del panel.',
                    'Ningún sistema es perfecto. Si pasara algo que afecte tus datos, te avisaremos por la app o por correo.',
                ],
            ],
            [
                'titulo' => '9. Menores de edad',
                'parrafos' => [
                    'Si eres menor de 18 años, usa la aplicación con permiso de tus padres o tutores. Los menores no pueden '
                    ."comprar bebidas alcohólicas ni tabaco (ver los Términos y condiciones en {$terminos}).",
                ],
            ],
            [
                'titulo' => '10. Cambios y ley aplicable',
                'parrafos' => [
                    'Si cambiamos esta política, lo avisaremos en la aplicación y aquí cambiará la fecha de arriba.',
                    'Se rige por las leyes del Estado Plurinacional de Bolivia, en especial la Constitución Política del '
                    .'Estado (artículos 21 y 130) y la Ley N° 164 General de Telecomunicaciones y Tecnologías de '
                    .'Información y Comunicación, con su reglamento (Decreto Supremo N° 1793).',
                ],
            ],
        ];
    }
}
