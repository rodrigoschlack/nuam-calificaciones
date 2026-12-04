# Cómo ejecutar la Evaluación 2 en un notebook con Windows

## 1. Prototipo interactivo (no requiere instalar nada)
Abrir `prototipo/index.html` con doble clic (Chrome o Edge). Funciona sin internet; con internet usa la fuente Carlito.
- Perfiles: analista Corredora Andes, analista Corredora Pacífico, administrador de la Bolsa, auditor.
- Contraseña: `Demo2026!` · Código MFA (administrador y auditor): `246810`.

## 2. Pruebas de base de datos (23 pruebas) con Docker
Requisito: Docker Desktop (https://www.docker.com/products/docker-desktop/) abierto.
En PowerShell, dentro de la carpeta `nuam-calificaciones`:

```powershell
docker run -d --name nuam-pg -e POSTGRES_PASSWORD=postgres -v "${PWD}:/repo" postgres:16
Start-Sleep -Seconds 8
docker exec -u postgres -w /repo nuam-pg bash -c "PGHOST=/var/run/postgresql PGPORT=5432 bash tests/run_pruebas_db.sh"
docker exec -u postgres -w /repo nuam-pg bash -c "PGHOST=/var/run/postgresql PGPORT=5432 PGBENCH=pgbench bash tests/perf/run_pgbench.sh"
```
Resultado esperado: `23 aprobadas de 23`. El detalle queda en `tests/resultados/resultados_db.csv`.
Nota: la primera ejecución con la base "en frío" puede superar los 3 s en R-01; repetir el comando una vez.
Para borrar el contenedor al terminar: `docker rm -f nuam-pg`.

## 3. Pruebas del validador CSV (8 pruebas)
Requisito: Node.js 22 LTS (https://nodejs.org).

```powershell
npx tsx --test tests/unit/validar_csv.test.ts
```
Resultado esperado: `pass 8`, `fail 0`.

## 4. Front End React (base para el Sprint 3)
Las pantallas React se conectan a Supabase y se construyen en el Sprint 3. Para levantarlas:
1. Instalar Supabase CLI y, con Docker abierto: `supabase start` y luego `supabase db reset` (aplica migraciones y semilla).
2. Copiar `frontend/.env.example` a `frontend/.env` con la URL y la clave pública que muestra `supabase start`.
3. `cd frontend`, `npm install`, `npm run dev` y abrir http://localhost:5173.
