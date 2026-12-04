// Carga masiva CSV (HU-04; pauta EV3 pilar 02): previsualizar y confirmar.
// 1) Se lee y valida el archivo en el navegador (sin grabar nada) y se muestra la previsualización.
// 2) Solo si no hay errores se habilita "Grabar": la base vuelve a validar todo en UNA transacción (todo o nada).
import { useCallback, useEffect, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import Cargando from '../components/Cargando';
import MensajeError from '../components/MensajeError';
import Modal from '../components/Modal';
import { useCatalogos } from '../context/CatalogosContext';
import { useSesion } from '../context/SesionContext';
import { useAvisos } from '../context/AvisosContext';
import { DECLARACIONES } from '../lib/constantes';
import { sumaFactores } from '../lib/decimal';
import { filasParaGrabar, MAX_BYTES, validarCsv } from '../lib/validarCsv';
import { mensajeError } from '../lib/errores';
import {
  grabarCargaMasiva, registrarCargaRechazada, registrarEventoSeguridad, subirArchivoCarga, ultimasCargas,
} from '../services/calificaciones';

const EJEMPLOS = [
  ['ejemplo_dj1948_montos.csv', 'MONTO', 'DJ1948', 'Válido · DJ 1948 por montos'],
  ['ejemplo_dj1922_factores.csv', 'FACTOR', 'DJ1922', 'Válido · DJ 1922 por factores'],
  ['ejemplo_con_errores.csv', 'MONTO', 'DJ1948', 'Con errores (para probar)'],
];
const fechaHora = (v) => new Date(v).toLocaleString('es-CL', { dateStyle: 'short', timeStyle: 'short' });

export default function CargaMasivaPage() {
  const { hasta, ejerciciosAbiertos, maxFilas } = useCatalogos();
  const { rol, usuario, idCorredor } = useSesion();
  const { avisar } = useAvisos();
  const [tipo, setTipo] = useState('MONTO');
  const [declaracion, setDeclaracion] = useState('DJ1948');
  const [archivo, setArchivo] = useState(null); // { nombre, texto, file }
  const [resultado, setResultado] = useState(null);
  const [procesando, setProcesando] = useState('');
  const [error, setError] = useState('');
  const [confirmar, setConfirmar] = useState(false);
  const [historial, setHistorial] = useState({ cargando: true, data: [], error: '' });
  const entrada = useRef(null);

  const cargarHistorial = useCallback(async () => {
    try { setHistorial({ cargando: false, data: await ultimasCargas(), error: '' }); }
    catch (err) { setHistorial({ cargando: false, data: [], error: mensajeError(err) }); }
  }, []);
  useEffect(() => { cargarHistorial(); }, [cargarHistorial]);

  const reiniciar = () => { setResultado(null); setError(''); };

  async function elegirArchivo(e) {
    reiniciar();
    const f = e.target.files?.[0];
    if (!f) return;
    if (!/\.csv$/i.test(f.name)) { setError('El archivo debe tener extensión .csv.'); e.target.value = ''; return; }
    if (f.size > MAX_BYTES) { setError('El archivo supera 5 MB.'); e.target.value = ''; return; }
    setArchivo({ nombre: f.name, texto: await f.text(), file: f });
  }

  async function usarEjemplo([nombre, t, dj]) {
    reiniciar();
    setProcesando('Descargando ejemplo…');
    try {
      const r = await fetch(`/ejemplos/${nombre}`);
      if (!r.ok) throw new Error('No se pudo descargar el ejemplo');
      const texto = await r.text();
      setTipo(t); setDeclaracion(dj);
      setArchivo({ nombre, texto, file: new File([texto], nombre, { type: 'text/csv' }) });
      if (entrada.current) entrada.current.value = '';
    } catch (err) { setError(mensajeError(err, 'No se pudo descargar el ejemplo.')); }
    finally { setProcesando(''); }
  }

  async function previsualizar() {
    if (!archivo) return;
    setProcesando('Validando el archivo…'); setError('');
    // se cede el hilo para que el indicador de carga se pinte antes de validar archivos grandes
    await new Promise((r) => setTimeout(r, 30));
    const r = validarCsv(archivo.texto, tipo, { hasta, tipoDeclaracion: declaracion, ejerciciosAbiertos });
    if (r.total > maxFilas) r.errores.unshift({ fila: 0, columna: '-', mensaje: `El archivo supera ${maxFilas} filas` });
    setResultado(r);
    setProcesando('');
    if (r.errores.length) {
      try {
        await registrarCargaRechazada({ tipo, archivo: archivo.nombre, total: r.total, errores: r.errores, idCorredor: rol === 'CORREDOR' ? idCorredor : null, idUsuario: usuario.id });
        registrarEventoSeguridad('ERROR_CARGA', { archivo: archivo.nombre, errores: r.errores.length });
        cargarHistorial();
      } catch { /* el registro del rechazo no debe impedir que el usuario vea sus errores */ }
    }
  }

  async function grabar() {
    setConfirmar(false);
    setProcesando('Grabando en una sola transacción…'); setError('');
    try {
      let ruta = archivo.nombre;
      try { ruta = await subirArchivoCarga(usuario.id, archivo.file); } catch { /* si el respaldo del archivo falla, la carga sigue y se informa */ avisar('No se pudo guardar una copia del archivo; la carga continúa.', 'info'); }
      const r = await grabarCargaMasiva(tipo, filasParaGrabar(resultado.validas, tipo), ruta);
      avisar(`Carga grabada: ${r.nuevas} nuevas y ${r.actualizadas} actualizadas (${tipo === 'MONTO' ? 'por monto' : 'por factor'}).`);
      setResultado(null); setArchivo(null);
      if (entrada.current) entrada.current.value = '';
      cargarHistorial();
    } catch (err) {
      setError(`${mensajeError(err, 'No se pudo grabar la carga.')} No se grabó ninguna fila.`);
      registrarEventoSeguridad('ERROR_CARGA', { archivo: archivo.nombre, causa: String(err.message ?? '').slice(0, 120) });
    } finally { setProcesando(''); }
  }

  const r = resultado;
  const columnasVista = [8, 9, 10, 11, 12, 13, 14, 15, 16];
  return (
    <main id="principal">
      <h1>{rol === 'ADMIN_BOLSA' ? 'Publicar calificaciones oficiales (carga masiva)' : 'Carga masiva'}</h1>
      <p className="sub">Flujo «previsualizar y confirmar»: nada se graba hasta que el archivo no tenga errores; si queda uno solo, no se graba ninguna fila (todo o nada).</p>

      <div className="panel">
        <div className="filtros carga">
          <label className="campo">Tipo de carga
            <select value={tipo} onChange={(e) => { setTipo(e.target.value); reiniciar(); }}>
              <option value="MONTO">Carga x Monto (convierte a factores)</option>
              <option value="FACTOR">Carga x Factor</option>
            </select>
          </label>
          <label className="campo">Declaración por defecto
            <select value={declaracion} onChange={(e) => { setDeclaracion(e.target.value); reiniciar(); }}>
              {Object.entries(DECLARACIONES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
          </label>
          <label className="campo">Archivo CSV (máx. 5 MB)
            <input type="file" accept=".csv,text/csv" ref={entrada} onChange={elegirArchivo} />
          </label>
          <div className="acciones-filtro">
            <button className="btn primario" type="button" onClick={previsualizar} disabled={!archivo || Boolean(procesando)}>Previsualizar</button>
          </div>
        </div>
        <div className="barra">
          <span className="nota">Archivos de ejemplo:</span>
          {EJEMPLOS.map((e) => <button key={e[0]} className="btn peq" type="button" onClick={() => usarEjemplo(e)} disabled={Boolean(procesando)}>{e[3]}</button>)}
          <a className="btn peq terciario" href="/ejemplos/plantilla_montos.csv" download>Plantilla x Monto</a>
          <a className="btn peq terciario" href="/ejemplos/plantilla_factores.csv" download>Plantilla x Factor</a>
        </div>
        {archivo && <p className="nota">Archivo seleccionado: <b>{archivo.nombre}</b></p>}
        <details>
          <summary>Formato del archivo</summary>
          <ul className="nota">
            <li>CSV separado por punto y coma (;) o coma; la primera fila tiene los nombres de columna.</li>
            <li>Columnas obligatorias: EJERCICIO;MERCADO;INSTRUMENTO;FEC_PAGO;SEC_EVE;DESCRIPCION y luego M08…M37 (montos) o F08…F37 (factores). Opcional: TIPO_DJ (DJ1948 o DJ1922).</li>
            <li>Fecha DD-MM-AAAA; secuencia mayor a 10.000; mercado ACC, CFI o FM; periodo comercial abierto.</li>
            <li>Montos ≥ 0 con hasta 4 decimales; factores entre 0 y 1 con hasta 8 decimales; la suma de los factores 8 a {hasta} no puede superar 1.</li>
            <li>Máximo {maxFilas.toLocaleString('es-CL')} filas. Si la llave (ejercicio, mercado, instrumento, secuencia) ya existe, la calificación se actualiza.</li>
            <li>Descripciones que empiezan con =, +, - o @ se neutralizan (inyección de fórmulas).</li>
          </ul>
        </details>
      </div>

      {procesando && <Cargando texto={procesando} />}
      <MensajeError texto={error} />

      {r && !procesando && (
        <>
          <div className="kpis">
            <div className="kpi"><b>{r.total}</b>filas leídas</div>
            <div className="kpi"><b>{r.validas.length}</b>filas válidas</div>
            <div className={`kpi ${r.errores.length ? 'kpi-mal' : 'kpi-ok'}`}><b>{r.errores.length}</b>errores</div>
            <div className="kpi"><b>{r.validas.filter((v) => v.neutralizada).length}</b>fórmulas neutralizadas</div>
          </div>
          {r.errores.length > 0 && (
            <div className="panel">
              <h2>Errores a corregir (no se grabó nada)</h2>
              <div className="grilla compacta"><table>
                <thead><tr><th scope="col">Fila</th><th scope="col">Columna</th><th scope="col">Problema</th></tr></thead>
                <tbody>{r.errores.slice(0, 500).map((e, i) => <tr key={i}><td>{e.fila}</td><td>{e.columna}</td><td className="ajustable">{e.mensaje}</td></tr>)}</tbody>
              </table></div>
              {r.errores.length > 500 && <p className="nota">Se muestran los primeros 500 errores de {r.errores.length}.</p>}
            </div>
          )}
          {r.validas.length > 0 && (
            <div className="panel">
              <h2>Previsualización {r.errores.length ? '(filas válidas; no se grabarán mientras haya errores)' : ''}</h2>
              <div className="grilla"><table>
                <thead><tr>
                  <th scope="col">Fila</th><th scope="col">DJ</th><th scope="col">Instrumento</th><th scope="col">Mercado</th><th scope="col">Ejercicio</th>
                  <th scope="col">Fecha</th><th scope="col">Secuencia</th><th scope="col">Descripción</th>
                  {columnasVista.map((n) => <th key={n} scope="col" className="num">F{n}</th>)}
                  <th scope="col" className="num">Σ F8–F{hasta}</th>
                </tr></thead>
                <tbody>{r.validas.slice(0, 200).map((v) => (
                  <tr key={v.fila}>
                    <td>{v.fila}</td><td>{DECLARACIONES[v.tipo_declaracion]}</td><td><b>{v.instrumento}</b></td><td>{v.codigo_mercado}</td><td>{v.ejercicio}</td>
                    <td>{v.fecha_pago}</td><td>{v.secuencia_evento}</td>
                    <td>{v.descripcion}{v.neutralizada && <span className="chip alerta"> fórmula neutralizada</span>}</td>
                    {columnasVista.map((n) => <td key={n} className="num">{v.factores?.[n] ?? ''}</td>)}
                    <td className="num"><b>{sumaFactores(v.factores ?? {}, hasta)}</b></td>
                  </tr>))}
                </tbody>
              </table></div>
              {r.validas.length > 200 && <p className="nota">Se muestran 200 de {r.validas.length} filas válidas.</p>}
              <div className="barra"><span className="sep" />
                <button className="btn primario" type="button" disabled={r.errores.length > 0} onClick={() => setConfirmar(true)}>
                  Grabar {r.validas.length} filas
                </button>
              </div>
            </div>
          )}
        </>
      )}

      <section className="panel">
        <h2>Últimas cargas {rol === 'CORREDOR' ? 'de su corredora' : ''}</h2>
        {historial.cargando ? <Cargando texto="Cargando historial…" enLinea /> : historial.error ? <MensajeError texto={historial.error} onReintentar={cargarHistorial} /> : (
          historial.data.length === 0 ? <p className="nota">Aún no hay cargas.</p> : (
            <div className="grilla compacta"><table>
              <thead><tr><th scope="col">#</th><th scope="col">Fecha</th><th scope="col">Usuario</th><th scope="col">Tipo</th><th scope="col">Estado</th><th scope="col" className="num">Filas</th><th scope="col" className="num">Errores</th></tr></thead>
              <tbody>{historial.data.map((c) => (
                <tr key={c.id_carga}><td>{c.id_carga}</td><td>{fechaHora(c.creado_en)}</td><td>{c.perfiles?.nombre ?? '—'}</td><td>{c.tipo}</td>
                  <td><span className={`chip ${c.estado === 'GRABADA' ? 'ok' : 'alerta'}`}>{c.estado}</span></td>
                  <td className="num">{c.filas_total}</td><td className="num">{c.filas_error}</td></tr>))}
              </tbody>
            </table></div>
          ))}
        <p className="nota">El detalle fila por fila queda en la <Link to="/bitacora">bitácora</Link> con la forma CARGA_MASIVA.</p>
      </section>

      {confirmar && (
        <Modal titulo="Confirmar carga masiva" onCerrar={() => setConfirmar(false)}
          pie={<>
            <button className="btn terciario" type="button" onClick={() => setConfirmar(false)}>Cancelar</button>
            <button className="btn primario" type="button" onClick={grabar}>Grabar {r.validas.length} filas</button>
          </>}>
          <p>Se grabarán <b>{r.validas.length}</b> calificaciones {rol === 'ADMIN_BOLSA' ? 'oficiales de la Bolsa' : 'locales de su corredora'} en una sola transacción.
            Las que ya existan con la misma llave se actualizan. Cada cambio queda en la bitácora.</p>
        </Modal>
      )}
    </main>
  );
}
