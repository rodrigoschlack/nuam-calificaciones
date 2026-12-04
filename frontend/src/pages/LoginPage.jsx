// Inicio de sesión: contraseña (Supabase Auth) y segundo factor TOTP obligatorio para Administrador y Auditor.
import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { useSesion } from '../context/SesionContext';
import { mensajeError } from '../lib/errores';
import Cargando from '../components/Cargando';

const CORREO_VALIDO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function FormularioClave() {
  const { motivo, limpiarMotivo } = useSesion();
  const [correo, setCorreo] = useState('');
  const [clave, setClave] = useState('');
  const [error, setError] = useState('');
  const [enviando, setEnviando] = useState(false);

  async function enviar(e) {
    e.preventDefault();
    limpiarMotivo();
    const c = correo.trim().toLowerCase();
    if (!CORREO_VALIDO.test(c)) { setError('Ingrese un correo válido.'); return; }
    if (!clave) { setError('Ingrese su contraseña.'); return; }
    setEnviando(true);
    setError('');
    const { error: err } = await supabase.auth.signInWithPassword({ email: c, password: clave });
    setEnviando(false);
    if (err) { setError(mensajeError(err, 'No se pudo iniciar sesión.')); setClave(''); }
  }

  return (
    <form onSubmit={enviar} noValidate aria-describedby="login-ayuda">
      <h2>Iniciar sesión</h2>
      {motivo && <div className="alerta-info" role="status">{motivo}</div>}
      <label className="campo">Correo
        <input type="email" autoComplete="username" value={correo} onChange={(e) => setCorreo(e.target.value)}
          aria-invalid={Boolean(error) && !CORREO_VALIDO.test(correo.trim())} maxLength={120} data-autofocus />
      </label>
      <label className="campo">Contraseña
        <input type="password" autoComplete="current-password" value={clave} onChange={(e) => setClave(e.target.value)} maxLength={72} />
      </label>
      <div className="err-campo" role="alert">{error}</div>
      <button className="btn primario" type="submit" disabled={enviando}>{enviando ? 'Verificando…' : 'Ingresar'}</button>
      <p className="nota" id="login-ayuda">
        Sin auto-registro: el Administrador Bolsa crea las cuentas. Administrador y Auditor usan además un código
        de 6 dígitos de una aplicación autenticadora (Google o Microsoft Authenticator).
      </p>
    </form>
  );
}

function CampoCodigo({ codigo, setCodigo }) {
  return (
    <label className="campo">Código de 6 dígitos
      <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={codigo} data-autofocus
        onChange={(e) => setCodigo(e.target.value.replace(/\D/g, '').slice(0, 6))} placeholder="000000" />
    </label>
  );
}

function VerificarMfa() {
  const { cerrarSesion, recargar } = useSesion();
  const [codigo, setCodigo] = useState('');
  const [error, setError] = useState('');
  const [enviando, setEnviando] = useState(false);

  async function verificar(e) {
    e.preventDefault();
    if (codigo.length !== 6) { setError('El código tiene 6 dígitos.'); return; }
    setEnviando(true); setError('');
    try {
      const { data, error: errF } = await supabase.auth.mfa.listFactors();
      if (errF) throw errF;
      const factor = data.totp.find((f) => f.status === 'verified');
      if (!factor) throw new Error('Sin factor');
      const { error: err } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code: codigo });
      if (err) throw err;
      await recargar();
    } catch (err) {
      setError(mensajeError(err, 'No se pudo verificar el código.'));
      setCodigo('');
    } finally { setEnviando(false); }
  }

  return (
    <form onSubmit={verificar} noValidate>
      <h2>Verificación en dos pasos</h2>
      <p>Su perfil requiere el código de 6 dígitos de su aplicación autenticadora.</p>
      <CampoCodigo codigo={codigo} setCodigo={setCodigo} />
      <div className="err-campo" role="alert">{error}</div>
      <button className="btn primario" type="submit" disabled={enviando}>{enviando ? 'Verificando…' : 'Verificar'}</button>
      <button className="btn terciario" type="button" onClick={() => cerrarSesion()}>Cancelar y salir</button>
    </form>
  );
}

function InscribirMfa() {
  const { cerrarSesion, recargar } = useSesion();
  const [factor, setFactor] = useState(null);
  const [codigo, setCodigo] = useState('');
  const [error, setError] = useState('');
  const [enviando, setEnviando] = useState(false);

  useEffect(() => {
    let vigente = true;
    (async () => {
      try {
        const { data: lista } = await supabase.auth.mfa.listFactors();
        for (const f of lista?.all ?? []) {
          if (f.status !== 'verified') await supabase.auth.mfa.unenroll({ factorId: f.id });
        }
        const { data, error: err } = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: `nuam-${Date.now()}` });
        if (err) throw err;
        if (vigente) setFactor(data);
      } catch (err) {
        if (vigente) setError(mensajeError(err, 'No se pudo preparar el segundo factor.'));
      }
    })();
    return () => { vigente = false; };
  }, []);

  async function confirmar(e) {
    e.preventDefault();
    if (codigo.length !== 6) { setError('El código tiene 6 dígitos.'); return; }
    setEnviando(true); setError('');
    const { error: err } = await supabase.auth.mfa.challengeAndVerify({ factorId: factor.id, code: codigo });
    setEnviando(false);
    if (err) { setError(mensajeError(err, 'Código incorrecto.')); setCodigo(''); return; }
    await recargar();
  }

  return (
    <form onSubmit={confirmar} noValidate>
      <h2>Active la verificación en dos pasos</h2>
      <p>Su perfil es privilegiado: antes de entrar debe registrar una aplicación autenticadora (una sola vez).</p>
      {!factor && !error && <Cargando texto="Preparando el código QR…" enLinea />}
      {factor && (
        <div className="mfa-qr">
          <img src={factor.totp.qr_code} alt="Código QR para la aplicación autenticadora" width="180" height="180" />
          <div>
            <ol>
              <li>Abra Google Authenticator o Microsoft Authenticator.</li>
              <li>Escanee el código QR (o ingrese la clave manual).</li>
              <li>Escriba el código de 6 dígitos que muestra la aplicación.</li>
            </ol>
            <p className="nota">Clave manual: <code className="clave-manual">{factor.totp.secret}</code></p>
          </div>
        </div>
      )}
      {factor && <CampoCodigo codigo={codigo} setCodigo={setCodigo} />}
      <div className="err-campo" role="alert">{error}</div>
      <button className="btn primario" type="submit" disabled={!factor || enviando}>{enviando ? 'Verificando…' : 'Activar y entrar'}</button>
      <button className="btn terciario" type="button" onClick={() => cerrarSesion()}>Cancelar y salir</button>
    </form>
  );
}

export default function LoginPage() {
  const { etapa } = useSesion();
  return (
    <main className="login" id="principal">
      <div className="caja">
        <div className="lado">
          <h1>Mantenedor de Calificaciones Tributarias</h1>
          <p>nuam Exchange · Gestión de factores 8 a 37 de las declaraciones juradas DJ 1948 y DJ 1922.</p>
          <ul className="lista-lado">
            <li>Ingreso manual por montos o por factores, con conversión exacta a 8 decimales.</li>
            <li>Carga masiva CSV con previsualización y validación antes de grabar.</li>
            <li>Bitácora inmutable por corredora y control de acceso por perfil.</li>
          </ul>
          <p className="nota-lado">Proyecto Integrado TIHV43 · INACAP Santiago Sur · Datos ficticios de demostración.</p>
        </div>
        {etapa === 'mfa_verificar' && <VerificarMfa />}
        {etapa === 'mfa_inscribir' && <InscribirMfa />}
        {etapa === 'sin_sesion' && <FormularioClave />}
      </div>
      <p className="pie-login"><Link to="/privacidad">Seguridad y privacidad de los datos</Link></p>
    </main>
  );
}
