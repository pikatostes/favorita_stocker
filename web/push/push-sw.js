/*
 * Service worker de Web Push para favorita_stocker.
 *
 * Flutter registra su propio service worker en la raíz para cachear la app;
 * este vive en `push/` (ámbito `/push/`) y se encarga solo de los avisos. Al
 * trabajar en un ámbito propio no interfiere con el de Flutter ni con las
 * actualizaciones de la PWA.
 *
 * El mensaje llega desde la Edge Function `send-push`:
 *   {
 *     "title": "...",
 *     "body": "...",
 *     "tag": "notice-12",
 *     "url": "?aviso=turnos&fecha=2026-12-20" // opcional, relativa a la app
 *   }
 *
 * La app se abre en la raíz del sitio calculada desde el ámbito del worker, así
 * que funciona igual si se despliega en `/` o en un subdirectorio.
 */

const APP_ROOT = new URL('../', self.registration.scope).href;
const ICON_URL = new URL('../icons/Icon-192.png', self.registration.scope).href;

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  let payload = {};
  try {
    payload = event.data ? event.data.json() : {};
  } catch (_) {
    payload = { body: event.data ? event.data.text() : '' };
  }

  const title = payload.title || 'favorita_stocker';
  const tag = payload.tag || undefined;
  const options = {
    body: payload.body || '',
    icon: payload.icon || ICON_URL,
    badge: payload.badge || ICON_URL,
    tag,
    renotify: Boolean(tag),
    data: { url: payload.url || APP_ROOT },
  };

  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  const data = event.notification.data || {};
  const target = new URL(data.url || APP_ROOT, APP_ROOT).href;

  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({
        type: 'window',
        includeUncontrolled: true,
      });

      // Si la app ya está abierta, reutiliza esa ventana en lugar de abrir otra.
      for (const client of windows) {
        if (client.url === target && 'focus' in client) return client.focus();
      }
      for (const client of windows) {
        if ('focus' in client && new URL(client.url).origin === self.location.origin) {
          await client.focus();
          // Lleva la ventana al destino del aviso (p. ej. `?aviso=turnos...`).
          // La app lee la URL al arrancar y abre la pantalla correspondiente.
          if (client.url === target) return client;
          if ('navigate' in client) {
            try {
              return await client.navigate(target);
            } catch (_) {
              // Si el navegador no deja navegar esa ventana, se abre el
              // destino en una pestaña nueva más abajo.
            }
          }
        }
      }
      if (self.clients.openWindow) return self.clients.openWindow(target);
      return undefined;
    })(),
  );
});
