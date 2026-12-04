// Aritmética decimal exacta con BigInt (nunca number/punto flotante para montos o factores).
// Replica la función public.calcular_factores de PostgreSQL para la previsualización en el navegador;
// la base vuelve a calcular y validar todo al grabar (el cliente nunca es la autoridad).

export const DECIMALES_FACTOR = 8;
export const DECIMALES_MONTO = 4;
export const PATRON_MONTO = /^\d{1,16}(\.\d{1,4})?$/;
export const PATRON_FACTOR = /^(0(\.\d{1,8})?|1(\.0{1,8})?)$/;
const UNO = 10n ** BigInt(DECIMALES_FACTOR); // 1,00000000 escalado

export function aEscalado(valor, decimales) {
  const [entero, fraccion = ''] = String(valor).trim().split('.');
  return BigInt((entero || '0') + fraccion.padEnd(decimales, '0').slice(0, decimales));
}

export function deEscalado(n, decimales) {
  const s = n.toString().padStart(decimales + 1, '0');
  return `${s.slice(0, -decimales)}.${s.slice(-decimales)}`;
}

/** Normaliza un valor escrito por el usuario: coma decimal -> punto, sin espacios. */
export function normalizar(valor) {
  return String(valor ?? '').trim().replace(',', '.');
}

/**
 * Fi = Mi / Σ(M8..Mhasta) con 8 decimales.
 * Factores de la base (8..hasta): método del resto mayor -> suman exactamente 1,00000000.
 * Factores fuera de la base: redondeo mitad hacia arriba (igual que round() de PostgreSQL).
 * Lanza Error('MONTOS_EN_CERO') o Error('FACTOR_FUERA_DE_RANGO:<n>').
 */
export function calcularFactores(montos, hasta = 16) {
  const entradas = Object.entries(montos)
    .filter(([, v]) => v !== '' && v != null)
    .map(([k, v]) => [Number(k), aEscalado(v, DECIMALES_MONTO)]);
  const enBase = (n) => n >= 8 && n <= hasta;
  const suma = entradas.filter(([n]) => enBase(n)).reduce((a, [, v]) => a + v, 0n);
  if (suma === 0n) throw new Error('MONTOS_EN_CERO');

  const base = entradas.filter(([n]) => enBase(n)).map(([n, v]) => {
    const q = (v * UNO) / suma;
    return { n, q, resto: v * UNO - q * suma };
  });
  let faltan = UNO - base.reduce((a, b) => a + b.q, 0n);
  base.sort((a, b) => (a.resto === b.resto ? a.n - b.n : a.resto > b.resto ? -1 : 1));
  const factores = {};
  for (const b of base) {
    factores[b.n] = deEscalado(b.q + (faltan > 0n ? 1n : 0n), DECIMALES_FACTOR);
    if (faltan > 0n) faltan -= 1n;
  }
  for (const [n, v] of entradas.filter(([k]) => !enBase(k))) {
    const q = (v * UNO * 2n + suma) / (2n * suma);
    if (q > UNO) throw new Error(`FACTOR_FUERA_DE_RANGO:${n}`);
    factores[n] = deEscalado(q, DECIMALES_FACTOR);
  }
  return Object.fromEntries(Object.entries(factores).sort((a, b) => Number(a[0]) - Number(b[0])));
}

/** Suma exacta de los factores 8..hasta como texto con 8 decimales. */
export function sumaFactores(factores, hasta = 16) {
  const s = Object.entries(factores)
    .filter(([k, v]) => Number(k) >= 8 && Number(k) <= hasta && v !== '' && v != null)
    .reduce((a, [, v]) => a + aEscalado(v, DECIMALES_FACTOR), 0n);
  return deEscalado(s, DECIMALES_FACTOR);
}

/** Regla de la pauta: Σ F8..F16 <= 1 (redondeada al 8.º decimal, sin tolerancia). */
export function sumaExcede(factores, hasta = 16) {
  return aEscalado(sumaFactores(factores, hasta), DECIMALES_FACTOR) > UNO;
}

/** Fecha DD-MM-AAAA que existe en el calendario (31-02-2026 no existe). */
export function fechaValida(v) {
  const m = /^(\d{2})-(\d{2})-(\d{4})$/.exec(v || '');
  if (!m) return false;
  const [d, mes, a] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const f = new Date(Date.UTC(a, mes - 1, d));
  return f.getUTCFullYear() === a && f.getUTCMonth() === mes - 1 && f.getUTCDate() === d;
}

/** AAAA-MM-DD (PostgreSQL) -> DD-MM-AAAA (pantalla y formularios). */
export function fechaDeBase(iso) {
  if (!iso) return '';
  const [a, m, d] = String(iso).slice(0, 10).split('-');
  return `${d}-${m}-${a}`;
}
