// Administración (RF-23, RF-24): usuarios y perfiles (RBAC), periodos comerciales, parámetros y catálogos.
// Solo ADMIN_BOLSA con MFA. Crear o desactivar usuarios lo hace el servidor (Edge Function con clave de servicio).
import { useCallback, useEffect, useState } from 'react';
import Cargando from '../components/Cargando';
import MensajeError from '../components/MensajeError';
import Modal from '../components/Modal';
import { useAvisos } from '../context/AvisosContext';
import { useCatalogos } from '../context/CatalogosContext';
import { useSesion } from '../context/SesionContext';
import { ROLES } from '../lib/constantes';
import { mensajeError } from '../lib/errores';
import { cambiarEstadoUsuario, crearUsuario, leerCorredores, listarUsuarios, reiniciarMfa } from '../services/administracion';
import { actualizarParametro, cambiarPeriodo, crearPeriodo } from '../services/calificaciones';

const CORREO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const fecha = (v) => (v ? new Date(v).toLocaleString('es-CL', { dateStyle: 'short', timeStyle: 'short' }) : 'Nunca');

export function problemasClave(c) {
  const p = [];
  if (c.length < 12) p.push('12 caracteres o más');
  if (!/[a-z]/.test(c)) p.push('una minúscula');
  if (!/[A-Z]/.test(c)) p.push('una mayúscula');
  if (!/\d/.test(c)) p.push('un número');
  if (!/[^A-Za-z0-9]/.test(c)) p.push('un símbolo');
  return p;
}

function NuevoUsuario({ corredores, onCerrar, onCreado }) {
  const [u, setU] = useState({ nombre: '', correo: '', rol: 'CORREDOR', id_corredor: corredores[0]?.id_corredor ?? '', clave: '' });
  const [errores, setErrores] = useState({});
  const [error, setError] = useState('');
  const [enviando, setEnviando] = useState(false);
  const cambiar = (c) => (e) => setU((x) => ({ ...x, [c]: e.target.value }));

  async function enviar(e) {
    e.preventDefault();
    const er = {};
    if (u.nombre.trim().length < 3) er.nombre = 'Ingrese el nombre completo.';
    if (!CORREO.test(u.correo.trim())) er.correo = 'Correo no válido.';
    if (u.rol === 'CORREDOR' && !u.id_corredor) er.id_corredor = 'Elija la corredora.';
    const pc = problemasClave(u.clave);
    if (pc.length) er.clave = `La contraseña temporal necesita: ${pc.join(', ')}.`;
    setErrores(er);
    if (Object.keys(er).length) return;
    setEnviando(true); setError('');
    try {
      await crearUsuario({ nombre: u.nombre.trim(), correo: u.correo.trim().toLowerCase(), rol: u.rol,
        id_corredor: u.rol === 'CORREDOR' ? Number(u.id_corredor) : null, clave: u.clave });
      onCreado(u.correo.trim().toLowerCase());
    } catch (err) {
      setError(mensajeError(err, err.message || 'No se pudo crear el usuario.'));
    } finally { setEnviando(false); }
  }

  return (
    <Modal titulo="Crear usuario" onCerrar={onCerrar} bloqueado={enviando}
      pie={<>
        <button className="btn terciario" type="button" onClick={onCerrar} disabled={enviando}>Cancelar</button>
        <button className="btn primario" type="submit" form="f-usuario" disabled={enviando}>{enviando ? 'Creando…' : 'Crear usuario'}</button>
      </>}>
      <form id="f-usuario" onSubmit={enviar} noValidate className="rejilla dos-col">
        <label className="campo">Nombre completo<input value={u.nombre} onChange={cambiar('nombre')} maxLength={100} aria-invalid={Boolean(errores.nombre)} data-autofocus /><span className="err-campo">{errores.nombre}</span></label>
        <label className="campo">Correo<input type="email" value={u.correo} onChange={cambiar('correo')} maxLength={120} aria-invalid={Boolean(errores.correo)} /><span className="err-campo">{errores.correo}</span></label>
        <label className="campo">Perfil
          <select value={u.rol} onChange={cambiar('rol')}>{Object.entries(ROLES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
          <span className="err-campo" />
        </label>
        {u.rol === 'CORREDOR' && (
          <label className="campo">Corredora
            <select value={u.id_corredor} onChange={cambiar('id_corredor')} aria-invalid={Boolean(errores.id_corredor)}>
              {corredores.filter((c) => c.activo).map((c) => <option key={c.id_corredor} value={c.id_corredor}>{c.nombre}</option>)}
            </select>
            <span className="err-campo">{errores.id_corredor}</span>
          </label>
        )}
        <label className="campo">Contraseña temporal<input type="password" autoComplete="new-password" value={u.clave} onChange={cambiar('clave')} maxLength={72} aria-invalid={Boolean(errores.clave)} /><span className="err-campo">{errores.clave}</span></label>
      </form>
      <p className="nota">El perfil y la corredora se guardan en <code>app_metadata</code> desde el servidor: el usuario no puede cambiarlos.
        {u.rol !== 'CORREDOR' && ' Este perfil deberá activar la verificación en dos pasos en su primer ingreso.'}</p>
      <MensajeError texto={error} />
    </Modal>
  );
}

export default function AdministracionPage() {
  const { usuario } = useSesion();
  const { avisar } = useAvisos();
  const cat = useCatalogos();
  const [usuarios, setUsuarios] = useState({ cargando: true, data: [], error: '' });
  const [corredores, setCorredores] = useState([]);
  const [modal, setModal] = useState(null);
  const [ocupado, setOcupado] = useState('');
  const [nuevoAnio, setNuevoAnio] = useState('');
  const [maxFilas, setMaxFilas] = useState('');

  const cargarUsuarios = useCallback(async () => {
    setUsuarios((u) => ({ ...u, cargando: true, error: '' }));
    try { setUsuarios({ cargando: false, data: (await listarUsuarios()).usuarios, error: '' }); }
    catch (err) { setUsuarios({ cargando: false, data: [], error: mensajeError(err, err.message || 'No se pudo cargar la lista de usuarios.') }); }
  }, []);
  useEffect(() => { cargarUsuarios(); leerCorredores().then(setCorredores).catch(() => setCorredores([])); }, [cargarUsuarios]);
  useEffect(() => { setMaxFilas(String(cat.maxFilas)); }, [cat.maxFilas]);

  async function accion(clave, fn, exito) {
    setOcupado(clave);
    try { await fn(); avisar(exito); } catch (err) { avisar(mensajeError(err, err.message || 'No se pudo completar la acción.'), 'error'); }
    finally { setOcupado(''); setModal(null); }
  }

  return (
    <main id="principal">
      <h1>Administración</h1>
      <p className="sub">Usuarios y perfiles (control de acceso por rol), periodos comerciales, parámetros y catálogos. No hay auto-registro: el administrador crea cada cuenta.</p>

      <section className="panel">
        <div className="barra"><h2 className="sin-margen">Usuarios y perfiles</h2><span className="sep" />
          <button className="btn primario" type="button" onClick={() => setModal({ tipo: 'nuevo' })}>Crear usuario</button>
          <button className="btn terciario" type="button" onClick={cargarUsuarios} disabled={usuarios.cargando}>Actualizar</button>
        </div>
        {usuarios.cargando ? <Cargando texto="Cargando usuarios…" enLinea /> : usuarios.error ? <MensajeError texto={usuarios.error} onReintentar={cargarUsuarios} /> : (
          <div className="grilla compacta"><table>
            <thead><tr><th scope="col">Nombre</th><th scope="col">Correo</th><th scope="col">Perfil</th><th scope="col">Organización</th><th scope="col">MFA</th><th scope="col">Último acceso</th><th scope="col">Estado</th><th scope="col">Acciones</th></tr></thead>
            <tbody>{usuarios.data.map((x) => (
              <tr key={x.id}>
                <td>{x.nombre}</td><td>{x.correo}</td><td>{ROLES[x.rol]}</td><td>{x.corredora ?? (x.rol === 'AUDITOR' ? 'Auditoría nuam' : 'Bolsa (nuam)')}</td>
                <td>{x.mfa ? <span className="chip ok">Activa</span> : x.rol === 'CORREDOR' ? <span className="chip">Opcional</span> : <span className="chip alerta">Pendiente</span>}</td>
                <td>{fecha(x.ultimo_acceso)}</td>
                <td>{x.activo ? <span className="chip ok">Activo</span> : <span className="chip alerta">Desactivado</span>}</td>
                <td className="acciones-fila">
                  {x.id !== usuario.id && (
                    <button className="btn peq" type="button" disabled={Boolean(ocupado)}
                      onClick={() => setModal({ tipo: 'estado', u: x })}>{x.activo ? 'Desactivar' : 'Activar'}</button>
                  )}
                  {x.mfa && x.id !== usuario.id && (
                    <button className="btn peq terciario" type="button" disabled={Boolean(ocupado)} onClick={() => setModal({ tipo: 'mfa', u: x })}>Reiniciar MFA</button>
                  )}
                  {x.id === usuario.id && <span className="nota">(usted)</span>}
                </td>
              </tr>))}
            </tbody>
          </table></div>
        )}
        <p className="nota">Un usuario con actividad no se borra: se desactiva (pierde el acceso de inmediato, también en la base de datos). La bitácora conserva su historial.</p>
      </section>

      <div className="dos">
        <section className="panel">
          <h2>Periodos comerciales</h2>
          <div className="grilla compacta"><table>
            <thead><tr><th scope="col">Ejercicio</th><th scope="col">Estado</th><th scope="col">Acción</th></tr></thead>
            <tbody>{cat.periodos.map((p) => (
              <tr key={p.ejercicio}><td>{p.ejercicio}</td>
                <td>{p.abierto ? <span className="chip ok">Abierto</span> : <span className="chip alerta">Cerrado</span>}</td>
                <td><button className="btn peq" type="button" disabled={Boolean(ocupado)}
                  onClick={() => accion(`p${p.ejercicio}`, async () => { await cambiarPeriodo(p.ejercicio, !p.abierto); await cat.recargar(); },
                    `Periodo ${p.ejercicio} ${p.abierto ? 'cerrado' : 'abierto'}.`)}>{p.abierto ? 'Cerrar' : 'Abrir'}</button></td>
              </tr>))}
            </tbody>
          </table></div>
          <form className="barra" onSubmit={(e) => {
            e.preventDefault();
            const a = Number(nuevoAnio);
            if (!/^\d{4}$/.test(nuevoAnio) || a < 2000 || a > 2100) { avisar('Ingrese un año entre 2000 y 2100.', 'error'); return; }
            accion('nuevo', async () => { await crearPeriodo(a); await cat.recargar(); setNuevoAnio(''); }, `Periodo ${a} creado y abierto.`);
          }}>
            <label className="campo en-linea">Nuevo ejercicio<input value={nuevoAnio} onChange={(e) => setNuevoAnio(e.target.value.replace(/\D/g, '').slice(0, 4))} inputMode="numeric" placeholder="2027" /></label>
            <button className="btn" type="submit" disabled={Boolean(ocupado)}>Agregar</button>
          </form>
        </section>

        <section className="panel">
          <h2>Parámetros de negocio</h2>
          <dl className="ficha">
            <div><dt>Factores que suman ≤ 1</dt><dd>8 a {cat.hasta} <span className="chip ok">confirmado</span></dd></div>
            <div><dt>Base de la conversión</dt><dd>Σ montos 8 a {cat.hasta}, 8 decimales (resto mayor)</dd></div>
          </dl>
          <form className="barra" onSubmit={(e) => {
            e.preventDefault();
            const n = Number(maxFilas);
            if (!Number.isInteger(n) || n < 1 || n > 10000) { avisar('El máximo de filas debe estar entre 1 y 10.000.', 'error'); return; }
            accion('param', async () => { await actualizarParametro('max_filas_csv', n); await cat.recargar(); }, 'Parámetro actualizado; el cambio quedó en la bitácora.');
          }}>
            <label className="campo en-linea">Máximo de filas por archivo CSV<input value={maxFilas} onChange={(e) => setMaxFilas(e.target.value.replace(/\D/g, '').slice(0, 5))} inputMode="numeric" /></label>
            <button className="btn" type="submit" disabled={Boolean(ocupado)}>Guardar</button>
          </form>
          <p className="nota">Último cambio de parámetros: {cat.parametros.map((p) => `${p.clave} (${p.perfiles?.nombre ?? 'carga inicial'}, ${fecha(p.actualizado_en)})`).join(' · ')}</p>
          <h2>Mercados y corredoras</h2>
          <ul className="lista-simple">
            {cat.mercados.map((m) => <li key={m.codigo}><b>{m.codigo}</b> · {m.nombre}</li>)}
            {corredores.map((c) => <li key={c.id_corredor}><b>{c.rut_corredor}</b> · {c.nombre}</li>)}
          </ul>
        </section>
      </div>

      {modal?.tipo === 'nuevo' && (
        <NuevoUsuario corredores={corredores} onCerrar={() => setModal(null)}
          onCreado={(correo) => { setModal(null); avisar(`Usuario ${correo} creado. Entréguele la contraseña temporal por un canal seguro.`); cargarUsuarios(); }} />
      )}
      {modal?.tipo === 'estado' && (
        <Modal titulo={modal.u.activo ? 'Desactivar usuario' : 'Activar usuario'} onCerrar={() => setModal(null)} bloqueado={Boolean(ocupado)}
          pie={<>
            <button className="btn terciario" type="button" onClick={() => setModal(null)} disabled={Boolean(ocupado)}>Cancelar</button>
            <button className="btn primario" type="button" disabled={Boolean(ocupado)}
              onClick={() => accion('estado', async () => { await cambiarEstadoUsuario(modal.u.id, !modal.u.activo); await cargarUsuarios(); },
                `Usuario ${modal.u.activo ? 'desactivado' : 'activado'}.`)}>{modal.u.activo ? 'Desactivar' : 'Activar'}</button>
          </>}>
          <p>{modal.u.activo
            ? <>¿Desactivar a <b>{modal.u.nombre}</b>? No podrá iniciar sesión y, si tiene una sesión abierta, la base de datos deja de entregarle datos de inmediato.</>
            : <>¿Activar nuevamente a <b>{modal.u.nombre}</b>?</>}</p>
        </Modal>
      )}
      {modal?.tipo === 'mfa' && (
        <Modal titulo="Reiniciar verificación en dos pasos" onCerrar={() => setModal(null)} bloqueado={Boolean(ocupado)}
          pie={<>
            <button className="btn terciario" type="button" onClick={() => setModal(null)} disabled={Boolean(ocupado)}>Cancelar</button>
            <button className="btn primario" type="button" disabled={Boolean(ocupado)}
              onClick={() => accion('mfa', async () => { await reiniciarMfa(modal.u.id); await cargarUsuarios(); }, 'Segundo factor reiniciado.')}>Reiniciar</button>
          </>}>
          <p>Use esta opción si <b>{modal.u.nombre}</b> perdió su teléfono. En su próximo ingreso deberá registrar de nuevo su aplicación autenticadora.</p>
        </Modal>
      )}
    </main>
  );
}
