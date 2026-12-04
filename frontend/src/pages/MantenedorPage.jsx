// Mantenedor (HU-01, HU-02, HU-03, HU-05): consulta con filtros, ingreso, modificación, versión local y eliminación.
import { useCallback, useEffect, useState } from 'react';
import { useLocation } from 'react-router-dom';
import FiltrosCalificaciones, { FILTROS_INICIALES } from '../components/FiltrosCalificaciones';
import GrillaCalificaciones from '../components/GrillaCalificaciones';
import VentanaCalificacion from '../components/VentanaCalificacion';
import DetalleCalificacion from '../components/DetalleCalificacion';
import Modal from '../components/Modal';
import Cargando from '../components/Cargando';
import MensajeError from '../components/MensajeError';
import { useSesion } from '../context/SesionContext';
import { useAvisos } from '../context/AvisosContext';
import { buscarCalificaciones, eliminarCalificacion, TAMANO_PAGINA } from '../services/calificaciones';
import { mensajeError } from '../lib/errores';

const horaActual = () => new Date().toLocaleTimeString('es-CL', { hour12: false });

export default function MantenedorPage() {
  const { rol, idCorredor, perfil } = useSesion();
  const { avisar } = useAvisos();
  const { state } = useLocation();
  const [filtros, setFiltros] = useState(FILTROS_INICIALES);
  const [pagina, setPagina] = useState(0);
  const [resultado, setResultado] = useState({ data: [], count: 0 });
  const [cargando, setCargando] = useState(true);
  const [error, setError] = useState('');
  const [consultado, setConsultado] = useState('');
  const [seleccion, setSeleccion] = useState(null);
  const [ventana, setVentana] = useState(null); // {tipo: 'ingresar'|'modificar'|'local'|'confirmarLocal'|'eliminar'|'detalle', c}
  const [eliminando, setEliminando] = useState(false);

  const auditor = rol === 'AUDITOR';
  const buscar = useCallback(async (f, p) => {
    setCargando(true); setError('');
    try {
      const r = await buscarCalificaciones({ ...f, pagina: p, todasLasVersiones: auditor });
      setResultado(r); setConsultado(horaActual());
    } catch (err) {
      setError(mensajeError(err, 'No se pudieron cargar las calificaciones.'));
    } finally { setCargando(false); }
  }, [auditor]);

  useEffect(() => { buscar(filtros, pagina); }, [buscar, filtros, pagina]);
  useEffect(() => { if (state?.denegado) avisar('Su perfil no tiene acceso a esa sección. El intento quedó registrado.', 'error'); }, [state, avisar]);

  const sel = resultado.data.find((c) => c.id_calificacion === seleccion) ?? null;
  const puedeEscribir = (c) => (rol === 'CORREDOR' ? c.origen === 'CORREDOR' && c.id_corredor === idCorredor
    : rol === 'ADMIN_BOLSA' ? c.origen === 'BOLSA' : false);

  function modificar() {
    if (!sel) return;
    if (rol === 'CORREDOR' && sel.origen === 'BOLSA') setVentana({ tipo: 'confirmarLocal', c: sel });
    else if (puedeEscribir(sel)) setVentana({ tipo: 'modificar', c: sel });
    else avisar('No tiene permiso para modificar esta calificación.', 'error');
  }

  async function eliminar() {
    setEliminando(true);
    try {
      await eliminarCalificacion(ventana.c.id_calificacion);
      avisar('Calificación eliminada. La bitácora guardó los valores anteriores.');
      setVentana(null); setSeleccion(null);
      buscar(filtros, pagina);
    } catch (err) {
      avisar(mensajeError(err, 'No se pudo eliminar.'), 'error');
    } finally { setEliminando(false); }
  }

  const alGrabar = (id) => { setVentana(null); setSeleccion(id); buscar(filtros, pagina); };
  const totalPaginas = Math.max(1, Math.ceil(resultado.count / TAMANO_PAGINA));
  const desde = resultado.count ? pagina * TAMANO_PAGINA + 1 : 0;
  const hasta = Math.min(resultado.count, (pagina + 1) * TAMANO_PAGINA);

  return (
    <main id="principal">
      <h1>{auditor ? 'Consulta de calificaciones' : 'Mantenedor de calificaciones'}</h1>
      <p className="sub">
        {rol === 'CORREDOR' && <>Ve las calificaciones oficiales de la Bolsa y las de <b>{perfil?.corredores?.nombre}</b>; las suyas tienen prioridad sobre las de la Bolsa.</>}
        {rol === 'ADMIN_BOLSA' && 'Ve y mantiene las calificaciones oficiales de la Bolsa (DJ 1948 y DJ 1922).'}
        {auditor && 'Consulta en solo lectura de todas las calificaciones y de todas sus versiones.'}
      </p>
      <FiltrosCalificaciones iniciales={filtros} cargando={cargando}
        onBuscar={(f) => { setSeleccion(null); setPagina(0); setFiltros(f); if (f === filtros) buscar(f, 0); }} />

      <div className="barra" role="toolbar" aria-label="Acciones sobre calificaciones">
        {!auditor && <button className="btn primario" type="button" onClick={() => setVentana({ tipo: 'ingresar' })}>Ingresar</button>}
        {!auditor && <button className="btn" type="button" disabled={!sel} onClick={modificar}>Modificar</button>}
        {!auditor && <button className="btn" type="button" disabled={!sel || !puedeEscribir(sel)} onClick={() => setVentana({ tipo: 'eliminar', c: sel })}>Eliminar</button>}
        <button className="btn" type="button" disabled={!sel} onClick={() => setVentana({ tipo: 'detalle', c: sel })}>Ver detalle</button>
        {auditor && <span className="chip">Solo lectura</span>}
        <span className="sep" />
        <span className="nota" aria-live="polite">
          {cargando ? 'Consultando…' : `${desde}–${hasta} de ${resultado.count}`}{consultado && ` · consultado a las ${consultado}`}
        </span>
        <button className="btn terciario" type="button" onClick={() => buscar(filtros, pagina)} disabled={cargando}
          title="La grilla no cambia sola: se consulta al buscar, al grabar o con este botón">Actualizar</button>
      </div>

      <MensajeError texto={error} onReintentar={() => buscar(filtros, pagina)} />
      {cargando && !resultado.data.length ? <Cargando texto="Cargando calificaciones…" /> : (
        <div className={cargando ? 'atenuado' : ''} aria-busy={cargando}>
          <GrillaCalificaciones filas={resultado.data} seleccion={seleccion} onSeleccionar={setSeleccion}
            onAbrir={(c) => { setSeleccion(c.id_calificacion); setVentana({ tipo: 'detalle', c }); }} mostrarCorredora={auditor} />
        </div>
      )}
      <div className="paginacion">
        <button className="btn peq" type="button" disabled={pagina === 0 || cargando} onClick={() => setPagina((p) => p - 1)}>Anterior</button>
        <span>Página {pagina + 1} de {totalPaginas}</span>
        <button className="btn peq" type="button" disabled={pagina + 1 >= totalPaginas || cargando} onClick={() => setPagina((p) => p + 1)}>Siguiente</button>
      </div>
      <p className="nota">Seleccione una fila con clic o barra espaciadora; Enter o doble clic abre el detalle. Desplace la grilla para ver los factores 20 a 37.</p>

      {ventana?.tipo === 'ingresar' && <VentanaCalificacion onCerrar={() => setVentana(null)} onGrabada={alGrabar} />}
      {ventana?.tipo === 'modificar' && <VentanaCalificacion calificacion={ventana.c} onCerrar={() => setVentana(null)} onGrabada={alGrabar} />}
      {ventana?.tipo === 'local' && <VentanaCalificacion calificacion={ventana.c} comoLocal onCerrar={() => setVentana(null)} onGrabada={alGrabar} />}
      {ventana?.tipo === 'detalle' && <DetalleCalificacion calificacion={ventana.c} onCerrar={() => setVentana(null)} />}
      {ventana?.tipo === 'confirmarLocal' && (
        <Modal titulo="Modificar una calificación de la Bolsa" onCerrar={() => setVentana(null)}
          pie={<>
            <button className="btn terciario" type="button" onClick={() => setVentana(null)}>Cancelar</button>
            <button className="btn primario" type="button" onClick={() => setVentana({ tipo: 'local', c: ventana.c })}>Crear versión local y editar</button>
          </>}>
          <p>La calificación <b>{ventana.c.instrumento}</b> es oficial de la Bolsa. Se creará una <b>versión local</b> solo para su corredora;
            la oficial no cambia y los demás corredores la siguen viendo igual.</p>
        </Modal>
      )}
      {ventana?.tipo === 'eliminar' && (
        <Modal titulo="Eliminar calificación" onCerrar={() => setVentana(null)} bloqueado={eliminando}
          pie={<>
            <button className="btn terciario" type="button" onClick={() => setVentana(null)} disabled={eliminando}>Cancelar</button>
            <button className="btn primario" type="button" onClick={eliminar} disabled={eliminando}>{eliminando ? 'Eliminando…' : 'Eliminar'}</button>
          </>}>
          <p>¿Eliminar <b>{ventana.c.instrumento}</b> (secuencia {ventana.c.secuencia_evento}, ejercicio {ventana.c.ejercicio})?
            La acción queda registrada en la bitácora con los valores anteriores y no se puede deshacer.</p>
        </Modal>
      )}
    </main>
  );
}
