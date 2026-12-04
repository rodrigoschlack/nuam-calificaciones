-- =====================================================================
-- Migración 0006 (EV3): hallazgo de la prueba R-01 en PRODUCCIÓN (Supabase)
-- La carga de 10.000 filas superó el tiempo máximo de la sentencia: en la misma transacción se insertan
-- 120.000 factores y las estadísticas de la tabla todavía dicen que tiene ~60 filas, así que el planificador
-- elegía un bucle anidado con lectura secuencial por cada calificación (10.000 × 120.000 comparaciones).
-- Solución: validar con una sola agregación (semi-join por hash) y desactivar el bucle anidado SOLO dentro de
-- los triggers de la carga, que siempre trabajan con conjuntos grandes y estadísticas desactualizadas.
-- =====================================================================
CREATE OR REPLACE FUNCTION private.validar_suma_factores() RETURNS trigger
  LANGUAGE plpgsql SET search_path = '' SET enable_nestloop = off
AS $$
DECLARE
  v_hasta smallint := private.parametro('suma_factores_hasta', 16)::smallint;
  v_id    bigint;
  v_suma  numeric;
BEGIN
  SELECT f.id_calificacion, round(sum(f.factor), 8) INTO v_id, v_suma
    FROM public.calificacion_factores f
   WHERE f.id_calificacion IN (SELECT x.id_calificacion FROM nuevos x)
     AND f.numero BETWEEN 8 AND v_hasta
   GROUP BY f.id_calificacion
  HAVING round(sum(f.factor), 8) > 1
   LIMIT 1;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES_EXCEDE_1: la calificación % suma % en los factores 8 a % (máximo 1,00000000)',
      v_id, v_suma, v_hasta USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

ALTER FUNCTION private.bitacora_factores() SET enable_nestloop = off;
ALTER FUNCTION private.bitacora_calificaciones() SET enable_nestloop = off;
