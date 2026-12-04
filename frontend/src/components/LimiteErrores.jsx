// Límite de errores: si un componente falla, se muestra un mensaje controlado en vez de una pantalla en blanco.
import { Component } from 'react';

export default class LimiteErrores extends Component {
  constructor(props) { super(props); this.state = { fallo: false }; }
  static getDerivedStateFromError() { return { fallo: true }; }
  render() {
    if (!this.state.fallo) return this.props.children;
    return (
      <main id="principal" className="publica">
        <div className="alerta-error" role="alert">
          <span>Ocurrió un error inesperado en la pantalla. Sus datos están a salvo en el servidor.</span>
          <button type="button" className="btn peq" onClick={() => window.location.assign('/')}>Volver al inicio</button>
        </div>
      </main>
    );
  }
}
