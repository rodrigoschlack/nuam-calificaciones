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
