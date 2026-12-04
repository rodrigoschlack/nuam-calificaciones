import { NUMEROS_FACTOR, DECLARACIONES } from '../lib/constantes';
import { fechaDeBase } from '../lib/decimal';

const fechaHora = (v) => new Date(v).toLocaleString('es-CL', { dateStyle: 'short', timeStyle: 'short' });

export function factoresComoMapa(c) {
  return Object.fromEntries((c.calificacion_factores ?? []).map((f) => [f.numero, f.factor]));
}

export default function GrillaCalificaciones({ filas, seleccion, onSeleccionar, onAbrir, mostrarCorredora }) {
  if (!filas.length) return <div className="panel vacio">No se encontraron calificaciones con estos filtros.</div>;
  return (
    <div className="grilla" tabIndex={0} role="region" aria-label="Grilla de calificaciones con factores 8 a 37">
      <table>
        <thead>
          <tr>
            <th className="fija" scope="col">Instrumento</th>
            <th scope="col">DJ</th><th scope="col">Ejercicio</th><th scope="col">Mercado</th>
            <th scope="col">Fecha pago</th><th scope="col">Secuencia</th><th scope="col">Origen</th>
            <th scope="col">Fuente</th><th scope="col">Últ. modificación</th>
            {NUMEROS_FACTOR.map((n) => <th key={n} scope="col" className="num">F{n}</th>)}
          </tr>
        </thead>
        <tbody>
          {filas.map((c) => {
            const f = factoresComoMapa(c);
            const sel = c.id_calificacion === seleccion;
            return (
              <tr key={c.id_calificacion} aria-selected={sel} tabIndex={0}
                onClick={() => onSeleccionar(c.id_calificacion)} onDoubleClick={() => onAbrir(c)}
                onKeyDown={(e) => {
                  if (e.key === ' ') { e.preventDefault(); onSeleccionar(c.id_calificacion); }
                  if (e.key === 'Enter') { e.preventDefault(); onAbrir(c); }
                }}>
                <td className="fija"><b>{c.instrumento}</b></td>
                <td>{DECLARACIONES[c.tipo_declaracion]}</td>
                <td>{c.ejercicio}</td><td>{c.codigo_mercado}</td>
                <td>{fechaDeBase(c.fecha_pago)}</td><td>{c.secuencia_evento}</td>
                <td>{c.origen === 'BOLSA'
                  ? <span className="chip bolsa">Bolsa</span>
                  : <span className="chip local">Local{mostrarCorredora ? ` · C${c.id_corredor}` : ''}</span>}</td>
                <td>{c.fuente_ingreso}</td>
                <td>{fechaHora(c.actualizado_en)}</td>
                {NUMEROS_FACTOR.map((n) => <td key={n} className="num">{f[n] ?? ''}</td>)}
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
