-- =====================================================================
-- PRUEBAS UNITARIAS de la base de datos (funciones y restricciones aisladas)
-- =====================================================================
SELECT pruebas.como('analista@andes.demo');
SET ROLE authenticated;

-- U-01 (PR-01): ejemplo del HDU, hoja 3.2
DO $$
DECLARE t0 timestamptz := clock_timestamp(); r text; s numeric;
BEGIN
  SELECT string_agg(numero || '=' || factor, '; ' ORDER BY numero), sum(factor) INTO r, s
    FROM public.calcular_factores('{"8": 192770580, "9": 64161878, "10": 0, "11": 111812860}');
  PERFORM pruebas.registrar('U-01', 'UNITARIA', 'RF-07 · HU-02 · PR-01',
    'Cálculo de factores con los montos del HDU (Fi = Mi / Σ M8..M19, 8 decimales)',
    '8=0.52277431; 9=0.17400052; 10=0.00000000; 11=0.30322517; suma 1.00000000',
    r || '; suma ' || s,
    r = '8=0.52277431; 9=0.17400052; 10=0.00000000; 11=0.30322517' AND s = 1,
    extract(epoch FROM clock_timestamp() - t0) * 1000);
END $$;

-- U-02 (PR-04): todos los montos en cero
DO $$
DECLARE e text := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"8": 0, "9": 0}')$q$);
BEGIN
  PERFORM pruebas.registrar('U-02', 'UNITARIA', 'RF-07 · HU-02 · PR-04',
    'Montos 8 a 19 en cero: no se divide por cero', 'Error 22012 MONTOS_EN_CERO', e, e = '22012 MONTOS_EN_CERO');
END $$;

-- U-03 (PR-03, EV3): montos 1, 1 y 4. Con redondeo simple la suma quedaba en 1,00000001 y la regla estricta
-- de la pauta (suma <= 1 al 8.º decimal) la rechazaría. Con el método del resto mayor suma exactamente 1.
DO $$
DECLARE r text; s numeric;
BEGIN
  SELECT string_agg(factor::text, ' + ' ORDER BY numero), sum(factor) INTO r, s
    FROM public.calcular_factores('{"8": 1, "9": 1, "11": 4}');
  PERFORM pruebas.registrar('U-03', 'UNITARIA', 'RN-02 · PR-03',
    'Montos 1, 1 y 4: la conversión (resto mayor) deja la suma de factores 8 a 16 en exactamente 1',
    '0.16666667 + 0.16666667 + 0.66666666 = 1.00000000', r || ' = ' || s, s = 1.00000000);
END $$;

-- U-04: montos inválidos (negativo, texto y columna fuera de 8..37)
DO $$
DECLARE a text := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"8": -5, "9": 10}')$q$);
        b text := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"8": "abc"}')$q$);
        c text := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"40": 100}')$q$);
BEGIN
  PERFORM pruebas.registrar('U-04', 'UNITARIA', 'RF-06 · RNF-04',
    'Montos negativos, no numéricos o de columnas fuera de 8 a 37 se rechazan',
    '3 × 22023 MONTOS_INVALIDOS', a || ' | ' || b || ' | ' || c,
    a = '22023 MONTOS_INVALIDOS' AND b = a AND c = a);
END $$;

-- U-05 (PR-02): suma de factores 1,05 con rango 8..19 y con rango 8..16 (D-01)
RESET ROLE;
DO $$
DECLARE a text; b text;
BEGIN
  UPDATE public.parametros SET valor = 19 WHERE clave = 'suma_factores_hasta';   -- rango alternativo del diseño
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  a := pruebas.error_de($q$SELECT public.ingresar_calificacion(
         '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"PRUEBA-U05A","fecha_pago":"10-05-2025","secuencia_evento":200001}',
         NULL, '{"8": 0.6, "9": 0.45}')$q$);
  RESET ROLE;
  UPDATE public.parametros SET valor = 16 WHERE clave = 'suma_factores_hasta';
  SET LOCAL ROLE authenticated;
  b := pruebas.error_de($q$SELECT public.ingresar_calificacion(
         '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"PRUEBA-U05B","fecha_pago":"10-05-2025","secuencia_evento":200002}',
         NULL, '{"8": 0.6, "16": 0.45}')$q$);
  RESET ROLE;   -- queda en 16, el valor confirmado en la pauta EV3
  PERFORM pruebas.registrar('U-05', 'UNITARIA', 'RF-08 · HU-02 · PR-02',
    'Factores que suman 1,05 no se graban, con el rango 8 a 19 y con el rango 8 a 16',
    '2 × 23514 SUMA_FACTORES_EXCEDE_1', a || ' | ' || b,
    a = '23514 SUMA_FACTORES_EXCEDE_1' AND b = a);
END $$;

-- U-06 (HU-02 escenario 4): secuencia 9.999 y fecha 31-02-2026
DO $$
DECLARE a text; b text;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  a := pruebas.error_de($q$SELECT public.ingresar_calificacion(
         '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"PRUEBA-U06","fecha_pago":"10-05-2025","secuencia_evento":9999}',
         '{"8": 100}')$q$);
  b := pruebas.error_de($q$SELECT public.ingresar_calificacion(
         '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"PRUEBA-U06","fecha_pago":"31-02-2026","secuencia_evento":200003}',
         '{"8": 100}')$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('U-06', 'UNITARIA', 'RF-05 · HU-02 · RNF-12',
    'Secuencia de evento 9.999 y fecha 31-02-2026 se rechazan',
    '23514 (secuencia > 10.000) | 22008 (fecha fuera de rango)', a || ' | ' || b,
    a LIKE '23514%' AND b LIKE '22008%');
END $$;

-- U-07: calificación por montos completa (HU-02 escenario 2) y fecha de modificación (RF-11)
DO $$
DECLARE v_id bigint; f text; t1 timestamptz; t2 timestamptz;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  v_id := public.ingresar_calificacion(
     '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"PRUEBA-U07","fecha_pago":"12-05-2025","secuencia_evento":200007}',
     '{"8": 192770580, "9": 64161878, "10": 0, "11": 111812860}');
  SELECT actualizado_en INTO t1 FROM public.calificaciones WHERE id_calificacion = v_id;
  PERFORM pg_sleep(0.01);
  PERFORM public.modificar_calificacion(v_id, '{"8": 100, "11": 300}');
  SELECT string_agg(numero || '=' || factor, '; ' ORDER BY numero) INTO f FROM public.calificacion_factores WHERE id_calificacion = v_id;
  SELECT actualizado_en INTO t2 FROM public.calificaciones WHERE id_calificacion = v_id;
  RESET ROLE;
  PERFORM pruebas.registrar('U-07', 'UNITARIA', 'RF-11 · HU-03',
    'Modificar montos recalcula los factores, quita columnas que ya no vienen y actualiza la fecha de modificación',
    '8=0.25000000; 11=0.75000000 y fecha posterior', f || CASE WHEN t2 > t1 THEN ' y fecha posterior' ELSE ' y fecha sin cambio' END,
    f = '8=0.25000000; 11=0.75000000' AND t2 > t1);
END $$;
RESET ROLE;
