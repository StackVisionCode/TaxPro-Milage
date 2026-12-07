import { HttpErrorResponse } from '@angular/common/http';

import { environment } from '../../environments/environment';

/** Motivo con que Auth rechaza el refresh (campo `reason` del ProblemDetails). */
export type SessionEndReason = 'password_change' | 'admin_revoke' | 'mfa_reset_by_office' | 'generic';

export const NO_CONNECTION_MESSAGE = "Sin conexión. Lo intentaremos de nuevo cuando vuelvas a estar en línea.";
export const QUICK_SIGN_IN_OFF_MESSAGE =
  'El acceso rápido se desactivó porque tu sesión terminó. Inicia sesión con tu contraseña para volver a activarlo.';
export const FORGOT_PASSWORD_HINT = "Restablécela en el portal de clientes de tu oficina.";

const SIGNED_OUT_MESSAGE = 'Se cerró tu sesión. Inicia sesión de nuevo para continuar.';
const MESSAGES: Record<SessionEndReason, string> = {
  password_change: 'Tu contraseña cambió. Inicia sesión con la nueva.',
  admin_revoke: SIGNED_OUT_MESSAGE,
  mfa_reset_by_office: 'Se restableció tu verificación en dos pasos. Inicia sesión de nuevo para continuar.',
  generic: SIGNED_OUT_MESSAGE,
};

/** El servidor rechazó el refresh del login rápido: ya se borraron las credenciales biométricas. */
export class QuickSignInDisabledError extends Error {
  constructor() {
    super(QUICK_SIGN_IN_OFF_MESSAGE);
    this.name = 'QuickSignInDisabledError';
  }
}

/** Sin respuesta, timeout o servidor caído: la sesión sigue siendo válida. */
export function isTransientRefreshFailure(error: unknown): boolean {
  if (error instanceof HttpErrorResponse) return error.status === 0 || error.status === 408 || error.status >= 500;
  return error instanceof Error && error.name === 'TimeoutError';
}

/** Motivo del rechazo; desconocido o ausente ⇒ genérico. */
export function refreshRejectionReason(error: unknown): SessionEndReason {
  const reason = error instanceof HttpErrorResponse ? readReason(error.error) : '';
  return Object.prototype.hasOwnProperty.call(MESSAGES, reason) ? (reason as SessionEndReason) : 'generic';
}

export function sessionEndMessage(reason: SessionEndReason): string {
  return MESSAGES[reason];
}

/** Login rápido: si el servidor rechaza el refresh se borran las credenciales; si falla la red, se conservan. */
export async function renewQuickSignIn<T>(
  refresh: () => Promise<T>,
  forgetCredentials: () => Promise<void>
): Promise<T> {
  try {
    return await refresh();
  } catch (error) {
    if (isTransientRefreshFailure(error)) throw new Error(NO_CONNECTION_MESSAGE);
    await forgetCredentials();
    throw new QuickSignInDisabledError();
  }
}

/** Dominio de la plataforma: el host de la API sin su primera etiqueta (`api.{dominio}`). */
export function platformBaseDomain(apiUrl: string = environment.apiUrl): string {
  const host = new URL(apiUrl).hostname.toLowerCase();
  const labels = host.split('.');
  if (labels.length < 3 || labels.every((label) => /^\d+$/.test(label))) return host;
  return labels.slice(1).join('.');
}

/** Forgot del portal de la oficina; sin oficina, el login central de clientes. */
export function forgotPasswordUrl(subdomain: string | null | undefined, apiUrl: string = environment.apiUrl): string {
  return officePortalUrl(subdomain, 'forgot-password', apiUrl);
}

/** Login del portal de la oficina; sin oficina, el login central de clientes. */
export function portalLoginUrl(subdomain: string | null | undefined, apiUrl: string = environment.apiUrl): string {
  return officePortalUrl(subdomain, 'login', apiUrl);
}

function officePortalUrl(subdomain: string | null | undefined, page: string, apiUrl: string): string {
  const baseDomain = platformBaseDomain(apiUrl);
  const office = subdomain?.trim().toLowerCase();
  if (!office || !/^[a-z0-9-]+$/.test(office)) return `https://app.${baseDomain}/client`;
  return `https://${office}.${baseDomain}/portal/client/auth/${page}`;
}

function readReason(body: unknown): string {
  if (typeof body === 'string') {
    try {
      body = JSON.parse(body);
    } catch {
      return '';
    }
  }
  if (!body || typeof body !== 'object') return '';
  const problem = body as { reason?: unknown; extensions?: { reason?: unknown } };
  const value = problem.reason ?? problem.extensions?.reason;
  return typeof value === 'string' ? value.trim().toLowerCase() : '';
}
