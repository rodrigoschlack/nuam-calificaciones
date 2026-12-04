// Seguridad y privacidad: cómo el sistema cumple OWASP, Ley 19.628, Ley 21.663 y el Decreto N° 7 (pauta EV3 pilar 04).
import { Link } from 'react-router-dom';
import { useSesion } from '../context/SesionContext';

const CONTROLES = [
  ['A01 Control de acceso roto', 'Políticas RLS en las 11 tablas, por perfil y por corredora; la interfaz solo ordena el menú. Un perfil desactivado pierde el acceso en la base aunque su token siga vigente.'],
  ['A02 Fallas criptográficas', 'HTTPS obligatorio (HSTS); contraseñas con hash en Supabase Auth; ninguna clave secreta en el navegador ni en el repositorio.'],
  ['A03 Inyección', 'Consultas parametrizadas (PostgREST y funciones con search_path vacío); sin SQL concatenado; neutralización de fórmulas en CSV.'],
  ['A04 Diseño inseguro', 'Carga «previsualizar y confirmar», todo o nada en una transacción; reglas de negocio en la base (CHECK, FK, triggers).'],
  ['A05 Configuración', 'Cabeceras CSP, X-Frame-Options DENY, nosniff, Referrer-Policy y Permissions-Policy; Realtime desactivado; sin auto-registro.'],
  ['A07 Autenticación', 'Supabase Auth con límite de intentos; MFA TOTP obligatoria para Administrador y Auditor (exigida también en la base con aal2); cierre por 15 minutos de inactividad.'],
  ['A08 Integridad', 'Bitácora de solo agregado: ni el dueño de la base puede editarla, borrarla ni vaciarla (no repudio).'],
  ['A09 Registro y monitoreo', 'Bitácora por corredora con usuario, fecha-hora y tipo de modificación; eventos de seguridad (accesos denegados, cargas con error).'],
];

export default function PrivacidadPage() {
  const { etapa } = useSesion();
  return (
    <main id="principal" className={etapa === 'lista' ? '' : 'publica'}>
      {etapa !== 'lista' && <p><Link to="/">← Volver al inicio de sesión</Link></p>}
      <h1>Seguridad y privacidad de los datos</h1>
      <p className="sub">Cómo el Mantenedor de Calificaciones Tributarias protege la información de nuam y de cada corredora.</p>

      <div className="dos">
        <section className="panel">
          <h2>Ley N° 19.628 · Protección de la vida privada</h2>
          <ul>
            <li><b>Finalidad:</b> solo se tratan los datos necesarios para mantener calificaciones tributarias (nombre, correo y perfil de los usuarios; datos de instrumentos, no de inversionistas).</li>
            <li><b>Minimización:</b> no se guardan RUT de personas naturales ni datos sensibles; los datos de ejemplo son ficticios.</li>
            <li><b>Seguridad y reserva:</b> cada corredora ve solo su información; el acceso se registra y puede auditarse.</li>
            <li><b>Calidad de los datos:</b> validaciones en el formulario y en la base impiden datos incompletos o inconsistentes.</li>
            <li><b>Derechos del titular:</b> el usuario puede solicitar al administrador la corrección de su nombre o correo, o la desactivación de su cuenta.</li>
          </ul>
          <p className="nota">La Ley N° 21.719 moderniza la Ley 19.628; su entrada en vigencia fue postergada por la Ley N° 21.855 (Diario Oficial del 23-11-2026) hasta el 15 de octubre de 2027. El diseño ya aplica sus principios de responsabilidad proactiva y seguridad.</p>
        </section>
        <section className="panel">
          <h2>Ley N° 21.663 Marco de Ciberseguridad y Decreto N° 7</h2>
          <ul>
            <li><b>Confidencialidad, integridad y disponibilidad:</b> RLS por perfil y corredora, reglas de integridad en la base y despliegue en servicios administrados con respaldo (Supabase y Vercel).</li>
            <li><b>Gestión de incidentes:</b> eventos de seguridad y bitácora con fecha y hora permiten detectar, investigar y reportar un incidente a la ANCI dentro de los plazos del reglamento de reporte.</li>
            <li><b>Control de acceso (Decreto N° 7, norma técnica de seguridad de la información):</b> cuentas nominativas creadas por el administrador, mínimo privilegio, segundo factor para perfiles privilegiados y desactivación inmediata.</li>
            <li><b>Trazabilidad:</b> cada cambio guarda quién, cuándo, desde qué corredora y el valor anterior y nuevo.</li>
          </ul>
        </section>
      </div>

      <section className="panel">
        <h2>Controles OWASP Top 10 aplicados</h2>
        <div className="grilla compacta"><table>
          <thead><tr><th scope="col">Riesgo</th><th scope="col">Control en este sistema</th></tr></thead>
          <tbody>{CONTROLES.map(([r, c]) => <tr key={r}><td><b>{r}</b></td><td className="ajustable">{c}</td></tr>)}</tbody>
        </table></div>
      </section>
      <section className="panel">
        <h2>Perfiles (control de acceso por rol)</h2>
        <div className="grilla compacta"><table>
          <thead><tr><th scope="col">Perfil</th><th scope="col">Puede</th><th scope="col">No puede</th></tr></thead>
          <tbody>
            <tr><td><b>Corredor de Bolsa</b></td><td className="ajustable">Ver calificaciones de la Bolsa y de su corredora; ingresar, modificar, eliminar y cargar las de su corredora; crear versiones locales; ver la bitácora de su corredora.</td><td className="ajustable">Modificar datos de la Bolsa o de otra corredora; administrar usuarios o parámetros.</td></tr>
            <tr><td><b>Administrador Bolsa</b></td><td className="ajustable">Mantener y publicar calificaciones oficiales; administrar usuarios, periodos y parámetros; ver toda la bitácora. Requiere MFA.</td><td className="ajustable">Ver o modificar datos locales de las corredoras; editar la bitácora.</td></tr>
            <tr><td><b>Auditor</b></td><td className="ajustable">Consultar todo en solo lectura, incluida la bitácora y los eventos de seguridad. Requiere MFA.</td><td className="ajustable">Crear, modificar o eliminar datos.</td></tr>
          </tbody>
        </table></div>
      </section>
    </main>
  );
}
