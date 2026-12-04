-- =====================================================================
-- Usuarios de DEMOSTRACIÓN (datos ficticios). Se ejecuta una sola vez en el editor SQL de Supabase.
-- La contraseña NO está en el repositorio: reemplace :CLAVE_DEMO antes de ejecutar (se entrega al docente aparte).
-- Las cuentas reales se crean desde la aplicación (Administración → Crear usuario), nunca con auto-registro.
-- =====================================================================
DO $$
DECLARE r record; v_id uuid; v_clave text := ':CLAVE_DEMO';
BEGIN
  IF v_clave = ':CLAVE_DEMO' THEN RAISE EXCEPTION 'Reemplace :CLAVE_DEMO por la contraseña de demostración'; END IF;
  FOR r IN SELECT * FROM (VALUES
    ('admin@bolsa.demo', 'Paula Fuentes', 'ADMIN_BOLSA', NULL::int),
    ('auditor@nuam.demo', 'Andrés Vera', 'AUDITOR', NULL),
    ('analista@andes.demo', 'Camila Rojas', 'CORREDOR', 1),
    ('analista@pacifico.demo', 'Diego Soto', 'CORREDOR', 2)) AS t(correo, nombre, rol, corr)
  LOOP
    v_id := gen_random_uuid();
    INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                            confirmation_token, recovery_token, email_change_token_new, email_change,
                            email_change_token_current, phone_change, phone_change_token, reauthentication_token)
    VALUES ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', r.correo,
            extensions.crypt(v_clave, extensions.gen_salt('bf')), now(),
            jsonb_strip_nulls(jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'),
                                                 'rol', r.rol, 'id_corredor', r.corr)),
            jsonb_build_object('nombre', r.nombre), now(), now(), '', '', '', '', '', '', '', '');
    INSERT INTO auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    VALUES (gen_random_uuid(), v_id, v_id::text,
            jsonb_build_object('sub', v_id::text, 'email', r.correo, 'email_verified', true, 'phone_verified', false),
            'email', now(), now(), now());
    INSERT INTO public.perfiles (id, nombre, correo, rol, id_corredor) VALUES (v_id, r.nombre, r.correo, r.rol, r.corr);
  END LOOP;
END $$;
