/**
 * TaxOffix - Guard de Autenticación
 * ========================================
 * Este guard protege las rutas que requieren autenticación.
 * Si el usuario no está autenticado, redirige al login.
 *
 * NOTA: Usa CustomerTokenService en vez de CustomerAuthService
 * para evitar dependencia circular (NG0200) con el interceptor HTTP.
 */

import { inject } from '@angular/core';
import { Router, CanActivateFn } from '@angular/router';
import { firstValueFrom, timeout } from 'rxjs';

import { CustomerSessionRefreshService } from '../services/customer-session-refresh.service';
import { CustomerTokenService } from '../services/customer-token.service';
import { isTransientRefreshFailure } from '../services/session-end';
import { SessionEndService } from '../services/session-end.service';

const RENEW_TIMEOUT_MS = 8000;

/**
 * Verifica si el token JWT está vigente
 */
function isTokenValid(tokenService: CustomerTokenService): boolean {
  const token = tokenService.token;
  if (!token) return false;
  const decoded = tokenService.decodeToken();
  if (!decoded) return false;
  const currentTime = Math.floor(Date.now() / 1000);
  return decoded.exp > currentTime;
}

/** El token de acceso dura minutos; la sesión sigue mientras se pueda renovar. */
function canRenew(tokenService: CustomerTokenService): boolean {
  return !!tokenService.refreshToken && !!tokenService.decodeToken();
}

/**
 * Protege rutas que requieren sesión. Con el token de acceso vencido renueva la sesión; sin conexión abre igual,
 * para poder registrar un recorrido. Solo va al login si no hay sesión o el servidor la cerró.
 */
export const authGuard: CanActivateFn = async (route, state) => {
  const tokenService = inject(CustomerTokenService);
  const refreshService = inject(CustomerSessionRefreshService);
  const sessionEnd = inject(SessionEndService);
  const login = inject(Router).createUrlTree(['/login'], { queryParams: { returnUrl: state.url } });

  if (isTokenValid(tokenService)) return true;
  if (!canRenew(tokenService)) return login;
  try {
    await firstValueFrom(refreshService.refreshAccessToken().pipe(timeout(RENEW_TIMEOUT_MS)));
    return true;
  } catch (error) {
    sessionEnd.handleRefreshFailure(error);
    return isTransientRefreshFailure(error) ? true : login;
  }
};

/**
 * Protege el login: con una sesión abierta va al dashboard.
 */
export const noAuthGuard: CanActivateFn = async () => {
  const tokenService = inject(CustomerTokenService);
  const dashboard = inject(Router).createUrlTree(['/tabs/dashboard']);
  return isTokenValid(tokenService) || canRenew(tokenService) ? dashboard : true;
};
