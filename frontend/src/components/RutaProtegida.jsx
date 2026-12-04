// Navegación por perfil. Si el perfil no puede ver la ruta, se registra el intento (evento de seguridad)
// y se vuelve al inicio. La protección real de los datos está en la base (RLS).
import { useEffect } from 'react';
import { Navigate, useLocation } from 'react-router-dom';
import { useSesion } from '../context/SesionContext';
import { registrarEventoSeguridad } from '../services/calificaciones';

export default function RutaProtegida({ roles, children }) {
  const { rol } = useSesion();
  const { pathname } = useLocation();
  const permitido = roles.includes(rol);
  useEffect(() => {
    if (!permitido) registrarEventoSeguridad('ACCESO_DENEGADO', { ruta: pathname });
  }, [permitido, pathname]);
  if (!permitido) return <Navigate to="/" replace state={{ denegado: pathname }} />;
  return children;
}
