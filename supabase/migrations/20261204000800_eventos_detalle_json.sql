-- Migración 0008 (EV3): el detalle del evento de seguridad se guarda como JSON (antes quedaba como texto escapado)
CREATE OR REPLACE FUNCTION public.registrar_evento_seguridad(p_tipo text, p_detalle jsonb DEFAULT '{}'::jsonb) RETURNS void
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
          CASE WHEN jsonb_typeof(p_detalle) = 'object' AND length(p_detalle::text) <= 2000 THEN p_detalle
               ELSE jsonb_build_object('truncado', true) END
          || jsonb_build_object('rol', private.rol()));
END $$;
REVOKE ALL ON FUNCTION public.registrar_evento_seguridad(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_evento_seguridad(text, jsonb) TO authenticated;
