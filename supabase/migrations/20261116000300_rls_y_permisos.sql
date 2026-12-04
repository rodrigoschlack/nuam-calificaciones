-- =====================================================================
-- Migración 0003: autorización (RBAC + Row Level Security) y permisos mínimos
-- Roles de negocio en el token: app_metadata.rol = CORREDOR | ADMIN_BOLSA | AUDITOR
-- y app_metadata.id_corredor para el perfil CORREDOR. Solo el servidor (service_role)
-- puede escribir app_metadata; user_metadata NO se usa para autorizar (el usuario lo edita).
-- =====================================================================

-- RLS activado en TODAS las tablas expuestas (SEG-09)
ALTER TABLE public.mercados              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.periodos_comerciales  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.factores_catalogo     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.parametros            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.corredores            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.perfiles              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calificaciones        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calificacion_factores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cargas_masivas        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bitacora              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.eventos_seguridad     ENABLE ROW LEVEL SECURITY;

-- El rol anónimo (sin sesión) no ve nada
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, PUBLIC;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA private TO authenticated;

GRANT SELECT ON public.mercados, public.periodos_comerciales, public.factores_catalogo, public.parametros,
                public.corredores, public.perfiles, public.calificaciones, public.calificacion_factores,
                public.cargas_masivas, public.bitacora, public.eventos_seguridad,
                public.v_calificaciones_vigentes TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.calificaciones, public.calificacion_factores TO authenticated;
GRANT INSERT, UPDATE ON public.mercados, public.periodos_comerciales, public.parametros, public.corredores,
                        public.perfiles, public.cargas_masivas TO authenticated;
GRANT EXECUTE ON FUNCTION public.calcular_factores(jsonb), public.ingresar_calificacion(jsonb, jsonb, jsonb),
                          public.modificar_calificacion(bigint, jsonb, jsonb, text), public.copiar_a_local(bigint),
                          public.grabar_carga_masiva(text, jsonb) TO authenticated;
-- Bitácora y eventos: nadie los modifica desde la API (solo agrega el trigger SECURITY DEFINER)
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.bitacora, public.eventos_seguridad FROM PUBLIC, anon, authenticated;

-- ---------- Catálogos: todos los usuarios con sesión leen; solo ADMIN_BOLSA mantiene (RF-24) ----------
CREATE POLICY catalogo_leer ON public.mercados             FOR SELECT TO authenticated USING (true);
CREATE POLICY catalogo_admin ON public.mercados            FOR ALL    TO authenticated
  USING ((SELECT private.rol()) = 'ADMIN_BOLSA') WITH CHECK ((SELECT private.rol()) = 'ADMIN_BOLSA');
CREATE POLICY periodo_leer ON public.periodos_comerciales  FOR SELECT TO authenticated USING (true);
CREATE POLICY periodo_admin ON public.periodos_comerciales FOR ALL    TO authenticated
  USING ((SELECT private.rol()) = 'ADMIN_BOLSA') WITH CHECK ((SELECT private.rol()) = 'ADMIN_BOLSA');
CREATE POLICY factor_cat_leer ON public.factores_catalogo  FOR SELECT TO authenticated USING (true);
CREATE POLICY parametro_leer ON public.parametros          FOR SELECT TO authenticated USING (true);
CREATE POLICY parametro_admin ON public.parametros         FOR UPDATE TO authenticated
  USING ((SELECT private.rol()) = 'ADMIN_BOLSA') WITH CHECK ((SELECT private.rol()) = 'ADMIN_BOLSA');

-- ---------- Corredores y perfiles (RF-23) ----------
CREATE POLICY corredor_leer ON public.corredores FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('ADMIN_BOLSA', 'AUDITOR') OR id_corredor = (SELECT private.id_corredor()));
CREATE POLICY corredor_admin ON public.corredores FOR ALL TO authenticated
  USING ((SELECT private.rol()) = 'ADMIN_BOLSA') WITH CHECK ((SELECT private.rol()) = 'ADMIN_BOLSA');

CREATE POLICY perfil_propio ON public.perfiles FOR SELECT TO authenticated
  USING (id = (SELECT auth.uid()) OR (SELECT private.rol()) IN ('ADMIN_BOLSA', 'AUDITOR'));
CREATE POLICY perfil_admin ON public.perfiles FOR ALL TO authenticated
  USING ((SELECT private.rol()) = 'ADMIN_BOLSA') WITH CHECK ((SELECT private.rol()) = 'ADMIN_BOLSA');

-- ---------- Calificaciones (RF-18, RF-19, RNF-02) ----------
-- Leer: Bolsa (todos); lo local solo su corredor; el auditor ve todo en solo lectura.
CREATE POLICY calif_leer ON public.calificaciones FOR SELECT TO authenticated
  USING (origen = 'BOLSA'
         OR id_corredor = (SELECT private.id_corredor())
         OR (SELECT private.rol()) = 'AUDITOR');
-- Escribir: el corredor solo filas locales de su corredora; el administrador solo filas de la Bolsa.
CREATE POLICY calif_insertar ON public.calificaciones FOR INSERT TO authenticated
  WITH CHECK (((SELECT private.rol()) = 'CORREDOR' AND origen = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor()))
           OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND origen = 'BOLSA' AND id_corredor IS NULL));
CREATE POLICY calif_modificar ON public.calificaciones FOR UPDATE TO authenticated
  USING (((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor()))
      OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND origen = 'BOLSA'))
  WITH CHECK (((SELECT private.rol()) = 'CORREDOR' AND origen = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor()))
           OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND origen = 'BOLSA' AND id_corredor IS NULL));
CREATE POLICY calif_eliminar ON public.calificaciones FOR DELETE TO authenticated
  USING (((SELECT private.rol()) = 'CORREDOR' AND id_corredor = (SELECT private.id_corredor()))
      OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND origen = 'BOLSA'));

-- Factores: heredan los permisos de su calificación.
-- Se usa "id IN (SELECT ...)" y no un EXISTS correlacionado ni una función por fila: PostgreSQL
-- calcula el conjunto una sola vez por sentencia (hallazgo de la prueba R-01: 14 s -> ver resultados).
CREATE POLICY factores_leer ON public.calificacion_factores FOR SELECT TO authenticated
  USING (id_calificacion IN (SELECT c.id_calificacion FROM public.calificaciones c));   -- RLS de calificaciones aplica
CREATE POLICY factores_insertar ON public.calificacion_factores FOR INSERT TO authenticated
  WITH CHECK (id_calificacion IN (SELECT c.id_calificacion FROM public.calificaciones c
               WHERE ((SELECT private.rol()) = 'CORREDOR' AND c.id_corredor = (SELECT private.id_corredor()))
                  OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND c.origen = 'BOLSA')));
CREATE POLICY factores_modificar ON public.calificacion_factores FOR UPDATE TO authenticated
  USING (id_calificacion IN (SELECT c.id_calificacion FROM public.calificaciones c
               WHERE ((SELECT private.rol()) = 'CORREDOR' AND c.id_corredor = (SELECT private.id_corredor()))
                  OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND c.origen = 'BOLSA')))
  WITH CHECK (id_calificacion IN (SELECT c.id_calificacion FROM public.calificaciones c
               WHERE ((SELECT private.rol()) = 'CORREDOR' AND c.id_corredor = (SELECT private.id_corredor()))
                  OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND c.origen = 'BOLSA')));
CREATE POLICY factores_eliminar ON public.calificacion_factores FOR DELETE TO authenticated
  USING (id_calificacion IN (SELECT c.id_calificacion FROM public.calificaciones c
               WHERE ((SELECT private.rol()) = 'CORREDOR' AND c.id_corredor = (SELECT private.id_corredor()))
                  OR ((SELECT private.rol()) = 'ADMIN_BOLSA' AND c.origen = 'BOLSA')));

-- ---------- Cargas masivas ----------
CREATE POLICY cargas_leer ON public.cargas_masivas FOR SELECT TO authenticated
  USING (creado_por = (SELECT auth.uid()) OR (SELECT private.rol()) = 'AUDITOR');
CREATE POLICY cargas_crear ON public.cargas_masivas FOR INSERT TO authenticated
  WITH CHECK (creado_por = (SELECT auth.uid()) AND (SELECT private.rol()) IN ('CORREDOR', 'ADMIN_BOLSA'));
CREATE POLICY cargas_actualizar ON public.cargas_masivas FOR UPDATE TO authenticated
  USING (creado_por = (SELECT auth.uid())) WITH CHECK (creado_por = (SELECT auth.uid()));

-- ---------- Bitácora y eventos de seguridad: lectura para auditor y administrador (RF-22, RNF-14) ----------
CREATE POLICY bitacora_leer ON public.bitacora FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('AUDITOR', 'ADMIN_BOLSA'));
CREATE POLICY eventos_leer ON public.eventos_seguridad FOR SELECT TO authenticated
  USING ((SELECT private.rol()) IN ('AUDITOR', 'ADMIN_BOLSA'));
