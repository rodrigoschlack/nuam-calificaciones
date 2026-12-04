#!/usr/bin/env bash
# Crea una base limpia y aplica emulación + migraciones + semilla + usuarios de prueba.
set -euo pipefail
PSQL="psql -h ${PGHOST:-/tmp/pg} -p ${PGPORT:-54329} -U postgres -v ON_ERROR_STOP=1 -q"
DB=${DB:-nuam_test}
$PSQL -d postgres -c "DROP DATABASE IF EXISTS $DB;" -c "CREATE DATABASE $DB;"
cd "$(dirname "$0")/../.."
for f in tests/db/00_emulacion_supabase.sql supabase/migrations/*.sql supabase/seed/seed.sql tests/db/01_usuarios_prueba.sql; do
  echo ">> $f"; $PSQL -d $DB -f "$f"
done
echo "OK: base $DB lista"
