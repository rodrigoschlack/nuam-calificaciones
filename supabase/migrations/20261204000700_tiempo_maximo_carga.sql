-- =====================================================================
-- Migración 0007 (EV3): la carga masiva de 10.000 filas (todo o nada en UNA transacción) tarda ~7 s en el plan
-- gratuito de Supabase; el límite por defecto del rol authenticated es 8 s. Se amplía a 30 s para no cortar
-- cargas válidas cerca del máximo permitido (RNF-04). Los demás roles mantienen sus límites.
-- =====================================================================
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    ALTER ROLE authenticated SET statement_timeout = '30s';
  END IF;
END $$;
NOTIFY pgrst, 'reload config';
