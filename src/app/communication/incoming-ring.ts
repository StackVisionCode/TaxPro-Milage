import { signal } from '@angular/core';
import { Capacitor, PluginListenerHandle, registerPlugin } from '@capacitor/core';
import { Subject } from 'rxjs';

/** Lo que la persona eligió fuera de la web, o lo que pasó con el timbre. */
export interface RingAnswer {
  callId: string;
  video: boolean;
  /** Nombre de la oficina guardado en el teléfono. */
  oficina?: string;
  accion: 'aceptar' | 'rechazar' | 'mostrar' | 'terminada';
}
interface TimbreLlamadaPlugin {
  cuenta(options: { tenantId?: string; userId?: string }): Promise<void>;
  sonar(options: { callId: string; video: boolean }): Promise<void>;
  parar(options: { callId: string }): Promise<void>;
  estado(): Promise<{ pantallaCompleta: boolean }>;
  abrirAjuste(): Promise<void>;
  oficina(options: { nombre: string }): Promise<void>;
  llamadaVisible(): Promise<void>;
  soltarBloqueo(options: { mensaje?: string }): Promise<void>;
  desbloquear(): Promise<void>;
  addListener(event: 'bloqueo', listener: (state: { activo: boolean }) => void): Promise<PluginListenerHandle>;
  addListener(event: 'respuesta', listener: (answer: RingAnswer) => void): Promise<PluginListenerHandle>;
}
const plugin = registerPlugin<TimbreLlamadaPlugin>('TimbreLlamada');

/** Timbre nativo de Android: suena con la app abierta, cerrada o el teléfono bloqueado, una sola vez por llamada. */
export const incomingRing = {
  /** La app se ve encima del bloqueo: solo puede mostrar la llamada. */
  locked: signal(false),
  unlocked$: new Subject<void>(),
  available(): boolean {
    return Capacitor.getPlatform() === 'android' && Capacitor.isPluginAvailable('TimbreLlamada');
  },
  /** Solo suenan las llamadas de esta cuenta; sin cuenta, ninguna. */
  account(tenantId?: string, userId?: string): void {
    if (this.available()) plugin.cuenta({ tenantId, userId }).catch(() => undefined);
  },
  /** Lo que dice la pantalla de llamada. Se queda en el teléfono: el push no lleva nombres. */
  office(name: string): void {
    if (this.available()) plugin.oficina({ nombre: name }).catch(() => undefined);
  },
  watchLock(): void {
    if (!this.available()) return;
    void plugin.addListener('bloqueo', ({ activo }) => {
      const before = this.locked();
      this.locked.set(activo);
      if (before && !activo) this.unlocked$.next();
    });
  },
  /** Con el teléfono bloqueado: la llamada ya está en pantalla. */
  callShown(): void {
    if (this.available()) plugin.llamadaVisible().catch(() => undefined);
  },
  /** Con el teléfono bloqueado: terminó la llamada y vuelve el bloqueo. */
  releaseLock(message?: string): void {
    if (this.available()) plugin.soltarBloqueo({ mensaje: message }).catch(() => undefined);
  },
  unlock(): Promise<void> {
    return plugin.desbloquear();
  },
  start(callId: string, video: boolean): void {
    if (this.available()) plugin.sonar({ callId, video }).catch(() => undefined);
  },
  stop(callId: string): void {
    if (this.available()) plugin.parar({ callId }).catch(() => undefined);
  },
  onAnswer(listener: (answer: RingAnswer) => void): void {
    if (this.available()) void plugin.addListener('respuesta', listener);
  },
  /** Falso en Android 14 o más si falta el permiso para verse sobre el bloqueo. */
  async fullScreenAllowed(): Promise<boolean> {
    if (!this.available()) return true;
    return plugin.estado().then(
      (state) => state.pantallaCompleta,
      () => true
    );
  },
  openFullScreenSettings(): Promise<void> {
    return plugin.abrirAjuste();
  },
};
