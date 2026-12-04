import Modal from './Modal';
import { useCatalogos } from '../context/CatalogosContext';
import { DECLARACIONES, MERCADOS } from '../lib/constantes';
import { fechaDeBase, sumaFactores } from '../lib/decimal';
import { factoresComoMapa } from './GrillaCalificaciones';

export default function DetalleCalificacion({ calificacion: c, onCerrar }) {
  const { rotulo, hasta } = useCatalogos();
  const f = factoresComoMapa(c);
  const filas = [...(c.calificacion_factores ?? [])].sort((a, b) => a.numero - b.numero);
  return (
    <Modal titulo={`Detalle · ${c.instrumento}`} onCerrar={onCerrar} ancho="ancho"
      pie={<button className="btn primario" type="button" onClick={onCerrar}>Cerrar</button>}>
      <dl className="ficha">
        <div><dt>Declaración</dt><dd>{DECLARACIONES[c.tipo_declaracion]}</dd></div>
        <div><dt>Mercado</dt><dd>{c.codigo_mercado} · {MERCADOS[c.codigo_mercado] ?? ''}</dd></div>
        <div><dt>Ejercicio</dt><dd>{c.ejercicio}</dd></div>
        <div><dt>Fecha de pago</dt><dd>{fechaDeBase(c.fecha_pago)}</dd></div>
        <div><dt>Secuencia</dt><dd>{c.secuencia_evento}</dd></div>
        <div><dt>Origen</dt><dd>{c.origen === 'BOLSA' ? 'Bolsa (oficial)' : `Corredor (local, corredora ${c.id_corredor})`}</dd></div>
        <div><dt>Fuente</dt><dd>{c.fuente_ingreso}</dd></div>
        <div><dt>Descripción</dt><dd>{c.descripcion || '—'}</dd></div>
      </dl>
      <div className="grilla compacta">
        <table>
          <thead><tr><th scope="col">N°</th><th scope="col">Concepto (certificado SII)</th><th scope="col" className="num">Monto</th><th scope="col" className="num">Factor</th></tr></thead>
          <tbody>
            {filas.map((x) => (
              <tr key={x.numero}><td>{x.numero}</td><td className="ajustable">{rotulo(x.numero)}</td>
                <td className="num">{x.monto ?? '—'}</td><td className="num">{x.factor}</td></tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="suma ok">Suma de factores 8 a {hasta}: {sumaFactores(f, hasta)}</p>
    </Modal>
  );
}
