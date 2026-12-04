-- Usuarios de prueba (datos ficticios). En Supabase se crean con Auth (invitación del administrador).
INSERT INTO auth.users (email, raw_app_meta_data) VALUES
  ('analista@andes.demo',   '{"rol":"CORREDOR","id_corredor":1}'),
  ('analista@pacifico.demo','{"rol":"CORREDOR","id_corredor":2}'),
  ('admin@bolsa.demo',      '{"rol":"ADMIN_BOLSA"}'),
  ('auditor@nuam.demo',     '{"rol":"AUDITOR"}');
INSERT INTO public.perfiles (id, nombre, rol, id_corredor)
SELECT id, split_part(email,'@',1) || ' (' || split_part(email,'@',2) || ')',
       raw_app_meta_data->>'rol', (raw_app_meta_data->>'id_corredor')::int FROM auth.users;
