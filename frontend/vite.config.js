import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  plugins: [react()],
  build: { sourcemap: false, target: 'es2020' }, // sin mapas de código fuente en producción
  server: { port: 5173 },
});
