#!/usr/bin/env bash
# Ejecuta las pruebas de base de datos (unitarias, integración y rendimiento) y exporta los resultados.
set -euo pipefail
cd "$(dirname "$0")/.."
DB=${DB:-nuam_test}
PSQL="psql -h ${PGHOST:-/tmp/pg} -p ${PGPORT:-54329} -U postgres -d $DB -v ON_ERROR_STOP=1 -q -X"
bash ./tests/db/run_migraciones.sh > /dev/null
for f in tests/db/05_marco_pruebas.sql tests/db/10_pruebas_unitarias.sql tests/db/20_pruebas_integracion.sql tests/db/50_pruebas_ev3.sql tests/perf/30_pruebas_rendimiento.sql; do
  echo ">> $f"; $PSQL -f "$f" > /dev/null
done
mkdir -p tests/resultados
$PSQL -c "\copy (SELECT id_prueba, tipo, requisito, descripcion, esperado, obtenido, CASE WHEN ok THEN 'APROBADA' ELSE 'FALLIDA' END AS estado, ms, to_char(ejecutado,'YYYY-MM-DD HH24:MI:SS') AS ejecutado FROM pruebas.resultados ORDER BY orden) TO 'tests/resultados/resultados_db.csv' WITH (FORMAT csv, HEADER)"
$PSQL -A -t -c "SELECT count(*) FILTER (WHERE ok) || ' aprobadas de ' || count(*) FROM pruebas.resultados"
