import { Injectable } from '@angular/core';
import { BehaviorSubject } from 'rxjs';

import { formatAppDate, t } from '../i18n/app-messages';
import { readProblem } from './api-problem';

/** `applicationAccess` de la respuesta móvil y de `/auth/me`. */
export interface IApplicationAccess {
  application: string;
  state: 'Allowed' | 'Grace' | 'NotIncluded';
  graceEndsAtUtc: string | null;
  alternativeApplication: string | null;
}

/** Rechazo comercial de Mobile: en gracia (viaje nuevo) o acceso terminado. */
export interface MobileAccessRejection {
  state: 'Grace' | 'NotIncluded';
  graceEndsAtUtc: string | null;
}

export const MOBILE_ACCESS_NOT_INCLUDED = 'Mobile.ApplicationAccessNotIncluded';
export const SESSION_EXPIRY_WARNING_DAYS = 7;

export function graceBannerMessage(access: IApplicationAccess | null | undefined): string | null {
  if (access?.state !== 'Grace' || !access.graceEndsAtUtc) return null;
  return t('access.graceBanner', { date: formatAppDate(access.graceEndsAtUtc) });
}

/** Texto cuando no se puede iniciar un viaje nuevo; null si se puede. */
export function captureBlockedMessage(access: Pick<IApplicationAccess, 'state' | 'graceEndsAtUtc'> | null | undefined): string | null {
  if (access?.state === 'NotIncluded') return t('access.ended');
  if (access?.state !== 'Grace') return null;
  return access.graceEndsAtUtc
    ? t('access.newTripBlocked', { date: formatAppDate(access.graceEndsAtUtc) })
    : t('access.ended');
}

export function mobileAccessRejection(error: unknown): MobileAccessRejection | null {
  const problem = readProblem(error);
  if (problem?.code !== MOBILE_ACCESS_NOT_INCLUDED) return null;
  const graceEndsAtUtc = problem.params['graceEndsAtUtc'];
  return {
    state: problem.params['state'] === 'Grace' ? 'Grace' : 'NotIncluded',
    graceEndsAtUtc: typeof graceEndsAtUtc === 'string' ? graceEndsAtUtc : null,
  };
}

/** Aviso unos días antes del límite absoluto de 90 días de la sesión móvil. */
export function sessionExpiryNotice(
  expiresAtUtc: string | null | undefined,
  now: Date = new Date(),
  warningDays = SESSION_EXPIRY_WARNING_DAYS
): string | null {
  if (!expiresAtUtc) return null;
  const remaining = Date.parse(expiresAtUtc) - now.getTime();
  if (!(remaining > 0) || remaining > warningDays * 86_400_000) return null;
  return t('session.expiresSoon', { date: formatAppDate(expiresAtUtc) });
}

/** Acceso de la sesión actual, leído de `/auth/me`. */
@Injectable({ providedIn: 'root' })
export class ApplicationAccessStore {
  readonly access$ = new BehaviorSubject<IApplicationAccess | null>(null);

  set(access: IApplicationAccess | null | undefined): void {
    this.access$.next(access ?? null);
  }

  clear(): void {
    this.access$.next(null);
  }

  captureBlockedMessage(): string | null {
    return captureBlockedMessage(this.access$.value);
  }
}
