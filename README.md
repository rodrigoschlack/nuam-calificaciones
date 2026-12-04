# Mantenedor de Calificaciones Tributarias · nuam Exchange

Proyecto Integrado (TIHV43) · INACAP Santiago Sur · **Evaluación Sumativa N°3 — MVP en producción**

**Aplicación desplegada:** https://nuam-calificaciones.vercel.app

Sistema web para que las corredoras de bolsa y la Bolsa (nuam) mantengan las calificaciones tributarias de las
declaraciones juradas **DJ 1948** y **DJ 1922** (factores 8 a 37), con carga masiva CSV, auditoría inmutable por
corredora y control de acceso por perfil.

## Funcionalidades (pilares de la pauta)

| Pilar | Qué hace | Dónde está |
|---|---|---|
| 01 Gestión manual | Ingresar, modificar, eliminar y consultar calificaciones DJ 1948 / DJ 1922; ingreso por **montos** (conversión automática a factores con 8 decimales exactos) o por **factores**; versión local de una calificación de la Bolsa | `frontend/src/pages/MantenedorPage.jsx`, `components/VentanaCalificacion.jsx`, `public.ingresar_calificacion` |
| 02 Carga masiva | CSV por monto o por factor, **previsualización antes de grabar**, errores por fila y columna, validación estricta **Σ F8..F16 ≤ 1** (al 8.º decimal), todo o nada en una transacción | `pages/CargaMasivaPage.jsx`, `lib/validarCsv.js`, `public.grabar_carga_masiva` |
| 03 Auditoría | Bitácora de solo agregado (usuario, corredora, fecha-hora, tipo de modificación, valores antes/después); cada corredora ve la suya; nadie puede editarla ni borrarla | `pages/BitacoraPage.jsx`, triggers `private.bitacora_*`, política `bitacora_leer` |
| 04 Seguridad | RBAC (Corredor de Bolsa, Administrador Bolsa, Auditor), RLS en las 11 tablas, MFA TOTP para perfiles privilegiados, sin auto-registro, cabeceras de seguridad, OWASP Top 10, Ley 19.628, Ley 21.663 y Decreto N° 7 | `supabase/migrations/*`, `vercel.json`, `pages/PrivacidadPage.jsx` |

## Arquitectura

```
Navegador (React 19 + Vite, SPA) ──HTTPS──► Vercel (estático + cabeceras CSP/HSTS)
        │
        └──► Supabase (São Paulo): Auth (contraseña + TOTP) · PostgREST + RLS · Storage (CSV originales)
                                   · Edge Function gestion-usuarios (única que usa la clave de servicio)
                                   · PostgreSQL 17 (reglas de negocio en funciones y triggers)
```

```
frontend/                  React (Vite): pages → components → context → services → lib
  src/lib/decimal.js       aritmética decimal exacta (BigInt): conversión montos → factores, suma ≤ 1
  src/lib/validarCsv.js    validación y previsualización de la carga masiva
  public/ejemplos/         plantillas y archivos CSV de ejemplo
  tests/                   pruebas unitarias de las validaciones del cliente (node --test)
  vercel.json              rutas SPA y cabeceras de seguridad
supabase/migrations/       0001 tablas · 0002 funciones/triggers · 0003 RLS · 0004 Storage · 0005 ajustes EV3 ·
                           0006 rendimiento en producción · 0007 tiempo máximo de la carga
supabase/functions/        gestion-usuarios (crear, activar/desactivar, reiniciar MFA)
supabase/seed/             catálogos y datos ficticios; usuarios_demo.sql (sin contraseñas en el repositorio)
tests/db, tests/perf       pruebas de base de datos (unitarias, integración, seguridad, rendimiento)
tests/produccion/          las mismas pruebas, ejecutables contra Supabase sin dejar rastro (todo se deshace)
tests/resultados/          evidencia de las ejecuciones
```

## Ejecutar en local

Requisitos: Node 20+ y un proyecto Supabase (o el de producción, solo lectura de la clave pública).

```bash
cd frontend
cp .env.example .env.local     # completar VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY (clave PÚBLICA)
npm install
npm run dev                    # http://localhost:5173
npm test                       # pruebas de validación (conversión exacta, CSV, suma ≤ 1)
npm run build                  # compilación de producción (dist/)
```

### Base de datos
```bash
supabase link --project-ref <ref>
supabase db push                                   # aplica supabase/migrations en orden
psql "$DB_URL" -f supabase/seed/seed.sql           # catálogos y datos ficticios
supabase functions deploy gestion-usuarios
```
Pruebas de base de datos en un PostgreSQL 16 local (emula lo mínimo de Supabase): `./tests/run_pruebas_db.sh`
(en Windows: `powershell -ExecutionPolicy Bypass -File tests\correr_pruebas.ps1`).

## Despliegue
- **Frontend:** Vercel, proyecto `nuam-calificaciones`, raíz `frontend/`, comando `npm run build`, salida `dist/`.
  Variables de entorno en Vercel: `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY` (clave pública).
- **Backend:** Supabase `nuam-calificaciones` (región sa-east-1). Realtime desactivado; registro público desactivado.
- **Secretos:** ningún `.env` ni clave `service_role` en el repositorio (`.gitignore` + gitleaks en CI).

## Acceso para la evaluación
Las cuentas de demostración (un usuario por perfil) y sus credenciales se entregan al docente por un canal privado;
no se publican en este repositorio. Administrador y Auditor usan además un código TOTP de 6 dígitos.

## Equipo
| Integrante | Rol |
|---|---|
| Mauricio Maluenda | Product Owner |
| Marcelo Peña | Scrum Master |
| Rodrigo Schlack | Seguridad |
| Braulio Curiqueo | Datos y QA |

Docente: Helton Bustos · Sección V-IEC-N4-P2-C1 · Datos 100 % ficticios.
