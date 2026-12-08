import { HttpErrorResponse } from '@angular/common/http';

import { environment } from '../../environments/environment';
import { AppMessageKey, t } from '../i18n/app-messages';
import { readProblem } from './api-problem';

/** Motivo con que Auth rechaza el refresh (campo `reason` del ProblemDetails, o el código). */
export type SessionEndReason =
  | 'password_change'
  | 'admin_revoke'
  | 'mfa_reset_by_office'
  | 'application_access_removed'
  | 'office_paused'
  | 'absolute_lifetime'
  | 'generic';

export const noConnectionMessage = () => t('session.noConnection');
export const quickSignInOffMessage = () => t('session.quickSignInOff');
export const forgotPasswordHint = () => t('session.forgotHint');

const MESSAGES: Record<SessionEndReason, AppMessageKey> = {
  password_change: 'session.passwordChanged',
  admin_revoke: 'session.signedOut',
  mfa_reset_by_office: 'session.mfaReset',
  application_access_removed: 'access.ended',
  office_paused: 'access.officePaused',
  absolute_lifetime: 'session.expired',
  generic: 'session.signedOut',
};

// El refresh que descubre el cambio responde con código, sin `reason` de la lista.
const CODES: Record<string, SessionEndReason> = {
  'Auth.ApplicationAccessNotIncluded': 'application_access_removed',
  'Auth.SubscriptionInactive': 'office_paused',
  'Auth.SessionExpired': 'absolute_lifetime',
};

/** El servidor rechazó el refresh del login rápido: ya se borraron las credenciales biométricas. */
export class QuickSignInDisabledError extends Error {
  constructor() {
    super(quickSignInOffMessage());
    this.name = 'QuickSignInDisabledError';
  }
}

/** Sin respuesta, timeout, servidor caído o demasiadas peticiones: la sesión sigue siendo válida. */
export function isTransientRefreshFailure(error: unknown): boolean {
  if (error instanceof HttpErrorResponse) return [0, 408, 429].includes(error.status) || error.status >= 500;
  return error instanceof Error && error.name === 'TimeoutError';
}

/** Motivo del rechazo; desconocido o ausente ⇒ genérico. */
export function refreshRejectionReason(error: unknown): SessionEndReason {
  const problem = readProblem(error);
  const reason = problem?.reason ?? '';
  if (Object.prototype.hasOwnProperty.call(MESSAGES, reason) && reason !== 'generic') return reason as SessionEndReason;
  const code = problem?.code ?? '';
  return Object.prototype.hasOwnProperty.call(CODES, code) ? CODES[code] : 'generic';
}

export function sessionEndMessage(reason: SessionEndReason): string {
  return t(MESSAGES[reason]);
}

/** Login rápido: si el servidor rechaza el refresh se borran las credenciales; si falla la red, se conservan. */
export async function renewQuickSignIn<T>(
  refresh: () => Promise<T>,
  forgetCredentials: () => Promise<void>
): Promise<T> {
  try {
    return await refresh();
  } catch (error) {
    if (isTransientRefreshFailure(error)) throw new Error(noConnectionMessage());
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
