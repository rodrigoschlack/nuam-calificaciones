# Ejecuta las 23 pruebas de base de datos en el PostgreSQL instalado en Windows (versión 15 o superior).
# Uso (PowerShell, dentro de la carpeta nuam-calificaciones):
#   powershell -ExecutionPolicy Bypass -File tests\correr_pruebas.ps1
# Crea (o reemplaza) una base de prueba llamada nuam_test. No toca otras bases.

$ErrorActionPreference = 'Continue'
Set-Location (Split-Path $PSScriptRoot -Parent)

# 1. Encontrar psql
$psql = (Get-Command psql -ErrorAction SilentlyContinue).Source
if (-not $psql) {
  $psql = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\psql.exe' -ErrorAction SilentlyContinue |
          Sort-Object { [int]$_.Directory.Parent.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $psql) { Write-Host 'No se encontró psql.exe. Revise la instalación de PostgreSQL.'; exit 1 }
Write-Host "psql: $psql"

# 2. Conexión
if (-not $env:PGHOST) { $env:PGHOST = 'localhost' }
if (-not $env:PGPORT) { $env:PGPORT = '5432' }
if (-not $env:PGUSER) { $env:PGUSER = 'postgres' }
if (-not $env:PGPASSWORD) {
  $sec = Read-Host "Contraseña del usuario $($env:PGUSER) de PostgreSQL" -AsSecureString
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}
$env:PGCLIENTENCODING = 'UTF8'
$env:PGOPTIONS = '-c client_min_messages=warning'
$DB = 'nuam_test'

$ver = & $psql -d postgres -A -t -X -c 'SHOW server_version_num'
if (-not $ver) { Write-Host 'No se pudo conectar. Revise la contraseña y que el servicio de PostgreSQL esté iniciado.'; exit 1 }
if ([int]$ver -lt 150000) { Write-Host "Se necesita PostgreSQL 15 o superior (UNIQUE NULLS NOT DISTINCT). Versión encontrada: $ver"; exit 1 }

# 3. Base limpia + emulación de Supabase + migraciones + semilla + usuarios + pruebas
& $psql -d postgres -q -X -c "DROP DATABASE IF EXISTS $DB;" -c "CREATE DATABASE $DB;"
$archivos = @('tests\db\00_emulacion_supabase.sql') +
            (Get-ChildItem 'supabase\migrations\*.sql' | Sort-Object Name | ForEach-Object { $_.FullName }) +
            @('supabase\seed\seed.sql', 'tests\db\01_usuarios_prueba.sql',
              'tests\db\05_marco_pruebas.sql', 'tests\db\10_pruebas_unitarias.sql',
              'tests\db\20_pruebas_integracion.sql', 'tests\perf\30_pruebas_rendimiento.sql')
foreach ($f in $archivos) {
  Write-Host ">> $f"
  & $psql -d $DB -v ON_ERROR_STOP=1 -q -X -f $f | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host "Falló al ejecutar $f"; exit 1 }
}

# 4. Resultados
& $psql -d $DB -X -c "SELECT id_prueba, tipo, CASE WHEN ok THEN 'APROBADA' ELSE 'FALLIDA' END AS estado, round(ms::numeric,1) AS ms FROM pruebas.resultados ORDER BY orden;"
& $psql -d $DB -A -t -X -c "SELECT count(*) FILTER (WHERE ok) || ' aprobadas de ' || count(*) FROM pruebas.resultados"
Write-Host 'Si R-01 falla por tiempo en la primera corrida (base en frío), ejecute el script otra vez.'
