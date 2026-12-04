// Traduce errores de Supabase/PostgreSQL a mensajes claros en español (manejo controlado de errores).
// Nunca se muestran trazas ni detalles internos: solo la causa entendible y qué hacer.

const POR_CODIGO_NEGOCIO = {
  PERIODO_CERRADO: 'El periodo comercial está cerrado: no admite cambios.',
  SUMA_FACTORES_EXCEDE_1: 'La suma de los factores 8 a 16 supera 1. No se grabó nada.',
  MONTOS_EN_CERO: 'Los montos 8 a 16 suman 0: no se pueden calcular factores.',
  MONTOS_INVALIDOS: 'Hay montos no válidos (deben ser números ≥ 0 con hasta 4 decimales, columnas 8 a 37).',
  FACTORES_INVALIDOS: 'Hay factores no válidos (entre 0 y 1, con hasta 8 decimales, columnas 8 a 37).',
  FACTOR_FUERA_DE_RANGO: 'Un monto fuera de los factores 8 a 16 es mayor que su suma (factor mayor a 1).',
  ACCESO_DENEGADO: 'Su perfil no tiene permiso para esta acción.',
  NO_ENCONTRADA_O_SIN_PERMISO: 'La calificación no existe o no tiene permiso para modificarla.',
  NO_ENCONTRADA: 'La calificación no existe.',
  DATOS_INVALIDOS: 'Los datos enviados no son válidos.',
  LLAVE_REPETIDA: 'El archivo trae dos filas con la misma llave de negocio.',
  BITACORA_INMUTABLE: 'La bitácora no se puede modificar ni borrar.',
};

export function mensajeError(error, porDefecto = 'No se pudo completar la operación. Intente nuevamente.') {
  if (!error) return porDefecto;
  const texto = String(error.message || error.error_description || error || '');
  const codigoNegocio = texto.split(':')[0].trim();
  if (POR_CODIGO_NEGOCIO[codigoNegocio]) return POR_CODIGO_NEGOCIO[codigoNegocio];
  switch (error.code) {
    case '23505': return 'Ya existe una calificación con la misma llave (ejercicio, mercado, instrumento y secuencia).';
    case '23503': return 'El dato hace referencia a un registro que no existe (por ejemplo, un mercado o periodo).';
    case '23514': return 'Los datos no cumplen una regla de negocio.';
    case '22008': case '22007': return 'Fecha inválida: use el formato DD-MM-AAAA.';
    case '42501': return 'Su perfil no tiene permiso para esta acción.';
    case 'PGRST301': case 'PGRST303': return 'Su sesión venció. Vuelva a iniciar sesión.';
    default: break;
  }
  if (/Invalid login credentials/i.test(texto)) return 'Correo o contraseña incorrectos.';
  if (/Email not confirmed/i.test(texto)) return 'La cuenta aún no está confirmada.';
  if (/rate limit|too many/i.test(texto)) return 'Demasiados intentos. Espere unos minutos antes de volver a intentar.';
  if (/Invalid TOTP|invalid.*code/i.test(texto)) return 'Código incorrecto o vencido. Use el código actual de su aplicación autenticadora.';
  if (/user is banned/i.test(texto)) return 'La cuenta está desactivada. Contacte al administrador.';
  if (/Failed to fetch|NetworkError|network/i.test(texto)) return 'Sin conexión con el servidor. Revise su conexión a internet.';
  if (/JWT expired|jwt/i.test(texto)) return 'Su sesión venció. Vuelva a iniciar sesión.';
  return porDefecto;
}
