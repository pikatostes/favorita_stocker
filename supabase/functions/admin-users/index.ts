// Edge Function: admin-users
//
// Crear, editar y desactivar cuentas exige la clave secreta de Supabase, que
// nunca puede viajar al cliente. Esta función comprueba que quien llama es un
// administrador del establecimiento que tiene activo y solo entonces usa el
// cliente privilegiado, limitado siempre a las personas de ese equipo.
//
// Acciones:
//   create     { email, name, surname, password?, role?, floor?, job_position?,
//                active?, opener?, working_days? }
//   update     { id, email, name, surname, password?, role?, floor?, job_position?,
//                active?, opener?, working_days? }
//   setActive  { id, active }

import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

type Payload = {
  action?: 'create' | 'update' | 'setActive';
  id?: number;
  email?: string;
  name?: string;
  surname?: string;
  password?: string;
  role?: 'admin' | 'employee' | 'bar_maintainer';
  floor?: 'planta_baja' | 'karaoke' | 'terraza';
  job_position?: 'camarero' | 'manteni' | 'bar_maintainer' | null;
  active?: boolean;
  opener?: boolean;
  working_days?: string;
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

/** Datos de la persona: los mismos en todos sus establecimientos. */
function profileValues(payload: Payload): Record<string, string> {
  const values: Record<string, string> = {};
  if (payload.name !== undefined) values.name = payload.name.trim();
  if (payload.surname !== undefined) values.surname = payload.surname.trim();
  if (payload.email !== undefined) values.email = payload.email.trim().toLowerCase();
  return values;
}

/** Datos de su puesto en un establecimiento (`establishment_member`). */
function memberValues(payload: Payload): Record<string, unknown> {
  const values: Record<string, unknown> = {};
  if (payload.role !== undefined) values.role = payload.role;
  if (payload.floor !== undefined) values.floor = payload.floor;
  if (payload.job_position !== undefined) values.job_position = payload.job_position;
  // El puesto de mantenimiento trabaja siempre en planta baja.
  if (payload.job_position === 'manteni') values.floor = 'planta_baja';
  if (payload.active !== undefined) values.active = payload.active;
  if (payload.opener !== undefined) values.opener = payload.opener;
  if (payload.working_days !== undefined) values.working_days = payload.working_days;
  return values;
}

async function requireAdmin(
  req: Request,
  url: string,
): Promise<
  | { admin: SupabaseClient; profileId: number; establishmentId: number }
  | Response
> {
  const authHeader = req.headers.get('Authorization');
  if (!authHeader) return json({ error: 'No autorizado.' }, 401);

  const anonKey =
    Deno.env.get('SUPABASE_ANON_KEY') ??
    Deno.env.get('SUPABASE_PUBLISHABLE_KEY');
  if (!anonKey) return json({ error: 'Falta la clave pública.' }, 500);

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) {
    return json({ error: 'Sesión no válida.' }, 401);
  }

  const admin = createClient(url, secretKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Se resuelve con la sesión de quien llama: las mismas funciones que usa la
  // RLS deciden cuál es su local activo y si lo administra.
  const [establishment, isAdmin, profile] = await Promise.all([
    userClient.rpc('current_establishment_id'),
    userClient.rpc('is_admin'),
    userClient.rpc('current_profile_id'),
  ]);
  const rpcError = establishment.error ?? isAdmin.error ?? profile.error;
  if (rpcError) return json({ error: rpcError.message }, 500);
  if (!establishment.data || !profile.data || isAdmin.data !== true) {
    return json({ error: 'Solo un administrador puede gestionar usuarios.' }, 403);
  }

  return {
    admin,
    profileId: profile.data as number,
    establishmentId: establishment.data as number,
  };
}

/** Persona del equipo de ese establecimiento, o `null` si no pertenece a él. */
async function findMember(
  admin: SupabaseClient,
  establishmentId: number,
  userId: number,
): Promise<Record<string, string> | null> {
  const { data: member, error: memberError } = await admin
    .from('establishment_member')
    .select('user_id')
    .eq('establishment_id', establishmentId)
    .eq('user_id', userId)
    .maybeSingle();
  if (memberError) throw new Error(memberError.message);
  if (!member) return null;

  const { data: profile, error: profileError } = await admin
    .from('profiles')
    .select('auth_id, name, surname, email')
    .eq('id', userId)
    .maybeSingle();
  if (profileError) throw new Error(profileError.message);
  return profile;
}

/**
 * Si un administrador puede cambiar el email, el nombre o la contraseña de esa
 * cuenta. No puede cuando la persona también está en otro establecimiento o es
 * la dueña de este: tomaría el control de datos que no administra.
 */
async function canEditAccount(
  admin: SupabaseClient,
  establishmentId: number,
  userId: number,
): Promise<boolean> {
  const [others, owned] = await Promise.all([
    admin
      .from('establishment_member')
      .select('user_id', { count: 'exact', head: true })
      .eq('user_id', userId)
      .neq('establishment_id', establishmentId),
    admin
      .from('establishment')
      .select('id', { count: 'exact', head: true })
      .eq('owner_id', userId),
  ]);
  const error = others.error ?? owned.error;
  if (error) throw new Error(error.message);
  return others.count === 0 && owned.count === 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return json({ error: 'Método no permitido.' }, 405);
  }

  const url = Deno.env.get('SUPABASE_URL');
  if (!url) return json({ error: 'Falta SUPABASE_URL.' }, 500);

  const auth = await requireAdmin(req, url);
  if (auth instanceof Response) return auth;
  const { admin, profileId, establishmentId } = auth;

  let payload: Payload;
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'Cuerpo JSON no válido.' }, 400);
  }

  try {
    switch (payload.action) {
      case 'create': {
        const email = payload.email?.trim().toLowerCase();
        if (!email) return json({ error: 'El email es obligatorio.' }, 400);
        if (!payload.name?.trim()) {
          return json({ error: 'El nombre es obligatorio.' }, 400);
        }

        const password = payload.password?.trim() || 'favorita';
        if (password.length < 6) {
          return json(
            { error: 'La contraseña debe tener al menos 6 caracteres.' },
            400,
          );
        }

        const { data: created, error: createError } =
          await admin.auth.admin.createUser({
            email,
            password,
            email_confirm: true,
            user_metadata: {
              name: payload.name.trim(),
              surname: payload.surname?.trim() ?? '',
            },
          });

        if (createError || !created.user) {
          // No se añade sola: unirse a un equipo lo decide cada persona.
          const message = createError?.code === 'email_exists'
            ? 'Ya existe una cuenta con ese email. Pídele que se una con el ' +
              'código de invitación del establecimiento.'
            : createError?.message ?? 'No se pudo crear la cuenta.';
          return json({ error: message }, 400);
        }

        // El perfil lo ha creado el trigger `handle_new_user`.
        const { data: profile, error: profileError } = await admin
          .from('profiles')
          .update({
            name: payload.name.trim(),
            surname: payload.surname?.trim() ?? '',
            email,
            must_change_password: true,
            active_establishment_id: establishmentId,
          })
          .eq('auth_id', created.user.id)
          .select('id')
          .single();

        const { error: memberError } = profileError
          ? { error: profileError }
          : await admin.from('establishment_member').insert({
            ...memberValues(payload),
            establishment_id: establishmentId,
            user_id: profile.id,
          });

        if (memberError) {
          await admin.auth.admin.deleteUser(created.user.id);
          return json({ error: memberError.message }, 400);
        }

        return json({ id: profile!.id });
      }

      case 'update': {
        if (!payload.id) return json({ error: 'Falta el id.' }, 400);

        const current = await findMember(admin, establishmentId, payload.id);
        if (!current) return json({ error: 'Usuario no encontrado.' }, 404);

        // La app envía siempre la ficha entera: solo cuenta lo que cambia.
        const changes = Object.fromEntries(
          Object.entries(profileValues(payload))
            .filter(([key, value]) => value !== current[key]),
        );
        if (
          (Object.keys(changes).length > 0 || payload.password) &&
          payload.id !== profileId &&
          !(await canEditAccount(admin, establishmentId, payload.id))
        ) {
          return json(
            {
              error: 'Solo esa persona puede cambiar su nombre, email o ' +
                'contraseña: es dueña de un establecimiento o trabaja en ' +
                'varios.',
            },
            403,
          );
        }
        if (payload.password && payload.password.length < 6) {
          return json(
            { error: 'La contraseña debe tener al menos 6 caracteres.' },
            400,
          );
        }

        // Primero el puesto: si la base de datos lo rechaza, la cuenta no se
        // ha tocado todavía.
        const member = memberValues(payload);
        if (Object.keys(member).length > 0) {
          const { error: memberError } = await admin
            .from('establishment_member')
            .update(member)
            .eq('establishment_id', establishmentId)
            .eq('user_id', payload.id);
          if (memberError) return json({ error: memberError.message }, 400);
        }

        const authChanges: Record<string, unknown> = {};
        if (changes.email !== undefined) {
          authChanges.email = changes.email;
          authChanges.email_confirm = true;
        }
        if (payload.password) authChanges.password = payload.password;
        if (changes.name !== undefined || changes.surname !== undefined) {
          authChanges.user_metadata = {
            name: changes.name ?? current.name,
            surname: changes.surname ?? current.surname,
          };
        }

        if (Object.keys(authChanges).length > 0) {
          type AdminAttributes = Parameters<
            typeof admin.auth.admin.updateUserById
          >[1];
          const { error: authError } = await admin.auth.admin.updateUserById(
            current.auth_id,
            authChanges as AdminAttributes,
          );
          if (authError) return json({ error: authError.message }, 400);
        }

        if (Object.keys(changes).length > 0) {
          const { error: updateError } = await admin
            .from('profiles')
            .update(changes)
            .eq('id', payload.id);
          if (updateError) return json({ error: updateError.message }, 400);
        }

        return json({ id: payload.id });
      }

      case 'setActive': {
        if (!payload.id || payload.active === undefined) {
          return json({ error: 'Faltan id o active.' }, 400);
        }

        const current = await findMember(admin, establishmentId, payload.id);
        if (!current) return json({ error: 'Usuario no encontrado.' }, 404);

        // La baja es solo en este establecimiento: la persona puede seguir
        // trabajando en otros, así que la cuenta de Auth no se bloquea.
        const { error: updateError } = await admin
          .from('establishment_member')
          .update({ active: payload.active })
          .eq('establishment_id', establishmentId)
          .eq('user_id', payload.id);

        if (updateError) return json({ error: updateError.message }, 400);

        // Las bajas anteriores a los establecimientos sí bloqueaban la cuenta.
        if (payload.active) {
          await admin.auth.admin.updateUserById(current.auth_id, {
            ban_duration: 'none',
          });
        }

        return json({ id: payload.id });
      }

      default:
        return json({ error: 'Acción no reconocida.' }, 400);
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return json({ error: message }, 500);
  }
});
