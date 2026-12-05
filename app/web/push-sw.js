'use strict';

// Notificaciones push de MDR Market (ver lib/core/push/ en la app y
// App\Support\PushWeb en la API).
//
// Está en /app/push-sw.js y se registra con alcance /app/push/: no controla
// la app (no guarda nada en caché ni intercepta pedidos), solo muestra los
// avisos. Así no choca con el service worker de Flutter, que usa /app/.

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  let aviso = {};
  try {
    aviso = event.data ? event.data.json() : {};
  } catch (_) {
    aviso = { titulo: event.data ? event.data.text() : '' };
  }

  const app = new URL('../', self.registration.scope).href; // /app/
  const urgente = aviso.tipo === 'pedido_nuevo';
  const opciones = {
    body: aviso.cuerpo || '',
    icon: app + 'icons/Icon-192.png',
    badge: app + 'icons/Icon-192.png',
    lang: 'es',
    // El mismo pedido reemplaza su aviso anterior en vez de juntar varios.
    tag: aviso.tag || undefined,
    renotify: Boolean(aviso.tag),
    // Un pedido nuevo se queda en pantalla hasta que la tienda lo vea.
    requireInteraction: urgente,
    vibrate: urgente ? [300, 150, 300, 150, 300] : [200],
    timestamp: aviso.fecha ? Date.parse(aviso.fecha) : Date.now(),
    data: { ruta: aviso.ruta || '/notificaciones', id: aviso.id || null },
  };

  event.waitUntil(self.registration.showNotification(aviso.titulo || 'MDR Market', opciones));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const ruta = (event.notification.data && event.notification.data.ruta) || '/notificaciones';
  const app = new URL('../', self.registration.scope).href;

  event.waitUntil((async () => {
    // Si la app ya está abierta, se trae al frente y se le dice qué pantalla abrir.
    const ventanas = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const ventana of ventanas) {
      if (ventana.url.startsWith(app)) {
        try {
          await ventana.focus();
        } catch (_) {
          // Algunos navegadores no dejan traerla al frente; igual se le avisa.
        }
        ventana.postMessage({ tipo: 'mdr-abrir', ruta });
        return;
      }
    }
    // Si no, se abre la app en esa pantalla (ver rutaPendiente en la app).
    await self.clients.openWindow(app + '?ir=' + encodeURIComponent(ruta));
  })());
});
