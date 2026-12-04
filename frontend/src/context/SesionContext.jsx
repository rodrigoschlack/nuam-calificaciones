// Estado de sesión: Supabase Auth (contraseña + TOTP), perfil de negocio y cierre por inactividad.
// El rol viene de app_metadata (solo el servidor puede escribirlo); user_metadata NUNCA se usa para autorizar.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { INACTIVIDAD_MS, ROLES_CON_MFA } from '../lib/constantes';

const SesionContext = createContext(null);

async function resolverEtapa(sesion) {
  if (!sesion) return { etapa: 'sin_sesion', perfil: null };
  const usuario = sesion.user;
  const rol = usuario.app_metadata?.rol;
  if (!rol) return { etapa: 'inactivo', perfil: null, motivo: 'La cuenta no tiene un perfil asignado.' };

  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  const requiereMfa = ROLES_CON_MFA.includes(rol);
  if (aal?.currentLevel !== 'aal2') {
    if (aal?.nextLevel === 'aal2') return { etapa: 'mfa_verificar', perfil: null };
    if (requiereMfa) return { etapa: 'mfa_inscribir', perfil: null };
  }
  const { data: perfil, error } = await supabase.from('perfiles')
    .select('id, nombre, correo, rol, id_corredor, activo, corredores(nombre)').eq('id', usuario.id).maybeSingle();
  if (error) throw error;
  if (!perfil || !perfil.activo) return { etapa: 'inactivo', perfil: null, motivo: 'La cuenta está desactivada. Contacte al administrador.' };
  return { etapa: 'lista', perfil };
}

export function SesionProvider({ children }) {
  const [estado, setEstado] = useState({ cargando: true, sesion: null, etapa: 'sin_sesion', perfil: null, motivo: '' });
  const temporizador = useRef(null);

  const actualizar = useCallback(async (sesion) => {
    try {
      const r = await resolverEtapa(sesion);
      if (r.etapa === 'inactivo') {
        await supabase.auth.signOut();
        setEstado({ cargando: false, sesion: null, etapa: 'sin_sesion', perfil: null, motivo: r.motivo });
        return;
      }
      setEstado({ cargando: false, sesion, etapa: r.etapa, perfil: r.perfil, motivo: '' });
    } catch {
      setEstado({ cargando: false, sesion: null, etapa: 'sin_sesion', perfil: null, motivo: 'No se pudo validar la sesión. Ingrese nuevamente.' });
    }
  }, []);

  useEffect(() => {
    if (!supabase) { setEstado((e) => ({ ...e, cargando: false })); return undefined; }
    let activo = true;
    supabase.auth.getSession().then(({ data }) => { if (activo) actualizar(data.session); });
    const { data: sub } = supabase.auth.onAuthStateChange((evento, sesion) => {
      // No llamar a Supabase dentro del callback (recomendación de supabase-js): se difiere.
      if (evento === 'SIGNED_OUT') {
        setEstado((e) => ({ ...e, cargando: false, sesion: null, etapa: 'sin_sesion', perfil: null }));
      } else if (evento === 'TOKEN_REFRESHED') {
        setEstado((e) => ({ ...e, sesion }));
      } else if (evento === 'SIGNED_IN' || evento === 'MFA_CHALLENGE_VERIFIED' || evento === 'USER_UPDATED') {
        setTimeout(() => { if (activo) actualizar(sesion); }, 0);
      }
    });
    return () => { activo = false; sub.subscription.unsubscribe(); };
  }, [actualizar]);

  const cerrarSesion = useCallback(async (motivo = '') => {
    await supabase.auth.signOut();
    setEstado({ cargando: false, sesion: null, etapa: 'sin_sesion', perfil: null, motivo });
  }, []);

  // Cierre por inactividad (15 min): protege equipos compartidos (Decreto 7, control de acceso)
  useEffect(() => {
    if (estado.etapa !== 'lista') return undefined;
    const reiniciar = () => {
      clearTimeout(temporizador.current);
      temporizador.current = setTimeout(() => cerrarSesion('Su sesión se cerró por 15 minutos de inactividad.'), INACTIVIDAD_MS);
    };
    const eventos = ['mousedown', 'keydown', 'touchstart', 'scroll'];
    eventos.forEach((e) => window.addEventListener(e, reiniciar, { passive: true }));
    reiniciar();
    return () => {
      clearTimeout(temporizador.current);
      eventos.forEach((e) => window.removeEventListener(e, reiniciar));
    };
  }, [estado.etapa, cerrarSesion]);

  const valor = useMemo(() => {
    const usuario = estado.sesion?.user ?? null;
    return {
      ...estado,
      usuario,
      rol: usuario?.app_metadata?.rol ?? null,
      idCorredor: usuario?.app_metadata?.id_corredor ?? null,
      recargar: () => supabase.auth.getSession().then(({ data }) => actualizar(data.session)),
      cerrarSesion,
      limpiarMotivo: () => setEstado((e) => ({ ...e, motivo: '' })),
    };
  }, [estado, actualizar, cerrarSesion]);

  return <SesionContext.Provider value={valor}>{children}</SesionContext.Provider>;
}

// eslint-disable-next-line react-refresh/only-export-components
export function useSesion() {
  const ctx = useContext(SesionContext);
  if (!ctx) throw new Error('useSesion debe usarse dentro de SesionProvider');
  return ctx;
}
