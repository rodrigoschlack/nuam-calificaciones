// Pruebas unitarias de las validaciones del cliente (node --test, sin dependencias).
// Ejecutar: npm test   (o: node --test tests/)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { calcularFactores, sumaFactores, sumaExcede, fechaValida } from '../src/lib/decimal.js';
import { validarCsv, neutralizarFormula, parsearCsv } from '../src/lib/validarCsv.js';

const ejemplo = (n) => readFileSync(new URL(`../public/ejemplos/${n}`, import.meta.url), 'utf8');

test('J-01 conversión exacta con los montos del HDU (igual que PostgreSQL)', () => {
  const f = calcularFactores({ 8: '192770580', 9: '64161878', 10: '0', 11: '111812860' });
  assert.deepEqual([f[8], f[9], f[10], f[11]], ['0.52277431', '0.17400052', '0.00000000', '0.30322517']);
  assert.equal(sumaFactores(f), '1.00000000');
});

test('J-02 resto mayor: montos 1, 1 y 4 suman exactamente 1 (redondeo simple daría 1,00000001)', () => {
  const f = calcularFactores({ 8: '1', 9: '1', 11: '4' });
  assert.equal(sumaFactores(f), '1.00000000');
  assert.equal(f[11], '0.66666666');
});

test('J-03 regla de la pauta: suma F8..F16 = 1,00000001 excede; F17 no entra en la suma', () => {
  assert.equal(sumaExcede({ 8: '0.50000001', 16: '0.5' }), true);
  assert.equal(sumaExcede({ 8: '0.5', 16: '0.5', 17: '0.9' }), false);
});

test('J-04 montos en cero y factor > 1 fuera de la base', () => {
  assert.throws(() => calcularFactores({ 8: '0', 9: '0' }), /MONTOS_EN_CERO/);
  assert.throws(() => calcularFactores({ 8: '10', 20: '11' }), /FACTOR_FUERA_DE_RANGO:20/);
});

test('J-05 fechas reales DD-MM-AAAA', () => {
  assert.equal(fechaValida('29-02-2024'), true);
  assert.equal(fechaValida('31-02-2025'), false);
  assert.equal(fechaValida('2025-02-01'), false);
});

test('J-06 neutralización de fórmulas (inyección CSV)', () => {
  assert.equal(neutralizarFormula('=SUMA(A1)'), "'=SUMA(A1)");
  assert.equal(neutralizarFormula('Dividendo'), 'Dividendo');
});

test('J-07 ejemplo válido DJ 1948 por montos: 5 filas, 0 errores, 1 fórmula neutralizada', () => {
  const r = validarCsv(ejemplo('ejemplo_dj1948_montos.csv'), 'MONTO', { ejerciciosAbiertos: [2025, 2026] });
  assert.equal(r.errores.length, 0);
  assert.equal(r.validas.length, 5);
  assert.equal(r.validas.filter((v) => v.neutralizada).length, 1);
  assert.ok(r.validas.every((v) => v.tipo_declaracion === 'DJ1948'));
});

test('J-08 ejemplo válido DJ 1922 por factores', () => {
  const r = validarCsv(ejemplo('ejemplo_dj1922_factores.csv'), 'FACTOR', { tipoDeclaracion: 'DJ1922', ejerciciosAbiertos: [2025] });
  assert.equal(r.errores.length, 0);
  assert.equal(r.validas.length, 3);
});

test('J-09 ejemplo con errores: cada problema informa fila y columna', () => {
  const r = validarCsv(ejemplo('ejemplo_con_errores.csv'), 'MONTO', { ejerciciosAbiertos: [2025, 2026] });
  const cols = r.errores.map((e) => `${e.fila}:${e.columna}`);
  for (const esperado of ['3:FEC_PAGO', '3:SEC_EVE', '4:MERCADO', '4:M08', '5:M08..M16', '6:SEC_EVE', '7:EJERCICIO', '8:TIPO_DJ']) {
    assert.ok(cols.includes(esperado), `falta ${esperado} en ${cols.join(', ')}`);
  }
  assert.equal(r.validas.length, 1);
});

test('J-10 tipo de carga equivocado se informa', () => {
  const r = validarCsv(ejemplo('ejemplo_dj1948_montos.csv'), 'FACTOR');
  assert.match(r.errores[0].mensaje, /No hay columnas de factores/);
});

test('J-11 CSV con comillas, coma decimal y BOM', () => {
  const filas = parsearCsv('﻿A;B\n"x;y";"1,5"\n');
  assert.deepEqual(filas, [['A', 'B'], ['x;y', '1,5']]);
});

test('J-12 rendimiento: 10.000 filas con 12 montos se validan en menos de 2 s', () => {
  const enc = 'EJERCICIO;MERCADO;INSTRUMENTO;FEC_PAGO;SEC_EVE;DESCRIPCION;' + Array.from({ length: 12 }, (_, i) => `M${String(i + 8).padStart(2, '0')}`).join(';');
  const filas = Array.from({ length: 10000 }, (_, i) => `2025;ACC;P-${i};15-07-2025;${200000 + i};Carga;${Array.from({ length: 12 }, (_, k) => 1000 + k + i).join(';')}`);
  const t0 = performance.now();
  const r = validarCsv([enc, ...filas].join('\n'), 'MONTO');
  const ms = performance.now() - t0;
  assert.equal(r.validas.length, 10000);
  assert.equal(r.errores.length, 0);
  assert.ok(ms < 2000, `${ms} ms`);
});
