export default function MensajeError({ texto, onReintentar }) {
  if (!texto) return null;
  return (
    <div className="alerta-error" role="alert">
      <span>{texto}</span>
      {onReintentar && <button type="button" className="btn peq" onClick={onReintentar}>Reintentar</button>}
    </div>
  );
}
