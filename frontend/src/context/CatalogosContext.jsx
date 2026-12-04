// Catálogos (mercados, periodos, rótulos de factores) y parámetros de negocio, leídos una vez por sesión.
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import { leerCatalogos } from '../services/calificaciones';
import { mensajeError } from '../lib/errores';

const CatalogosContext = createContext(null);

export function CatalogosProvider({ children }) {
  const [estado, setEstado] = useState({ cargando: true, error: '', mercados: [], periodos: [], parametros: [], factores: [] });
  const cargar = useCallback(async () => {
    setEstado((e) => ({ ...e, cargando: true, error: '' }));
    try {
      const datos = await leerCatalogos();
      setEstado({ cargando: false, error: '', ...datos });
    } catch (err) {
      setEstado((e) => ({ ...e, cargando: false, error: mensajeError(err, 'No se pudieron leer los catálogos.') }));
    }
  }, []);
  useEffect(() => { cargar(); }, [cargar]);

  const valor = useMemo(() => {
    const parametro = (clave, defecto) => {
      const p = estado.parametros.find((x) => x.clave === clave);
      return p ? Number(p.valor) : defecto;
    };
    return {
      ...estado,
      recargar: cargar,
      hasta: parametro('suma_factores_hasta', 16),
      maxFilas: parametro('max_filas_csv', 10000),
      ejerciciosAbiertos: estado.periodos.filter((p) => p.abierto).map((p) => p.ejercicio),
      rotulo: (n) => estado.factores.find((f) => f.numero === n)?.rotulo ?? '',
    };
  }, [estado, cargar]);
  return <CatalogosContext.Provider value={valor}>{children}</CatalogosContext.Provider>;
}

// eslint-disable-next-line react-refresh/only-export-components
export function useCatalogos() {
  const ctx = useContext(CatalogosContext);
  if (!ctx) throw new Error('useCatalogos debe usarse dentro de CatalogosProvider');
  return ctx;
}
