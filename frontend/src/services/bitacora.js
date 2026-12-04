import { supabase } from '../lib/supabase';

export const TAMANO_PAGINA_BITACORA = 50;

/** RLS decide qué filas vuelven: corredor = su corredora; administrador y auditor = todas. */
export async function leerBitacora({ desde, hasta, accion, forma, usuario, texto, pagina = 0 }) {
  let q = supabase.from('bitacora')
    .select('id_evento, fecha, accion, forma, tabla, llave_negocio, valores_anteriores, valores_nuevos, usuario, id_corredor, perfiles(nombre, correo), corredores(nombre)', { count: 'exact' })
    .order('fecha', { ascending: false })
    .range(pagina * TAMANO_PAGINA_BITACORA, pagina * TAMANO_PAGINA_BITACORA + TAMANO_PAGINA_BITACORA - 1);
  if (desde) q = q.gte('fecha', `${desde}T00:00:00`);
  if (hasta) q = q.lte('fecha', `${hasta}T23:59:59.999`);
  if (accion) q = q.eq('accion', accion);
  if (forma) q = q.eq('forma', forma);
  if (usuario) q = q.eq('usuario', usuario);
  if (texto) q = q.ilike('llave_negocio', `%${texto.replace(/[%_\\]/g, '')}%`);
  const { data, error, count } = await q;
  if (error) throw error;
  return { data, count };
}

export async function usuariosVisibles() {
  const { data, error } = await supabase.from('perfiles').select('id, nombre, correo').order('nombre');
  if (error) throw error;
  return data;
}

export async function leerEventosSeguridad() {
  const { data, error } = await supabase.from('eventos_seguridad')
    .select('id_evento, fecha, tipo, detalle, perfiles(nombre, correo)').order('fecha', { ascending: false }).limit(50);
  if (error) throw error;
  return data;
}
