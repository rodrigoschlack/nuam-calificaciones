-- =====================================================================
-- Datos semilla: catálogos, parámetros y calificaciones oficiales de ejemplo (datos ficticios, RNF-13)
-- =====================================================================
SELECT set_config('app.forma', 'SISTEMA', false);

INSERT INTO public.mercados (codigo, nombre) VALUES
  ('ACC', 'Acciones'), ('CFI', 'Cuotas de Fondos de Inversión'), ('FM', 'Fondos Mutuos');

INSERT INTO public.periodos_comerciales (ejercicio, abierto) VALUES
  (2024, false), (2025, true), (2026, true);

INSERT INTO public.parametros (clave, valor, descripcion) VALUES
  ('suma_factores_hasta', 16, 'Último factor de la suma <= 1 y de la base de conversión (confirmado en la pauta EV3: factores 8 a 16)'),
  ('max_filas_csv', 10000, 'Máximo de filas por archivo de carga masiva (RNF-04)');

-- Rótulos de la hoja 3.2 del HDU (certificados del SII)
INSERT INTO public.factores_catalogo (numero, rotulo, grupo) VALUES
  (8, 'Con crédito por IDPC generados a contar del 01.01.2017', 'Montos / afectos a IGC y/o IA'),
  (9, 'Con crédito por IDPC acumulados hasta el 31.12.2016', 'Montos / afectos a IGC y/o IA'),
  (10, 'Con derecho a crédito por pago de IDPC voluntario', 'Montos / afectos a IGC y/o IA'),
  (11, 'Sin derecho a crédito', 'Montos / afectos a IGC y/o IA'),
  (12, 'Rentas provenientes del registro RAP y Diferencia Inicial de sociedad acogida al ex Art. 14 TER A) LIR', 'Montos / REX con tributación cumplida'),
  (13, 'Otras rentas percibidas sin prioridad en su orden de imputación', 'Montos / REX con tributación cumplida'),
  (14, 'Exceso de distribuciones desproporcionadas (N° 9 Art. 14 A)', 'Montos / REX con tributación cumplida'),
  (15, 'Utilidades afectadas con impuesto sustitutivo al FUT (ISFUT) Ley N° 20.780', 'Montos / REX con tributación cumplida'),
  (16, 'Rentas generadas hasta el 31.12.1983 y/o utilidades con ISFUT Ley N° 21.210', 'Montos / REX con tributación cumplida'),
  (17, 'Rentas exentas de IGC (Art. 11, Ley 18.401), afectas a Impuesto Adicional', 'Montos / rentas exentas'),
  (18, 'Rentas exentas de IGC y/o Impuesto Adicional (IA)', 'Montos / rentas exentas'),
  (19, 'Ingresos no constitutivos de renta', 'Montos / ingresos no constitutivos'),
  (20, 'Crédito acumulado desde 01.01.2017, asociado a rentas afectas, no sujeto a restitución hasta 31.12.2019, sin derecho a devolución', 'Créditos para IGC o IA'),
  (21, 'Igual que el 20, con derecho a devolución', 'Créditos para IGC o IA'),
  (22, 'Crédito acumulado desde 01.01.2017, asociado a rentas afectas, no sujeto a restitución desde 01.01.2020, sin derecho a devolución', 'Créditos para IGC o IA'),
  (23, 'Igual que el 22, con derecho a devolución', 'Créditos para IGC o IA'),
  (24, 'Crédito acumulado desde 01.01.2017, asociado a rentas afectas, sujeto a restitución, sin derecho a devolución', 'Créditos para IGC o IA'),
  (25, 'Igual que el 24, con derecho a devolución', 'Créditos para IGC o IA'),
  (26, 'Crédito acumulado desde 01.01.2017, asociado a rentas exentas, sujeto a restitución, sin derecho a devolución', 'Créditos para IGC o IA'),
  (27, 'Igual que el 26, con derecho a devolución', 'Créditos para IGC o IA'),
  (28, 'Crédito por IPE (acumulado desde 01.01.2017)', 'Créditos para IGC o IA'),
  (29, 'Crédito acumulado hasta 31.12.2016, asociado a rentas afectas, sin derecho a devolución', 'Créditos para IGC o IA'),
  (30, 'Igual que el 29, con derecho a devolución', 'Créditos para IGC o IA'),
  (31, 'Crédito acumulado hasta 31.12.2016, asociado a rentas exentas (Art. 11, Ley 18.401), sin derecho a devolución', 'Créditos para IGC o IA'),
  (32, 'Igual que el 31, con derecho a devolución', 'Créditos para IGC o IA'),
  (33, 'Crédito por IPE (acumulado hasta 31.12.2016)', 'Créditos para IGC o IA'),
  (34, 'Crédito por impuesto tasa adicional, Ex. Art. 21 LIR', 'Créditos para IGC o IA'),
  (35, 'Tasa efectiva del crédito del FUT (TEF)', 'Tasas efectivas'),
  (36, 'Tasa efectiva del crédito del FUNT (TEX)', 'Tasas efectivas'),
  (37, 'Devolución de capital Art. 17 N° 7 LIR', 'Devolución de capital');

INSERT INTO public.corredores (rut_corredor, nombre) VALUES
  ('76.100.200-1', 'Corredora Andes S.A. (ficticia)'),
  ('76.300.400-2', 'Corredora Pacífico S.A. (ficticia)');

-- Calificación oficial de la Bolsa con el ejemplo del HDU (hoja 3.2)
INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
                                   origen, fuente_ingreso)
VALUES (2025, 'ACC', 'EJEMPLO', '2025-05-05', 100000809, 'Dividendo de ejemplo del HDU', 'BOLSA', 'SISTEMA');

INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
SELECT c.id_calificacion, f.numero, f.monto, f.factor
  FROM public.calificaciones c,
       public.calcular_factores('{"8": 192770580, "9": 64161878, "10": 0, "11": 111812860}'::jsonb) f
 WHERE c.instrumento = 'EJEMPLO';

-- Otras calificaciones oficiales de ejemplo
INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion,
                                   origen, fuente_ingreso)
VALUES (2025, 'ACC', 'ANDINA-B', '2025-04-28', 100000810, 'Dividendo definitivo', 'BOLSA', 'SISTEMA'),
       (2025, 'CFI', 'CFIRENTA', '2025-06-15', 100000811, 'Reparto de beneficios', 'BOLSA', 'SISTEMA');


INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
SELECT c.id_calificacion, f.numero, f.monto, f.factor
  FROM public.calificaciones c,
       public.calcular_factores('{"8": 500000, "11": 250000, "17": 250000}'::jsonb) f
 WHERE c.instrumento IN ('ANDINA-B', 'CFIRENTA');

-- Declaración jurada: acciones -> DJ 1948; cuotas de fondos -> DJ 1922
UPDATE public.calificaciones SET tipo_declaracion = 'DJ1922' WHERE codigo_mercado IN ('CFI', 'FM');

-- Más calificaciones oficiales de ejemplo (ficticias) para que la grilla tenga contenido en la demostración
INSERT INTO public.calificaciones (ejercicio, codigo_mercado, instrumento, fecha_pago, secuencia_evento, descripcion, origen, fuente_ingreso, tipo_declaracion)
SELECT 2025, x.m, x.i, make_date(2025, 4 + (x.n % 6), 10 + x.n), 100000820 + x.n, 'Dividendo provisorio', 'BOLSA', 'SISTEMA',
       CASE WHEN x.m = 'ACC' THEN 'DJ1948' ELSE 'DJ1922' END
  FROM (VALUES (0,'ACC','CHILECOM'),(1,'ACC','ENERSUR'),(2,'ACC','BANCOANDES'),(3,'ACC','RETAILCL'),(4,'ACC','MINERANOR'),
               (5,'ACC','AGUASSUR'),(6,'ACC','FORESTAL'),(7,'ACC','PUERTOVAL'),(8,'ACC','SALMONES'),(9,'ACC','VINASUR'),
               (10,'CFI','CFIDEUDA'),(11,'FM','FMRENTA')) x(n, m, i);
INSERT INTO public.calificacion_factores (id_calificacion, numero, monto, factor)
SELECT c.id_calificacion, f.numero, f.monto, f.factor
  FROM public.calificaciones c
 CROSS JOIN LATERAL public.calcular_factores(jsonb_build_object(
        '8', 300000 + (c.secuencia_evento - 100000820) * 12500, '9', 80000 + (c.secuencia_evento - 100000820) * 3000,
        '11', 120000 + (c.secuencia_evento - 100000820) * 7000, '13', 15000 + (c.secuencia_evento - 100000820) * 900)) f
 WHERE c.secuencia_evento BETWEEN 100000820 AND 100000831;
