-- =====================================================================
-- Mantenedor de Calificaciones Tributarias · nuam Exchange
-- Migración 0001: tablas, claves e integridad referencial (PostgreSQL / Supabase)
-- Convención: snake_case; montos y factores en NUMERIC (nunca FLOAT).
-- =====================================================================

-- ---------- Catálogos (RF-24) ----------
CREATE TABLE public.mercados (
  codigo      varchar(5)   PRIMARY KEY,                 -- ACC, CFI, FM (código único, Q-05)
  nombre      varchar(60)  NOT NULL UNIQUE,
  activo      boolean      NOT NULL DEFAULT true
);

CREATE TABLE public.periodos_comerciales (
  ejercicio   smallint     PRIMARY KEY CHECK (ejercicio BETWEEN 2000 AND 2100),
  abierto     boolean      NOT NULL DEFAULT true        -- un periodo cerrado no admite cambios
);

CREATE TABLE public.factores_catalogo (
  numero      smallint     PRIMARY KEY CHECK (numero BETWEEN 8 AND 37),
  rotulo      text         NOT NULL,                    -- rótulo del certificado del SII (hoja 3.2 del HDU)
  grupo       varchar(40)  NOT NULL
);

-- ---------- Organización y usuarios (RF-23) ----------
CREATE TABLE public.corredores (
  id_corredor   integer      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  rut_corredor  varchar(12)  NOT NULL UNIQUE,
  nombre        varchar(100) NOT NULL,
  activo        boolean      NOT NULL DEFAULT true
);

-- Supabase Auth guarda credenciales y sesiones en auth.users; aquí solo el perfil de negocio.
CREATE TABLE public.perfiles (
  id           uuid         PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  nombre       varchar(100) NOT NULL,
  rol          varchar(12)  NOT NULL CHECK (rol IN ('CORREDOR', 'ADMIN_BOLSA', 'AUDITOR')),
  id_corredor  integer      REFERENCES public.corredores (id_corredor) ON DELETE RESTRICT,
  activo       boolean      NOT NULL DEFAULT true,
  creado_en    timestamptz  NOT NULL DEFAULT now(),
  -- solo el perfil CORREDOR pertenece a una corredora
  CONSTRAINT perfil_corredor_coherente CHECK ((rol = 'CORREDOR') = (id_corredor IS NOT NULL))
);
-- Regla de integridad: un perfil con actividad registrada NO se borra (las FK con RESTRICT lo impiden);
-- se desactiva con activo = false. Así la bitácora y los eventos nunca quedan sin su usuario.

-- Parámetros de negocio que el cliente debe confirmar (D-01, Q-01, Q-15).
-- Cada cambio queda ligado al administrador que lo hizo (antes era una tabla sin relaciones).
CREATE TABLE public.parametros (
  clave            varchar(40)  PRIMARY KEY,
  valor            numeric      NOT NULL,
  descripcion      text         NOT NULL,
  actualizado_por  uuid         REFERENCES public.perfiles (id) ON DELETE RESTRICT,
  actualizado_en   timestamptz  NOT NULL DEFAULT now()
);

-- ---------- Núcleo del negocio (RF-01 a RF-20) ----------
CREATE TABLE public.calificaciones (
  id_calificacion        bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ejercicio              smallint     NOT NULL REFERENCES public.periodos_comerciales (ejercicio),
  codigo_mercado         varchar(5)   NOT NULL REFERENCES public.mercados (codigo),
  instrumento            varchar(30)  NOT NULL,
  fecha_pago             date         NOT NULL,
  secuencia_evento       bigint       NOT NULL CHECK (secuencia_evento > 10000),
  descripcion            varchar(200),
  valor_historico        numeric(18,4) NOT NULL DEFAULT 0 CHECK (valor_historico >= 0),
  factor_actualizacion   numeric(10,8) NOT NULL DEFAULT 0 CHECK (factor_actualizacion >= 0),
  acogido_isfut          boolean      NOT NULL DEFAULT false,
  origen                 varchar(9)   NOT NULL CHECK (origen IN ('BOLSA', 'CORREDOR')),
  fuente_ingreso         varchar(14)  NOT NULL CHECK (fuente_ingreso IN ('MANUAL', 'ARCHIVO', 'SISTEMA')),
  id_corredor            integer      REFERENCES public.corredores (id_corredor) ON DELETE RESTRICT,
  id_calificacion_bolsa  bigint       REFERENCES public.calificaciones (id_calificacion) ON DELETE SET NULL,
  creado_por             uuid         REFERENCES public.perfiles (id) ON DELETE RESTRICT,
  creado_en              timestamptz  NOT NULL DEFAULT now(),
  actualizado_en         timestamptz  NOT NULL DEFAULT now(),
  CONSTRAINT origen_coherente CHECK ((origen = 'CORREDOR') = (id_corredor IS NOT NULL)),
  CONSTRAINT version_local_coherente CHECK (id_calificacion_bolsa IS NULL OR origen = 'CORREDOR'),
  -- misma llave de negocio = misma calificación (RF-17); una por corredor y una de la Bolsa
  CONSTRAINT llave_negocio_unica UNIQUE NULLS NOT DISTINCT
    (ejercicio, codigo_mercado, instrumento, secuencia_evento, id_corredor)
);

CREATE TABLE public.calificacion_factores (
  id_calificacion  bigint        NOT NULL REFERENCES public.calificaciones (id_calificacion) ON DELETE CASCADE,
  numero           smallint      NOT NULL REFERENCES public.factores_catalogo (numero),
  monto            numeric(20,4) CHECK (monto >= 0),
  factor           numeric(10,8) NOT NULL CHECK (factor BETWEEN 0 AND 1),
  PRIMARY KEY (id_calificacion, numero)
);

-- ---------- Carga masiva (RF-14 a RF-17): metadatos estructurados + errores en JSONB ----------
CREATE TABLE public.cargas_masivas (
  id_carga      bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tipo          varchar(6)   NOT NULL CHECK (tipo IN ('MONTO', 'FACTOR')),
  archivo_path  text         NOT NULL,                -- objeto en Supabase Storage (bucket "cargas")
  estado        varchar(14)  NOT NULL DEFAULT 'PREVISUALIZADA'
                CHECK (estado IN ('PREVISUALIZADA', 'GRABADA', 'RECHAZADA')),
  filas_total   integer      NOT NULL DEFAULT 0 CHECK (filas_total >= 0),
  filas_error   integer      NOT NULL DEFAULT 0 CHECK (filas_error >= 0),
  errores       jsonb        NOT NULL DEFAULT '[]'::jsonb,   -- [{fila, columna, mensaje}]
  id_corredor   integer      REFERENCES public.corredores (id_corredor),
  creado_por    uuid         NOT NULL REFERENCES public.perfiles (id) ON DELETE RESTRICT,
  creado_en     timestamptz  NOT NULL DEFAULT now()
);

-- ---------- Trazabilidad (RF-21, RF-22, RNF-06) y seguridad (RNF-14) ----------
-- Ligada a perfiles y corredores con RESTRICT: el registro nunca queda huérfano y, como un perfil
-- con actividad no se puede borrar (solo desactivar), la bitácora siempre sabe quién hizo cada cambio.
-- usuario NULL solo para procesos del sistema (por ejemplo, la carga inicial de datos).
CREATE TABLE public.bitacora (
  id_evento          bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha              timestamptz  NOT NULL DEFAULT now(),
  usuario            uuid         REFERENCES public.perfiles (id) ON DELETE RESTRICT,
  id_corredor        integer      REFERENCES public.corredores (id_corredor) ON DELETE RESTRICT,
  accion             varchar(12)  NOT NULL CHECK (accion IN ('INGRESO', 'MODIFICACION', 'ELIMINACION')),
  forma              varchar(14)  NOT NULL CHECK (forma IN ('MANUAL', 'CARGA_MASIVA', 'SISTEMA')),
  tabla              varchar(30)  NOT NULL,
  llave_negocio      text         NOT NULL,
  valores_anteriores jsonb,
  valores_nuevos     jsonb
);

-- usuario NULL cuando el intento no corresponde a ninguna cuenta (por ejemplo, un correo inexistente).
CREATE TABLE public.eventos_seguridad (
  id_evento   bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha       timestamptz  NOT NULL DEFAULT now(),
  usuario     uuid         REFERENCES public.perfiles (id) ON DELETE RESTRICT,
  tipo        varchar(30)  NOT NULL CHECK (tipo IN ('LOGIN_FALLIDO', 'ACCESO_DENEGADO', 'ERROR_CARGA',
                                                      'CUENTA_BLOQUEADA')),
  detalle     jsonb        NOT NULL DEFAULT '{}'::jsonb
);

-- ---------- Índices (FK y filtros frecuentes, RNF-07) ----------
CREATE INDEX idx_perfiles_corredor           ON public.perfiles (id_corredor);
CREATE INDEX idx_calif_corredor              ON public.calificaciones (id_corredor);
CREATE INDEX idx_calif_filtros               ON public.calificaciones (ejercicio, codigo_mercado, origen);
CREATE INDEX idx_calif_bolsa                 ON public.calificaciones (id_calificacion_bolsa);
CREATE INDEX idx_factores_numero             ON public.calificacion_factores (numero);
CREATE INDEX idx_cargas_corredor             ON public.cargas_masivas (id_corredor);
CREATE INDEX idx_bitacora_fecha              ON public.bitacora (fecha DESC);
CREATE INDEX idx_bitacora_usuario            ON public.bitacora (usuario);
CREATE INDEX idx_bitacora_valores            ON public.bitacora USING gin (valores_nuevos jsonb_path_ops);
CREATE INDEX idx_eventos_fecha               ON public.eventos_seguridad (fecha DESC);
CREATE INDEX idx_eventos_usuario             ON public.eventos_seguridad (usuario);
CREATE INDEX idx_bitacora_corredor           ON public.bitacora (id_corredor);
CREATE INDEX idx_calif_creado_por            ON public.calificaciones (creado_por);
CREATE INDEX idx_cargas_creado_por           ON public.cargas_masivas (creado_por);
CREATE INDEX idx_parametros_actualizado_por  ON public.parametros (actualizado_por);
