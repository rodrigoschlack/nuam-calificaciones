-- =====================================================================
-- Migración 0005 (EV3): ajustes exigidos por la pauta de la Evaluación Sumativa N°3
--   1. Tipo de declaración jurada (DJ 1948 / DJ 1922) en cada calificación.
--   2. Validación estricta: suma de factores 8 a 16 <= 1 redondeada al 8.º decimal (sin tolerancia).
--      La conversión montos -> factores usa el método del resto mayor: los factores 8..16
--      suman exactamente 1,00000000, así una conversión válida nunca queda en 1,00000001.
--   3. Auditoría local por corredora: cada corredor lee la bitácora de SU corredora.
--   4. Perfiles: correo visible para el administrador; corredor ve a los usuarios de su corredora;
--      un perfil desactivado pierde todo acceso (también en la base, no solo en la pantalla).
--   5. Sin auto-registro: una cuenta sin perfil asignado por el administrador no se puede crear.
--   6. Bitácora de cambios de parámetros y registro de eventos de seguridad desde la aplicación.
-- =====================================================================

-- ---------- 1. DJ 1948 (acciones) y DJ 1922 (cuotas de fondos) ----------
ALTER TABLE public.calificaciones
  ADD COLUMN tipo_declaracion varchar(6) NOT NULL DEFAULT 'DJ1948'
  CHECK (tipo_declaracion IN ('DJ1948', 'DJ1922'));
CREATE INDEX idx_calif_tipo_dj ON public.calificaciones (tipo_declaracion);

-- La vista se recrea para incluir la nueva columna (c.* se expande al crearla)
DROP VIEW public.v_calificaciones_vigentes;
CREATE VIEW public.v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT DISTINCT ON (c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento)
       c.*, (c.origen = 'CORREDOR') AS es_local
  FROM public.calificaciones c
 ORDER BY c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento,
          (c.origen = 'CORREDOR') DESC, c.actualizado_en DESC;
GRANT SELECT ON public.v_calificaciones_vigentes TO authenticated;

-- ---------- 2. Parámetro confirmado: factores 8 a 16; sin tolerancia ----------
UPDATE public.parametros
   SET valor = 16,
       descripcion = 'Último factor de la suma <= 1 y de la base de conversión (confirmado en la pauta EV3: factores 8 a 16)'
 WHERE clave = 'suma_factores_hasta';
DELETE FROM public.parametros WHERE clave = 'tolerancia_por_factor';

-- Conversión exacta: Fi = Mi / Σ(M8..M16) con 8 decimales.
-- Factores de la base (8..16): método del resto mayor -> la suma es exactamente 1,00000000.
-- Factores fuera de la base (17..37): redondeo normal a 8 decimales y nunca mayores a 1.
CREATE OR REPLACE FUNCTION public.calcular_factores(p_montos jsonb)
  RETURNS TABLE (numero smallint, monto numeric, factor numeric)
  LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  v_hasta smallint := private.parametro('suma_factores_hasta', 16)::smallint;
  v_suma  numeric;
  v_mal   smallint;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    RAISE EXCEPTION 'MONTOS_INVALIDOS: se esperaba un objeto {"8": monto, ...}' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(p_montos) e
              WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37
                 OR e.value !~ '^[0-9]{1,16}(\.[0-9]{1,4})?$') THEN
    RAISE EXCEPTION 'MONTOS_INVALIDOS: columnas 8 a 37 y montos numéricos no negativos (hasta 4 decimales)'
      USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(sum(e.value::numeric), 0) INTO v_suma
    FROM jsonb_each_text(p_montos) e WHERE e.key::int BETWEEN 8 AND v_hasta;
  IF v_suma = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: la suma de los montos 8 a % es 0; no se puede dividir', v_hasta
      USING ERRCODE = '22012';
  END IF;
  SELECT e.key::smallint INTO v_mal FROM jsonb_each_text(p_montos) e
   WHERE e.key::int > v_hasta AND round(e.value::numeric / v_suma, 8) > 1 LIMIT 1;
  IF v_mal IS NOT NULL THEN
    RAISE EXCEPTION 'FACTOR_FUERA_DE_RANGO: el monto % es mayor que la suma de los montos 8 a % (factor > 1)', v_mal, v_hasta
      USING ERRCODE = '22003';
  END IF;
  RETURN QUERY
  WITH m AS (
    SELECT e.key::smallint AS n, e.value::numeric AS v, (e.key::int BETWEEN 8 AND v_hasta) AS en_base
      FROM jsonb_each_text(p_montos) e
  ), b AS (
    SELECT m.*, floor(m.v * 100000000 / v_suma) AS q,
           m.v * 100000000 - floor(m.v * 100000000 / v_suma) * v_suma AS resto
      FROM m
  ), d AS (
    SELECT 100000000 - coalesce(sum(b.q) FILTER (WHERE b.en_base), 0) AS faltan FROM b
  ), r AS (
    SELECT b.*, row_number() OVER (PARTITION BY b.en_base ORDER BY b.resto DESC, b.n) AS puesto FROM b
  )
  SELECT r.n, r.v,
         CASE WHEN r.en_base
              THEN ((r.q + CASE WHEN r.puesto <= d.faltan THEN 1 ELSE 0 END) / 100000000)::numeric(10,8)
              ELSE round(r.v / v_suma, 8)::numeric(10,8) END
    FROM r CROSS JOIN d
   ORDER BY r.n;
END $$;

-- Validación estricta de la pauta: Σ F8..F16 <= 1 (los factores ya tienen 8 decimales; la suma se
-- redondea al 8.º decimal y debe ser <= 1). Sin tolerancia.
CREATE OR REPLACE FUNCTION private.validar_suma_factores() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
  v_hasta smallint := private.parametro('suma_factores_hasta', 16)::smallint;
  v_id    bigint;
  v_suma  numeric;
BEGIN
  SELECT n.id_calificacion, s.suma INTO v_id, v_suma
    FROM (SELECT DISTINCT x.id_calificacion FROM nuevos x) n
   CROSS JOIN LATERAL (SELECT round(sum(f.factor), 8) AS suma
                         FROM public.calificacion_factores f
                        WHERE f.id_calificacion = n.id_calificacion AND f.numero BETWEEN 8 AND v_hasta) s
   WHERE s.suma > 1
   LIMIT 1;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES_EXCEDE_1: la calificación % suma % en los factores 8 a % (máximo 1,00000000)',
      v_id, v_suma, v_hasta USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

-- ---------- Ingreso manual con tipo de declaración ----------
CREATE OR REPLACE FUNCTION public.ingresar_calificacion(p_datos jsonb, p_montos jsonb DEFAULT NULL, p_factores jsonb DEFAULT NULL)
  RETURNS bigint
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  v_rol    text    := private.rol();
  v_origen text;
  v_corr   integer;
  v_fuente text    := coalesce(p_datos ->> 'fuente_ingreso', 'MANUAL');
  v_id     bigint;
BEGIN
  IF v_rol = 'CORREDOR' THEN
    v_origen := 'CORREDOR'; v_corr := private.id_corredor();
  ELSIF v_rol = 'ADMIN_BOLSA' THEN
    v_origen := 'BOLSA';    v_corr := NULL;
  ELSE
    RAISE EXCEPTION 'ACCESO_DENEGADO: el perfil % no puede ingresar calificaciones', nullif(v_rol, '') USING ERRCODE = '42501';
  END IF;
  IF (p_montos IS NULL) = (p_factores IS NULL) THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: indique montos o factores (uno de los dos)' USING ERRCODE = '22023';
  END IF;
  IF p_factores IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_each_text(p_factores) e
       WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37 OR e.value !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$') THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: columnas 8 a 37 y factores entre 0 y 1 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('app.forma', CASE v_fuente WHEN 'ARCHIVO' THEN 'CARGA_MASIVA' ELSE 'MANUAL' END, true);

  INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
                                     valor_historico, factor_actualizacion, acogido_isfut, origen, fuente_ingreso,
                                     id_corredor, creado_por, tipo_declaracion)
  VALUES ((p_datos ->> 'ejercicio')::smallint, p_datos ->> 'codigo_mercado', upper(p_datos ->> 'instrumento'),
          to_date(p_datos ->> 'fecha_pago', 'DD-MM-YYYY'), (p_datos ->> 'secuencia_evento')::bigint,
          p_datos ->> 'descripcion', coalesce((p_datos ->> 'valor_historico')::numeric, 0),
          coalesce((p_datos ->> 'factor_actualizacion')::numeric, 0), coalesce((p_datos ->> 'acogido_isfut')::boolean, false),
          v_origen, v_fuente, v_corr, (SELECT auth.uid()), coalesce(p_datos ->> 'tipo_declaracion', 'DJ1948'))
  RETURNING id_calificacion INTO v_id;

  IF p_montos IS NOT NULL THEN
    INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
    SELECT v_id, c.numero, c.monto, c.factor FROM public.calcular_factores(p_montos) c;
  ELSE
    INSERT INTO public.calificacion_factores (id_calificacion, numero, factor)
    SELECT v_id, e.key::smallint, e.value::numeric FROM jsonb_each_text(p_factores) e;
  END IF;
  RETURN v_id;
END $$;

-- Modificar: ahora también reemplaza el conjunto completo de factores al editar por factores
-- y permite cambiar descripción y tipo de declaración.
CREATE OR REPLACE FUNCTION public.modificar_calificacion(p_id bigint, p_montos jsonb DEFAULT NULL, p_factores jsonb DEFAULT NULL,
                                                        p_forma text DEFAULT 'MANUAL')
  RETURNS bigint
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF private.rol() NOT IN ('CORREDOR', 'ADMIN_BOLSA') THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: perfil sin permiso de modificación' USING ERRCODE = '42501';
  END IF;
  IF p_forma NOT IN ('MANUAL', 'CARGA_MASIVA') THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: forma %', p_forma USING ERRCODE = '22023';
  END IF;
  IF (p_montos IS NULL) = (p_factores IS NULL) THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: indique montos o factores (uno de los dos)' USING ERRCODE = '22023';
  END IF;
  IF p_factores IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_each_text(p_factores) e
       WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37 OR e.value !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$') THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: columnas 8 a 37 y factores entre 0 y 1 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('app.forma', p_forma, true);
  UPDATE public.calificaciones SET actualizado_en = now() WHERE id_calificacion = p_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ENCONTRADA_O_SIN_PERMISO: calificación %', p_id USING ERRCODE = '42501';
  END IF;
  IF p_montos IS NOT NULL THEN
    DELETE FROM public.calificacion_factores
     WHERE id_calificacion = p_id AND numero NOT IN (SELECT k::smallint FROM jsonb_object_keys(p_montos) k);
    INSERT INTO public.calificacion_factores AS f (id_calificacion, numero, monto, factor)
    SELECT p_id, c.numero, c.monto, c.factor FROM public.calcular_factores(p_montos) c
    ON CONFLICT (id_calificacion, numero) DO UPDATE SET monto = excluded.monto, factor = excluded.factor;
  ELSE
    DELETE FROM public.calificacion_factores
     WHERE id_calificacion = p_id AND numero NOT IN (SELECT k::smallint FROM jsonb_object_keys(p_factores) k);
    INSERT INTO public.calificacion_factores AS f (id_calificacion, numero, monto, factor)
    SELECT p_id, e.key::smallint, NULL, e.value::numeric FROM jsonb_each_text(p_factores) e
    ON CONFLICT (id_calificacion, numero) DO UPDATE SET factor = excluded.factor, monto = NULL;
  END IF;
  RETURN p_id;
END $$;

-- Versión local: copia también el tipo de declaración
CREATE OR REPLACE FUNCTION public.copiar_a_local(p_id_bolsa bigint) RETURNS bigint
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE v_id bigint;
BEGIN
  IF private.rol() <> 'CORREDOR' THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: solo un corredor crea versiones locales' USING ERRCODE = '42501';
  END IF;
  PERFORM set_config('app.forma', 'MANUAL', true);
  INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
         valor_historico, factor_actualizacion, acogido_isfut, origen, fuente_ingreso, id_corredor,
         id_calificacion_bolsa, creado_por, tipo_declaracion)
  SELECT b.ejercicio, b.codigo_mercado, b.instrumento, b.fecha_pago, b.secuencia_evento, b.descripcion,
         b.valor_historico, b.factor_actualizacion, b.acogido_isfut, 'CORREDOR', 'MANUAL', private.id_corredor(),
         b.id_calificacion, (SELECT auth.uid()), b.tipo_declaracion
    FROM public.calificaciones b WHERE b.id_calificacion = p_id_bolsa AND b.origen = 'BOLSA'
  RETURNING id_calificacion INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'NO_ENCONTRADA: calificación de la Bolsa %', p_id_bolsa USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
  SELECT v_id, f.numero, f.monto, f.factor FROM public.calificacion_factores f WHERE f.id_calificacion = p_id_bolsa;
  RETURN v_id;
END $$;

-- El registro GRABADA solo lo escribe la base al terminar la transacción de carga (el cliente no puede falsificarlo)
CREATE FUNCTION private.registrar_carga_grabada(p_tipo text, p_archivo text, p_filas integer, p_corr integer) RETURNS bigint
  LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  INSERT INTO public.cargas_masivas (tipo, archivo_path, estado, filas_total, filas_error, id_corredor, creado_por)
  VALUES (p_tipo, left(coalesce(p_archivo, 'sin-archivo.csv'), 300), 'GRABADA', p_filas, 0, p_corr, (SELECT auth.uid()))
  RETURNING id_carga
$$;

-- ---------- Carga masiva: todo o nada, mismo cálculo que el ingreso manual y registro de la carga ----------
DROP FUNCTION public.grabar_carga_masiva(text, jsonb);
CREATE FUNCTION public.grabar_carga_masiva(p_tipo text, p_filas jsonb, p_archivo text DEFAULT 'sin-archivo.csv')
  RETURNS jsonb
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  v_rol     text    := private.rol();
  v_origen  text    := CASE WHEN v_rol = 'ADMIN_BOLSA' THEN 'BOLSA' ELSE 'CORREDOR' END;
  v_corr    integer := CASE WHEN v_rol = 'ADMIN_BOLSA' THEN NULL ELSE private.id_corredor() END;
  v_max     integer := private.parametro('max_filas_csv', 10000)::integer;
  v_n       integer;
  v_nuevas  integer;
  v_id      bigint;
  v_hasta   smallint := private.parametro('suma_factores_hasta', 16)::smallint;
BEGIN
  IF v_rol NOT IN ('CORREDOR', 'ADMIN_BOLSA') THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: perfil % sin permiso de carga', nullif(v_rol, '') USING ERRCODE = '42501';
  END IF;
  IF p_tipo NOT IN ('MONTO', 'FACTOR') THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: tipo de carga %', p_tipo USING ERRCODE = '22023';
  END IF;
  IF p_filas IS NULL OR jsonb_typeof(p_filas) <> 'array' OR jsonb_array_length(p_filas) = 0 THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: la carga no trae filas' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_filas) > v_max THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: la carga supera % filas', v_max USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('app.forma', 'CARGA_MASIVA', true);

  CREATE TEMP TABLE IF NOT EXISTS tmp_carga (
    fila int, ejercicio smallint, codigo_mercado varchar(5), instrumento varchar(30), fecha_pago date,
    secuencia_evento bigint, descripcion varchar(200), tipo_declaracion varchar(6), valores jsonb,
    id_calificacion bigint, existia boolean) ON COMMIT DROP;
  TRUNCATE tmp_carga;
  INSERT INTO tmp_carga (fila, ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
                         tipo_declaracion, valores)
  SELECT r.ordinality, (r.value ->> 'ejercicio')::smallint, r.value ->> 'codigo_mercado', upper(r.value ->> 'instrumento'),
         to_date(r.value ->> 'fecha_pago', 'DD-MM-YYYY'), (r.value ->> 'secuencia_evento')::bigint, r.value ->> 'descripcion',
         coalesce(r.value ->> 'tipo_declaracion', 'DJ1948'),
         CASE p_tipo WHEN 'MONTO' THEN r.value -> 'montos' ELSE r.value -> 'factores' END
    FROM jsonb_array_elements(p_filas) WITH ORDINALITY r;
  ANALYZE tmp_carga;

  IF EXISTS (SELECT 1 FROM tmp_carga GROUP BY ejercicio, codigo_mercado, instrumento, secuencia_evento HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'LLAVE_REPETIDA: el archivo trae dos filas con la misma llave de negocio' USING ERRCODE = '23505';
  END IF;
  IF p_tipo = 'FACTOR' AND EXISTS (SELECT 1 FROM tmp_carga t, jsonb_each_text(t.valores) e
       WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37 OR e.value !~ '^(0(\.[0-9]{1,8})?|1(\.0{1,8})?)$') THEN
    RAISE EXCEPTION 'FACTORES_INVALIDOS: columnas 8 a 37 y factores entre 0 y 1 con hasta 8 decimales' USING ERRCODE = '22023';
  END IF;

  WITH ins AS (
    INSERT INTO public.calificaciones AS c (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento,
           descripcion, origen, fuente_ingreso, id_corredor, creado_por, tipo_declaracion)
    SELECT t.ejercicio, t.codigo_mercado, t.instrumento, t.fecha_pago, t.secuencia_evento, t.descripcion,
           v_origen, 'ARCHIVO', v_corr, (SELECT auth.uid()), t.tipo_declaracion
      FROM tmp_carga t
    ON CONFLICT ON CONSTRAINT llave_negocio_unica DO UPDATE
       SET fecha_pago = excluded.fecha_pago, descripcion = excluded.descripcion, fuente_ingreso = 'ARCHIVO',
           tipo_declaracion = excluded.tipo_declaracion
    RETURNING c.id_calificacion, c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento,
              (c.xmax <> 0) AS existia      -- xmax <> 0: la fila ya existía y se actualizó (ON CONFLICT)
  )
  UPDATE tmp_carga t SET id_calificacion = i.id_calificacion, existia = i.existia
    FROM ins i
   WHERE t.ejercicio = i.ejercicio AND t.codigo_mercado = i.codigo_mercado
     AND t.instrumento = i.instrumento AND t.secuencia_evento = i.secuencia_evento;

  DELETE FROM public.calificacion_factores WHERE id_calificacion IN (SELECT id_calificacion FROM tmp_carga);

  IF p_tipo = 'MONTO' THEN
    -- mismo cálculo exacto que calcular_factores (resto mayor en 8..16), pero en una sola sentencia para todas
    -- las filas (llamar la función fila a fila tardaba ~1 s más en 10.000 filas).
    IF EXISTS (SELECT 1 FROM tmp_carga t, jsonb_each_text(t.valores) e
                WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37
                   OR e.value !~ '^[0-9]{1,16}(\.[0-9]{1,4})?$') THEN
      RAISE EXCEPTION 'MONTOS_INVALIDOS: columnas 8 a 37 y montos numéricos no negativos (hasta 4 decimales)'
        USING ERRCODE = '22023';
    END IF;
    CREATE TEMP TABLE IF NOT EXISTS tmp_montos (id_calificacion bigint, n smallint, v numeric, en_base boolean) ON COMMIT DROP;
    TRUNCATE tmp_montos;
    INSERT INTO tmp_montos
    SELECT t.id_calificacion, e.key::smallint, e.value::numeric, e.key::int BETWEEN 8 AND v_hasta
      FROM tmp_carga t, jsonb_each_text(t.valores) e;
    CREATE TEMP TABLE IF NOT EXISTS tmp_sumas (id_calificacion bigint PRIMARY KEY, tot numeric) ON COMMIT DROP;
    TRUNCATE tmp_sumas;
    INSERT INTO tmp_sumas
    SELECT t.id_calificacion, coalesce(sum(m.v) FILTER (WHERE m.en_base), 0)
      FROM tmp_carga t LEFT JOIN tmp_montos m USING (id_calificacion) GROUP BY t.id_calificacion;
    IF EXISTS (SELECT 1 FROM tmp_sumas WHERE tot = 0) THEN
      RAISE EXCEPTION 'MONTOS_EN_CERO: una fila tiene la suma de los montos 8 a % en 0', v_hasta USING ERRCODE = '22012';
    END IF;
    IF EXISTS (SELECT 1 FROM tmp_montos m JOIN tmp_sumas s USING (id_calificacion)
                WHERE NOT m.en_base AND round(m.v / s.tot, 8) > 1) THEN
      RAISE EXCEPTION 'FACTOR_FUERA_DE_RANGO: un monto fuera de la base es mayor que la suma de los montos 8 a %', v_hasta
        USING ERRCODE = '22003';
    END IF;
    INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
    WITH b AS (
      SELECT m.id_calificacion, m.n, m.v, m.en_base, s.tot,
             div(m.v * 100000000, s.tot) AS q, mod(m.v * 100000000, s.tot) AS resto
        FROM tmp_montos m JOIN tmp_sumas s USING (id_calificacion)
    ), r AS (
      SELECT b.*,
             row_number() OVER (PARTITION BY b.id_calificacion, b.en_base ORDER BY b.resto DESC, b.n) AS puesto,
             100000000 - sum(b.q) OVER (PARTITION BY b.id_calificacion, b.en_base) AS faltan
        FROM b
    )
    SELECT r.id_calificacion, r.n, r.v,
           CASE WHEN r.en_base THEN ((r.q + CASE WHEN r.puesto <= r.faltan THEN 1 ELSE 0 END) / 100000000)::numeric(10,8)
                ELSE round(r.v / r.tot, 8)::numeric(10,8) END
      FROM r;
  ELSE
    INSERT INTO public.calificacion_factores (id_calificacion, numero, factor)
    SELECT t.id_calificacion, e.key::smallint, e.value::numeric
      FROM tmp_carga t, jsonb_each_text(t.valores) e;
  END IF;

  SELECT count(*), count(*) FILTER (WHERE NOT existia) INTO v_n, v_nuevas FROM tmp_carga;
  v_id := private.registrar_carga_grabada(p_tipo, p_archivo, v_n, v_corr);
  RETURN jsonb_build_object('id_carga', v_id, 'filas', v_n, 'nuevas', v_nuevas, 'actualizadas', v_n - v_nuevas);
END $$;

-- ---------- 3. Bitácora: id_corredor también en las eliminaciones de factores ----------
CREATE OR REPLACE FUNCTION private.bitacora_factores() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_usuario uuid := (SELECT auth.uid());
  v_forma   text := private.forma_actual();
BEGIN
  -- Primero se agrupa por calificación (un registro con todos sus factores) y después se une con la
  -- calificación para obtener su llave de negocio y su corredora.
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_nuevos)
    SELECT v_usuario, c.id_corredor, 'INGRESO', v_forma, 'calificacion_factores',
           coalesce(c.ejercicio || '-' || c.codigo_mercado || '-' || c.instrumento || '-' || c.secuencia_evento, 'id:' || g.id),
           g.valores
      FROM (SELECT n.id_calificacion AS id, jsonb_object_agg('f' || lpad(n.numero::text, 2, '0'), n.factor) AS valores
              FROM nuevos n GROUP BY n.id_calificacion) g
      LEFT JOIN public.calificaciones c ON c.id_calificacion = g.id;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores, valores_nuevos)
    SELECT v_usuario, c.id_corredor, 'MODIFICACION', v_forma, 'calificacion_factores',
           coalesce(c.ejercicio || '-' || c.codigo_mercado || '-' || c.instrumento || '-' || c.secuencia_evento, 'id:' || g.id),
           g.antes, g.despues
      FROM (SELECT n.id_calificacion AS id,
                   jsonb_object_agg('f' || lpad(a.numero::text, 2, '0'), a.factor) AS antes,
                   jsonb_object_agg('f' || lpad(n.numero::text, 2, '0'), n.factor) AS despues
              FROM nuevos n JOIN anteriores a USING (id_calificacion, numero) GROUP BY n.id_calificacion) g
      LEFT JOIN public.calificaciones c ON c.id_calificacion = g.id;
  ELSE
    -- si la calificación ya se eliminó (cascada), la corredora es la del usuario que elimina
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores)
    SELECT v_usuario, coalesce(c.id_corredor, private.id_corredor()), 'ELIMINACION', v_forma, 'calificacion_factores',
           coalesce(c.ejercicio || '-' || c.codigo_mercado || '-' || c.instrumento || '-' || c.secuencia_evento, 'id:' || g.id),
           g.antes
      FROM (SELECT a.id_calificacion AS id, jsonb_object_agg('f' || lpad(a.numero::text, 2, '0'), a.factor) AS antes
              FROM anteriores a GROUP BY a.id_calificacion) g
      LEFT JOIN public.calificaciones c ON c.id_calificacion = g.id;
  END IF;
  RETURN NULL;
END $$;

-- Cambios de parámetros también quedan en la bitácora (quién, cuándo, antes y después)
CREATE FUNCTION private.bitacora_parametros() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores, valores_nuevos)
  VALUES ((SELECT auth.uid()), NULL, 'MODIFICACION', 'MANUAL', 'parametros', 'parametro:' || NEW.clave,
          jsonb_build_object('valor', OLD.valor), jsonb_build_object('valor', NEW.valor));
  RETURN NULL;
END $$;
CREATE TRIGGER trg_parametros_bitacora AFTER UPDATE OF valor ON public.parametros
  FOR EACH ROW WHEN (OLD.valor IS DISTINCT FROM NEW.valor) EXECUTE FUNCTION private.bitacora_parametros();

-- ---------- 4. Perfiles: correo, usuarios de la misma corredora y perfiles desactivados ----------
ALTER TABLE public.perfiles ADD COLUMN correo varchar(120);
CREATE UNIQUE INDEX idx_perfiles_correo ON public.perfiles (lower(correo));

-- Un perfil desactivado (o sin perfil) no tiene rol: ninguna política le da acceso aunque su token siga vigente.
-- El resultado se guarda durante la transacción (una petición a la API = una transacción), con el usuario y el
-- nivel de autenticación como llave, para no consultar perfiles en cada fila evaluada por RLS.
CREATE OR REPLACE FUNCTION private.rol() RETURNS text
  LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_jwt   jsonb := auth.jwt();
  v_llave text  := coalesce(v_jwt ->> 'sub', '-') || '|' || coalesce(v_jwt ->> 'aal', 'aal1') || '|'
                   || coalesce(v_jwt -> 'app_metadata' ->> 'rol', '');
  v_cache text  := current_setting('app.rol_cache', true);
  v_rol   text  := coalesce(v_jwt -> 'app_metadata' ->> 'rol', '');
BEGIN
  IF v_cache IS NOT NULL AND split_part(v_cache, '#', 1) = v_llave THEN
    RETURN split_part(v_cache, '#', 2);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.perfiles p WHERE p.id = nullif(v_jwt ->> 'sub', '')::uuid AND p.activo) THEN
    v_rol := 'INACTIVO';
  ELSIF v_rol IN ('ADMIN_BOLSA', 'AUDITOR') AND coalesce(v_jwt ->> 'aal', 'aal1') <> 'aal2' THEN
    v_rol := 'SIN_MFA';
  END IF;
  PERFORM set_config('app.rol_cache', v_llave || '#' || v_rol, true);
  RETURN v_rol;
END $$;

CREATE POLICY perfil_misma_corredora ON public.perfiles FOR SELECT TO authenticated
  USING ((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor()));

-- Lecturas: solo perfiles activos con un rol válido (y con MFA si es privilegiado)
DROP POLICY calif_leer ON public.calificaciones;
CREATE POLICY calif_leer ON public.calificaciones FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR')
         AND (origen = 'BOLSA' OR id_corredor = (SELECT private.id_corredor()) OR (SELECT private.rol()) = 'AUDITOR'));
DROP POLICY catalogo_leer ON public.mercados;
CREATE POLICY catalogo_leer ON public.mercados FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR'));
DROP POLICY periodo_leer ON public.periodos_comerciales;
CREATE POLICY periodo_leer ON public.periodos_comerciales FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR'));
DROP POLICY factor_cat_leer ON public.factores_catalogo;
CREATE POLICY factor_cat_leer ON public.factores_catalogo FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR'));
DROP POLICY parametro_leer ON public.parametros;
CREATE POLICY parametro_leer ON public.parametros FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR'));
DROP POLICY corredor_leer ON public.corredores;
CREATE POLICY corredor_leer ON public.corredores FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('ADMIN_BOLSA', 'AUDITOR')
         OR ((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor())));

-- ---------- 3 (cont.). Auditoría local por corredora ----------
DROP POLICY bitacora_leer ON public.bitacora;
CREATE POLICY bitacora_leer ON public.bitacora FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('AUDITOR', 'ADMIN_BOLSA')
         OR ((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor())));

-- Las cargas de una corredora las ven todos sus corredores (no solo quien la subió)
DROP POLICY cargas_leer ON public.cargas_masivas;
CREATE POLICY cargas_leer ON public.cargas_masivas FOR SELECT TO authenticated
  USING (creado_por = (SELECT auth.uid())
         OR (SELECT private.rol()) IN ('AUDITOR', 'ADMIN_BOLSA')
         OR ((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor())));

-- ---------- 5. Sin auto-registro (defensa en profundidad además de desactivar el registro en Auth) ----------
-- Solo se crean cuentas que traen un rol en app_metadata (lo pone el administrador con la clave de servicio).
CREATE FUNCTION private.bloquear_autoregistro() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF coalesce(NEW.raw_app_meta_data ->> 'rol', '') NOT IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR') THEN
    RAISE EXCEPTION 'AUTOREGISTRO_DESHABILITADO: las cuentas las crea el administrador' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_bloquear_autoregistro BEFORE INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION private.bloquear_autoregistro();
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    GRANT USAGE ON SCHEMA private TO supabase_auth_admin;
    GRANT EXECUTE ON FUNCTION private.bloquear_autoregistro() TO supabase_auth_admin;
  END IF;
END $$;

-- ---------- 6. Eventos de seguridad reportados por la aplicación (el usuario no puede suplantar a otro) ----------
CREATE FUNCTION public.registrar_evento_seguridad(p_tipo text, p_detalle jsonb DEFAULT '{}'::jsonb) RETURNS void
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF p_tipo NOT IN ('ACCESO_DENEGADO', 'ERROR_CARGA') THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: tipo de evento %', p_tipo USING ERRCODE = '22023';
  END IF;
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: se requiere sesión' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.eventos_seguridad (usuario, tipo, detalle)
  VALUES ((SELECT auth.uid()), p_tipo,
          jsonb_build_object('detalle', left(coalesce(p_detalle, '{}'::jsonb)::text, 2000), 'rol', private.rol()));
END $$;

-- ---------- Permisos (mínimo privilegio) ----------
REVOKE ALL ON FUNCTION public.grabar_carga_masiva(text, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.registrar_evento_seguridad(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grabar_carga_masiva(text, jsonb, text), public.registrar_evento_seguridad(text, jsonb)
  TO authenticated;
REVOKE ALL ON FUNCTION private.bitacora_parametros(), private.bloquear_autoregistro() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.calcular_factores(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.calcular_factores(jsonb) TO authenticated;
DROP POLICY cargas_crear ON public.cargas_masivas;
CREATE POLICY cargas_crear ON public.cargas_masivas FOR INSERT TO authenticated
  WITH CHECK (creado_por = (SELECT auth.uid()) AND estado = 'RECHAZADA'
              AND (SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA')
              AND id_corredor IS NOT DISTINCT FROM (SELECT private.id_corredor()));
DROP POLICY cargas_actualizar ON public.cargas_masivas;
-- el cliente ya no inserta ni actualiza cargas directamente (lo hace grabar_carga_masiva o el servidor)
REVOKE INSERT, UPDATE ON public.cargas_masivas FROM authenticated;
GRANT INSERT ON public.cargas_masivas TO authenticated;   -- solo para registrar cargas RECHAZADAS (política cargas_crear)
-- Perfiles y corredores: los crea/edita la función de administración (servidor); el cliente solo lee
REVOKE INSERT, UPDATE ON public.perfiles FROM authenticated;
