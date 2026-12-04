// Capa de servicio: única puerta de la interfaz hacia la base (los componentes no llaman a Supabase directo).
// Consultas parametrizadas del cliente de Supabase: sin SQL concatenado (OWASP A03).
import { supabase } from '../lib/supabase';

const COLUMNAS = 'id_calificacion, ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion, '
  + 'origen, fuente_ingreso, id_corredor, id_calificacion_bolsa, tipo_declaracion, es_local, actualizado_en, '
  + 'calificacion_factores(numero, monto::text, factor::text)';
export const TAMANO_PAGINA = 50;

// Respuesta simple (RPC o lista): devuelve solo los datos o lanza el error
function lanzar({ data, error }) {
  if (error) throw error;
  return data;
}
// Respuesta paginada: datos + total de filas
function lanzarConTotal({ data, error, count }) {
  if (error) throw error;
  return { data, count: count ?? 0 };
}

/** Grilla con prioridad local (vista v_calificaciones_vigentes). El auditor ve todas las versiones. */
export async function buscarCalificaciones({ ejercicio, mercado, origen, instrumento, declaracion, pagina = 0, todasLasVersiones = false }) {
  let q = supabase
    .from(todasLasVersiones ? 'calificaciones' : 'v_calificaciones_vigentes')
    .select(todasLasVersiones ? COLUMNAS.replace('es_local, ', '') : COLUMNAS, { count: 'exact' })
    .order('fecha_pago', { ascending: false })
    .order('instrumento', { ascending: true })
    .range(pagina * TAMANO_PAGINA, pagina * TAMANO_PAGINA + TAMANO_PAGINA - 1);
  if (ejercicio) q = q.eq('ejercicio', Number(ejercicio));
  if (mercado) q = q.eq('codigo_mercado', mercado);
  if (origen) q = q.eq('origen', origen);
  if (declaracion) q = q.eq('tipo_declaracion', declaracion);
  if (instrumento) q = q.ilike('instrumento', `%${instrumento.replace(/[%_\\]/g, '')}%`);
  return lanzarConTotal(await q);
}

export async function existeLlave({ ejercicio, mercado, instrumento, secuencia, idCorredor }) {
  let q = supabase.from('calificaciones').select('id_calificacion', { count: 'exact', head: true })
    .eq('ejercicio', ejercicio).eq('codigo_mercado', mercado).eq('instrumento', instrumento).eq('secuencia_evento', secuencia);
  q = idCorredor ? q.eq('id_corredor', idCorredor) : q.is('id_corredor', null);
  const { count, error } = await q;
  if (error) throw error;
  return count > 0;
}

export async function ingresarCalificacion(datos, { montos = null, factores = null }) {
  return lanzar(await supabase.rpc('ingresar_calificacion', { p_datos: datos, p_montos: montos, p_factores: factores }));
}
export async function modificarCalificacion(id, { montos = null, factores = null }) {
  return lanzar(await supabase.rpc('modificar_calificacion', { p_id: id, p_montos: montos, p_factores: factores, p_forma: 'MANUAL' }));
}
export async function copiarALocal(idBolsa) {
  return lanzar(await supabase.rpc('copiar_a_local', { p_id_bolsa: idBolsa }));
}
export async function eliminarCalificacion(id) {
  const { data, error } = await supabase.from('calificaciones').delete().eq('id_calificacion', id).select('id_calificacion');
  if (error) throw error;
  if (!data || data.length === 0) throw new Error('NO_ENCONTRADA_O_SIN_PERMISO: calificación');
  return data;
}
export async function calcularFactoresServidor(montos) {
  return lanzar(await supabase.rpc('calcular_factores', { p_montos: montos }));
}

// ---------- Carga masiva ----------
export async function grabarCargaMasiva(tipo, filas, archivo) {
  return lanzar(await supabase.rpc('grabar_carga_masiva', { p_tipo: tipo, p_filas: filas, p_archivo: archivo }));
}
export async function registrarCargaRechazada({ tipo, archivo, total, errores, idCorredor, idUsuario }) {
  const { error } = await supabase.from('cargas_masivas').insert({
    tipo, archivo_path: archivo.slice(0, 300), estado: 'RECHAZADA', filas_total: total, filas_error: errores.length,
    errores: errores.slice(0, 200), id_corredor: idCorredor ?? null, creado_por: idUsuario,
  });
  if (error) throw error;
}
export async function subirArchivoCarga(idUsuario, archivo) {
  const limpio = archivo.name.replace(/[^A-Za-z0-9._-]/g, '_').slice(-80);
  const ruta = `${idUsuario}/${new Date().toISOString().replace(/[:.]/g, '-')}_${limpio}`;
  const { error } = await supabase.storage.from('cargas').upload(ruta, archivo, { contentType: 'text/csv', upsert: false });
  if (error) throw error;
  return ruta;
}
export async function ultimasCargas() {
  return lanzar(await supabase.from('cargas_masivas')
    .select('id_carga, tipo, archivo_path, estado, filas_total, filas_error, creado_en, perfiles(nombre)')
    .order('creado_en', { ascending: false }).limit(10));
}

// ---------- Catálogos y parámetros ----------
export async function leerCatalogos() {
  const [mercados, periodos, parametros, factores] = await Promise.all([
    supabase.from('mercados').select('codigo, nombre, activo').order('codigo'),
    supabase.from('periodos_comerciales').select('ejercicio, abierto').order('ejercicio', { ascending: false }),
    supabase.from('parametros').select('clave, valor, descripcion, actualizado_en, perfiles(nombre)').order('clave'),
    supabase.from('factores_catalogo').select('numero, rotulo, grupo').order('numero'),
  ]);
  for (const r of [mercados, periodos, parametros, factores]) if (r.error) throw r.error;
  return { mercados: mercados.data, periodos: periodos.data, parametros: parametros.data, factores: factores.data };
}
export async function actualizarParametro(clave, valor) {
  const { data, error } = await supabase.from('parametros').update({ valor }).eq('clave', clave).select('clave');
  if (error) throw error;
  if (!data?.length) throw new Error('ACCESO_DENEGADO: parámetro');
}
export async function cambiarPeriodo(ejercicio, abierto) {
  const { data, error } = await supabase.from('periodos_comerciales').update({ abierto }).eq('ejercicio', ejercicio).select('ejercicio');
  if (error) throw error;
  if (!data?.length) throw new Error('ACCESO_DENEGADO: periodo');
}
export async function crearPeriodo(ejercicio) {
  const { error } = await supabase.from('periodos_comerciales').insert({ ejercicio, abierto: true });
  if (error) throw error;
}

export async function registrarEventoSeguridad(tipo, detalle) {
  // best effort: si falla, no interrumpe al usuario
  try { await supabase.rpc('registrar_evento_seguridad', { p_tipo: tipo, p_detalle: detalle }); } catch { /* sin acción */ }
}
