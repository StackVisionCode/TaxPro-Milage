import { Capacitor, PluginListenerHandle, registerPlugin } from '@capacitor/core';

interface LlamadaEnCursoPlugin {
  empezar(options: { titulo: string }): Promise<void>;
  terminar(): Promise<void>;
  addListener(event: 'colgar', listener: () => void): Promise<PluginListenerHandle>;
}
const plugin = registerPlugin<LlamadaEnCursoPlugin>('LlamadaEnCurso');
const available = () =>
  Capacitor.getPlatform() === 'android' && Capacitor.isPluginAvailable('LlamadaEnCurso');

/**
 * El WebView congela el codigo de una pagina oculta al minuto si no suena nada (por ejemplo, si la otra
 * persona esta en silencio): la app no se enteraria de que colgaron ni podria reconectar. Un tono de
 * 30 Hz a -60 dB, imposible de oir en un telefono, hace que cuente como pagina con sonido.
 */
let keepAlive: AudioContext | null = null;
function startTone(): void {
  if (keepAlive) return;
  try {
    const context = new AudioContext();
    keepAlive = context;
    const tone = context.createOscillator();
    const volume = context.createGain();
    tone.frequency.value = 30;
    volume.gain.value = 0.001;
    tone.connect(volume).connect(context.destination);
    tone.start();
    void context.resume().catch(() => undefined);
  } catch {
    /* sin Web Audio la llamada sigue igual */
  }
}
function stopTone(): void {
  void keepAlive?.close().catch(() => undefined);
  keepAlive = null;
}

/**
 * Servicio en primer plano de Android que mantiene el micrófono y la conexión al salir de la app.
 * Debe empezar con la app a la vista y el micrófono ya concedido. Si falla, la llamada sigue igual.
 */
export const ongoingCall = {
  start(title: string): void {
    if (!available()) return;
    startTone();
    plugin.empezar({ titulo: title }).catch(() => undefined);
  },
  stop(): void {
    if (!available()) return;
    stopTone();
    plugin.terminar().catch(() => undefined);
  },
  onHangup(listener: () => void): void {
    if (available()) void plugin.addListener('colgar', listener);
  },
};
