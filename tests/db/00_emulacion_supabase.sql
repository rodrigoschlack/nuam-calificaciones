-- =====================================================================
-- SOLO PARA PRUEBAS LOCALES: emula lo mínimo de Supabase para correr las migraciones
-- en un PostgreSQL 16 sin Supabase (roles anon/authenticated/service_role, esquema auth,
-- auth.uid() y auth.jwt() leyendo request.jwt.claims, igual que en Supabase).
-- En el proyecto Supabase real esto ya existe y este archivo NO se ejecuta.
-- =====================================================================
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')          THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role')  THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS auth;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

CREATE TABLE IF NOT EXISTS auth.users (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email              text UNIQUE NOT NULL,
  raw_app_meta_data  jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at         timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION auth.jwt() RETURNS jsonb
  LANGUAGE sql STABLE
AS $$ SELECT coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;

CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid
  LANGUAGE sql STABLE
AS $$ SELECT nullif(auth.jwt() ->> 'sub', '')::uuid $$;

GRANT EXECUTE ON FUNCTION auth.jwt(), auth.uid() TO anon, authenticated, service_role;

-- Helpers de prueba: "iniciar sesión" como un usuario (equivale a enviar su JWT a la API)
CREATE SCHEMA IF NOT EXISTS pruebas;
CREATE OR REPLACE FUNCTION pruebas.como(p_email text) RETURNS void
  LANGUAGE plpgsql
AS $$
DECLARE u auth.users;
BEGIN
  SELECT * INTO u FROM auth.users WHERE email = p_email;
  PERFORM set_config('request.jwt.claims',
          jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal2',
                             'app_metadata', u.raw_app_meta_data)::text, false);
END $$;
GRANT USAGE ON SCHEMA pruebas TO authenticated;
GRANT EXECUTE ON FUNCTION pruebas.como(text) TO authenticated;
GRANT SELECT ON auth.users TO authenticated;

-- Supabase crea la publicación supabase_realtime vacía; las tablas solo entran si una migración las agrega.
SET client_min_messages = error;   -- sin el aviso de wal_level de un PostgreSQL local
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    CREATE PUBLICATION supabase_realtime;
  END IF;
END $$;
RESET client_min_messages;

-- Sesión con contraseña pero SIN segundo factor (aal1)
CREATE OR REPLACE FUNCTION pruebas.como_sin_mfa(p_email text) RETURNS void
  LANGUAGE plpgsql
AS $$
DECLARE u auth.users;
BEGIN
  SELECT * INTO u FROM auth.users WHERE email = p_email;
  PERFORM set_config('request.jwt.claims',
          jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal1',
                             'app_metadata', u.raw_app_meta_data)::text, false);
END $$;
GRANT EXECUTE ON FUNCTION pruebas.como_sin_mfa(text) TO authenticated;
