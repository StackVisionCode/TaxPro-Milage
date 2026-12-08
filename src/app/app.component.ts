import { SessionOverlayComponent } from './communication/session-overlay.component';
import { MobilePushService } from './communication/mobile-push.service';
import { incomingRing } from './communication/incoming-ring';
import { inject } from '@angular/core';
import { Component, ChangeDetectionStrategy } from '@angular/core';
import { IonApp, IonRouterOutlet } from '@ionic/angular';
import { App } from '@capacitor/app';
import { Capacitor } from '@capacitor/core';
import { StatusBar } from '@capacitor/status-bar';

@Component({
  selector: 'app-root',
  templateUrl: 'app.component.html',
  styles: ['.behind-lock { opacity: 0; }'],
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [IonApp, IonRouterOutlet, SessionOverlayComponent],
})
export class AppComponent {
  private push=inject(MobilePushService);
  /** Con el teléfono bloqueado solo se ve la llamada. */
  readonly locked = incomingRing.locked;

  constructor() {
    if (Capacitor.getPlatform() !== 'android') return;
    // El arranque oculta la barra de estado (splash a pantalla completa): se comprueba varias veces
    for (const delay of [600, 2500, 5000]) setTimeout(() => void this.ensureStatusBarInset(), delay);
    void App.addListener('appStateChange', (state) => {
      if (state.isActive) void this.ensureStatusBarInset();
    });
  }

  /**
   * Red de seguridad para el encabezado que quedaba debajo de la hora en algunos teléfonos.
   * En WebView 140+ el contenido se dibuja bajo la barra de estado y el alto de esa barra llega por
   * CSS (`env()` o la variable que publica Capacitor). Si ese valor quedó en 0 —pasa cuando se midió
   * con la barra oculta por el splash— se toma el alto real de la barra de estado.
   * En WebView anteriores Capacitor ya aparta el contenido de forma nativa: ahí no se toca nada.
   */
  private async ensureStatusBarInset(): Promise<void> {
    const webView = Number(/Chrome\/(\d+)/.exec(navigator.userAgent)?.[1] ?? 0);
    if (webView < 140) return;
    const probe = document.createElement('div');
    probe.style.cssText = 'position:fixed;visibility:hidden;height:var(--ion-safe-area-top, 0px);width:1px;';
    document.body.appendChild(probe);
    const current = probe.getBoundingClientRect().height;
    probe.remove();
    if (current > 0) return;
    try {
      const info = await StatusBar.getInfo();
      if (info.visible && info.height > 0) {
        document.documentElement.style.setProperty('--safe-area-inset-top', info.height + 'px');
      }
    } catch {
      /* sin plugin de barra de estado: se queda como estaba */
    }
  }
}
