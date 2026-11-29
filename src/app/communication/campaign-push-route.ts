/** Pantalla de la app a la que lleva el clic de un push de campaña. */
export interface CampaignPushRoute {
  path: string;
  queryParams: Record<string, string>;
}

/**
 * Traduce el `data.actionPath` del push (ruta del portal) a una pantalla de la app. Solo rutas internas conocidas:
 * `/n/open?ev=` → bandeja de avisos; `/client/...` → portada. Cualquier otro valor (externo o raro) → null.
 */
export function campaignPushRoute(actionPath: unknown): CampaignPushRoute | null {
  if (typeof actionPath !== 'string' || !actionPath.startsWith('/') || actionPath.startsWith('//')) return null;
  if (actionPath === '/n/open' || actionPath.startsWith('/n/open?'))
    return { path: '/communication', queryParams: { section: 'notifications' } };
  if (actionPath.startsWith('/client/')) return { path: '/tabs/dashboard', queryParams: {} };
  return null;
}
