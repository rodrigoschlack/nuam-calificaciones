-- pgbench: cada transacción es un corredor (1 o 2) que busca la primera página de su grilla con RLS activo
\set c random(1, 2)
\set m random(1, 3)
RESET ROLE;
SELECT set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', gen_random_uuid(),
       'app_metadata', json_build_object('rol', 'CORREDOR', 'id_corredor', :c))::text, false);
SET ROLE authenticated;
SELECT v.id_calificacion, v.instrumento, v.fecha_pago, v.es_local
  FROM public.v_calificaciones_vigentes v
 WHERE v.ejercicio = 2025 AND v.codigo_mercado = (ARRAY['ACC','CFI','FM'])[:m]
 ORDER BY v.fecha_pago DESC, v.instrumento
 LIMIT 200;
