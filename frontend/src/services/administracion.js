// Gestión de usuarios: la hace la Edge Function "gestion-usuarios" en el servidor (con la clave de servicio,
// que nunca llega al navegador). La función vuelve a verificar que quien llama es ADMIN_BOLSA con MFA.
import { supabase } from '../lib/supabase';

async function invocar(accion, datos = {}) {
  const { data, error } = await supabase.functions.invoke('gestion-usuarios', { body: { accion, ...datos } });
  if (error) {
    let mensaje = error.message;
    try { const cuerpo = await error.context?.json?.(); if (cuerpo?.error) mensaje = cuerpo.error; } catch { /* sin cuerpo */ }
    throw new Error(mensaje);
  }
  if (data?.error) throw new Error(data.error);
  return data;
}

export const listarUsuarios = () => invocar('listar');
export const crearUsuario = (u) => invocar('crear', u);
export const cambiarEstadoUsuario = (id, activo) => invocar('estado', { id, activo });
export const reiniciarMfa = (id) => invocar('reiniciar_mfa', { id });

export async function leerCorredores() {
  const { data, error } = await supabase.from('corredores').select('id_corredor, rut_corredor, nombre, activo').order('nombre');
  if (error) throw error;
  return data;
}
