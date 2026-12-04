// Bitácora de auditoría (HU-06; pauta EV3 pilar 03): log inmutable con usuario, corredora, fecha-hora y tipo de
// modificación. El corredor ve solo la de su corredora; administrador y auditor ven todas (lo decide RLS).
import { useCallback, useEffect, useState } from 'react';
import Cargando from '../components/Cargando';
import MensajeError from '../components/MensajeError';
import Modal from '../components/Modal';
import { useSesion } from '../context/SesionContext';
import { leerBitacora, leerEventosSeguridad, TAMANO_PAGINA_BITACORA, usuariosVisibles } from '../services/bitacora';
import { mensajeError } from '../lib/errores';
import { neutralizarFormula } from '../lib/validarCsv';

const INICIAL = { desde: '', hasta: '', accion: '', forma: '', usuario: '', texto: '' };
const fechaHora = (v) => new Date(v).toLocaleString('es-CL', { dateStyle: 'short', timeStyle: 'medium' });
const TABLAS = { calificaciones: 'Calificación', calificacion_factores: 'Factores', parametros: 'Parámetro', perfiles: 'Usuario' };

function exportarCsv(filas) {
  const celda = (v) => `"${neutralizarFormula(String(v ?? '')).replace(/"/g, '""')}"`;
  const lineas = [['id', 'fecha_hora', 'usuario', 'correo', 'corredora', 'accion', 'forma', 'tabla', 'llave_negocio'].join(';'),
    ...filas.map((b) => [b.id_evento, fechaHora(b.fecha), b.perfiles?.nombre ?? 'Sistema', b.perfiles?.correo ?? '',
      b.corredores?.nombre ?? 'Bolsa', b.accion, b.forma, b.tabla, b.llave_negocio].map(celda).join(';'))];
  const blob = new Blob([`﻿${lineas.join('\r\n')}`], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = `bitacora_${new Date().toISOString().slice(0, 10)}.csv`; a.click();
  URL.revokeObjectURL(url);
}

export default function BitacoraPage() {
  const { rol, perfil } = useSesion();
  const [filtros, setFiltros] = useState(INICIAL);
  const [borrador, setBorrador] = useState(INICIAL);
  const [pagina, setPagina] = useState(0);
  const [res, setRes] = useState({ data: [], count: 0 });
  const [usuarios, setUsuarios] = useState([]);
  const [cargando, setCargando] = useState(true);
  const [error, setError] = useState('');
  const [detalle, setDetalle] = useState(null);
  const [vista, setVista] = useState('bitacora');
  const [eventos, setEventos] = useState({ cargando: false, data: null, error: '' });

  const cargar = useCallback(async (f, p) => {
    setCargando(true); setError('');
    try { setRes(await leerBitacora({ ...f, pagina: p })); }
    catch (err) { setError(mensajeError(err, 'No se pudo leer la bitácora.')); }
    finally { setCargando(false); }
  }, []);
  useEffect(() => { cargar(filtros, pagina); }, [cargar, filtros, pagina]);
  useEffect(() => { usuariosVisibles().then(setUsuarios).catch(() => setUsuarios([])); }, []);

  async function verEventos() {
    setVista('eventos');
    if (eventos.data) return;
    setEventos({ cargando: true, data: null, error: '' });
    try { setEventos({ cargando: false, data: await leerEventosSeguridad(), error: '' }); }
    catch (err) { setEventos({ cargando: false, data: null, error: mensajeError(err) }); }
  }

  const cambiar = (c) => (e) => setBorrador((b) => ({ ...b, [c]: e.target.value }));
  const total = Math.max(1, Math.ceil(res.count / TAMANO_PAGINA_BITACORA));
  const privilegiado = rol !== 'CORREDOR';

  return (
    <main id="principal">
      <h1>Bitácora de auditoría</h1>
      <p className="sub">
        Registro de solo agregado: nadie puede editarlo ni borrarlo, ni siquiera un administrador (no repudio).
        {rol === 'CORREDOR' && <> Usted ve los cambios de <b>{perfil?.corredores?.nombre}</b>.</>}
      </p>
      {privilegiado && (
        <div className="pestanas" role="tablist">
          <button type="button" role="tab" aria-selected={vista === 'bitacora'} onClick={() => setVista('bitacora')}>Cambios en los datos</button>
          <button type="button" role="tab" aria-selected={vista === 'eventos'} onClick={verEventos}>Eventos de seguridad</button>
        </div>
      )}

      {vista === 'bitacora' && (
        <>
          <form className="panel filtros" onSubmit={(e) => { e.preventDefault(); setPagina(0); setFiltros({ ...borrador }); }}>
            <label className="campo">Desde<input type="date" value={borrador.desde} onChange={cambiar('desde')} /></label>
            <label className="campo">Hasta<input type="date" value={borrador.hasta} onChange={cambiar('hasta')} min={borrador.desde || undefined} /></label>
            <label className="campo">Tipo de modificación
              <select value={borrador.accion} onChange={cambiar('accion')}>
                <option value="">Todas</option><option value="INGRESO">Ingreso</option><option value="MODIFICACION">Modificación</option><option value="ELIMINACION">Eliminación</option>
              </select>
            </label>
            <label className="campo">Forma
              <select value={borrador.forma} onChange={cambiar('forma')}>
                <option value="">Todas</option><option value="MANUAL">Manual</option><option value="CARGA_MASIVA">Carga masiva</option><option value="SISTEMA">Sistema</option>
              </select>
            </label>
            <label className="campo">Usuario
              <select value={borrador.usuario} onChange={cambiar('usuario')}>
                <option value="">Todos</option>
                {usuarios.map((u) => <option key={u.id} value={u.id}>{u.nombre}</option>)}
              </select>
            </label>
            <label className="campo">Instrumento o llave<input value={borrador.texto} onChange={cambiar('texto')} maxLength={60} placeholder="Ej.: EJEMPLO" /></label>
            <div className="acciones-filtro">
              <button className="btn primario" type="submit" disabled={cargando}>Filtrar</button>
              <button className="btn" type="button" onClick={() => { setBorrador(INICIAL); setPagina(0); setFiltros(INICIAL); }}>Limpiar</button>
            </div>
          </form>
          <div className="barra">
            <span className="nota" aria-live="polite">{cargando ? 'Consultando…' : `${res.count} registros`}</span>
            <span className="sep" />
            <button className="btn peq" type="button" disabled={!res.data.length} onClick={() => exportarCsv(res.data)}>Exportar página (CSV)</button>
            <button className="btn terciario" type="button" onClick={() => cargar(filtros, pagina)} disabled={cargando}>Actualizar</button>
          </div>
          <MensajeError texto={error} onReintentar={() => cargar(filtros, pagina)} />
          {cargando && !res.data.length ? <Cargando texto="Cargando bitácora…" /> : res.data.length === 0 ? (
            <div className="panel vacio">No hay registros con estos filtros.</div>
          ) : (
            <div className={`grilla ${cargando ? 'atenuado' : ''}`}>
              <table>
                <thead><tr>
                  <th scope="col">#</th><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Corredora</th>
                  <th scope="col">Tipo de modificación</th><th scope="col">Forma</th><th scope="col">Dato</th><th scope="col">Llave de negocio</th><th scope="col">Detalle</th>
                </tr></thead>
                <tbody>{res.data.map((b) => (
                  <tr key={b.id_evento}>
                    <td>{b.id_evento}</td><td>{fechaHora(b.fecha)}</td>
                    <td title={b.perfiles?.correo ?? ''}>{b.perfiles?.nombre ?? 'Sistema'}</td>
                    <td>{b.corredores?.nombre ?? (b.id_corredor ? `Corredora ${b.id_corredor}` : 'Bolsa')}</td>
                    <td><span className={`chip ${b.accion === 'ELIMINACION' ? 'alerta' : b.accion === 'INGRESO' ? 'ok' : 'bolsa'}`}>{b.accion}</span></td>
                    <td>{b.forma}</td><td>{TABLAS[b.tabla] ?? b.tabla}</td><td>{b.llave_negocio}</td>
                    <td><button className="btn peq" type="button" onClick={() => setDetalle(b)}>Antes / después</button></td>
                  </tr>))}
                </tbody>
              </table>
            </div>
          )}
          <div className="paginacion">
            <button className="btn peq" type="button" disabled={pagina === 0 || cargando} onClick={() => setPagina((p) => p - 1)}>Anterior</button>
            <span>Página {pagina + 1} de {total}</span>
            <button className="btn peq" type="button" disabled={pagina + 1 >= total || cargando} onClick={() => setPagina((p) => p + 1)}>Siguiente</button>
          </div>
        </>
      )}

      {vista === 'eventos' && (
        <section className="panel">
          <h2>Eventos de seguridad (últimos 50)</h2>
          <p className="nota">Accesos denegados y cargas con errores registrados por la aplicación. Los intentos de inicio de sesión fallidos los registra Supabase Auth en su registro de auditoría.</p>
          {eventos.cargando && <Cargando enLinea />}
          <MensajeError texto={eventos.error} />
          {eventos.data && (eventos.data.length === 0 ? <p className="nota">Sin eventos.</p> : (
            <div className="grilla compacta"><table>
              <thead><tr><th scope="col">#</th><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Tipo</th><th scope="col">Detalle</th></tr></thead>
              <tbody>{eventos.data.map((e) => (
                <tr key={e.id_evento}><td>{e.id_evento}</td><td>{fechaHora(e.fecha)}</td><td>{e.perfiles?.nombre ?? '—'}</td>
                  <td><span className="chip alerta">{e.tipo}</span></td><td className="ajustable">{Object.entries(e.detalle ?? {}).map(([k, v]) => <div key={k}><b>{k}:</b> {typeof v === 'object' ? JSON.stringify(v) : String(v)}</div>)}</td></tr>))}
              </tbody>
            </table></div>
          ))}
        </section>
      )}

      {detalle && (
        <Modal titulo={`Registro ${detalle.id_evento}`} onCerrar={() => setDetalle(null)} ancho="ancho"
          pie={<button className="btn primario" type="button" onClick={() => setDetalle(null)}>Cerrar</button>}>
          <p>{fechaHora(detalle.fecha)} · {detalle.perfiles?.nombre ?? 'Sistema'} · {detalle.corredores?.nombre ?? 'Bolsa'} · {detalle.accion} · {detalle.forma}<br />
            <b>{detalle.llave_negocio}</b></p>
          <div className="dos">
            <div><h3 className="subtitulo">Antes</h3><pre className="json">{detalle.valores_anteriores ? JSON.stringify(detalle.valores_anteriores, null, 2) : '—'}</pre></div>
            <div><h3 className="subtitulo">Después</h3><pre className="json">{detalle.valores_nuevos ? JSON.stringify(detalle.valores_nuevos, null, 2) : '—'}</pre></div>
          </div>
        </Modal>
      )}
    </main>
  );
}
