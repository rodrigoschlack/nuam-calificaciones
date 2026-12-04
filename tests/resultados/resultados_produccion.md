# Evidencia de pruebas en PRODUCCIÓN — Evaluación Sumativa N°3

- **Aplicación:** https://nuam-calificaciones.vercel.app (Vercel, compilación desde `main`)
- **Base de datos:** Supabase `nuam-calificaciones` (sa-east-1, PostgreSQL 17)
- **Fecha:** 04-12-2026

## 1. Pruebas de base de datos ejecutadas contra Supabase (sin dejar rastro)
Guion: `tests/produccion/correr_en_supabase.sql`. Corre en UNA transacción, devuelve los resultados en un error
controlado y PostgreSQL deshace todo (datos, esquema de pruebas y cambios de parámetros).

**Resultado: 35 de 36 aprobadas** en la ejecución conjunta. La única no aprobada fue R-01 (rendimiento) por un
efecto del propio guion: medida dentro de la misma transacción larga que las otras 35 pruebas tardó 52 s.
Medida como la hace un usuario real (una petición = una transacción nueva) **la carga de 10.000 filas y
120.000 factores tardó 6.884 ms y 6.793 ms** en dos ejecuciones, bajo el límite de 30 s configurado.

| Prueba | Qué demuestra | Resultado en producción |
|---|---|---|
| U-01 | Conversión exacta con los montos del HDU | 0.52277431 / 0.17400052 / 0.30322517, suma 1.00000000 |
| U-03, E-03 | Resto mayor: la suma 8..16 de una conversión es exactamente 1 | 1.00000000 |
| U-05, E-02 | Suma F8..F16 = 1,05 o 1,00000001 se rechaza; 1,00000000 se acepta | 23514 SUMA_FACTORES_EXCEDE_1 / OK |
| U-06 | Fecha 31-02 y secuencia 9.999 se rechazan en la base | 22008 / 23514 |
| E-01 | Ingreso manual DJ 1922 por montos y DJ 1948 por factores | guardadas, suma 1.00000000 |
| I-01 | Versión local: la Bolsa y la otra corredora no cambian | A 0.5 / B y Bolsa 0.52277431 |
| I-02 | Corredora B no lee, modifica, borra ni crea datos de A | 0 / 0 / 0 / 42501 |
| I-03, E-05 | Bitácora inmutable (API y dueño de la base) | 42501 BITACORA_INMUTABLE |
| I-04, E-04 | Bitácora: usuario, corredora, fecha-hora y tipo; cada corredora ve solo la suya | 6 registros; 0 ajenos |
| I-06 | Sin sesión no se accede a nada | 42501 |
| I-07, E-11 | Carga masiva todo o nada | 23514 y 0 filas nuevas |
| I-08, E-10 | Llave existente se actualiza; carga registrada GRABADA; registro falso rechazado | +1; 0.75; 42501 |
| I-09 | Integridad referencial de bitácora, eventos y parámetros | 23503 ×4 |
| I-10 | Sin Realtime ni asistente de IA | 0 tablas en vivo |
| I-11, E-06 | Escalamiento de privilegios del corredor | 0 cambios; 42501 |
| I-12 | El administrador no ve datos locales de corredoras | 0 y 0 |
| I-13, E-13 | Administrador/auditor sin MFA (aal1) no acceden | 0; 42501 |
| E-07 | Cambio de parámetro firmado y en bitácora | administrador, 2 registros |
| E-08 | Usuario desactivado con token vigente pierde el acceso | 15 → 0 filas; 42501 |
| E-09 | Sin auto-registro | 42501 AUTOREGISTRO_DESHABILITADO |
| E-12 | Evento de seguridad no suplantable | usuario propio; 22023 |
| R-02 | Búsqueda con filtros | 2.400 filas en 57 ms |
| R-03 | Cálculo de factores | 0,135 ms promedio |

## 2. Hallazgo corregido gracias a la prueba en producción (R-01)
La primera ejecución de la carga de 10.000 filas en Supabase **superó el tiempo máximo**: dentro de la misma
transacción se insertan 120.000 factores y las estadísticas de la tabla seguían indicando ~60 filas, por lo que el
planificador elegía un bucle anidado (10.000 × 120.000 comparaciones). Corrección (migraciones 0006 y 0007):
validación con una sola agregación por hash, `enable_nestloop = off` solo dentro de los triggers de la carga y
límite de sentencia de 30 s para el rol `authenticated` (Supabase trae 8 s). Resultado: 6,8 s.

## 3. Pruebas funcionales en el navegador (producción)
Capturas en `capturas_produccion/`.

| # | Perfil | Prueba | Resultado |
|---|---|---|---|
| 01 | — | Página de inicio de sesión, sin errores en consola | OK |
| 02 | Corredor | Mantenedor con datos de la Bolsa y de su corredora | OK |
| 03 | Corredor | Validaciones en el cliente (fecha inexistente, secuencia ≤ 10.000) | Mensajes junto a cada campo |
| 04 | Corredor | Conversión montos → factores en vivo (HDU) y suma 8..16 = 1.00000000 | OK |
| 05 | Corredor | Grabar calificación DJ 1948 | Aviso y grilla actualizada |
| 06 | Corredor | Modificar una calificación de la Bolsa → versión local | Confirmación y edición |
| 07 | Corredor | Carga con errores: 8 errores con fila y columna, registrada RECHAZADA; carga válida: 4 nuevas y 1 actualizada, archivo respaldado en Storage | OK |
| 08 | Corredor | Bitácora solo de su corredora | OK |
| 09 | Corredor | Entrar a /administracion → redirige y registra ACCESO_DENEGADO | OK |
| 10 | Administrador (con MFA TOTP) | Lista de usuarios vía Edge Function, estado MFA, periodos y parámetros | OK |
| 11 | Administrador | Eventos de seguridad (acceso denegado, carga con errores) | OK |
| 12 | Administrador | Vista móvil 375 px | OK |

Hallazgo de esta etapa: la versión local no se grababa porque el cliente leía la respuesta del RPC como objeto
(`[object Object]`). Se corrigió en el commit «Corrige respuesta de RPC…» y se volvió a desplegar.

## 4. Cabeceras de seguridad servidas por Vercel (verificadas en producción)
`Content-Security-Policy` (default-src 'self', connect-src solo Supabase, frame-ancestors 'none'),
`Strict-Transport-Security` (2 años, preload), `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`,
`Referrer-Policy: strict-origin-when-cross-origin`, `Permissions-Policy` (sin cámara, micrófono, ubicación ni pagos).

## 5. Asesor de seguridad de Supabase
- `registrar_evento_seguridad` es SECURITY DEFINER y ejecutable por usuarios con sesión: **intencional** (el usuario
  del evento lo pone la base, no el cliente; solo acepta dos tipos; prueba E-12).
- Protección de contraseñas filtradas (HaveIBeenPwned): no disponible en el plan gratuito; se compensa con política
  de contraseñas de 12+ caracteres en la creación de usuarios y MFA para perfiles privilegiados.

## 6. Pruebas locales
`./tests/run_pruebas_db.sh` (PostgreSQL 16): **36 de 36** · `cd frontend && npm test`: **12 de 12**
· Comparación aparte de 300 casos aleatorios entre la conversión del navegador (`decimal.js`) y
`public.calcular_factores`: 300 resultados idénticos.
