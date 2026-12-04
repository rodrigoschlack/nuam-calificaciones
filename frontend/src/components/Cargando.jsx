export default function Cargando({ texto = 'Cargando…', enLinea = false }) {
  return (
    <div className={enLinea ? 'cargando en-linea' : 'cargando'} role="status" aria-live="polite">
      <span className="giro" aria-hidden="true" />
      <span>{texto}</span>
    </div>
  );
}
