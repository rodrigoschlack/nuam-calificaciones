// Avisos breves (toasts) accesibles: role="status" con aria-live para lectores de pantalla.
import { createContext, useCallback, useContext, useMemo, useState } from 'react';

const AvisosContext = createContext(null);
let siguienteId = 1;

export function AvisosProvider({ children }) {
  const [avisos, setAvisos] = useState([]);
  const quitar = useCallback((id) => setAvisos((a) => a.filter((x) => x.id !== id)), []);
  const avisar = useCallback((texto, tipo = 'ok') => {
    const id = siguienteId++;
    setAvisos((a) => [...a.slice(-3), { id, texto, tipo }]);
    setTimeout(() => quitar(id), tipo === 'error' ? 8000 : 5000);
  }, [quitar]);
  const valor = useMemo(() => ({ avisar }), [avisar]);
  return (
    <AvisosContext.Provider value={valor}>
      {children}
      <div className="avisos" role="status" aria-live="polite">
        {avisos.map((a) => (
          <div key={a.id} className={`aviso ${a.tipo}`}>
            <span>{a.texto}</span>
            <button type="button" className="cerrar-aviso" aria-label="Cerrar aviso" onClick={() => quitar(a.id)}>×</button>
          </div>
        ))}
      </div>
    </AvisosContext.Provider>
  );
}

// eslint-disable-next-line react-refresh/only-export-components
export function useAvisos() {
  const ctx = useContext(AvisosContext);
  if (!ctx) throw new Error('useAvisos debe usarse dentro de AvisosProvider');
  return ctx;
}
