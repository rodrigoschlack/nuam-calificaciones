// Ventana modal accesible: foco inicial, Escape para cerrar, aria-modal y título asociado.
import { useEffect, useId, useRef } from 'react';

export default function Modal({ titulo, onCerrar, children, pie, ancho = 'normal', bloqueado = false }) {
  const id = useId();
  const caja = useRef(null);
  const cerrarRef = useRef(onCerrar);
  const bloqueadoRef = useRef(bloqueado);
  cerrarRef.current = onCerrar;
  bloqueadoRef.current = bloqueado;

  useEffect(() => {
    const anterior = document.activeElement;
    const el = caja.current?.querySelector('[data-autofocus], input:not([type=radio]), select, textarea, footer button');
    el?.focus();
    const tecla = (e) => { if (e.key === 'Escape' && !bloqueadoRef.current) cerrarRef.current(); };
    document.addEventListener('keydown', tecla);
    document.body.classList.add('sin-scroll');
    return () => {
      document.removeEventListener('keydown', tecla);
      document.body.classList.remove('sin-scroll');
      if (anterior instanceof HTMLElement) anterior.focus();
    };
  }, []);

  return (
    <div className="velo" role="presentation">
      <div className={`modal ${ancho}`} role="dialog" aria-modal="true" aria-labelledby={id} ref={caja}>
        <header>
          <h2 id={id}>{titulo}</h2>
          <button type="button" className="cerrar" aria-label="Cerrar" onClick={onCerrar} disabled={bloqueado}>×</button>
        </header>
        <div className="cuerpo">{children}</div>
        {pie && <footer>{pie}</footer>}
      </div>
    </div>
  );
}
