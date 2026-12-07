/**
 * Modo "incrustado": esta misma app web corre dentro de un WKWebView de la app nativa de iPhone
 * para las reuniones grandes (SFU/mediasoup), que el iPhone no tiene implementadas de forma nativa.
 *
 * La app nativa:
 * - pone `window.__taxoffixEmbedded = true` y el token de acceso en localStorage antes de cargar;
 * - recibe mensajes por `webkit.messageHandlers.taxoffix` (`ended`, `needToken`, `ready`);
 * - renueva la sesión ella misma y entrega el token nuevo con `window.__taxoffixSetToken(token)`.
 * Aquí nunca hay token de renovación: la sesión es de la app nativa.
 */
type HostMessage =
  | { type: 'ready' }
  | { type: 'needToken' }
  | { type: 'ended'; error?: string | null };

interface EmbeddedWindow {
  __taxoffixEmbedded?: boolean;
  __taxoffixSetToken?: (token: string) => void;
  webkit?: { messageHandlers?: { taxoffix?: { postMessage(message: HostMessage): void } } };
}

const host = (): EmbeddedWindow => window as unknown as EmbeddedWindow;

export function isEmbedded(): boolean {
  return host().__taxoffixEmbedded === true;
}

export function postToHost(message: HostMessage): void {
  try {
    host().webkit?.messageHandlers?.taxoffix?.postMessage(message);
  } catch {
    /* sin anfitrión (pruebas en navegador) */
  }
}

export function onHostToken(handler: (token: string) => void): void {
  host().__taxoffixSetToken = handler;
}
