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
