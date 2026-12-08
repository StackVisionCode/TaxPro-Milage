import { Injectable } from '@angular/core';
import { Capacitor, registerPlugin } from '@capacitor/core';
import { NativeBiometric } from '@capgo/capacitor-native-biometric';

export interface SessionVault {
  read(): Promise<string | null>;
  write(value: string): Promise<void>;
  remove(): Promise<void>;
}
interface SesionSeguraPlugin {
  leer(): Promise<{ valor?: string }>;
  guardar(options: { valor: string }): Promise<void>;
  borrar(): Promise<void>;
}
const plugin = registerPlugin<SesionSeguraPlugin>('SesionSegura');
const KEY = 'taxoffix.session';

/** Plugin del acceso biométrico, sin control biométrico. En varios Android no se lee con el teléfono bloqueado. */
const biometricVault: SessionVault = {
  read: async () => (await NativeBiometric.getData({ key: KEY })).value || null,
  write: (value) => NativeBiometric.setData({ key: KEY, value }),
  remove: () => NativeBiometric.deleteData({ key: KEY }),
};

/** Keystore de Android, legible con el teléfono bloqueado para contestar llamadas. */
const androidVault: SessionVault = {
  read: async () => (await plugin.leer()).valor || null,
  write: (valor) => plugin.guardar({ valor }),
  remove: () => plugin.borrar(),
};

const readOrNull = (vault: SessionVault) => vault.read().catch(() => null);

/** Lee la sesión y pasa al almacén nuevo la que dejó una versión anterior. */
export async function readMovingSession(vault: SessionVault, previous: SessionVault): Promise<string | null> {
  const value = await readOrNull(vault);
  if (value) return value;
  const old = await readOrNull(previous);
  if (!old) return null;
  // La copia vieja se borra solo si la nueva quedó guardada
  await vault.write(old).then(() => previous.remove()).catch(() => undefined);
  return old;
}

/** Almacén seguro del sistema (Keychain / Keystore) para la sesión de la app: se lee al abrirla sin pedir huella. */
@Injectable({ providedIn: 'root' })
export class SecureSessionStore {
  private android = Capacitor.getPlatform() === 'android' && Capacitor.isPluginAvailable('SesionSegura');

  isAvailable(): boolean {
    return Capacitor.isNativePlatform();
  }

  read(): Promise<string | null> {
    return this.android ? readMovingSession(androidVault, biometricVault) : readOrNull(biometricVault);
  }

  write(value: string): Promise<void> {
    return this.android ? androidVault.write(value) : biometricVault.write(value);
  }

  async remove(): Promise<void> {
    if (this.android) await androidVault.remove();
    // Sin dato guardado no hay nada que borrar
    await biometricVault.remove().catch(() => undefined);
  }
}
