-- =====================================================================
-- Migración 0002: cálculo de factores, reglas de negocio, bitácora y vista de prioridad local
-- Las funciones de negocio son SECURITY INVOKER: corren con los permisos del usuario, así RLS se aplica.
-- Solo los triggers de bitácora son SECURITY DEFINER (escriben donde el usuario no puede).
-- =====================================================================
CREATE SCHEMA IF NOT EXISTS private;          -- no expuesto por la API REST de Supabase

-- ---------- Datos del token (Supabase pone app_metadata en el JWT; el usuario no puede editarlo) ----------
-- MFA obligatoria para perfiles privilegiados (HU-07 escenario 4, SEG-02): si un ADMIN_BOLSA o AUDITOR
-- no completó el segundo factor (claim aal distinto de aal2), la base lo trata como 'SIN_MFA' y ninguna
-- política le da acceso. La exigencia vive en la base, no solo en la pantalla.
CREATE FUNCTION private.rol() RETURNS text
  LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT CASE
           WHEN r IN ('ADMIN_BOLSA', 'AUDITOR') AND coalesce((SELECT auth.jwt()) ->> 'aal', 'aal1') <> 'aal2' THEN 'SIN_MFA'
           ELSE r
         END
    FROM (SELECT coalesce((SELECT auth.jwt()) -> 'app_metadata' ->> 'rol', '') AS r) x
$$;

CREATE FUNCTION private.id_corredor() RETURNS integer
  LANGUAGE sql STABLE SET search_path = ''
AS $$ SELECT nullif((SELECT auth.jwt()) -> 'app_metadata' ->> 'id_corredor', '')::integer $$;

CREATE FUNCTION private.parametro(p_clave text, p_defecto numeric) RETURNS numeric
  LANGUAGE sql STABLE SET search_path = ''
AS $$ SELECT coalesce((SELECT valor FROM public.parametros WHERE clave = p_clave), p_defecto) $$;

-- ---------- RF-07: Fi = Mi / Σ(M8..M19), NUMERIC y redondeo a 8 decimales ----------
-- p_montos: {"8": 192770580, "9": 64161878, ...}
CREATE FUNCTION public.calcular_factores(p_montos jsonb)
  RETURNS TABLE (numero smallint, monto numeric, factor numeric)
  LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  v_hasta smallint := private.parametro('suma_factores_hasta', 19)::smallint;  -- D-01: 16 o 19
  v_suma  numeric;
BEGIN
  IF p_montos IS NULL OR jsonb_typeof(p_montos) <> 'object' THEN
    RAISE EXCEPTION 'MONTOS_INVALIDOS: se esperaba un objeto {"8": monto, ...}' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(p_montos) e
              WHERE e.key !~ '^[0-9]+$' OR e.key::int NOT BETWEEN 8 AND 37
                 OR e.value !~ '^[0-9]+(\.[0-9]+)?$') THEN
    RAISE EXCEPTION 'MONTOS_INVALIDOS: columnas 8 a 37 y montos numéricos no negativos' USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(sum(e.value::numeric), 0) INTO v_suma
    FROM jsonb_each_text(p_montos) e WHERE e.key::int BETWEEN 8 AND v_hasta;
  IF v_suma = 0 THEN
    RAISE EXCEPTION 'MONTOS_EN_CERO: la suma de los montos 8 a % es 0; no se puede dividir', v_hasta
      USING ERRCODE = '22012';
  END IF;
  RETURN QUERY
    SELECT e.key::smallint, e.value::numeric, round(e.value::numeric / v_suma, 8)
      FROM jsonb_each_text(p_montos) e
     ORDER BY e.key::int;
END $$;

-- ---------- RF-08: la suma de factores 8..19 no puede superar 1 (+ tolerancia de redondeo, Q-15) ----------
-- Hallazgo de la prueba R-01 (ejecución 1): con 12 montos el redondeo dio 1,00000002 y una tolerancia fija
-- de 0,00000001 rechazaba cargas válidas. Se usa media unidad del 8.º decimal por factor sumado.
CREATE FUNCTION private.validar_suma_factores() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
  v_hasta smallint := private.parametro('suma_factores_hasta', 19)::smallint;
  -- cada factor redondeado a 8 decimales puede desviarse hasta 0,000000005: la tolerancia crece con el n.º de factores
  v_tol   numeric  := private.parametro('tolerancia_por_factor', 0.000000005);
  v_id    bigint;
  v_suma  numeric;
BEGIN
  -- LATERAL: una búsqueda por índice (PK) por cada calificación tocada; no depende de estadísticas
  -- (hallazgo de la prueba R-01: con estadísticas desactualizadas el plan hacía 600 millones de comparaciones).
  SELECT n.id_calificacion, s.suma INTO v_id, v_suma
    FROM (SELECT DISTINCT x.id_calificacion FROM nuevos x) n
   CROSS JOIN LATERAL (SELECT sum(f.factor) AS suma, count(*) AS cant
                         FROM public.calificacion_factores f
                        WHERE f.id_calificacion = n.id_calificacion AND f.numero BETWEEN 8 AND v_hasta) s
   WHERE s.suma > 1 + v_tol * s.cant
   LIMIT 1;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'SUMA_FACTORES_EXCEDE_1: la calificación % suma % en los factores 8 a %', v_id, v_suma, v_hasta
      USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_factores_suma_ins AFTER INSERT ON public.calificacion_factores
  REFERENCING NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.validar_suma_factores();
CREATE TRIGGER trg_factores_suma_upd AFTER UPDATE ON public.calificacion_factores
  REFERENCING NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.validar_suma_factores();

-- ---------- Reglas de la calificación: periodo abierto y fecha de última modificación (RF-11) ----------
CREATE FUNCTION private.antes_de_guardar_calificacion() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.periodos_comerciales p WHERE p.ejercicio = NEW.ejercicio AND p.abierto) THEN
    RAISE EXCEPTION 'PERIODO_CERRADO: el ejercicio % no admite cambios', NEW.ejercicio USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'UPDATE' THEN
    NEW.actualizado_en := clock_timestamp();
    NEW.creado_por     := OLD.creado_por;     -- campos de auditoría no editables
    NEW.creado_en      := OLD.creado_en;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_calif_antes BEFORE INSERT OR UPDATE ON public.calificaciones
  FOR EACH ROW EXECUTE FUNCTION private.antes_de_guardar_calificacion();

-- ---------- Bitácora de solo agregado (RF-21, RNF-06, SEG-05) ----------
CREATE FUNCTION private.forma_actual() RETURNS text
  LANGUAGE sql STABLE SET search_path = ''
AS $$ SELECT coalesce(nullif(current_setting('app.forma', true), ''), 'MANUAL') $$;

-- Trigger por SENTENCIA con tablas de transición: una sola inserción en la bitácora para todas las filas
-- afectadas (hallazgo de la prueba R-01: el trigger por fila costaba ~1,7 s en una carga de 10.000 filas).
CREATE FUNCTION private.bitacora_calificaciones() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_nuevos)
    SELECT (SELECT auth.uid()), n.id_corredor, 'INGRESO', private.forma_actual(), 'calificaciones',
           format('%s-%s-%s-%s', n.ejercicio, n.codigo_mercado, n.instrumento, n.secuencia_evento), to_jsonb(n)
      FROM nuevos n;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores, valores_nuevos)
    SELECT (SELECT auth.uid()), n.id_corredor, 'MODIFICACION', private.forma_actual(), 'calificaciones',
           format('%s-%s-%s-%s', n.ejercicio, n.codigo_mercado, n.instrumento, n.secuencia_evento), to_jsonb(a), to_jsonb(n)
      FROM nuevos n JOIN anteriores a USING (id_calificacion);
  ELSE
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores)
    SELECT (SELECT auth.uid()), a.id_corredor, 'ELIMINACION', private.forma_actual(), 'calificaciones',
           format('%s-%s-%s-%s', a.ejercicio, a.codigo_mercado, a.instrumento, a.secuencia_evento), to_jsonb(a)
      FROM anteriores a;
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_calif_bit_ins AFTER INSERT ON public.calificaciones
  REFERENCING NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_calificaciones();
CREATE TRIGGER trg_calif_bit_upd AFTER UPDATE ON public.calificaciones
  REFERENCING OLD TABLE AS anteriores NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_calificaciones();
CREATE TRIGGER trg_calif_bit_del AFTER DELETE ON public.calificaciones
  REFERENCING OLD TABLE AS anteriores FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_calificaciones();

-- Un registro por calificación con todos sus factores (no uno por factor)
CREATE FUNCTION private.bitacora_factores() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_nuevos)
    SELECT (SELECT auth.uid()), c.id_corredor, 'INGRESO', private.forma_actual(), 'calificacion_factores',
           'id:' || n.id_calificacion, jsonb_object_agg('f' || lpad(n.numero::text, 2, '0'), n.factor)
      FROM nuevos n LEFT JOIN public.calificaciones c USING (id_calificacion)
     GROUP BY n.id_calificacion, c.id_corredor;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores, valores_nuevos)
    SELECT (SELECT auth.uid()), c.id_corredor, 'MODIFICACION', private.forma_actual(), 'calificacion_factores',
           'id:' || n.id_calificacion,
           jsonb_object_agg('f' || lpad(a.numero::text, 2, '0'), a.factor),
           jsonb_object_agg('f' || lpad(n.numero::text, 2, '0'), n.factor)
      FROM nuevos n JOIN anteriores a USING (id_calificacion, numero)
      LEFT JOIN public.calificaciones c USING (id_calificacion)
     GROUP BY n.id_calificacion, c.id_corredor;
  ELSE
    INSERT INTO public.bitacora (usuario, id_corredor, accion, forma, tabla, llave_negocio, valores_anteriores)
    SELECT (SELECT auth.uid()), NULL, 'ELIMINACION', private.forma_actual(), 'calificacion_factores',
           'id:' || a.id_calificacion, jsonb_object_agg('f' || lpad(a.numero::text, 2, '0'), a.factor)
      FROM anteriores a GROUP BY a.id_calificacion;
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_factores_bit_ins AFTER INSERT ON public.calificacion_factores
  REFERENCING NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_factores();
CREATE TRIGGER trg_factores_bit_upd AFTER UPDATE ON public.calificacion_factores
  REFERENCING OLD TABLE AS anteriores NEW TABLE AS nuevos FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_factores();
CREATE TRIGGER trg_factores_bit_del AFTER DELETE ON public.calificacion_factores
  REFERENCING OLD TABLE AS anteriores FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_factores();

-- Nadie (ni el dueño de la base ni service_role) puede editar o borrar la bitácora
CREATE FUNCTION private.bitacora_inmutable() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'BITACORA_INMUTABLE: la bitácora es de solo agregado (%)', TG_OP USING ERRCODE = '42501';
END $$;

CREATE TRIGGER trg_bitacora_inmutable BEFORE UPDATE OR DELETE ON public.bitacora
  FOR EACH ROW EXECUTE FUNCTION private.bitacora_inmutable();
CREATE TRIGGER trg_bitacora_sin_truncate BEFORE TRUNCATE ON public.bitacora
  FOR EACH STATEMENT EXECUTE FUNCTION private.bitacora_inmutable();

-- ---------- Ingreso de una calificación (HU-02, HU-03): por montos o por factores ----------
CREATE FUNCTION public.ingresar_calificacion(p_datos jsonb, p_montos jsonb DEFAULT NULL, p_factores jsonb DEFAULT NULL)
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
  PERFORM set_config('app.forma',
          CASE v_fuente WHEN 'ARCHIVO' THEN 'CARGA_MASIVA' ELSE 'MANUAL' END, true);

  INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
                                     valor_historico, factor_actualizacion, acogido_isfut, origen, fuente_ingreso,
                                     id_corredor, creado_por)
  VALUES ((p_datos ->> 'ejercicio')::smallint, p_datos ->> 'codigo_mercado', upper(p_datos ->> 'instrumento'),
          to_date(p_datos ->> 'fecha_pago', 'DD-MM-YYYY'), (p_datos ->> 'secuencia_evento')::bigint,
          p_datos ->> 'descripcion', coalesce((p_datos ->> 'valor_historico')::numeric, 0),
          coalesce((p_datos ->> 'factor_actualizacion')::numeric, 0), coalesce((p_datos ->> 'acogido_isfut')::boolean, false),
          v_origen, v_fuente, v_corr, (SELECT auth.uid()))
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

-- ---------- RF-11: modificar montos y recalcular (o editar factores) ----------
CREATE FUNCTION public.modificar_calificacion(p_id bigint, p_montos jsonb DEFAULT NULL, p_factores jsonb DEFAULT NULL,
                                              p_forma text DEFAULT 'MANUAL')
  RETURNS bigint
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  PERFORM set_config('app.forma', p_forma, true);
  -- toca la fila padre: actualiza la fecha de modificación y pasa por RLS (UPDATE) antes de cambiar factores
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
  ELSIF p_factores IS NOT NULL THEN
    INSERT INTO public.calificacion_factores AS f (id_calificacion, numero, factor)
    SELECT p_id, e.key::smallint, e.value::numeric FROM jsonb_each_text(p_factores) e
    ON CONFLICT (id_calificacion, numero) DO UPDATE SET factor = excluded.factor;
  END IF;
  RETURN p_id;
END $$;

-- ---------- RF-18: versión local de una calificación de la Bolsa (la de la Bolsa no cambia) ----------
CREATE FUNCTION public.copiar_a_local(p_id_bolsa bigint) RETURNS bigint
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE v_id bigint;
BEGIN
  IF private.rol() <> 'CORREDOR' THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: solo un corredor crea versiones locales' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
         valor_historico, factor_actualizacion, acogido_isfut, origen, fuente_ingreso, id_corredor,
         id_calificacion_bolsa, creado_por)
  SELECT b.ejercicio, b.codigo_mercado, b.instrumento, b.fecha_pago, b.secuencia_evento, b.descripcion,
         b.valor_historico, b.factor_actualizacion, b.acogido_isfut, 'CORREDOR', 'MANUAL', private.id_corredor(),
         b.id_calificacion, (SELECT auth.uid())
    FROM public.calificaciones b WHERE b.id_calificacion = p_id_bolsa AND b.origen = 'BOLSA'
  RETURNING id_calificacion INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'NO_ENCONTRADA: calificación de la Bolsa %', p_id_bolsa USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
  SELECT v_id, f.numero, f.monto, f.factor FROM public.calificacion_factores f WHERE f.id_calificacion = p_id_bolsa;
  RETURN v_id;
END $$;

-- ---------- RF-19: vista con prioridad local (la del corredor reemplaza a la de la Bolsa) ----------
CREATE VIEW public.v_calificaciones_vigentes WITH (security_invoker = true) AS
SELECT DISTINCT ON (c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento)
       c.*, (c.origen = 'CORREDOR') AS es_local
  FROM public.calificaciones c
 ORDER BY c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento,
          (c.origen = 'CORREDOR') DESC, c.actualizado_en DESC;

-- ---------- RF-14 a RF-17: grabación atómica de una carga masiva (todo o nada) ----------
-- p_filas: arreglo JSON ya validado por la Edge Function "carga-masiva":
-- [{"ejercicio":2025,"codigo_mercado":"ACC","instrumento":"X","fecha_pago":"05-05-2025",
--   "secuencia_evento":100001,"montos":{"8":...}}]   (o "factores":{"8":...} si p_tipo = 'FACTOR')
CREATE FUNCTION public.grabar_carga_masiva(p_tipo text, p_filas jsonb) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  v_rol    text    := private.rol();
  v_origen text    := CASE WHEN v_rol = 'ADMIN_BOLSA' THEN 'BOLSA' ELSE 'CORREDOR' END;
  v_corr   integer := CASE WHEN v_rol = 'ADMIN_BOLSA' THEN NULL ELSE private.id_corredor() END;
  v_hasta  smallint := private.parametro('suma_factores_hasta', 19)::smallint;
  v_n      integer;
BEGIN
  IF v_rol NOT IN ('CORREDOR', 'ADMIN_BOLSA') THEN
    RAISE EXCEPTION 'ACCESO_DENEGADO: perfil % sin permiso de carga', nullif(v_rol, '') USING ERRCODE = '42501';
  END IF;
  IF p_tipo NOT IN ('MONTO', 'FACTOR') THEN
    RAISE EXCEPTION 'DATOS_INVALIDOS: tipo de carga %', p_tipo USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('app.forma', 'CARGA_MASIVA', true);

  -- 1) Se pasa el JSON a una tabla temporal tipada (y con estadísticas) para que los JOIN sean hash y no anidados
  CREATE TEMP TABLE IF NOT EXISTS tmp_carga (
    fila int, ejercicio smallint, codigo_mercado varchar(5), instrumento varchar(30), fecha_pago date,
    secuencia_evento bigint, descripcion varchar(200), valores jsonb, id_calificacion bigint) ON COMMIT DROP;
  TRUNCATE tmp_carga;
  INSERT INTO tmp_carga (fila, ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion, valores)
  SELECT r.ordinality, (r.value ->> 'ejercicio')::smallint, r.value ->> 'codigo_mercado', upper(r.value ->> 'instrumento'),
         to_date(r.value ->> 'fecha_pago', 'DD-MM-YYYY'), (r.value ->> 'secuencia_evento')::bigint, r.value ->> 'descripcion',
         CASE p_tipo WHEN 'MONTO' THEN r.value -> 'montos' ELSE r.value -> 'factores' END
    FROM jsonb_array_elements(p_filas) WITH ORDINALITY r;
  ANALYZE tmp_carga;

  -- 2) RF-17: si la llave existe se actualiza; si no, se agrega
  WITH ins AS (
    INSERT INTO public.calificaciones AS c (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento,
           descripcion, origen, fuente_ingreso, id_corredor, creado_por)
    SELECT t.ejercicio, t.codigo_mercado, t.instrumento, t.fecha_pago, t.secuencia_evento, t.descripcion,
           v_origen, 'ARCHIVO', v_corr, (SELECT auth.uid())
      FROM tmp_carga t
    ON CONFLICT ON CONSTRAINT llave_negocio_unica DO UPDATE
       SET fecha_pago = excluded.fecha_pago, descripcion = excluded.descripcion, fuente_ingreso = 'ARCHIVO'
    RETURNING c.id_calificacion, c.ejercicio, c.codigo_mercado, c.instrumento, c.secuencia_evento
  )
  UPDATE tmp_carga t SET id_calificacion = i.id_calificacion
    FROM ins i
   WHERE t.ejercicio = i.ejercicio AND t.codigo_mercado = i.codigo_mercado
     AND t.instrumento = i.instrumento AND t.secuencia_evento = i.secuencia_evento;

  -- 3) Factores: se reemplazan los de las calificaciones de la carga
  DELETE FROM public.calificacion_factores WHERE id_calificacion IN (SELECT id_calificacion FROM tmp_carga);

  IF p_tipo = 'MONTO' THEN
    WITH m AS (
      SELECT t.id_calificacion, e.key::smallint AS numero, e.value::numeric AS monto
        FROM tmp_carga t, jsonb_each_text(t.valores) e
    ), s AS (
      SELECT id_calificacion, sum(monto) FILTER (WHERE numero BETWEEN 8 AND v_hasta) AS suma FROM m GROUP BY 1
    )
    INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
    SELECT m.id_calificacion, m.numero, m.monto, round(m.monto / nullif(s.suma, 0), 8)
      FROM m JOIN s USING (id_calificacion);
  ELSE
    INSERT INTO public.calificacion_factores (id_calificacion, numero, factor)
    SELECT t.id_calificacion, e.key::smallint, e.value::numeric
      FROM tmp_carga t, jsonb_each_text(t.valores) e;
  END IF;

  SELECT count(*) INTO v_n FROM tmp_carga;
  RETURN v_n;
END $$;

-- ---------- Parámetros: cada cambio queda firmado por el administrador que lo hizo ----------
CREATE FUNCTION private.antes_de_cambiar_parametro() RETURNS trigger
  LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  NEW.actualizado_por := (SELECT auth.uid());
  NEW.actualizado_en  := clock_timestamp();
  RETURN NEW;
END $$;

CREATE TRIGGER trg_parametros_firma BEFORE INSERT OR UPDATE ON public.parametros
  FOR EACH ROW EXECUTE FUNCTION private.antes_de_cambiar_parametro();
