export const ROLES = {
  CORREDOR: 'Corredor de Bolsa',
  ADMIN_BOLSA: 'Administrador Bolsa',
  AUDITOR: 'Auditor',
};
export const ROLES_CON_MFA = ['ADMIN_BOLSA', 'AUDITOR'];
export const MERCADOS = { ACC: 'Acciones', CFI: 'Cuotas de Fondos de Inversión', FM: 'Fondos Mutuos' };
export const DECLARACIONES = { DJ1948: 'DJ 1948', DJ1922: 'DJ 1922' };
export const DECLARACION_POR_MERCADO = { ACC: 'DJ1948', CFI: 'DJ1922', FM: 'DJ1922' };
export const NUMEROS_FACTOR = Array.from({ length: 30 }, (_, i) => i + 8); // 8..37
export const INACTIVIDAD_MS = 15 * 60 * 1000; // cierre de sesión por inactividad (15 min)

// Menú por perfil (RBAC en la interfaz). La autorización real la hace la base con RLS.
export const MENU = {
  CORREDOR: [
    ['/', 'Mantenedor'],
    ['/carga', 'Carga masiva'],
    ['/bitacora', 'Bitácora de mi corredora'],
    ['/privacidad', 'Seguridad y privacidad'],
  ],
  ADMIN_BOLSA: [
    ['/', 'Mantenedor'],
    ['/carga', 'Publicar (carga masiva)'],
    ['/bitacora', 'Bitácora'],
    ['/administracion', 'Administración'],
    ['/privacidad', 'Seguridad y privacidad'],
  ],
  AUDITOR: [
    ['/', 'Consulta'],
    ['/bitacora', 'Bitácora'],
    ['/privacidad', 'Seguridad y privacidad'],
  ],
};
