import { Observable } from 'rxjs';

export interface BiometricCredentials {
  username: string;
  password: string;
}

export interface BiometricVault {
  get(): Promise<BiometricCredentials | null>;
  set(credentials: BiometricCredentials): Promise<void>;
}

export interface BiometricTokens {
  accessToken: string;
  refreshToken: string;
  sessionExpiresAtUtc: string | null;
}

interface CurrentSession {
  refreshToken: string | null;
  email: string | null;
  sessionExpiresAtUtc: string | null;
}

/**
 * Copia de la sesión para entrar con huella. El refresh token cambia en cada renovación y el servidor toma uno
 * viejo como robo y cierra la sesión: la copia tiene que seguir siempre al vigente.
 */
export class BiometricSessionCopy {
  private writes: Promise<void> = Promise.resolve();

  constructor(private vault: BiometricVault, private enabled: () => boolean) {}

  follow(token$: Observable<string | null>, current: () => CurrentSession): void {
    token$.subscribe((accessToken) => {
      const { refreshToken, email, sessionExpiresAtUtc } = current();
      if (!accessToken || !refreshToken || !email || !this.enabled()) return;
      this.queue(async () => {
        const saved = await this.vault.get();
        // La copia de otra cuenta solo se cambia al confirmar la huella en el login
        if (!saved || saved.username.toLowerCase() !== email.toLowerCase()) return;
        await this.save(saved.username, { accessToken, refreshToken, sessionExpiresAtUtc });
      });
    });
  }

  save(username: string, tokens: BiometricTokens): Promise<void> {
    return this.vault.set({ username, password: JSON.stringify(tokens) });
  }

  /** Termina cuando se guardó el último cambio. */
  settled(): Promise<void> {
    return this.writes;
  }

  private queue(write: () => Promise<void>): void {
    this.writes = this.writes.then(write).catch(() => console.warn('No se pudo actualizar el acceso con huella.'));
  }
}
