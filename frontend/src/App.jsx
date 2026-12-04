// Rutas por perfil (RBAC en la interfaz). La autorización real de los datos está en la base (RLS).
import { Navigate, Route, Routes } from 'react-router-dom';
import { useSesion } from './context/SesionContext';
import { CatalogosProvider, useCatalogos } from './context/CatalogosContext';
import Encabezado from './components/Encabezado';
import RutaProtegida from './components/RutaProtegida';
import Cargando from './components/Cargando';
import MensajeError from './components/MensajeError';
import LoginPage from './pages/LoginPage';
import MantenedorPage from './pages/MantenedorPage';
import CargaMasivaPage from './pages/CargaMasivaPage';
import BitacoraPage from './pages/BitacoraPage';
import AdministracionPage from './pages/AdministracionPage';
import PrivacidadPage from './pages/PrivacidadPage';
import { configuracionCompleta } from './lib/supabase';

function AreaPrivada() {
  const { cargando, error, recargar } = useCatalogos();
  if (cargando) return <Cargando texto="Preparando el mantenedor…" />;
  if (error) return <main id="principal"><MensajeError texto={error} onReintentar={recargar} /></main>;
  return (
    <Routes>
      <Route path="/" element={<MantenedorPage />} />
      <Route path="/carga" element={<RutaProtegida roles={['CORREDOR', 'ADMIN_BOLSA']}><CargaMasivaPage /></RutaProtegida>} />
      <Route path="/bitacora" element={<RutaProtegida roles={['CORREDOR', 'AUDITOR', 'ADMIN_BOLSA']}><BitacoraPage /></RutaProtegida>} />
      <Route path="/administracion" element={<RutaProtegida roles={['ADMIN_BOLSA']}><AdministracionPage /></RutaProtegida>} />
      <Route path="/privacidad" element={<PrivacidadPage />} />
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}

export default function App() {
  const { cargando, etapa } = useSesion();
  if (!configuracionCompleta) {
    return <main id="principal" className="publica"><MensajeError texto="Falta configurar VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY (ver README)." /></main>;
  }
  if (cargando) return <Cargando texto="Verificando la sesión…" />;
  if (etapa !== 'lista') {
    return (
      <Routes>
        <Route path="/privacidad" element={<PrivacidadPage />} />
        <Route path="*" element={<LoginPage />} />
      </Routes>
    );
  }
  return (
    <CatalogosProvider>
      <a className="skip" href="#principal">Saltar al contenido</a>
      <Encabezado />
      <AreaPrivada />
    </CatalogosProvider>
  );
}
