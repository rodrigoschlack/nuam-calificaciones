// Ingreso y modificación manual de una calificación (HU-02, HU-03; pauta EV3 pilar 01).
// Paso 1: datos del evento (DJ 1948 / DJ 1922). Paso 2: montos (conversión automática) o factores directos.
// El navegador previsualiza con aritmética exacta; la base recalcula y valida al grabar.
import { useMemo, useState } from 'react';
import Modal from './Modal';
import { useCatalogos } from '../context/CatalogosContext';
import { useSesion } from '../context/SesionContext';
import { useAvisos } from '../context/AvisosContext';
import { DECLARACIONES, DECLARACION_POR_MERCADO, NUMEROS_FACTOR } from '../lib/constantes';
import {
  calcularFactores, fechaValida, fechaDeBase, normalizar, PATRON_FACTOR, PATRON_MONTO, sumaExcede, sumaFactores,
} from '../lib/decimal';
import { PATRON_INSTRUMENTO } from '../lib/validarCsv';
import { mensajeError } from '../lib/errores';
import {
  copiarALocal, eliminarCalificacion, existeLlave, ingresarCalificacion, modificarCalificacion,
} from '../services/calificaciones';

// 192770580.0000 -> 192770580 ; 12.5000 -> 12.5 (solo para mostrar en el formulario)
const sinCerosFinales = (v) => (v.includes('.') ? v.replace(/\.?0+$/, '') : v);

function valoresIniciales(c) {
  if (!c) return { modo: 'montos', montos: {}, factores: {} };
  const filas = c.calificacion_factores ?? [];
  const conMontos = filas.length > 0 && filas.every((f) => f.monto !== null && f.monto !== undefined);
  return {
    modo: conMontos ? 'montos' : 'factores',
    montos: conMontos ? Object.fromEntries(filas.map((f) => [f.numero, sinCerosFinales(String(f.monto))])) : {},
    factores: Object.fromEntries(filas.map((f) => [f.numero, String(f.factor)])),
  };
}

export default function VentanaCalificacion({ calificacion, comoLocal = false, onCerrar, onGrabada }) {
  const { mercados, ejerciciosAbiertos, hasta, rotulo } = useCatalogos();
  const { rol, idCorredor } = useSesion();
  const { avisar } = useAvisos();
  const edicion = Boolean(calificacion);
  const ini = useMemo(() => valoresIniciales(calificacion), [calificacion]);

  const [paso, setPaso] = useState(edicion ? 2 : 1);
  const [datos, setDatos] = useState(() => (calificacion ? {
    ejercicio: String(calificacion.ejercicio), codigo_mercado: calificacion.codigo_mercado, instrumento: calificacion.instrumento,
    fecha_pago: fechaDeBase(calificacion.fecha_pago), secuencia_evento: String(calificacion.secuencia_evento),
    descripcion: calificacion.descripcion ?? '', tipo_declaracion: calificacion.tipo_declaracion,
    valor_historico: '', factor_actualizacion: '', acogido_isfut: false,
  } : {
    ejercicio: String(ejerciciosAbiertos[ejerciciosAbiertos.length - 1] ?? ''), codigo_mercado: 'ACC', instrumento: '',
    fecha_pago: '', secuencia_evento: '', descripcion: '', tipo_declaracion: 'DJ1948',
    valor_historico: '', factor_actualizacion: '', acogido_isfut: false,
  }));
  const [modo, setModo] = useState(ini.modo);
  const [montos, setMontos] = useState(ini.montos);
  const [factores, setFactores] = useState(ini.factores);
  const [erroresCampos, setErroresCampos] = useState({});
  const [errorGeneral, setErrorGeneral] = useState('');
  const [grabando, setGrabando] = useState(false);

  // Previsualización en vivo (exacta) de la conversión y de la suma 8..16
  const vista = useMemo(() => {
    if (modo === 'montos') {
      const limpios = Object.fromEntries(Object.entries(montos).map(([k, v]) => [k, normalizar(v)]).filter(([, v]) => v !== ''));
      const malo = Object.entries(limpios).find(([, v]) => !PATRON_MONTO.test(v));
      if (malo) return { error: `Monto ${malo[0]} no válido: número ≥ 0 con hasta 4 decimales (sin puntos de miles).` };
      if (!Object.keys(limpios).length) return { vacio: true };
      try {
        const f = calcularFactores(limpios, hasta);
        return { factores: f, valores: limpios, suma: sumaFactores(f, hasta), excede: sumaExcede(f, hasta) };
      } catch (e) {
        if (String(e.message).startsWith('FACTOR_FUERA_DE_RANGO')) {
          return { error: `El monto ${e.message.split(':')[1]} es mayor que la suma de los montos 8 a ${hasta}: su factor superaría 1.` };
        }
        return { error: `Los montos 8 a ${hasta} suman 0: no se puede dividir por cero.` };
      }
    }
    const limpios = Object.fromEntries(Object.entries(factores).map(([k, v]) => [k, normalizar(v)]).filter(([, v]) => v !== ''));
    const malo = Object.entries(limpios).find(([, v]) => !PATRON_FACTOR.test(v));
    if (malo) return { error: `Factor ${malo[0]} no válido: entre 0 y 1 con hasta 8 decimales.` };
    if (!Object.keys(limpios).length) return { vacio: true };
    return { factores: limpios, valores: limpios, suma: sumaFactores(limpios, hasta), excede: sumaExcede(limpios, hasta) };
  }, [modo, montos, factores, hasta]);

  const titulo = comoLocal ? 'Versión local de una calificación de la Bolsa' : edicion ? 'Modificar calificación' : 'Ingresar calificación';
  const cambiar = (campo) => (e) => {
    const valor = e.target.type === 'checkbox' ? e.target.checked : e.target.value;
    setDatos((d) => {
      const nuevo = { ...d, [campo]: valor };
      if (campo === 'codigo_mercado' && !edicion) nuevo.tipo_declaracion = DECLARACION_POR_MERCADO[valor] ?? d.tipo_declaracion;
      return nuevo;
    });
  };

  async function continuar() {
    const d = { ...datos, instrumento: datos.instrumento.trim().toUpperCase(), fecha_pago: datos.fecha_pago.trim(), secuencia_evento: datos.secuencia_evento.trim() };
    const e = {};
    if (!ejerciciosAbiertos.includes(Number(d.ejercicio))) e.ejercicio = 'Elija un periodo comercial abierto.';
    if (!PATRON_INSTRUMENTO.test(d.instrumento)) e.instrumento = 'Obligatorio: letras, números, punto o guion (máx. 30).';
    if (!fechaValida(d.fecha_pago)) e.fecha_pago = 'Fecha inexistente o formato distinto de DD-MM-AAAA.';
    if (!/^\d{1,15}$/.test(d.secuencia_evento) || Number(d.secuencia_evento) <= 10000) e.secuencia_evento = 'Debe ser un número entero mayor a 10.000.';
    if (d.valor_historico !== '' && !PATRON_MONTO.test(normalizar(d.valor_historico))) e.valor_historico = 'Número ≥ 0 con hasta 4 decimales.';
    if (d.factor_actualizacion !== '' && !PATRON_FACTOR.test(normalizar(d.factor_actualizacion)) && !/^\d{1,2}(\.\d{1,8})?$/.test(normalizar(d.factor_actualizacion))) e.factor_actualizacion = 'Número con hasta 8 decimales.';
    if (/^[=+\-@]/.test(d.descripcion)) e.descripcion = 'La descripción no puede comenzar con =, +, - o @.';
    setDatos(d);
    setErroresCampos(e);
    if (Object.keys(e).length) return;
    try {
      setGrabando(true);
      const repetida = await existeLlave({ ejercicio: Number(d.ejercicio), mercado: d.codigo_mercado, instrumento: d.instrumento,
        secuencia: Number(d.secuencia_evento), idCorredor: rol === 'CORREDOR' ? idCorredor : null });
      if (repetida) { setErroresCampos({ secuencia_evento: 'Ya existe una calificación suya con esta llave (ejercicio, mercado, instrumento y secuencia).' }); return; }
      setPaso(2);
    } catch (err) {
      setErrorGeneral(mensajeError(err));
    } finally { setGrabando(false); }
  }

  async function grabar() {
    setErrorGeneral('');
    if (vista.error) { setErrorGeneral(vista.error); return; }
    if (vista.vacio) { setErrorGeneral('Ingrese al menos un valor.'); return; }
    if (vista.excede) { setErrorGeneral(`La suma de los factores 8 a ${hasta} es ${vista.suma}: supera 1 y no se puede grabar.`); return; }
    const carga = modo === 'montos' ? { montos: vista.valores } : { factores: vista.valores };
    setGrabando(true);
    let idCopia = null;
    try {
      if (comoLocal) {
        idCopia = await copiarALocal(calificacion.id_calificacion);
        await modificarCalificacion(idCopia, carga);
        avisar('Versión local creada. La calificación oficial de la Bolsa no cambió.');
        onGrabada(idCopia);
      } else if (edicion) {
        await modificarCalificacion(calificacion.id_calificacion, carga);
        avisar('Calificación modificada y registrada en la bitácora.');
        onGrabada(calificacion.id_calificacion);
      } else {
        const id = await ingresarCalificacion({
          ejercicio: Number(datos.ejercicio), codigo_mercado: datos.codigo_mercado, instrumento: datos.instrumento,
          fecha_pago: datos.fecha_pago, secuencia_evento: Number(datos.secuencia_evento), descripcion: datos.descripcion.trim(),
          tipo_declaracion: datos.tipo_declaracion, fuente_ingreso: 'MANUAL', acogido_isfut: datos.acogido_isfut,
          ...(datos.valor_historico !== '' ? { valor_historico: normalizar(datos.valor_historico) } : {}),
          ...(datos.factor_actualizacion !== '' ? { factor_actualizacion: normalizar(datos.factor_actualizacion) } : {}),
        }, carga);
        avisar('Calificación grabada y registrada en la bitácora.');
        onGrabada(id);
      }
    } catch (err) {
      if (idCopia) { try { await eliminarCalificacion(idCopia); } catch { /* la copia queda visible y puede eliminarse */ } }
      setErrorGeneral(mensajeError(err, 'No se pudo grabar la calificación.'));
    } finally { setGrabando(false); }
  }

  const campo = (nombre, etiqueta, props = {}) => (
    <label className="campo">{etiqueta}
      <input value={datos[nombre]} onChange={cambiar(nombre)} aria-invalid={Boolean(erroresCampos[nombre])} {...props} />
      <span className="err-campo">{erroresCampos[nombre] ?? ''}</span>
    </label>
  );

  const listaValores = (desde, hastaN) => NUMEROS_FACTOR.filter((n) => n >= desde && n <= hastaN).map((n) => (
    <label className="campo" key={n} title={rotulo(n)}>
      {modo === 'montos' ? `Monto ${n}` : `Factor ${n}`}
      <input inputMode="decimal" placeholder={modo === 'montos' ? '0' : '0.00000000'}
        value={(modo === 'montos' ? montos[n] : factores[n]) ?? ''}
        onChange={(e) => (modo === 'montos' ? setMontos : setFactores)((m) => ({ ...m, [n]: e.target.value }))} />
    </label>
  ));

  const pie = paso === 1 ? (
    <>
      <button className="btn terciario" type="button" onClick={onCerrar}>Cancelar</button>
      <button className="btn primario" type="button" onClick={continuar} disabled={grabando}>{grabando ? 'Validando…' : 'Continuar'}</button>
    </>
  ) : (
    <>
      <button className="btn terciario" type="button" onClick={onCerrar} disabled={grabando}>Cancelar</button>
      {!edicion && <button className="btn" type="button" onClick={() => setPaso(1)} disabled={grabando}>Atrás</button>}
      <button className="btn primario" type="button" onClick={grabar} disabled={grabando || Boolean(vista.error) || vista.vacio || vista.excede}>
        {grabando ? 'Grabando…' : 'Grabar'}
      </button>
    </>
  );

  return (
    <Modal titulo={titulo} onCerrar={onCerrar} pie={pie} ancho="ancho" bloqueado={grabando}>
      <div className="pasos" aria-hidden="true">
        <div className={`paso ${paso === 1 ? 'activo' : ''}`}>1. Datos del evento</div>
        <div className={`paso ${paso === 2 ? 'activo' : ''}`}>2. Montos o factores</div>
      </div>
      {paso === 1 ? (
        <div className="rejilla">
          <label className="campo">Declaración jurada
            <select value={datos.tipo_declaracion} onChange={cambiar('tipo_declaracion')}>
              {Object.entries(DECLARACIONES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
            <span className="err-campo" />
          </label>
          <label className="campo">Mercado
            <select value={datos.codigo_mercado} onChange={cambiar('codigo_mercado')}>
              {mercados.filter((m) => m.activo).map((m) => <option key={m.codigo} value={m.codigo}>{m.codigo} · {m.nombre}</option>)}
            </select>
            <span className="err-campo" />
          </label>
          <label className="campo">Periodo comercial (ejercicio)
            <select value={datos.ejercicio} onChange={cambiar('ejercicio')} aria-invalid={Boolean(erroresCampos.ejercicio)}>
              {ejerciciosAbiertos.map((a) => <option key={a} value={a}>{a}</option>)}
            </select>
            <span className="err-campo">{erroresCampos.ejercicio ?? ''}</span>
          </label>
          {campo('instrumento', 'Instrumento (nemotécnico)', { maxLength: 30, 'data-autofocus': true, autoCapitalize: 'characters' })}
          {campo('fecha_pago', 'Fecha de pago (DD-MM-AAAA)', { placeholder: '05-05-2025', inputMode: 'numeric', maxLength: 10 })}
          {campo('secuencia_evento', 'Secuencia del evento', { placeholder: 'mayor a 10.000', inputMode: 'numeric', maxLength: 15 })}
          {campo('descripcion', 'Descripción', { maxLength: 200 })}
          {campo('valor_historico', 'Valor histórico (opcional)', { inputMode: 'decimal', placeholder: '0' })}
          {campo('factor_actualizacion', 'Factor de actualización (opcional)', { inputMode: 'decimal', placeholder: '0.00000000' })}
          <label className="check"><input type="checkbox" checked={datos.acogido_isfut} onChange={cambiar('acogido_isfut')} /> Acogido a ISFUT</label>
        </div>
      ) : (
        <>
          <p className="resumen-evento">
            <b>{datos.instrumento}</b> · {DECLARACIONES[datos.tipo_declaracion]} · {datos.codigo_mercado} · ejercicio {datos.ejercicio} ·
            pago {datos.fecha_pago} · secuencia {datos.secuencia_evento}
          </p>
          {comoLocal && <div className="alerta-info"><span>Se creará una versión <b>local</b> para su corredora. La calificación oficial de la Bolsa no cambia.</span></div>}
          <fieldset className="barra">
            <legend className="sr">Ingresar por</legend>
            <label className="check"><input type="radio" name="modo" value="montos" checked={modo === 'montos'} onChange={() => setModo('montos')} /> Por montos (convierte a factores)</label>
            <label className="check"><input type="radio" name="modo" value="factores" checked={modo === 'factores'} onChange={() => setModo('factores')} /> Por factores</label>
          </fieldset>
          <h3 className="subtitulo">Columnas 8 a 19 (montos o factores del certificado)</h3>
          <div className="rejilla4">{listaValores(8, 19)}</div>
          <details>
            <summary>Columnas 20 a 37 (créditos, tasas efectivas y devolución de capital)</summary>
            <div className="rejilla4">{listaValores(20, 37)}</div>
          </details>
          {vista.error && <div className="err-campo" role="alert">{vista.error}</div>}
          {vista.factores && (
            <>
              <div className="calc" aria-label="Factores resultantes">
                {Object.entries(vista.factores).map(([k, v]) => <div key={k}>F{k}: <b>{v}</b></div>)}
              </div>
              <div className={`suma ${vista.excede ? 'mal' : 'ok'}`} role="status">
                Suma de factores 8 a {hasta}: {vista.suma} {vista.excede ? '— supera 1: no se puede grabar' : '— válida (≤ 1)'}
              </div>
            </>
          )}
          <p className="nota">
            {modo === 'montos'
              ? `Conversión automática: Fi = Mi ÷ Σ(M8…M${hasta}) con 8 decimales exactos; los factores 8 a ${hasta} suman exactamente 1.`
              : `Regla: la suma de los factores 8 a ${hasta}, redondeada al 8.º decimal, no puede superar 1.`}
            {' '}Al grabar, la base de datos vuelve a calcular y validar.
          </p>
        </>
      )}
      {errorGeneral && <div className="alerta-error" role="alert">{errorGeneral}</div>}
    </Modal>
  );
}
