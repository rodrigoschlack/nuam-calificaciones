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
