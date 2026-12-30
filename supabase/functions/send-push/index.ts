// Edge Function: send-push
//
// Envía por Web Push un aviso guardado en `public.notification`. La llama un
// webhook de base de datos (Dashboard → Database → Webhooks) en cada INSERT de
// `notification`, así que funciona aunque no haya ninguna pestaña abierta.
//
// Secretos necesarios (supabase secrets set ...):
//   VAPID_PUBLIC_KEY   clave pública VAPID en base64url
//   VAPID_PRIVATE_KEY  clave privada VAPID en base64url
//   VAPID_SUBJECT      contacto para el servicio push (mailto:... u https://)
//   PUSH_WEBHOOK_SECRET  obligatorio; el webhook lo envía en la cabecera
//                        `x-webhook-secret` (tipo "HTTP Request") o, si el
//                        webhook es de tipo "Supabase Edge Functions", la
//                        función acepta la clave secreta del proyecto en
//                        `Authorization: Bearer` / `apikey`.
//
// La función no se fía del contenido del webhook: solo usa el id del aviso y
// vuelve a leerlo de la base de datos con la clave secreta. `pushed_at` evita
// reenviar el mismo aviso si el webhook se reintenta.

import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2';
import * as webpush from 'jsr:@negrel/webpush';
const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type, x-webhook-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

type WebhookBody = {
  type?: string;
  table?: string;
  record?: { id?: number | string };
};

type StoredNotice = {
  id: number;
  user_id: number;
  establishment_id: number;
  title: string;
  body: string;
  tag: string;
  pushed_at: string | null;
  data?: Record<string, unknown> | null;
  notification_kind?: string | null;
  kind?: string | null;
};

/** Parámetro de la URL que la app interpreta al arrancar. */
function noticeUrl(notice: StoredNotice): string | null {
  const data = notice.data ?? {};
  const kind = notice.notification_kind ?? notice.kind ?? '';

  const text = (value: unknown): string | null =>
    typeof value === 'string' && value.length > 0 ? value : null;
  const number = (value: unknown): string | null => {
    if (typeof value === 'number') return String(value);
    if (typeof value === 'string' && /^\d+$/.test(value)) return value;
    return null;
  };

  if (kind.startsWith('shift_')) {
    const date = text(data['first_date']) ?? text(data['date']) ??
      text(data['last_date']);
    return date
      ? `?aviso=turnos&fecha=${encodeURIComponent(date)}`
      : '?aviso=turnos';
  }

  if (kind === 'list_confirmed' || kind === 'night_finalized') {
    const id = number(data['night_id']);
    return id ? `?aviso=lista&id=${id}` : '?aviso=lista';
  }

  if (kind.startsWith('task_')) {
    const id = number(data['task_id']);
    return id ? `?aviso=tareas&id=${id}` : '?aviso=tareas';
  }

  if (kind.startsWith('incident_')) {
    const id = number(data['incident_id']);
    return id ? `?aviso=incidencias&id=${id}` : '?aviso=incidencias';
  }

  if (kind === 'stock_low' || kind === 'stock_out') return '?aviso=stock';

  return null;
}

type StoredSubscription = {
  id: number;
  endpoint: string;
  p256dh: string;
  auth: string;
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

/** Clave secreta nueva (sb_secret_...) con fallback a la legacy. */
function secretKey(): string {
  const raw = Deno.env.get('SUPABASE_SECRET_KEYS');
  if (raw) {
    const keys = JSON.parse(raw) as Record<string, string>;
    const first = keys['default'] ?? Object.values(keys)[0];
    if (first) return first;
  }
  const legacy = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!legacy) throw new Error('Falta la clave secreta de Supabase');
  return legacy;
}

/**
 * Autoriza la llamada del webhook. Se aceptan las dos formas de configurar un
 * webhook de base de datos en Supabase:
 *
 * 1. Tipo *HTTP Request* con la cabecera propia
 *    `x-webhook-secret: <PUSH_WEBHOOK_SECRET>`.
 * 2. Tipo *Supabase Edge Functions* con «Add secret key», que envía
 *    `Authorization: Bearer <clave secreta del proyecto>` (o `apikey` con esa
 *    misma clave). Es el mecanismo que documenta Supabase.
 *
 * En ningún caso se confía en el cuerpo de la petición: el id del aviso se
 * vuelve a leer de la base de datos con la clave secreta.
 */
function isAuthorized(req: Request, webhookSecret: string): boolean {
  if (req.headers.get('x-webhook-secret') === webhookSecret) return true;

  const authorization = req.headers.get('authorization') ?? '';
  const [scheme, ...rest] = authorization.split(' ');
  const bearer = scheme.toLowerCase() === 'bearer' ? rest.join(' ').trim() : '';

  let serviceKey: string;
  try {
    serviceKey = secretKey();
  } catch {
    return false;
  }

  return (bearer !== '' && bearer === serviceKey) ||
    req.headers.get('apikey') === serviceKey;
}

/**
 * Pistas para depurar un 401 desde los logs del webhook (`net._http_response`).
 * Nunca incluye el valor de los secretos, solo si llegaron y su longitud.
 */
function pistasDeRechazo(req: Request): Record<string, string> {
  const recibida = req.headers.get('x-webhook-secret');
  return {
    'x-webhook-secret': recibida === null
      ? 'ausente'
      : `presente (${recibida.length} caracteres)`,
    authorization: req.headers.get('authorization') ? 'presente' : 'ausente',
    apikey: req.headers.get('apikey') ? 'presente' : 'ausente',
  };
}

/** Decodifica base64url (formato de las claves VAPID de `web-push`). */
function decodeBase64Url(value: string): Uint8Array {
  const normalized = value.replace(/\s+/g, '').replaceAll('-', '+').replaceAll(
    '_',
    '/',
  ).replace(/=+$/, '');
  const padded = normalized + '='.repeat((4 - (normalized.length % 4)) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function encodeBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replace(
    /=+$/,
    '',
  );
}

/**
 * Convierte las claves VAPID que genera `npx web-push generate-vapid-keys`
 * (base64url sin formato) al JWK que espera `@negrel/webpush`.
 *
 * La pública son 65 bytes: 0x04 || X (32) || Y (32). La privada es el escalar
 * `d` de 32 bytes.
 */
function vapidJwk(
  publicKey: string,
  privateKey: string,
): webpush.ExportedVapidKeys {
  const pub = decodeBase64Url(publicKey);
  const d = decodeBase64Url(privateKey);
  if (pub.length !== 65 || pub[0] !== 0x04) {
    throw new Error('La clave pública VAPID no es un punto P-256 válido.');
  }
  if (d.length !== 32) {
    throw new Error('La clave privada VAPID no tiene 32 bytes.');
  }
  const x = encodeBase64Url(pub.slice(1, 33));
  const y = encodeBase64Url(pub.slice(33, 65));
  const publicJwk: JsonWebKey = { kty: 'EC', crv: 'P-256', x, y };
  return {
    publicKey: publicJwk,
    privateKey: { ...publicJwk, d: encodeBase64Url(d) },
  };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return json({ error: 'Método no permitido.' }, 405);
  }

  const webhookSecret = Deno.env.get('PUSH_WEBHOOK_SECRET');
  if (!webhookSecret) {
    return json({ error: 'Falta configurar PUSH_WEBHOOK_SECRET.' }, 500);
  }
  if (!isAuthorized(req, webhookSecret)) {
    return json({ error: 'No autorizado.', recibido: pistasDeRechazo(req) }, 401);
  }

  let body: WebhookBody;
  try {
    body = (await req.json()) as WebhookBody;
  } catch {
    return json({ error: 'El cuerpo no es JSON válido.' }, 400);
  }

  const notificationId = Number(body?.record?.id);
  if (!Number.isFinite(notificationId) || notificationId <= 0) {
    return json({ error: 'Falta el id del aviso.' }, 400);
  }

  const url = Deno.env.get('SUPABASE_URL');
  const vapidPublicKey = Deno.env.get('VAPID_PUBLIC_KEY');
  const vapidPrivateKey = Deno.env.get('VAPID_PRIVATE_KEY');
  const vapidSubject = Deno.env.get('VAPID_SUBJECT') ??
    'mailto:admin@favorita.local';

  if (!url || !vapidPublicKey || !vapidPrivateKey) {
    return json(
      { error: 'Faltan SUPABASE_URL o las claves VAPID.' },
      500,
    );
  }

  const admin = createClient(url, secretKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // `select('*')` funciona antes y después de la migración 0028, cuando la
  // columna `kind` pasa a llamarse `notification_kind`.
  const { data: notice, error: noticeError } = await admin
    .from('notification')
    .select('*')
    .eq('id', notificationId)
    .maybeSingle<StoredNotice>();

  if (noticeError) {
    return json({ error: noticeError.message }, 500);
  }
  if (!notice) {
    return json({ error: 'Aviso no encontrado.' }, 404);
  }
  if (notice.pushed_at) {
    return json({ ok: true, skipped: 'already-pushed' });
  }

  const { data: subscriptions, error: subscriptionsError } = await admin
    .from('push_subscription')
    .select('id, endpoint, p256dh, auth')
    .eq('user_id', notice.user_id)
    .returns<StoredSubscription[]>();

  if (subscriptionsError) {
    return json({ error: subscriptionsError.message }, 500);
  }

  // Sin dispositivos suscritos no hay nada que enviar. Se marca igualmente para
  // que un reintento del webhook no repita la consulta.
  if (!subscriptions || subscriptions.length === 0) {
    await markPushed(admin, notificationId);
    return json({ ok: true, sent: 0 });
  }

  let appServer: webpush.ApplicationServer;
  try {
    const vapidKeys = await webpush.importVapidKeys(
      vapidJwk(vapidPublicKey, vapidPrivateKey),
      { extractable: false },
    );
    appServer = await webpush.ApplicationServer.new({
      contactInformation: vapidSubject,
      vapidKeys,
    });
  } catch (error) {
    console.error('send-push: claves VAPID no válidas', error);
    return json({ error: 'Las claves VAPID no son válidas.' }, 500);
  }

  const target = noticeUrl(notice);
  const place = await placeLabel(admin, notice);
  const payload = JSON.stringify({
    title: place ? `${place} · ${notice.title}` : notice.title,
    body: notice.body,
    tag: `notice-${notice.id}`,
    // El service worker resuelve esta URL relativa contra la raíz de la app.
    ...(target ? { url: target } : {}),
  });

  const gone: number[] = [];
  let sent = 0;

  for (const subscription of subscriptions) {
    try {
      await appServer
        .subscribe({
          endpoint: subscription.endpoint,
          keys: {
            p256dh: subscription.p256dh,
            auth: subscription.auth,
          },
        })
        .pushTextMessage(payload, {
          urgency: webpush.Urgency.High,
          ttl: 3600,
        });
      sent++;
    } catch (error) {
      if (error instanceof webpush.PushMessageError) {
        const status = error.response.status;
        console.warn(
          `send-push: ${status} ${subscription.endpoint}`,
        );
        // 404/410: el navegador ya no existe o revocó el permiso.
        if (error.isGone() || status === 404) gone.push(subscription.id);
      } else {
        console.error('send-push: error inesperado', error);
      }
    }
  }

  if (gone.length > 0) {
    await admin.from('push_subscription').delete().in('id', gone);
  }

  await markPushed(admin, notificationId);
  return json({ ok: true, sent, removed: gone.length });
});

async function markPushed(
  admin: SupabaseClient,
  notificationId: number,
): Promise<void> {
  await admin
    .from('notification')
    .update({ pushed_at: new Date().toISOString() })
    .eq('id', notificationId);
}

/** Nombre del local del aviso, solo si la persona trabaja en más de uno. */
async function placeLabel(
  admin: SupabaseClient,
  notice: StoredNotice,
): Promise<string | null> {
  const { data } = await admin
    .from('establishment_member')
    .select('establishment_id, establishment(name)')
    .eq('user_id', notice.user_id)
    .eq('active', true)
    .returns<
      { establishment_id: number; establishment: { name: string } | null }[]
    >();
  if (!data || data.length < 2) return null;
  return data.find((row) => row.establishment_id === notice.establishment_id)
    ?.establishment?.name ?? null;
}
