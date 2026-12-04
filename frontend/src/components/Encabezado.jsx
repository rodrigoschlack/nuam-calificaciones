import { NavLink } from 'react-router-dom';
import { useSesion } from '../context/SesionContext';
import { MENU, ROLES } from '../lib/constantes';

export default function Encabezado() {
  const { rol, perfil, cerrarSesion } = useSesion();
  const organizacion = perfil?.corredores?.nombre ?? (rol === 'AUDITOR' ? 'Auditoría nuam' : 'Bolsa (nuam)');
  return (
    <header className="top">
      <div className="marca">nuam · Calificaciones<small>Mantenedor tributario</small></div>
      <nav className="menu" aria-label="Menú principal">
        {(MENU[rol] ?? []).map(([ruta, texto]) => (
          <NavLink key={ruta} to={ruta} end={ruta === '/'}>{texto}</NavLink>
        ))}
      </nav>
      <div className="usuario">
        <span className="nombre" title={perfil?.correo ?? ''}>{perfil?.nombre}</span>
        <span className="rol" title={organizacion}>{ROLES[rol]}</span>
        <button type="button" onClick={() => cerrarSesion()}>Salir</button>
      </div>
    </header>
  );
}
