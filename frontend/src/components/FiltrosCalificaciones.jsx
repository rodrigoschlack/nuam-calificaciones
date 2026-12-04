import { useState } from 'react';
import { useCatalogos } from '../context/CatalogosContext';
import { DECLARACIONES } from '../lib/constantes';

export const FILTROS_INICIALES = { ejercicio: '', mercado: '', origen: '', declaracion: '', instrumento: '' };

export default function FiltrosCalificaciones({ iniciales, onBuscar, cargando }) {
  const { mercados, periodos } = useCatalogos();
  const [f, setF] = useState(iniciales);
  const cambiar = (campo) => (e) => setF((x) => ({ ...x, [campo]: e.target.value }));
  return (
    <form className="panel filtros" aria-label="Filtros de búsqueda"
      onSubmit={(e) => { e.preventDefault(); onBuscar({ ...f, instrumento: f.instrumento.trim().toUpperCase() }); }}>
      <label className="campo">Periodo comercial
        <select value={f.ejercicio} onChange={cambiar('ejercicio')}>
          <option value="">Todos</option>
          {periodos.map((p) => <option key={p.ejercicio} value={p.ejercicio}>{p.ejercicio}{p.abierto ? '' : ' (cerrado)'}</option>)}
        </select>
      </label>
      <label className="campo">Mercado
        <select value={f.mercado} onChange={cambiar('mercado')}>
          <option value="">Todos</option>
          {mercados.map((m) => <option key={m.codigo} value={m.codigo}>{m.codigo} · {m.nombre}</option>)}
        </select>
      </label>
      <label className="campo">Declaración
        <select value={f.declaracion} onChange={cambiar('declaracion')}>
          <option value="">Todas</option>
          {Object.entries(DECLARACIONES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
      </label>
      <label className="campo">Origen
        <select value={f.origen} onChange={cambiar('origen')}>
          <option value="">Todos</option>
          <option value="BOLSA">Bolsa</option>
          <option value="CORREDOR">Corredor (local)</option>
        </select>
      </label>
      <label className="campo">Instrumento
        <input value={f.instrumento} onChange={cambiar('instrumento')} placeholder="Ej.: EJEMPLO" maxLength={30} />
      </label>
      <div className="acciones-filtro">
        <button className="btn primario" type="submit" disabled={cargando}>Buscar</button>
        <button className="btn" type="button" disabled={cargando}
          onClick={() => { setF(FILTROS_INICIALES); onBuscar(FILTROS_INICIALES); }}>Limpiar</button>
      </div>
    </form>
  );
}
