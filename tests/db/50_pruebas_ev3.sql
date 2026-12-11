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
-- (el trigger es diferido desde la migración 0009: se fuerza su revisión con SET CONSTRAINTS ... IMMEDIATE)
DO $$
DECLARE e text;
BEGIN
  BEGIN
    INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES (gen_random_uuid(), 'intruso@correo.demo', '{"provider":"email"}');
    SET CONSTRAINTS ALL IMMEDIATE;
    e := 'SIN ERROR';
  EXCEPTION WHEN OTHERS THEN
    e := SQLSTATE || ' ' || split_part(SQLERRM, ':', 1);
  END;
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
