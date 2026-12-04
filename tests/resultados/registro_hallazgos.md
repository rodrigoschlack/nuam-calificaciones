# Registro de hallazgos de las pruebas (ejecuciones del 13-11-2026)

| ID | Prueba | Qué pasó en la ejecución | Causa | Corrección | Resultado tras corregir |
|----|--------|--------------------------|-------|------------|-------------------------|
| H-01 | R-01 (carga 10.000 filas) | La carga fue rechazada: "la calificación 22 suma 1.00000002" | Con 12 montos, cada factor redondeado a 8 decimales puede desviarse 0,000000005; la tolerancia fija de 0,00000001 era insuficiente | Tolerancia proporcional: 0,000000005 × n.º de factores sumados (parámetro `tolerancia_por_factor`, por confirmar con el cliente, Q-15) | R-01 graba las 10.000 filas; U-05 sigue rechazando 1,05 |
| H-02 | R-01 | 14,1 s (meta < 3 s) | La política RLS de `calificacion_factores` llamaba una función con EXISTS por cada una de las 120.000 filas | Políticas con `id IN (SELECT ...)`: PostgreSQL calcula el conjunto una vez por sentencia | 3,6 s |
| H-03 | R-01 | 3,6 s | Trigger de bitácora por fila (10.000 ejecuciones de PL/pgSQL) | Trigger por sentencia con tablas de transición (una sola inserción) | ≈ 3,0 s |
| H-04 | R-01 (2.ª corrida en la misma sesión) | 37 a 84 s | Con estadísticas desactualizadas el planificador eligió un ciclo anidado: 600 millones de comparaciones al validar la suma | Validación con `CROSS JOIN LATERAL` (una búsqueda por índice por calificación) y tabla temporal tipada con `ANALYZE` | 2,6 s estable (3 corridas: 2,57 / 2,76 / 2,57 s) |
| H-05 | U-07 | La fecha de última modificación no cambiaba | `now()` devuelve la hora de inicio de la transacción | `clock_timestamp()` en el trigger | U-07 aprobada |

Los archivos `resultados_db.csv`, `resultados_unitarias_js.csv` y `pgbench_consulta.txt` contienen la ejecución final.
`ejecucion_1_hallazgos.txt` conserva la primera ejecución con las pruebas fallidas.

## Ejecución del 03-12-2026 (versión 2.1, tras las observaciones del docente a la Sumativa 2)
| Cambio | Efecto en las pruebas |
|---|---|
| Se quitó el asistente de IA (MCP) | I-09 e I-10 anteriores (asistente) se reemplazaron por: I-09 integridad referencial de bitácora, eventos y parámetros; I-10 sin Realtime ni asistente |
| Se quitó Realtime | I-10 comprueba que la publicación `supabase_realtime` no contiene tablas |
| Tablas sueltas conectadas con FK `ON DELETE RESTRICT` | I-09: borrar un perfil con actividad o registrar un usuario inexistente falla con 23503; 0 registros huérfanos |
| R-01 con calentamiento no medido de 200 filas | Evita medir el arranque en frío de una base recién creada; las FK nuevas agregan ≈ 0,2 s (2,7 s, meta < 3 s) |

Resultado: 23 de 23 pruebas de base de datos y 8 de 8 del validador aprobadas; pgbench 15.217 consultas en 20 s (761 por segundo, 13,1 ms, 0 fallos).
