// Validación y previsualización de archivos CSV de carga masiva (RF-14 a RF-17, pauta EV3 pilar 02).
// Módulo puro (sin React ni red): se prueba con `node --test` y se usa en la página de carga.
// Nada se graba aquí: la base vuelve a validar todo dentro de una sola transacción (todo o nada).
import { calcularFactores, fechaValida, sumaExcede, PATRON_FACTOR, PATRON_MONTO } from './decimal.js';

export const MERCADOS = ['ACC', 'CFI', 'FM'];
export const TIPOS_DJ = ['DJ1948', 'DJ1922'];
export const MAX_FILAS = 10000;
export const MAX_BYTES = 5 * 1024 * 1024;
export const COLUMNAS_BASE = ['EJERCICIO', 'MERCADO', 'INSTRUMENTO', 'FEC_PAGO', 'SEC_EVE', 'DESCRIPCION'];
export const PATRON_INSTRUMENTO = /^[A-Z0-9.-]{1,30}$/;
const NUMEROS = Array.from({ length: 30 }, (_, i) => i + 8); // 8..37
const columna = (prefijo, n) => `${prefijo}${String(n).padStart(2, '0')}`;

/** CSV con separador ';' (planillas en español) o ',' y comillas dobles. */
export function parsearCsv(texto) {
  const limpio = String(texto).replace(/^﻿/, ''); // BOM de Excel
  const primera = limpio.split(/\r?\n/, 1)[0] ?? '';
  const sep = primera.includes(';') ? ';' : ',';
  const filas = [];
  let campo = '';
  let fila = [];
  let comillas = false;
  for (let i = 0; i < limpio.length; i++) {
    const c = limpio[i];
    if (comillas) {
      if (c === '"' && limpio[i + 1] === '"') { campo += '"'; i++; }
      else if (c === '"') comillas = false;
      else campo += c;
    } else if (c === '"') comillas = true;
    else if (c === sep) { fila.push(campo); campo = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && limpio[i + 1] === '\n') i++;
      fila.push(campo); campo = '';
      if (fila.some((v) => v.trim() !== '')) filas.push(fila);
      fila = [];
    } else campo += c;
  }
  fila.push(campo);
  if (fila.some((v) => v.trim() !== '')) filas.push(fila);
  return filas;
}

/** Inyección de fórmulas en planillas (OWASP CSV Injection): =, +, -, @ al inicio se neutralizan. */
export function neutralizarFormula(valor) {
  return /^[=+\-@\t\r]/.test(valor) ? `'${valor}` : valor;
}

/**
 * @param {string} texto contenido del archivo
 * @param {'MONTO'|'FACTOR'} tipo
 * @param {{hasta?: number, tipoDeclaracion?: string, ejerciciosAbiertos?: number[]}} opciones
 */
export function validarCsv(texto, tipo, { hasta = 16, tipoDeclaracion = 'DJ1948', ejerciciosAbiertos = null } = {}) {
  const errores = [];
  const validas = [];
  const filas = parsearCsv(texto);
  if (filas.length === 0) return { validas, errores: [{ fila: 0, columna: '-', mensaje: 'El archivo está vacío' }], total: 0 };

  const encabezado = filas[0].map((c) => c.trim().toUpperCase());
  const prefijo = tipo === 'MONTO' ? 'M' : 'F';
  for (const c of COLUMNAS_BASE) {
    if (!encabezado.includes(c)) errores.push({ fila: 1, columna: c, mensaje: 'Falta la columna obligatoria' });
  }
  const columnasValor = NUMEROS.map((n) => columna(prefijo, n)).filter((c) => encabezado.includes(c));
  if (columnasValor.length === 0) {
    errores.push({ fila: 1, columna: `${prefijo}08..${prefijo}37`, mensaje: `No hay columnas de ${tipo === 'MONTO' ? 'montos' : 'factores'} (¿eligió el tipo de carga correcto?)` });
  }
  if (errores.length) return { validas, errores, total: Math.max(filas.length - 1, 0) };
  if (filas.length - 1 > MAX_FILAS) {
    return { validas, errores: [{ fila: 0, columna: '-', mensaje: `El archivo supera ${MAX_FILAS} filas` }], total: filas.length - 1 };
  }
  if (filas.length === 1) return { validas, errores: [{ fila: 0, columna: '-', mensaje: 'El archivo no tiene filas de datos' }], total: 0 };

  const indice = (c) => encabezado.indexOf(c);
  const tieneTipoDj = encabezado.includes('TIPO_DJ');
  const llaves = new Map();
  for (let i = 1; i < filas.length; i++) {
    const f = filas[i];
    const nFila = i + 1; // la fila 1 es el encabezado
    const v = (c) => (f[indice(c)] ?? '').trim();
    const err = (col, mensaje) => errores.push({ fila: nFila, columna: col, mensaje });
    const antes = errores.length;

    const ejercicio = v('EJERCICIO');
    if (!/^\d{4}$/.test(ejercicio)) err('EJERCICIO', 'Debe ser un año de 4 dígitos');
    else if (ejerciciosAbiertos && !ejerciciosAbiertos.includes(Number(ejercicio))) err('EJERCICIO', `El periodo ${ejercicio} está cerrado o no existe`);
    const mercado = v('MERCADO').toUpperCase();
    if (!MERCADOS.includes(mercado)) err('MERCADO', `Debe ser ${MERCADOS.join(', ')}`);
    const instrumento = v('INSTRUMENTO').toUpperCase();
    if (!PATRON_INSTRUMENTO.test(instrumento)) err('INSTRUMENTO', 'Obligatorio, hasta 30 caracteres: letras, números, punto o guion');
    const fecha = v('FEC_PAGO');
    if (!fechaValida(fecha)) err('FEC_PAGO', 'Formato inválido o fecha inexistente (DD-MM-AAAA)');
    const secuencia = v('SEC_EVE');
    if (!/^\d{1,15}$/.test(secuencia) || Number(secuencia) <= 10000) err('SEC_EVE', 'Debe ser un entero mayor a 10.000');
    const original = v('DESCRIPCION');
    const descripcion = neutralizarFormula(original).slice(0, 200);
    let dj = tipoDeclaracion;
    if (tieneTipoDj && v('TIPO_DJ') !== '') {
      dj = v('TIPO_DJ').toUpperCase().replace(/\s/g, '');
      if (!TIPOS_DJ.includes(dj)) err('TIPO_DJ', 'Debe ser DJ1948 o DJ1922');
    }

    const valores = {};
    for (const c of columnasValor) {
      const crudo = v(c).replace(',', '.');
      if (crudo === '') continue;
      const patron = tipo === 'MONTO' ? PATRON_MONTO : PATRON_FACTOR;
      if (!patron.test(crudo)) {
        err(c, tipo === 'MONTO' ? 'Monto no válido (número ≥ 0, hasta 4 decimales)' : 'Factor no válido (entre 0 y 1, hasta 8 decimales)');
      } else valores[String(Number(c.slice(1)))] = crudo;
    }
    if (Object.keys(valores).length === 0 && errores.length === antes) err(columnasValor.join('/'), 'La fila no trae valores');

    const llave = `${ejercicio}-${mercado}-${instrumento}-${secuencia}`;
    if (llaves.has(llave)) err('SEC_EVE', `Llave repetida en el archivo (igual a la fila ${llaves.get(llave)})`);
    else llaves.set(llave, nFila);

    let factores = null;
    if (errores.length === antes) {
      try {
        if (tipo === 'MONTO') factores = calcularFactores(valores, hasta);
        else {
          factores = valores;
          if (sumaExcede(valores, hasta)) err(`${prefijo}08..${prefijo}${hasta}`, `La suma de los factores 8 a ${hasta} supera 1`);
        }
      } catch (e) {
        if (String(e.message).startsWith('FACTOR_FUERA_DE_RANGO')) {
          err(columna(prefijo, Number(e.message.split(':')[1])), `El monto es mayor que la suma de los montos 8 a ${hasta} (factor > 1)`);
        } else err(`${prefijo}08..${prefijo}${hasta}`, `Los montos 8 a ${hasta} suman 0: no se pueden calcular factores`);
      }
    }
    if (errores.length === antes) {
      validas.push({
        fila: nFila, ejercicio: Number(ejercicio), codigo_mercado: mercado, instrumento, fecha_pago: fecha,
        secuencia_evento: Number(secuencia), descripcion, neutralizada: descripcion !== original.slice(0, 200),
        tipo_declaracion: dj, valores, factores,
      });
    }
  }
  return { validas, errores, total: filas.length - 1 };
}

/** Filas en el formato que espera public.grabar_carga_masiva. */
export function filasParaGrabar(validas, tipo) {
  return validas.map((f) => ({
    ejercicio: f.ejercicio, codigo_mercado: f.codigo_mercado, instrumento: f.instrumento, fecha_pago: f.fecha_pago,
    secuencia_evento: f.secuencia_evento, descripcion: f.descripcion, tipo_declaracion: f.tipo_declaracion,
    [tipo === 'MONTO' ? 'montos' : 'factores']: f.valores,
  }));
}
