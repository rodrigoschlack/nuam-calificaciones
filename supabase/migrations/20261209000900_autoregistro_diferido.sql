-- Corrige el bloqueo de auto-registro: el Administrador no podía crear usuarios.
-- Causa: Supabase Auth (GoTrue), al crear un usuario desde la API de administración, primero inserta la fila
-- en auth.users solo con {provider, providers} y después, en la MISMA transacción, agrega el app_metadata
-- (rol, id_corredor). El trigger BEFORE INSERT veía la fila sin rol y la rechazaba.
-- Solución: un trigger de restricción DIFERIDO que revisa la fila al confirmar la transacción.
--   * Alta por el Administrador (Edge Function gestion-usuarios): al confirmar ya tiene rol -> se acepta.
--   * Auto-registro público (/auth/v1/signup): nunca recibe rol -> se rechaza y no se crea la cuenta.

DROP TRIGGER IF EXISTS trg_bloquear_autoregistro ON auth.users;

CREATE OR REPLACE FUNCTION private.bloquear_autoregistro() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_rol text;
BEGIN
  -- Se lee la fila tal como quedó al final de la transacción (NEW es la versión del INSERT original)
  SELECT u.raw_app_meta_data ->> 'rol' INTO v_rol FROM auth.users u WHERE u.id = NEW.id;
  IF NOT FOUND THEN
    RETURN NULL;   -- la fila se borró en la misma transacción (compensación): nada que validar
  END IF;
  IF coalesce(v_rol, '') NOT IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR') THEN
    RAISE EXCEPTION 'AUTOREGISTRO_DESHABILITADO: las cuentas las crea el administrador' USING ERRCODE = '42501';
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER trg_bloquear_autoregistro
  AFTER INSERT ON auth.users
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION private.bloquear_autoregistro();

REVOKE ALL ON FUNCTION private.bloquear_autoregistro() FROM PUBLIC, anon, authenticated;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    GRANT EXECUTE ON FUNCTION private.bloquear_autoregistro() TO supabase_auth_admin;
  END IF;
END $$;
