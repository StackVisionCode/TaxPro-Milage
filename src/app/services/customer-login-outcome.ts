import { HttpErrorResponse } from '@angular/common/http';
import { formatAppDate, t, tCount } from '../i18n/app-messages';
import { ICustomerLoginResponse, ICustomerTenantOption, OfficeAvailability } from '../models/customer-login.interface';
import { readProblem } from './api-problem';

/** Qué hacer con la respuesta de POST /auth/mobile/login. */
export type LoginOutcome =
  | { kind: 'selectOffice'; reference: string; offices: ICustomerTenantOption[] }
  | { kind: 'mfaSetupRequired' }
  | { kind: 'passwordChangeRequired'; portalUrl: string | null; accessToken?: string }
  | { kind: 'takeover'; ticket: string }
  | { kind: 'session'; accessToken: string; refreshToken: string }
  | { kind: 'invalid' };

/** Texto y acción de un caso comercial (§5.2). */
export interface AccessNotice {
  title: string;
  message: string;
  portalAction: boolean;
}

/** La oficina exige verificación en dos pasos y el cliente aún no la configuró: se activa en el portal web. */
export class MfaSetupRequiredError extends Error {
  constructor() {
    super('MFA setup required');
    this.name = 'MfaSetupRequiredError';
  }
}

/** La oficina pidió cambiar la contraseña: se hace en su portal web; la app no abre sesión. */
export class PasswordChangeRequiredError extends Error {
  constructor(readonly portalUrl: string | null) {
    super('Password change required');
    this.name = 'PasswordChangeRequiredError';
  }
}

/**
 * Con MFA pendiente, Auth solo emite un token para configurarlo, que la API de la app rechaza. Por eso se
 * corta antes del takeover: no tiene sentido cerrar la otra sesión para entrar con un token inútil.
 */
export function interpretLoginResponse(response: ICustomerLoginResponse): LoginOutcome {
  if (response.requiresTenantSelection && response.discoverySessionRef && response.offices.length > 0)
    return { kind: 'selectOffice', reference: response.discoverySessionRef, offices: response.offices };
  // Cambio obligatorio: los tokens son restringidos y tampoco se toma la otra sesión.
  if (response.passwordChangeRequired)
    return { kind: 'passwordChangeRequired', portalUrl: response.portalUrl ?? null, accessToken: response.accessToken };
  if (response.mfaSetupRequired) return { kind: 'mfaSetupRequired' };
  if (response.takeoverRequired && response.takeoverTicket) return { kind: 'takeover', ticket: response.takeoverTicket };
  if (response.accessToken && response.refreshToken)
    return { kind: 'session', accessToken: response.accessToken, refreshToken: response.refreshToken };
  return { kind: 'invalid' };
}

export function officeAvailability(office: ICustomerTenantOption): OfficeAvailability {
  return office.availability ?? 'Available';
}

/** Se eligen las disponibles y las que están en gracia. */
export function isOfficeSelectable(office: ICustomerTenantOption): boolean {
  const availability = officeAvailability(office);
  return availability === 'Available' || availability === 'Grace';
}

/** Motivo corto bajo el nombre de la oficina en el selector. */
export function officeStatusLabel(office: ICustomerTenantOption): string | null {
  switch (officeAvailability(office)) {
    case 'Grace':
      return office.graceEndsAtUtc ? t('access.graceShort', { date: formatAppDate(office.graceEndsAtUtc) }) : null;
    case 'ApplicationNotIncluded':
      return t('access.notInAppShort');
    case 'OfficePaused':
      return t('access.officePausedShort');
    default:
      return null;
  }
}

/** Detalle al tocar una oficina deshabilitada. */
export function unavailableOfficeNotice(office: ICustomerTenantOption): AccessNotice {
  return officeAvailability(office) === 'OfficePaused'
    ? pausedNotice()
    : notIncludedNotice(office.alternativeApplication);
}

/** Caso comercial de un error de Auth; null si no lo es. */
export function applicationAccessNotice(error: unknown): AccessNotice | null {
  const problem = readProblem(error);
  if (problem?.code === 'Auth.SubscriptionInactive') return pausedNotice();
  if (problem?.code !== 'Auth.ApplicationAccessNotIncluded') return null;
  const alternative = problem.params['alternativeApplication'];
  return notIncludedNotice(typeof alternative === 'string' ? alternative : null);
}

/** Mensaje para el cliente según el código de error de Auth; nunca el texto técnico del servidor. */
export function loginErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof MfaSetupRequiredError) return t('login.mfaSetupRequired');
  if (!(error instanceof HttpErrorResponse)) return fallback;
  if (error.status === 0) return t('login.noConnection');

  const notice = applicationAccessNotice(error);
  if (notice) return notice.message;

  const body = error.error as { code?: string; retryAfterSeconds?: number } | null;
  switch (body?.code) {
    case 'Auth.LockedOut':
      return tCount('login.lockedOut', Math.max(1, Math.ceil((body.retryAfterSeconds ?? 60) / 60)));
    case 'Auth.Invalid':
      return t('login.invalid');
    case 'Auth.MfaInvalid':
      return t('login.mfaInvalid');
    case 'Auth.HandoffInvalid':
      return t('login.handoffInvalid');
    case 'Auth.TakeoverInvalid':
      return t('login.takeoverInvalid');
    default:
      return fallback;
  }
}

function notIncludedNotice(alternative: string | null | undefined): AccessNotice {
  const portal = alternative === 'client_portal';
  return {
    title: t('access.notIncludedTitle'),
    message: t(portal ? 'access.notIncludedUsePortal' : 'access.notIncludedContact'),
    portalAction: portal,
  };
}

function pausedNotice(): AccessNotice {
  return { title: t('access.officePausedShort'), message: t('access.officePaused'), portalAction: false };
}
