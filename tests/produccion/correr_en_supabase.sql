-- =====================================================================
-- Pruebas contra el proyecto Supabase de PRODUCCIÓN sin dejar rastro:
-- todo el guion corre en UNA transacción y termina con un error controlado que devuelve los resultados
-- en el mensaje; PostgreSQL deshace todo (datos de prueba, esquema "pruebas", cambios de parámetros).
-- Se ejecuta desde el editor SQL de Supabase o con la herramienta execute_sql.
-- =====================================================================
CREATE SCHEMA pruebas;
GRANT USAGE ON SCHEMA pruebas TO authenticated, anon;
-- "Iniciar sesión" como un usuario real de Auth: arma los mismos claims del JWT que envía la API
CREATE FUNCTION pruebas.como(p_email text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE u auth.users;
BEGIN
  SELECT * INTO u FROM auth.users WHERE email = p_email;
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email,
          'aal', 'aal2', 'app_metadata', u.raw_app_meta_data)::text, false);
  PERFORM set_config('app.rol_cache', '', false);
END $$;
CREATE FUNCTION pruebas.como_sin_mfa(p_email text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE u auth.users;
BEGIN
  SELECT * INTO u FROM auth.users WHERE email = p_email;
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email,
          'aal', 'aal1', 'app_metadata', u.raw_app_meta_data)::text, false);
  PERFORM set_config('app.rol_cache', '', false);
END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pruebas TO authenticated, anon;

-- ===== db/05_marco_pruebas.sql =====
-- Marco mínimo de pruebas en SQL: cada prueba registra esperado, obtenido y si pasó.
CREATE TABLE IF NOT EXISTS pruebas.resultados (
  orden      serial PRIMARY KEY,
  id_prueba  text NOT NULL,
  tipo       text NOT NULL,          -- UNITARIA | INTEGRACION | RENDIMIENTO | SEGURIDAD
  requisito  text NOT NULL,
  descripcion text NOT NULL,
  esperado   text NOT NULL,
  obtenido   text NOT NULL,
  ok         boolean NOT NULL,
  ms         numeric(12,2),
  ejecutado  timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION pruebas.registrar(p_id text, p_tipo text, p_req text, p_desc text,
                                             p_esperado text, p_obtenido text, p_ok boolean, p_ms numeric DEFAULT NULL)
  RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
  INSERT INTO pruebas.resultados (id_prueba, tipo, requisito, descripcion, esperado, obtenido, ok, ms)
  VALUES (p_id, p_tipo, p_req, p_desc, p_esperado, coalesce(p_obtenido, '(nulo)'), coalesce(p_ok, false), p_ms);
$$;
GRANT EXECUTE ON FUNCTION pruebas.registrar(text, text, text, text, text, text, boolean, numeric) TO authenticated, anon;
GRANT USAGE ON SCHEMA pruebas TO anon;

-- Ejecuta una sentencia y devuelve el texto del error (o 'OK' si no falla). Corre con el rol actual.
CREATE OR REPLACE FUNCTION pruebas.error_de(p_sql text) RETURNS text
  LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'OK';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLSTATE || ' ' || split_part(SQLERRM, ':', 1);
END $$;
GRANT EXECUTE ON FUNCTION pruebas.error_de(text) TO authenticated, anon;

-- ===== db/10_pruebas_unitarias.sql =====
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

-- ===== db/20_pruebas_integracion.sql =====
-- =====================================================================
-- PRUEBAS DE INTEGRACIÓN: funciones + RLS + triggers + bitácora trabajando juntos,
-- con los cuatro perfiles (cada bloque "inicia sesión" con el JWT de un usuario de prueba).
-- =====================================================================

-- I-01 (PR-07, HU-05): versión local del corredor A; la de la Bolsa no cambia y A ve la suya con prioridad
DO $$
DECLARE v_bolsa bigint; v_local bigint; f_bolsa numeric; f_a numeric; f_b numeric; n_a int;
BEGIN
  SELECT id_calificacion INTO v_bolsa FROM public.calificaciones WHERE instrumento = 'EJEMPLO' AND origen = 'BOLSA';
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  v_local := public.copiar_a_local(v_bolsa);
  PERFORM public.modificar_calificacion(v_local, '{"8": 1, "11": 1}');
  SELECT f.factor INTO f_a FROM public.v_calificaciones_vigentes v JOIN public.calificacion_factores f USING (id_calificacion)
   WHERE v.instrumento = 'EJEMPLO' AND f.numero = 8;
  RESET ROLE;
  PERFORM pruebas.como('analista@pacifico.demo');
  SET LOCAL ROLE authenticated;
  SELECT f.factor INTO f_b FROM public.v_calificaciones_vigentes v JOIN public.calificacion_factores f USING (id_calificacion)
   WHERE v.instrumento = 'EJEMPLO' AND f.numero = 8;
  RESET ROLE;
  SELECT factor INTO f_bolsa FROM public.calificacion_factores WHERE id_calificacion = v_bolsa AND numero = 8;
  PERFORM pruebas.registrar('I-01', 'INTEGRACION', 'RF-18 · RF-19 · HU-05 · PR-07',
    'El corredor A modifica una calificación de la Bolsa: queda versión local de A, la de la Bolsa y la que ve B no cambian',
    'A ve 0.50000000; B ve 0.52277431; Bolsa sigue en 0.52277431',
    format('A ve %s; B ve %s; Bolsa sigue en %s', f_a, f_b, f_bolsa),
    f_a = 0.5 AND f_b = 0.52277431 AND f_bolsa = 0.52277431);
END $$;

-- I-02 (PR-08, RNF-02): acceso cruzado entre corredores
DO $$
DECLARE n_ver int; n_upd int; n_del int; e_ins text;
BEGIN
  PERFORM pruebas.como('analista@pacifico.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_ver FROM public.calificaciones WHERE id_corredor = 1;
  UPDATE public.calificaciones SET descripcion = 'hack' WHERE id_corredor = 1;   GET DIAGNOSTICS n_upd = ROW_COUNT;
  DELETE FROM public.calificaciones WHERE id_corredor = 1;                         GET DIAGNOSTICS n_del = ROW_COUNT;
  e_ins := pruebas.error_de($q$INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago,
            secuencia_evento, origen, fuente_ingreso, id_corredor) VALUES (2025,'ACC','HACK','2025-05-05',300000,'CORREDOR','MANUAL',1)$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('I-02', 'SEGURIDAD', 'RNF-02 · SEG-01 · HU-05 · PR-08',
    'El corredor B intenta leer, modificar, borrar y crear registros locales del corredor A',
    '0 filas leídas, 0 modificadas, 0 borradas; inserción rechazada (42501)',
    format('%s leídas, %s modificadas, %s borradas; inserción: %s', n_ver, n_upd, n_del, e_ins),
    n_ver = 0 AND n_upd = 0 AND n_del = 0 AND e_ins LIKE '42501%');
END $$;

-- I-03 (PR-09, RNF-06, SEG-05): nadie puede alterar la bitácora
DO $$
DECLARE a text; b text; c text; d text;
BEGIN
  PERFORM pruebas.como('admin@bolsa.demo');
  SET LOCAL ROLE authenticated;
  a := pruebas.error_de('UPDATE public.bitacora SET accion = ''INGRESO''');
  b := pruebas.error_de('DELETE FROM public.bitacora');
  RESET ROLE;                                     -- dueño de la base (equivale a service_role o a un DBA)
  c := pruebas.error_de('UPDATE public.bitacora SET accion = ''INGRESO'' WHERE id_evento = 1');
  d := pruebas.error_de('TRUNCATE public.bitacora');
  PERFORM pruebas.registrar('I-03', 'SEGURIDAD', 'RF-21 · RNF-06 · SEG-05 · HU-06 · PR-09',
    'Un administrador (API) y el dueño de la base intentan editar, borrar o vaciar la bitácora',
    'API: 42501 permiso denegado ×2 | dueño: 42501 BITACORA_INMUTABLE ×2',
    a || ' | ' || b || ' | ' || c || ' | ' || d,
    a LIKE '42501%' AND b LIKE '42501%' AND c = '42501 BITACORA_INMUTABLE' AND d = '42501 BITACORA_INMUTABLE');
END $$;

-- I-04 (RF-21): cada ingreso, modificación y eliminación deja registro con usuario, acción y valores
DO $$
DECLARE n0 int; n1 int; v_id bigint; u uuid; ok_det boolean;
BEGIN
  SELECT count(*) INTO n0 FROM public.bitacora;
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  v_id := public.ingresar_calificacion(
     '{"ejercicio":2025,"codigo_mercado":"FM","instrumento":"PRUEBA-I04","fecha_pago":"20-05-2025","secuencia_evento":200040}',
     '{"8": 10, "9": 30}');
  PERFORM public.modificar_calificacion(v_id, '{"8": 20, "9": 20}');
  DELETE FROM public.calificaciones WHERE id_calificacion = v_id;
  RESET ROLE;
  SELECT count(*) INTO n1 FROM public.bitacora;
  SELECT id INTO u FROM auth.users WHERE email = 'analista@andes.demo';
  SELECT bool_and(usuario = u) AND bool_or(accion = 'ELIMINACION' AND valores_anteriores IS NOT NULL)
    INTO ok_det FROM public.bitacora WHERE id_evento > n0;
  PERFORM pruebas.registrar('I-04', 'INTEGRACION', 'RF-21 · HU-06 escenario 1',
    'Ingreso, modificación y eliminación de una calificación quedan en la bitácora con usuario y valores antes/después',
    '6 registros (3 de cabecera y 3 de factores), todos con el usuario',
    format('%s registros; usuario y valores correctos: %s', n1 - n0, ok_det), n1 - n0 = 6 AND ok_det);
END $$;

-- I-05 (RF-22, HU-06): lectura de la bitácora por perfil
DO $$
DECLARE n_aud int; n_cor int; n_ajena int; e_aud text;
BEGIN
  PERFORM pruebas.como('auditor@nuam.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_aud FROM public.bitacora WHERE accion = 'MODIFICACION';
  e_aud := pruebas.error_de($q$SELECT public.ingresar_calificacion(
           '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"AUD","fecha_pago":"20-05-2025","secuencia_evento":200050}', '{"8":1}')$q$);
  RESET ROLE;
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*), count(*) FILTER (WHERE id_corredor IS DISTINCT FROM 1) INTO n_cor, n_ajena FROM public.bitacora;
  RESET ROLE;
  PERFORM pruebas.registrar('I-05', 'SEGURIDAD', 'RF-22 · RF-23 · HU-06 · EV3 auditoría local por corredora',
    'El auditor filtra la bitácora y no puede ingresar datos; el corredor ve solo la bitácora de su corredora',
    'Auditor ve registros > 0 y recibe 42501 al ingresar; corredor ve > 0 registros, 0 de otra corredora',
    format('Auditor ve %s; ingreso del auditor: %s; corredor ve %s, de otra corredora %s', n_aud, e_aud, n_cor, n_ajena),
    n_aud > 0 AND e_aud LIKE '42501%' AND n_cor > 0 AND n_ajena = 0);
END $$;

-- I-06: sin sesión (rol anon) no se accede a nada
DO $$
DECLARE a text; b text;
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  SET LOCAL ROLE anon;
  a := pruebas.error_de('SELECT count(*) FROM public.calificaciones');
  b := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"8":1}')$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('I-06', 'SEGURIDAD', 'RNF-01 · SEG-01 · SEG-09',
    'Un visitante sin sesión intenta leer calificaciones y usar el cálculo',
    '42501 permiso denegado ×2', a || ' | ' || b, a LIKE '42501%' AND b LIKE '42501%');
END $$;

-- I-07 (PR-06, HU-04 escenario 2): carga masiva todo o nada
DO $$
DECLARE n0 int; n1 int; e text;
BEGIN
  SELECT count(*) INTO n0 FROM public.calificaciones;
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  e := pruebas.error_de($q$SELECT public.grabar_carga_masiva('FACTOR', '[
     {"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"LOTE-1","fecha_pago":"01-06-2025","secuencia_evento":210001,"factores":{"8":0.5,"9":0.5}},
     {"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"LOTE-2","fecha_pago":"01-06-2025","secuencia_evento":210002,"factores":{"8":0.6,"9":0.45}},
     {"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"LOTE-3","fecha_pago":"01-06-2025","secuencia_evento":210003,"factores":{"8":1}}]')$q$);
  RESET ROLE;
  SELECT count(*) INTO n1 FROM public.calificaciones;
  PERFORM pruebas.registrar('I-07', 'INTEGRACION', 'RF-16 · RNF-09 · HU-04 · PR-06',
    'Un archivo de 3 filas con 1 fila inválida (suma 1,05) no graba ninguna fila',
    'Error 23514 y 0 filas nuevas', e || format(' y %s filas nuevas', n1 - n0), e LIKE '23514%' AND n1 = n0);
END $$;

-- I-08 (RF-17, HU-04 escenario 3): la misma llave actualiza; una llave nueva agrega
DO $$
DECLARE n0 int; n1 int; n2 int; fuente text; f numeric;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  PERFORM public.grabar_carga_masiva('MONTO', '[
     {"ejercicio":2025,"codigo_mercado":"CFI","instrumento":"LOTE-A","fecha_pago":"02-06-2025","secuencia_evento":220001,"montos":{"8":100,"11":100}}]');
  SELECT count(*) INTO n0 FROM public.calificaciones WHERE id_corredor = 1;
  PERFORM public.grabar_carga_masiva('MONTO', '[
     {"ejercicio":2025,"codigo_mercado":"CFI","instrumento":"LOTE-A","fecha_pago":"03-06-2025","secuencia_evento":220001,"montos":{"8":300,"11":100}},
     {"ejercicio":2025,"codigo_mercado":"CFI","instrumento":"LOTE-B","fecha_pago":"03-06-2025","secuencia_evento":220002,"montos":{"8":1}}]');
  SELECT count(*) INTO n1 FROM public.calificaciones WHERE id_corredor = 1;
  SELECT c.fuente_ingreso, fa.factor INTO fuente, f FROM public.calificaciones c
    JOIN public.calificacion_factores fa USING (id_calificacion) WHERE c.instrumento = 'LOTE-A' AND fa.numero = 8;
  RESET ROLE;
  PERFORM pruebas.registrar('I-08', 'INTEGRACION', 'RF-17 · HU-04 escenario 3',
    'Segunda carga con una llave existente y una nueva: actualiza la primera y agrega la segunda',
    '+1 calificación; LOTE-A con factor 8 = 0.75000000 y fuente ARCHIVO',
    format('+%s calificación; LOTE-A con factor 8 = %s y fuente %s', n1 - n0, f, fuente),
    n1 - n0 = 1 AND f = 0.75 AND fuente = 'ARCHIVO');
END $$;

-- I-09: integridad referencial de las tablas que antes estaban sueltas (bitácora, eventos y parámetros)
DO $$
DECLARE v_admin uuid; v_a uuid; firma uuid; e_perfil text; e_auth text; e_bit text; e_evt text; n_huerf int;
BEGIN
  SELECT id INTO v_admin FROM auth.users WHERE email = 'admin@bolsa.demo';
  SELECT id INTO v_a     FROM auth.users WHERE email = 'analista@andes.demo';
  PERFORM pruebas.como('admin@bolsa.demo');
  SET LOCAL ROLE authenticated;
  UPDATE public.parametros SET valor = 19 WHERE clave = 'suma_factores_hasta';   -- el administrador cambia un parámetro
  UPDATE public.parametros SET valor = 16 WHERE clave = 'suma_factores_hasta';   -- y lo vuelve al valor confirmado
  RESET ROLE;
  SELECT actualizado_por INTO firma FROM public.parametros WHERE clave = 'suma_factores_hasta';
  -- intentos de dejar registros huérfanos (con el rol de servicio, que se salta RLS pero no las FK)
  e_perfil := pruebas.error_de(format('DELETE FROM public.perfiles WHERE id = %L', v_a));
  e_auth   := pruebas.error_de($q$DELETE FROM auth.users WHERE email = 'analista@andes.demo'$q$);
  e_bit    := pruebas.error_de($q$INSERT INTO public.bitacora (usuario, accion, forma, tabla, llave_negocio)
                                  VALUES (gen_random_uuid(), 'INGRESO', 'MANUAL', 'calificaciones', 'X')$q$);
  e_evt    := pruebas.error_de($q$INSERT INTO public.eventos_seguridad (usuario, tipo)
                                  VALUES (gen_random_uuid(), 'ACCESO_DENEGADO')$q$);
  SELECT (SELECT count(*) FROM public.bitacora b LEFT JOIN public.perfiles p ON p.id = b.usuario
           WHERE b.usuario IS NOT NULL AND p.id IS NULL)
       + (SELECT count(*) FROM public.eventos_seguridad e LEFT JOIN public.perfiles p ON p.id = e.usuario
           WHERE e.usuario IS NOT NULL AND p.id IS NULL) INTO n_huerf;
  PERFORM pruebas.registrar('I-09', 'INTEGRACION', 'RF-21 · RF-24 · RNF-06 · SEG-05',
    'Bitácora, eventos de seguridad y parámetros quedan ligados a perfiles: se intenta borrar un perfil con actividad y registrar usuarios inexistentes',
    'Parámetro firmado por el administrador; borrar perfil: 23503; borrar usuario Auth: 23503; bitácora y evento con usuario inexistente: 23503; 0 huérfanos',
    format('Parámetro firmado por %s; borrar perfil: %s; borrar usuario Auth: %s; bitácora: %s; evento: %s; %s huérfanos',
           CASE WHEN firma = v_admin THEN 'el administrador' ELSE coalesce(firma::text, 'nadie') END,
           left(e_perfil, 5), left(e_auth, 5), left(e_bit, 5), left(e_evt, 5), n_huerf),
    firma = v_admin AND e_perfil LIKE '23503%' AND e_auth LIKE '23503%' AND e_bit LIKE '23503%'
      AND e_evt LIKE '23503%' AND n_huerf = 0);
END $$;

-- I-10: sin datos en vivo ni asistente de IA (observaciones del docente a la Sumativa 2)
DO $$
DECLARE n_pub int; existe_mcp boolean; e_fuente text;
BEGIN
  SELECT count(*) INTO n_pub FROM pg_publication_tables WHERE pubname = 'supabase_realtime';
  existe_mcp := to_regclass('public.solicitudes_mcp') IS NOT NULL
             OR EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('confirmar_solicitud_mcp', 'es_canal_mcp'));
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  e_fuente := pruebas.error_de($q$SELECT public.ingresar_calificacion(
                '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"VIA-IA","fecha_pago":"05-06-2025","secuencia_evento":230002,"fuente_ingreso":"ASISTENTE_MCP"}', '{"8":1}')$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('I-10', 'INTEGRACION', 'RNF-07 · arquitectura v2.1',
    'La publicación Realtime no incluye tablas; no existen la tabla ni las funciones del asistente; una fuente "ASISTENTE_MCP" se rechaza',
    '0 tablas publicadas en vivo; asistente inexistente; fuente rechazada con 23514',
    format('%s tablas publicadas en vivo; asistente %s; fuente rechazada con %s',
           n_pub, CASE WHEN existe_mcp THEN 'presente' ELSE 'inexistente' END, left(e_fuente, 5)),
    n_pub = 0 AND NOT existe_mcp AND e_fuente LIKE '23514%');
END $$;

-- I-11: periodo cerrado y escalamiento de privilegios
DO $$
DECLARE a text; n_perfil int := 0; n_adm int; e_perfil text;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  a := pruebas.error_de($q$SELECT public.ingresar_calificacion(
         '{"ejercicio":2024,"codigo_mercado":"ACC","instrumento":"CERRADO","fecha_pago":"10-05-2024","secuencia_evento":240001}', '{"8":1}')$q$);
  -- EV3: el cliente ya no tiene permiso UPDATE sobre perfiles (solo la función de administración del servidor)
  e_perfil := pruebas.error_de($q$UPDATE public.perfiles SET rol = 'ADMIN_BOLSA' WHERE id = (SELECT auth.uid())$q$);
  IF e_perfil = 'OK' THEN n_perfil := 1; END IF;
  UPDATE public.calificaciones SET descripcion = 'cambio' WHERE origen = 'BOLSA'; GET DIAGNOSTICS n_adm = ROW_COUNT;
  RESET ROLE;
  PERFORM pruebas.registrar('I-11', 'SEGURIDAD', 'RF-23 · RNF-01 · SEG-01 · HU-07',
    'Un corredor intenta grabar en un periodo cerrado, cambiarse el rol a administrador y editar datos de la Bolsa',
    '23514 PERIODO_CERRADO; 0 perfiles cambiados; 0 calificaciones de la Bolsa cambiadas',
    format('%s; %s perfiles cambiados; %s calificaciones de la Bolsa cambiadas', a, n_perfil, n_adm),
    a = '23514 PERIODO_CERRADO' AND n_perfil = 0 AND n_adm = 0);
END $$;

-- I-12: el administrador de la Bolsa no puede modificar datos locales de un corredor
DO $$
DECLARE n int; n_ver int;
BEGIN
  PERFORM pruebas.como('admin@bolsa.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_ver FROM public.calificaciones WHERE origen = 'CORREDOR';
  UPDATE public.calificaciones SET descripcion = 'cambio' WHERE origen = 'CORREDOR'; GET DIAGNOSTICS n = ROW_COUNT;
  RESET ROLE;
  PERFORM pruebas.registrar('I-12', 'SEGURIDAD', 'RF-18 · RNF-02',
    'El administrador de la Bolsa intenta ver y modificar calificaciones locales de los corredores',
    '0 vistas y 0 modificadas', format('%s vistas y %s modificadas', n_ver, n), n = 0 AND n_ver = 0);
END $$;

-- I-13 (HU-07 escenario 4, SEG-02): un administrador o auditor sin segundo factor (aal1) no accede
DO $$
DECLARE n_bit int; e_ins text; n_aud int;
BEGIN
  PERFORM pruebas.como_sin_mfa('admin@bolsa.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_bit FROM public.bitacora;
  e_ins := pruebas.error_de($q$SELECT public.ingresar_calificacion(
           '{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"SIN-MFA","fecha_pago":"20-05-2025","secuencia_evento":250001}', '{"8":1}')$q$);
  RESET ROLE;
  PERFORM pruebas.como_sin_mfa('auditor@nuam.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_aud FROM public.bitacora;
  RESET ROLE;
  PERFORM pruebas.registrar('I-13', 'SEGURIDAD', 'RF-23 · HU-07 escenario 4 · SEG-02',
    'Administrador y auditor que ingresaron solo con contraseña (sin MFA, aal1) intentan usar el sistema',
    'Administrador: 0 registros de bitácora y 42501 al ingresar; auditor: 0 registros',
    format('Administrador: %s registros y %s; auditor: %s registros', n_bit, e_ins, n_aud),
    n_bit = 0 AND e_ins LIKE '42501%' AND n_aud = 0);
END $$;

-- ===== db/50_pruebas_ev3.sql =====
-- =====================================================================
-- PRUEBAS EV3: requisitos de la pauta de la Evaluación Sumativa N°3
-- (DJ 1948/1922, suma 8..16 <= 1 estricta, auditoría por corredora, RBAC, perfiles inactivos,
--  sin auto-registro, carga masiva con registro, eventos de seguridad)
-- Se ejecutan igual en el PostgreSQL local y en el proyecto Supabase de producción.
-- =====================================================================
RESET ROLE;

-- E-01: ingreso manual DJ 1922 por montos (conversión automática) y DJ 1948 por factores
DO $$
DECLARE id1 bigint; id2 bigint; dj1 text; dj2 text; s1 numeric; f8 numeric;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  id1 := public.ingresar_calificacion('{"ejercicio":2025,"codigo_mercado":"CFI","instrumento":"E01-DJ1922","fecha_pago":"10-06-2025","secuencia_evento":510001,"tipo_declaracion":"DJ1922"}',
                                      '{"8": 192770580, "9": 64161878, "10": 0, "11": 111812860, "17": 1000}');
  id2 := public.ingresar_calificacion('{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E01-DJ1948","fecha_pago":"10-06-2025","secuencia_evento":510002,"tipo_declaracion":"DJ1948"}',
                                      NULL, '{"8": "0.6", "16": "0.4", "20": "0.15"}');
  SELECT tipo_declaracion INTO dj1 FROM public.calificaciones WHERE id_calificacion = id1;
  SELECT tipo_declaracion INTO dj2 FROM public.calificaciones WHERE id_calificacion = id2;
  SELECT sum(factor) FILTER (WHERE numero BETWEEN 8 AND 16), max(factor) FILTER (WHERE numero = 8) INTO s1, f8
    FROM public.calificacion_factores WHERE id_calificacion = id1;
  RESET ROLE;
  PERFORM pruebas.registrar('E-01', 'INTEGRACION', 'Pauta 1.2 · RF-01 · RF-07 · HU-02',
    'Gestión manual: DJ 1922 por montos (conversión automática) y DJ 1948 por factores',
    'DJ1922 y DJ1948 guardadas; F8 = 0.52277431 y suma F8..F16 = 1.00000000',
    format('%s y %s guardadas; F8 = %s y suma F8..F16 = %s', dj1, dj2, f8, s1),
    dj1 = 'DJ1922' AND dj2 = 'DJ1948' AND f8 = 0.52277431 AND s1 = 1);
END $$;

-- E-02: suma F8..F16 = 1,00000001 se rechaza (regla estricta al 8.º decimal); 1,00000000 se acepta
DO $$
DECLARE a text; b text;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  a := pruebas.error_de($q$SELECT public.ingresar_calificacion('{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E02-MAL","fecha_pago":"11-06-2025","secuencia_evento":510003}',
         NULL, '{"8": "0.50000001", "16": "0.5"}')$q$);
  b := pruebas.error_de($q$SELECT public.ingresar_calificacion('{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E02-OK","fecha_pago":"11-06-2025","secuencia_evento":510004}',
         NULL, '{"8": "0.5", "16": "0.5", "17": "0.9"}')$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('E-02', 'UNITARIA', 'Pauta 1.3 · RF-08 · RN-02',
    'Suma de factores 8 a 16: 1,00000001 se rechaza y 1,00000000 se acepta (F17 no entra en la suma)',
    '23514 SUMA_FACTORES_EXCEDE_1 | OK', a || ' | ' || b, a = '23514 SUMA_FACTORES_EXCEDE_1' AND b = 'OK');
END $$;

-- E-03: conversión: montos 1/3 en tres columnas (redondeo simple daría 0,99999999 + ...); suma exacta 1
--       y un monto fuera de la base mayor a la suma se rechaza (factor > 1)
DO $$
DECLARE s numeric; e text;
BEGIN
  SELECT sum(factor) INTO s FROM public.calcular_factores('{"8": 1, "9": 1, "10": 1}') WHERE numero BETWEEN 8 AND 16;
  e := pruebas.error_de($q$SELECT * FROM public.calcular_factores('{"8": 10, "20": 11}')$q$);
  PERFORM pruebas.registrar('E-03', 'UNITARIA', 'Pauta 1.2 · RF-07',
    'Conversión montos -> factores con precisión de 8 decimales (resto mayor) y control de factor > 1',
    'suma 1.00000000 | 22003 FACTOR_FUERA_DE_RANGO', s || ' | ' || e, s = 1 AND e = '22003 FACTOR_FUERA_DE_RANGO');
END $$;

-- E-04: auditoría local por corredora (usuario, corredora, fecha-hora y tipo de modificación)
DO $$
DECLARE n_andes int; n_ajenos int; n_pac int; completos boolean;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*), count(*) FILTER (WHERE id_corredor IS DISTINCT FROM 1),
         bool_and(usuario IS NOT NULL AND fecha IS NOT NULL AND accion IS NOT NULL AND id_corredor = 1)
    INTO n_andes, n_ajenos, completos FROM public.bitacora;
  RESET ROLE;
  PERFORM pruebas.como('analista@pacifico.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_pac FROM public.bitacora WHERE llave_negocio LIKE '%E01-%';
  RESET ROLE;
  PERFORM pruebas.registrar('E-04', 'SEGURIDAD', 'Pauta 1.4 · RF-21 · RF-22',
    'Cada corredora ve solo su bitácora; cada registro tiene usuario, corredora, fecha-hora y tipo de modificación',
    'Andes ve > 0 registros, 0 ajenos, todos completos; Pacífico ve 0 registros de Andes',
    format('Andes ve %s, ajenos %s, completos %s; Pacífico ve %s de Andes', n_andes, n_ajenos, completos, n_pac),
    n_andes > 0 AND n_ajenos = 0 AND completos AND n_pac = 0);
END $$;

-- E-05: la bitácora es inmutable incluso para el dueño de la base (no repudio)
DO $$
DECLARE a text := pruebas.error_de('UPDATE public.bitacora SET accion = ''INGRESO''');
        b text := pruebas.error_de('DELETE FROM public.bitacora');
        c text := pruebas.error_de('TRUNCATE public.bitacora');
BEGIN
  PERFORM pruebas.registrar('E-05', 'SEGURIDAD', 'Pauta 1.4 · RNF-06 · SEG-05',
    'Editar, borrar o vaciar la bitácora con el usuario dueño de la base (más que un administrador)',
    '3 × 42501 BITACORA_INMUTABLE', a || ' | ' || b || ' | ' || c,
    a = '42501 BITACORA_INMUTABLE' AND b = a AND c = a);
END $$;

-- E-06: RBAC: el corredor no puede usar funciones de administración, cambiar parámetros ni publicar datos de la Bolsa
DO $$
DECLARE n_par int; n_per int; e_cor text;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  UPDATE public.parametros SET valor = 19 WHERE clave = 'suma_factores_hasta'; GET DIAGNOSTICS n_par = ROW_COUNT;
  SELECT count(*) INTO n_per FROM public.perfiles WHERE id_corredor IS DISTINCT FROM 1;
  e_cor := pruebas.error_de($q$INSERT INTO public.corredores (rut_corredor, nombre) VALUES ('1-9', 'Falsa')$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('E-06', 'SEGURIDAD', 'Pauta 3.3 · RF-23 · RNF-01 · OWASP A01',
    'Un corredor intenta cambiar un parámetro, ver usuarios de otras organizaciones y crear una corredora',
    '0 parámetros cambiados; 0 perfiles ajenos visibles; 42501 al crear corredora',
    format('%s parámetros cambiados; %s perfiles ajenos visibles; %s', n_par, n_per, e_cor),
    n_par = 0 AND n_per = 0 AND e_cor LIKE '42501%');
END $$;

-- E-07: el administrador cambia el parámetro y queda firmado y en la bitácora
DO $$
DECLARE firma uuid; yo uuid; n int;
BEGIN
  PERFORM pruebas.como('admin@bolsa.demo');
  yo := auth.uid();
  SET LOCAL ROLE authenticated;
  UPDATE public.parametros SET valor = 16 + 0 * valor WHERE clave = 'max_filas_csv';   -- cambio de prueba
  UPDATE public.parametros SET valor = 10000 WHERE clave = 'max_filas_csv';
  RESET ROLE;
  SELECT actualizado_por INTO firma FROM public.parametros WHERE clave = 'max_filas_csv';
  SELECT count(*) INTO n FROM public.bitacora WHERE llave_negocio = 'parametro:max_filas_csv' AND usuario = yo;
  PERFORM pruebas.registrar('E-07', 'INTEGRACION', 'RF-24 · Pauta 1.4',
    'El administrador cambia un parámetro: queda firmado por él y con antes/después en la bitácora',
    'firma = administrador y 2 registros en bitácora', format('firma = %s y %s registros', CASE WHEN firma = yo THEN 'administrador' ELSE 'otro' END, n),
    firma = yo AND n = 2);
END $$;

-- E-08: perfil desactivado: su token sigue siendo válido pero la base no le da acceso a nada
DO $$
DECLARE n_antes int; n_despues int; e text;
BEGIN
  PERFORM pruebas.como('analista@pacifico.demo');
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_antes FROM public.calificaciones;
  RESET ROLE;
  UPDATE public.perfiles SET activo = false WHERE id = auth.uid();
  PERFORM set_config('app.rol_cache', '', true);   -- en la API cada petición es una transacción nueva
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n_despues FROM public.calificaciones;
  e := pruebas.error_de($q$SELECT public.ingresar_calificacion('{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E08","fecha_pago":"11-06-2025","secuencia_evento":510008}', '{"8":1}')$q$);
  RESET ROLE;
  UPDATE public.perfiles SET activo = true WHERE id = auth.uid();
  PERFORM pruebas.registrar('E-08', 'SEGURIDAD', 'RF-23 · Pauta 3.3 · OWASP A01/A07',
    'Un usuario desactivado por el administrador intenta seguir usando su sesión',
    'antes > 0 filas; después 0 filas y 42501 al ingresar', format('antes %s; después %s y %s', n_antes, n_despues, e),
    n_antes > 0 AND n_despues = 0 AND e LIKE '42501%');
END $$;

-- E-09: no hay auto-registro: una cuenta sin rol asignado por el administrador no se crea
DO $$
DECLARE e text := pruebas.error_de($q$INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES (gen_random_uuid(), 'intruso@correo.demo', '{"provider":"email"}')$q$);
BEGIN
  PERFORM pruebas.registrar('E-09', 'SEGURIDAD', 'RF-23 · Pauta 3.3 · OWASP A07',
    'Registro de una cuenta nueva sin rol (lo que haría un auto-registro desde la página)',
    '42501 AUTOREGISTRO_DESHABILITADO', e, e = '42501 AUTOREGISTRO_DESHABILITADO');
END $$;

-- E-10: carga masiva: queda registrada como GRABADA por la base; el cliente no puede falsificar ese registro
DO $$
DECLARE r jsonb; n_reg int; e text;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  r := public.grabar_carga_masiva('MONTO', '[
    {"ejercicio":2025,"codigo_mercado":"FM","instrumento":"E10-A","fecha_pago":"12-06-2025","secuencia_evento":510010,"tipo_declaracion":"DJ1922","montos":{"8":1,"9":1,"10":1}},
    {"ejercicio":2025,"codigo_mercado":"FM","instrumento":"E10-A","fecha_pago":"12-06-2025","secuencia_evento":510011,"montos":{"8":5}}]', 'e10.csv');
  SELECT count(*) INTO n_reg FROM public.cargas_masivas WHERE archivo_path = 'e10.csv' AND estado = 'GRABADA' AND filas_total = 2;
  e := pruebas.error_de($q$INSERT INTO public.cargas_masivas (tipo, archivo_path, estado, filas_total, id_corredor, creado_por)
         VALUES ('MONTO', 'falsa.csv', 'GRABADA', 999, 1, auth.uid())$q$);
  RESET ROLE;
  PERFORM pruebas.registrar('E-10', 'INTEGRACION', 'Pauta 1.3 · RF-14 a RF-17 · OWASP A04',
    'Carga masiva por monto (todo o nada) queda registrada; un registro GRABADA falsificado desde el cliente se rechaza',
    '2 nuevas, 1 registro GRABADA; 42501 al falsificar',
    format('%s nuevas, %s registro GRABADA; %s', r ->> 'nuevas', n_reg, e),
    (r ->> 'nuevas')::int = 2 AND n_reg = 1 AND e LIKE '42501%');
END $$;

-- E-11: carga con una fila que suma más de 1: no se graba ninguna fila (todo o nada)
DO $$
DECLARE n0 int; n1 int; e text;
BEGIN
  SELECT count(*) INTO n0 FROM public.calificaciones;
  PERFORM pruebas.como('analista@andes.demo');
  SET LOCAL ROLE authenticated;
  e := pruebas.error_de($q$SELECT public.grabar_carga_masiva('FACTOR', '[
    {"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E11-OK","fecha_pago":"12-06-2025","secuencia_evento":510020,"factores":{"8":"0.5"}},
    {"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"E11-MAL","fecha_pago":"12-06-2025","secuencia_evento":510021,"factores":{"8":"0.7","15":"0.30000001"}}]')$q$);
  RESET ROLE;
  SELECT count(*) INTO n1 FROM public.calificaciones;
  PERFORM pruebas.registrar('E-11', 'INTEGRACION', 'Pauta 1.3 · RF-08 · RF-16',
    'Carga por factor con una fila cuya suma 8..16 es 1,00000001: se rechaza el archivo completo',
    '23514 SUMA_FACTORES_EXCEDE_1 y 0 filas nuevas', format('%s y %s filas nuevas', e, n1 - n0),
    e = '23514 SUMA_FACTORES_EXCEDE_1' AND n1 = n0);
END $$;

-- E-12: eventos de seguridad: el usuario no puede suplantar a otro ni inventar tipos
DO $$
DECLARE yo uuid; e text; u uuid;
BEGIN
  PERFORM pruebas.como('analista@andes.demo');
  yo := auth.uid();
  SET LOCAL ROLE authenticated;
  PERFORM public.registrar_evento_seguridad('ACCESO_DENEGADO', '{"ruta":"/administracion","usuario":"otra-persona"}');
  e := pruebas.error_de($q$SELECT public.registrar_evento_seguridad('LOGIN_FALLIDO', '{}')$q$);
  RESET ROLE;
  SELECT usuario INTO u FROM public.eventos_seguridad ORDER BY id_evento DESC LIMIT 1;
  PERFORM pruebas.registrar('E-12', 'SEGURIDAD', 'RNF-14 · Ley 21.663 (registro de incidentes)',
    'La aplicación registra un acceso denegado; el usuario del evento lo pone la base (no el cliente)',
    'evento del propio usuario; 22023 al inventar un tipo', format('evento de %s; %s', CASE WHEN u = yo THEN 'el propio usuario' ELSE 'otro' END, e),
    u = yo AND e = '22023 DATOS_INVALIDOS');
END $$;

-- E-13: administrador sin MFA (aal1) no administra: no cambia parámetros ni ve la bitácora
DO $$
DECLARE n_par int; n_bit int;
BEGIN
  PERFORM pruebas.como_sin_mfa('admin@bolsa.demo');
  SET LOCAL ROLE authenticated;
  UPDATE public.parametros SET valor = 19 WHERE clave = 'suma_factores_hasta'; GET DIAGNOSTICS n_par = ROW_COUNT;
  SELECT count(*) INTO n_bit FROM public.bitacora;
  RESET ROLE;
  PERFORM pruebas.registrar('E-13', 'SEGURIDAD', 'Pauta 3.3 · SEG-02 · Decreto 7 (control de acceso)',
    'Administrador con contraseña pero sin segundo factor intenta cambiar un parámetro y leer la bitácora',
    '0 parámetros cambiados y 0 registros visibles', format('%s parámetros cambiados y %s registros visibles', n_par, n_bit),
    n_par = 0 AND n_bit = 0);
END $$;

-- ===== perf/30_pruebas_rendimiento.sql =====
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

-- ===== resultado: se devuelve en el mensaje y se deshace todo =====
RESET ROLE;
DO $$ BEGIN
  RAISE EXCEPTION 'RESULTADOS_PRUEBAS %', (SELECT json_agg(json_build_object('id', id_prueba, 'tipo', tipo, 'ok', ok, 'obtenido', obtenido, 'ms', round(ms)) ORDER BY orden) FROM pruebas.resultados);
END $$;