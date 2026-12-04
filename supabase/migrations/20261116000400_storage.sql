-- =====================================================================
-- Migración 0004: datos no estructurados en Supabase Storage
-- (solo existe en Supabase; en el PostgreSQL de pruebas local este bloque no hace nada)
-- =====================================================================
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    -- Bucket privado para los CSV originales de cada carga masiva (evidencia de auditoría)
    INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    VALUES ('cargas', 'cargas', false, 5242880, ARRAY['text/csv'])
    ON CONFLICT (id) DO NOTHING;

    -- Ruta: cargas/<uid del usuario>/<fecha>_<archivo>.csv ; cada uno sube y lee solo su carpeta
    EXECUTE $p$CREATE POLICY cargas_subir_propio ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'cargas' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)$p$;
    EXECUTE $p$CREATE POLICY cargas_leer_propio ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'cargas' AND ((storage.foldername(name))[1] = (SELECT auth.uid())::text
                                       OR (SELECT private.rol()) = 'AUDITOR'))$p$;
    -- Sin política de UPDATE ni DELETE: el archivo original no se modifica (evidencia)
  END IF;

END $$;

-- Sin Realtime: ninguna tabla se publica en supabase_realtime. La grilla se actualiza al buscar
-- y después de cada grabación (consulta bajo demanda): no se mantienen conexiones abiertas ni datos en vivo.
