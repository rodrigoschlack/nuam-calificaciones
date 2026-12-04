import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import App from './App';
import LimiteErrores from './components/LimiteErrores';
import { SesionProvider } from './context/SesionContext';
import { AvisosProvider } from './context/AvisosContext';
import './styles/app.css';

createRoot(document.getElementById('root')).render(
  <StrictMode>
    <LimiteErrores>
      <BrowserRouter>
        <AvisosProvider>
          <SesionProvider>
            <App />
          </SesionProvider>
        </AvisosProvider>
      </BrowserRouter>
    </LimiteErrores>
  </StrictMode>,
);
