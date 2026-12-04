-- =====================================================================
-- PRUEBAS DE RENDIMIENTO (RNF-07): carga de 10.000 filas y búsqueda con RLS activo
-- Metas del equipo (Informe 1): procesar 10.000 filas en < 3 s y buscar en < 2 s.
-- =====================================================================

-- R-01 (PR-06): carga masiva por monto de 10.000 calificaciones, 12 montos cada una (120.000 factores)
DO $$
DECLARE filas jsonb; t0 timestamptz; ms numeric; n int; nf int;
BEGIN
  SELECT jsonb_agg(jsonb_build_object(
           'ejercicio', 2025, 'codigo_mercado', (ARRAY['ACC','CFI','FM'])[1 + g % 3],
           'instrumento', 'PERF-' || g, 'fecha_pago', '15-07-2025', 'secuencia_evento', 500000 + g,
           'montos', jsonb_build_object('8', 1000 + g, '9', 2000, '10', 0, '11', 3000 + g % 97, '12', 10, '13', 20,
                                        '14', 30, '15', 40, '16', 50, '17', 60, '18', 70, '19', 80)))
    INTO filas FROM generate_series(1, 10000) g;
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  -- Calentamiento (no se mide): una carga pequeña de 200 filas deja en memoria índices y planes,
  -- como ocurre en un servidor en uso. Evita medir el arranque en frío de una base recién creada.
  PERFORM public.grabar_carga_masiva('MONTO', (SELECT jsonb_agg(jsonb_build_object(
            'ejercicio', 2025, 'codigo_mercado', 'ACC', 'instrumento', 'CALENT-' || g, 'fecha_pago', '15-07-2025',
            'secuencia_evento', 900000 + g, 'montos', jsonb_build_object('8', 1, '11', 1)))
          FROM generate_series(1, 200) g));
  t0 := clock_timestamp();
  n  := (public.grabar_carga_masiva('MONTO', filas) ->> 'filas')::int;
  ms := extract(epoch FROM clock_timestamp() - t0) * 1000;
  RESET ROLE;
  SELECT count(*) INTO nf FROM public.calificacion_factores f JOIN public.calificaciones c USING (id_calificacion)
   WHERE c.instrumento LIKE 'PERF-%';
  PERFORM pruebas.registrar('R-01', 'RENDIMIENTO', 'RNF-07 · HU-04 · PR-06',
    'Carga masiva por monto de 10.000 filas con 12 montos (cálculo, validación, RLS y bitácora incluidos)',
    '10.000 filas y 120.000 factores en < 3.000 ms',
    format('%s filas y %s factores en %s ms', n, nf, round(ms)), n = 10000 AND nf = 120000 AND ms < 3000, ms);
END $$;

-- R-02: búsqueda con filtros (mercado, origen, periodo) sobre la vista con prioridad local, como corredor
DO $$
DECLARE t0 timestamptz; ms numeric; n int;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  t0 := clock_timestamp();
  SELECT count(*) INTO n FROM (
    SELECT v.id_calificacion, v.instrumento, v.fecha_pago, f.numero, f.factor
      FROM public.v_calificaciones_vigentes v
      JOIN public.calificacion_factores f USING (id_calificacion)
     WHERE v.ejercicio = 2025 AND v.codigo_mercado = 'ACC'
     ORDER BY v.fecha_pago DESC, v.instrumento LIMIT 200 * 12) q;
  ms := extract(epoch FROM clock_timestamp() - t0) * 1000;
  RESET ROLE;
  PERFORM pruebas.registrar('R-02', 'RENDIMIENTO', 'RNF-07 · RF-01 · RF-03 · HU-01',
    'Búsqueda por ejercicio y mercado sobre > 10.000 calificaciones (primera página de 200 filas con sus factores)',
    'Primera página en < 2.000 ms', format('%s filas en %s ms', n, round(ms, 1)), ms < 2000, ms);
END $$;

-- R-03: cálculo puntual de factores (lo que usa la ventana Ingresar), 1.000 repeticiones
DO $$
DECLARE t0 timestamptz; ms numeric;
BEGIN
  t0 := clock_timestamp();
  PERFORM (SELECT count(*) FROM public.calcular_factores(
             jsonb_build_object('8', 192770580 + g, '9', 64161878, '10', 0, '11', 111812860)))   -- distinto en cada vuelta
    FROM generate_series(1, 1000) g;
  ms := extract(epoch FROM clock_timestamp() - t0) * 1000 / 1000;
  PERFORM pruebas.registrar('R-03', 'RENDIMIENTO', 'RNF-07 · RF-07',
    'Tiempo promedio del cálculo de factores de una calificación (1.000 repeticiones)',
    '< 50 ms por cálculo', format('%s ms promedio', round(ms, 3)), ms < 50, ms);
END $$;
