import { inject, Injectable } from '@angular/core';
import { BehaviorSubject } from 'rxjs';
import { jwtDecode } from 'jwt-decode';

import { SecureSessionStore } from './secure-session-store';

interface StoredSession {
  accessToken: string;
  refreshToken: string;
  sessionExpiresAtUtc: string | null;
}

interface TaxVisionTokenClaims {
  sub: string;
  email: string;
  jti: string;
  sid: string;
  tenant_id: string;
  actor_type: string;
  customer_id?: string;
  role?: string | string[];
  zoneinfo?: string;
  exp: number;
}

export interface CustomerDecodedToken extends TaxVisionTokenClaims {
  nameid: string;
  companyId: string;
  roles: string[];
  portal: string[];
}

@Injectable({ providedIn: 'root' })
export class CustomerTokenService {
  private readonly TOKEN_KEY = 'customer_auth_token';
  private readonly REFRESH_TOKEN_KEY = 'customer_refresh_token';
  private readonly EXPIRES_KEY = 'customer_session_expires_at';
  private secure = inject(SecureSessionStore);
  // En el teléfono los tokens viven en el almacén seguro y en memoria; en el navegador, en localStorage.
  private native = this.secure.isAvailable();
  private refresh: string | null = this.native ? null : localStorage.getItem(this.REFRESH_TOKEN_KEY);
  private expiresAt: string | null = this.native ? null : localStorage.getItem(this.EXPIRES_KEY);
  private writes: Promise<void> = Promise.resolve();
  private tokenSubject = new BehaviorSubject<string | null>(
    this.native ? null : localStorage.getItem(this.TOKEN_KEY)
  );

  decodeToken(): CustomerDecodedToken | null {
    const token = this.token;
    if (!token) return null;

    try {
      const claims = jwtDecode<TaxVisionTokenClaims>(token);
      const roles = claims.role
        ? Array.isArray(claims.role)
          ? claims.role
          : [claims.role]
        : [];

      return {
        ...claims,
        nameid: claims.customer_id ?? claims.sub,
        companyId: claims.tenant_id,
        roles,
        portal: claims.actor_type === 'CustomerPortal' ? ['customer'] : [],
      };
    } catch (error) {
      console.error('Error decoding customer token:', error);
      return null;
    }
  }

  getStoredToken(): string | null {
    return this.token;
  }

  getStoredRefreshToken(): string | null {
    return this.refresh;
  }

  /** Al abrir la app: lee el almacén seguro y pasa ahí los tokens que dejó en localStorage una versión anterior. */
  async restore(): Promise<void> {
    if (!this.native) return;
    const legacyAccess = localStorage.getItem(this.TOKEN_KEY);
    const legacyRefresh = localStorage.getItem(this.REFRESH_TOKEN_KEY);
    if (legacyAccess && legacyRefresh) {
      this.clearLegacy();
      if (!this.token) this.setTokens(legacyAccess, legacyRefresh);
      return;
    }
    this.clearLegacy();
    const stored = parseSession(await this.secure.read());
    if (!stored || this.token) return;
    this.refresh = stored.refreshToken;
    this.expiresAt = stored.sessionExpiresAtUtc;
    this.tokenSubject.next(stored.accessToken);
  }

  setTokens(accessToken: string, refreshToken: string, sessionExpiresAtUtc: string | null = null): void {
    this.refresh = refreshToken;
    this.expiresAt = sessionExpiresAtUtc;
    this.tokenSubject.next(accessToken);
    if (this.native) {
      const session: StoredSession = { accessToken, refreshToken, sessionExpiresAtUtc };
      this.persist(() => this.secure.write(JSON.stringify(session)));
      return;
    }
    localStorage.setItem(this.TOKEN_KEY, accessToken);
    localStorage.setItem(this.REFRESH_TOKEN_KEY, refreshToken);
    if (sessionExpiresAtUtc) localStorage.setItem(this.EXPIRES_KEY, sessionExpiresAtUtc);
    else localStorage.removeItem(this.EXPIRES_KEY);
  }

  removeTokens(): void {
    this.refresh = null;
    this.expiresAt = null;
    this.tokenSubject.next(null);
    this.clearLegacy();
    if (this.native) this.persist(() => this.secure.remove());
  }

  /** Termina cuando se guardó el último cambio. */
  persisted(): Promise<void> {
    return this.writes;
  }

  /** Fin absoluto de la sesión móvil (90 días); null si Auth no lo informó. */
  get sessionExpiresAtUtc(): string | null {
    return this.expiresAt;
  }

  private persist(write: () => Promise<void>): void {
    this.writes = this.writes.then(write).catch((error) => console.error('No se pudo guardar la sesión:', error));
  }

  private clearLegacy(): void {
    localStorage.removeItem(this.TOKEN_KEY);
    localStorage.removeItem(this.REFRESH_TOKEN_KEY);
    localStorage.removeItem(this.EXPIRES_KEY);
  }

  getCustomerIdFromToken(): string | null {
    return this.decodeToken()?.customer_id ?? null;
  }

  getUserIdFromToken(): string | null {
    return this.decodeToken()?.sub ?? null;
  }

  getCustomerDisplayNameFromToken(): string | null {
    return this.decodeToken()?.email ?? null;
  }

  getCustomerEmailFromToken(): string | null {
    return this.decodeToken()?.email ?? null;
  }

  getCompanyIdFromToken(): string | null {
    return this.decodeToken()?.tenant_id ?? null;
  }

  isCustomerPortalToken(): boolean {
    return this.decodeToken()?.actor_type === 'CustomerPortal';
  }

  getCustomerRoles(): string[] {
    return this.decodeToken()?.roles ?? [];
  }

  getCustomerPermissions(): string[] {
    return [];
  }

  get token$() {
    return this.tokenSubject.asObservable();
  }

  get token(): string | null {
    return this.tokenSubject.value;
  }

  get refreshToken(): string | null {
    return this.refresh;
  }
}

function parseSession(value: string | null): StoredSession | null {
  if (!value) return null;
  try {
    const session = JSON.parse(value) as Partial<StoredSession>;
    if (!session.accessToken || !session.refreshToken) return null;
    return {
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
      sessionExpiresAtUtc: session.sessionExpiresAtUtc ?? null,
    };
  } catch {
    return null;
  }
}
