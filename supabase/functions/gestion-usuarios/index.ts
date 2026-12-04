// Edge Function "gestion-usuarios" (Deno · Supabase Edge Runtime) — RF-23, pauta EV3 pilar 04 (RBAC).
// Crea usuarios, los activa/desactiva y reinicia su segundo factor. Es el ÚNICO lugar que usa la clave
// service_role, que vive como secreto del servidor y nunca llega al navegador.
// Doble control: (1) Supabase verifica el JWT antes de invocar (verify_jwt = true) y (2) aquí se exige que
// quien llama sea ADMIN_BOLSA, con perfil activo y sesión con segundo factor (aal2).
import { createClient } from 'npm:@supabase/supabase-js@2';

const ORIGENES = [/^https:\/\/nuam-calificaciones[a-z0-9-]*\.vercel\.app$/, /^http:\/\/localhost:5173$/];
const ROLES = ['CORREDOR', 'ADMIN_BOLSA', 'AUDITOR'];
const CORREO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function cors(origen: string | null): Record<string, string> {
  const permitido = origen && ORIGENES.some((r) => r.test(origen)) ? origen : 'null';
  return {
    'Access-Control-Allow-Origin': permitido,
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    Vary: 'Origin',
  };
}

function claimsDe(token: string): Record<string, unknown> {
  try {
    const cuerpo = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    return JSON.parse(atob(cuerpo.padEnd(cuerpo.length + ((4 - (cuerpo.length % 4)) % 4), '=')));
  } catch { return {}; }
}

function claveSegura(c: unknown): boolean {
  return typeof c === 'string' && c.length >= 12 && c.length <= 72 && /[a-z]/.test(c) && /[A-Z]/.test(c) && /\d/.test(c) && /[^A-Za-z0-9]/.test(c);
}

Deno.serve(async (req) => {
  const encabezados = cors(req.headers.get('Origin'));
  const json = (cuerpo: unknown, estado = 200) =>
    new Response(JSON.stringify(cuerpo), { status: estado, headers: { ...encabezados, 'Content-Type': 'application/json' } });
  if (req.method === 'OPTIONS') return new Response('ok', { headers: encabezados });
  if (req.method !== 'POST') return json({ error: 'Método no permitido' }, 405);

  const url = Deno.env.get('SUPABASE_URL')!;
  const servicio = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });

  // ---------- 1. ¿Quién llama? ----------
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) return json({ error: 'Sesión requerida' }, 401);
  const { data: quien, error: errQuien } = await servicio.auth.getUser(token);
  if (errQuien || !quien?.user) return json({ error: 'Sesión inválida o vencida' }, 401);
  const admin = quien.user;
  const claims = claimsDe(token);
  const { data: perfilAdmin } = await servicio.from('perfiles').select('activo, rol').eq('id', admin.id).maybeSingle();
  if (admin.app_metadata?.rol !== 'ADMIN_BOLSA' || perfilAdmin?.rol !== 'ADMIN_BOLSA' || !perfilAdmin?.activo) {
    await servicio.from('eventos_seguridad').insert({ usuario: perfilAdmin ? admin.id : null, tipo: 'ACCESO_DENEGADO', detalle: { funcion: 'gestion-usuarios' } });
    return json({ error: 'Solo el Administrador Bolsa puede gestionar usuarios' }, 403);
  }
  if (claims.aal !== 'aal2') return json({ error: 'Se requiere la verificación en dos pasos (MFA)' }, 403);

  let cuerpo: Record<string, unknown>;
  try { cuerpo = await req.json(); } catch { return json({ error: 'Cuerpo inválido' }, 400); }
  const accion = String(cuerpo.accion ?? '');

  const bitacora = (accionBit: 'INGRESO' | 'MODIFICACION', llave: string, antes: unknown, despues: unknown, idCorredor: number | null) =>
    servicio.from('bitacora').insert({
      usuario: admin.id, id_corredor: idCorredor, accion: accionBit, forma: 'MANUAL', tabla: 'perfiles',
      llave_negocio: llave, valores_anteriores: antes, valores_nuevos: despues,
    });

  try {
    // ---------- 2. Listar usuarios (perfil + estado de MFA y último acceso desde Auth) ----------
    if (accion === 'listar') {
      const [{ data: perfiles, error: e1 }, { data: auth, error: e2 }] = await Promise.all([
        servicio.from('perfiles').select('id, nombre, correo, rol, id_corredor, activo, corredores(nombre)').order('nombre'),
        servicio.auth.admin.listUsers({ page: 1, perPage: 1000 }),
      ]);
      if (e1 || e2) throw e1 ?? e2;
      const porId = new Map(auth.users.map((u) => [u.id, u]));
      // listUsers no trae los factores MFA: se consultan por usuario (pocos usuarios, en paralelo)
      const conMfa = new Set<string>();
      await Promise.all((perfiles ?? []).map(async (p) => {
        const { data: f } = await servicio.auth.admin.mfa.listFactors({ userId: p.id });
        if ((f?.factors ?? []).some((x) => x.status === 'verified')) conMfa.add(p.id);
      }));
      const usuarios = (perfiles ?? []).map((p) => {
        const u = porId.get(p.id);
        return {
          id: p.id, nombre: p.nombre, correo: p.correo ?? u?.email, rol: p.rol, activo: p.activo,
          corredora: (p.corredores as { nombre?: string } | null)?.nombre ?? null,
          mfa: conMfa.has(p.id),
          ultimo_acceso: u?.last_sign_in_at ?? null,
        };
      });
      return json({ usuarios });
    }

    // ---------- 3. Crear usuario (sin auto-registro) ----------
    if (accion === 'crear') {
      const nombre = String(cuerpo.nombre ?? '').trim();
      const correo = String(cuerpo.correo ?? '').trim().toLowerCase();
      const rol = String(cuerpo.rol ?? '');
      const idCorredor = rol === 'CORREDOR' ? Number(cuerpo.id_corredor) : null;
      if (nombre.length < 3 || nombre.length > 100) return json({ error: 'Nombre inválido' }, 400);
      if (!CORREO.test(correo) || correo.length > 120) return json({ error: 'Correo inválido' }, 400);
      if (!ROLES.includes(rol)) return json({ error: 'Perfil inválido' }, 400);
      if (rol === 'CORREDOR') {
        const { data: c } = await servicio.from('corredores').select('id_corredor').eq('id_corredor', idCorredor).eq('activo', true).maybeSingle();
        if (!c) return json({ error: 'Corredora inválida' }, 400);
      }
      if (!claveSegura(cuerpo.clave)) return json({ error: 'La contraseña temporal no cumple la política (12+ caracteres, mayúscula, minúscula, número y símbolo)' }, 400);
      const { data: creado, error: errCrear } = await servicio.auth.admin.createUser({
        email: correo, password: String(cuerpo.clave), email_confirm: true,
        app_metadata: rol === 'CORREDOR' ? { rol, id_corredor: idCorredor } : { rol },
        user_metadata: { nombre },
      });
      if (errCrear || !creado.user) {
        const repetido = /already|registered|exists/i.test(errCrear?.message ?? '');
        return json({ error: repetido ? 'Ya existe un usuario con ese correo' : 'No se pudo crear el usuario' }, repetido ? 409 : 400);
      }
      const { error: errPerfil } = await servicio.from('perfiles').insert({ id: creado.user.id, nombre, correo, rol, id_corredor: idCorredor });
      if (errPerfil) {
        await servicio.auth.admin.deleteUser(creado.user.id);   // compensación: no quedan cuentas sin perfil
        return json({ error: 'No se pudo crear el perfil' }, 500);
      }
      await bitacora('INGRESO', `usuario:${correo}`, null, { nombre, correo, rol, id_corredor: idCorredor }, idCorredor);
      return json({ id: creado.user.id });
    }

    // ---------- 4. Activar / desactivar (nunca borrar: la bitácora conserva su historial) ----------
    if (accion === 'estado') {
      const id = String(cuerpo.id ?? '');
      const activo = cuerpo.activo === true;
      if (id === admin.id) return json({ error: 'No puede desactivar su propia cuenta' }, 400);
      const { data: p } = await servicio.from('perfiles').select('correo, activo, id_corredor').eq('id', id).maybeSingle();
      if (!p) return json({ error: 'Usuario no encontrado' }, 404);
      const { error: errBan } = await servicio.auth.admin.updateUserById(id, { ban_duration: activo ? 'none' : '876000h' });
      if (errBan) throw errBan;
      const { error: errAct } = await servicio.from('perfiles').update({ activo }).eq('id', id);
      if (errAct) throw errAct;
      await bitacora('MODIFICACION', `usuario:${p.correo}`, { activo: p.activo }, { activo }, p.id_corredor);
      return json({ ok: true });
    }

    // ---------- 5. Reiniciar el segundo factor (teléfono perdido) ----------
    if (accion === 'reiniciar_mfa') {
      const id = String(cuerpo.id ?? '');
      if (id === admin.id) return json({ error: 'No puede reiniciar su propio segundo factor' }, 400);
      const { data: p } = await servicio.from('perfiles').select('correo, id_corredor').eq('id', id).maybeSingle();
      if (!p) return json({ error: 'Usuario no encontrado' }, 404);
      const { data: factores, error: errF } = await servicio.auth.admin.mfa.listFactors({ userId: id });
      if (errF) throw errF;
      for (const f of factores.factors) await servicio.auth.admin.mfa.deleteFactor({ id: f.id, userId: id });
      await bitacora('MODIFICACION', `usuario:${p.correo}`, { mfa: 'activa' }, { mfa: 'reiniciada' }, p.id_corredor);
      return json({ ok: true });
    }

    return json({ error: 'Acción desconocida' }, 400);
  } catch (_e) {
    // manejo controlado: no se exponen detalles internos
    return json({ error: 'Error interno al gestionar usuarios' }, 500);
  }
});
