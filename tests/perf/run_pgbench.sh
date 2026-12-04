#!/usr/bin/env bash
# Prueba de carga concurrente: 10 sesiones simultáneas durante 20 s (requiere haber corrido run_pruebas_db.sh)
set -euo pipefail
cd "$(dirname "$0")/../.."
${PGBENCH:-/usr/lib/postgresql/16/bin/pgbench} -h ${PGHOST:-/tmp/pg} -p ${PGPORT:-54329} -U postgres -n -c 10 -j 2 -T 20 \
  -f tests/perf/pgbench_consulta.sql ${DB:-nuam_test} | tee tests/resultados/pgbench_consulta.txt
