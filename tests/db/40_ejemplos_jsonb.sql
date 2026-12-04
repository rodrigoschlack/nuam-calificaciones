-- Ejemplos funcionales de datos NO estructurados (JSONB) sobre la base de pruebas
\pset footer off
\echo '== E1. Auditor: historial de cambios de factores de una calificación (documentos JSONB de la bitácora)'
SELECT pruebas.como('auditor@nuam.demo') \gset
SET ROLE authenticated;
SELECT b.fecha::timestamp(0) AS fecha, b.accion, b.forma,
       b.valores_anteriores ->> 'f08' AS f08_antes, b.valores_nuevos ->> 'f08' AS f08_despues
  FROM public.bitacora b
 WHERE b.tabla = 'calificacion_factores' AND b.valores_nuevos ? 'f08' AND b.valores_anteriores IS NOT NULL
 ORDER BY b.id_evento LIMIT 5;

\echo '== E2. Auditor: ¿qué se grabó por carga masiva? (búsqueda por contenido con el índice GIN)'
SELECT b.fecha::timestamp(0) AS fecha, b.llave_negocio, b.valores_nuevos ->> 'fuente_ingreso' AS fuente
  FROM public.bitacora b
 WHERE b.valores_nuevos @> '{"fuente_ingreso": "ARCHIVO"}' ORDER BY b.id_evento LIMIT 5;
RESET ROLE;

\echo '== E3. Errores de una carga guardados como arreglo JSON y consultados por fila y columna'
INSERT INTO public.cargas_masivas (tipo, archivo_path, estado, filas_total, filas_error, errores, id_corredor, creado_por)
SELECT 'MONTO', u.id || '/2026-11-20_dj1948.csv', 'RECHAZADA', 3, 2,
       '[{"fila": 2, "columna": "FEC_PAGO", "mensaje": "Formato inválido o fecha inexistente (DD-MM-AAAA)"},
         {"fila": 4, "columna": "MERCADO", "mensaje": "Debe ser ACC, CFI, FM"}]', 1, u.id
  FROM auth.users u WHERE u.email = 'analista@andes.demo';
SELECT c.id_carga, e ->> 'fila' AS fila, e ->> 'columna' AS columna, e ->> 'mensaje' AS mensaje
  FROM public.cargas_masivas c, jsonb_array_elements(c.errores) e;

\echo '== E4. Evento de seguridad con detalle JSON, ligado a su perfil por clave foránea'
INSERT INTO public.eventos_seguridad (usuario, tipo, detalle)
SELECT u.id, 'ACCESO_DENEGADO', '{"tabla": "calificaciones", "operacion": "UPDATE", "motivo": "fila de otra corredora"}'
  FROM auth.users u WHERE u.email = 'analista@pacifico.demo';
SELECT e.fecha::timestamp(0) AS fecha, p.nombre, p.rol, e.tipo, e.detalle ->> 'operacion' AS operacion, e.detalle ->> 'motivo' AS motivo
  FROM public.eventos_seguridad e JOIN public.perfiles p ON p.id = e.usuario;

\echo '== E5. Plan de ejecución: la búsqueda por contenido usa el índice GIN'
SET enable_seqscan = off;
EXPLAIN (COSTS OFF) SELECT id_evento FROM public.bitacora WHERE valores_nuevos @> '{"fuente_ingreso": "ARCHIVO"}';
