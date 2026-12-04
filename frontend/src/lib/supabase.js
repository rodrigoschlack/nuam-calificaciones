// Única instancia del cliente de Supabase (patrón Singleton). Ningún componente crea otro cliente.
// Solo se usan la URL y la clave PÚBLICA: la seguridad la ponen Supabase Auth y las políticas RLS.
import { createClient } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL;
const clavePublica = import.meta.env.VITE_SUPABASE_ANON_KEY;

export const configuracionCompleta = Boolean(url && clavePublica);

export const supabase = configuracionCompleta
  ? createClient(url, clavePublica, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'nuam-sesion' },
    })
  : null;
