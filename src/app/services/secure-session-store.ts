import { Injectable } from '@angular/core';
import { Capacitor } from '@capacitor/core';
import { NativeBiometric } from '@capgo/capacitor-native-biometric';

/**
 * Almacén seguro del sistema (Keychain / Keystore) para la sesión de la app. Reutiliza el plugin del acceso
 * biométrico, sin control biométrico: se lee al abrir la app sin pedir huella.
 */
@Injectable({ providedIn: 'root' })
export class SecureSessionStore {
  private readonly key = 'taxoffix.session';

  isAvailable(): boolean {
    return Capacitor.isNativePlatform();
  }

  async read(): Promise<string | null> {
    try {
      return (await NativeBiometric.getData({ key: this.key })).value || null;
    } catch {
      return null;
    }
  }

  write(value: string): Promise<void> {
    return NativeBiometric.setData({ key: this.key, value });
  }

  async remove(): Promise<void> {
    try {
      await NativeBiometric.deleteData({ key: this.key });
    } catch {
      // Sin dato guardado: nada que borrar.
    }
  }
}
