import { Capacitor, PluginListenerHandle, registerPlugin } from '@capacitor/core';

/** Lo que la persona eligió fuera de la web, o lo que pasó con el timbre. */
export interface RingAnswer {
  callId: string;
  video: boolean;
  accion: 'aceptar' | 'rechazar' | 'mostrar' | 'terminada';
}
interface TimbreLlamadaPlugin {
  cuenta(options: { tenantId?: string; userId?: string }): Promise<void>;
  sonar(options: { callId: string; video: boolean }): Promise<void>;
  parar(options: { callId: string }): Promise<void>;
  estado(): Promise<{ pantallaCompleta: boolean }>;
  abrirAjuste(): Promise<void>;
  addListener(event: 'respuesta', listener: (answer: RingAnswer) => void): Promise<PluginListenerHandle>;
}
const plugin = registerPlugin<TimbreLlamadaPlugin>('TimbreLlamada');

/** Timbre nativo de Android: suena con la app abierta, cerrada o el teléfono bloqueado, una sola vez por llamada. */
export const incomingRing = {
  available(): boolean {
    return Capacitor.getPlatform() === 'android' && Capacitor.isPluginAvailable('TimbreLlamada');
  },
  /** Solo suenan las llamadas de esta cuenta; sin cuenta, ninguna. */
  account(tenantId?: string, userId?: string): void {
    if (this.available()) plugin.cuenta({ tenantId, userId }).catch(() => undefined);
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
