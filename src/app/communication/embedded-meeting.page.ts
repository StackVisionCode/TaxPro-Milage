import { Component, OnDestroy, OnInit, effect, inject } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CustomerTokenService } from '../services/customer-token.service';
import { CommunicationApiService } from './communication-api.service';
import { MobileSessionService } from './mobile-session.service';
import { onHostToken, postToHost } from './embedded-host';

/**
 * Sala de reunión para la app nativa de iPhone (`/embedded-meeting`).
 * Entra directo a la reunión que indica la URL; la interfaz de la sala es el `app-session-overlay`
 * global. Al salir (o si no se pudo entrar) avisa a la app nativa para que cierre el WebView.
 *
 * Parámetros: `meetingId` o `code`, y opcionales `passcode`, `token` (invitación), `video=0|1`, `mic=0|1`.
 */
@Component({
  selector: 'app-embedded-meeting',
  standalone: true,
  imports: [InfinityLoaderComponent],
  template: `<main class="embedded">
    <app-infinity-loader [size]="64" [light]="true" />
    <p>Entrando a la reunión…</p>
  </main>`,
  styles: [
    `
      .embedded {
        position: fixed;
        inset: 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 14px;
        background: #111318;
        color: rgba(255, 255, 255, 0.8);
        font-family: 'Inter', sans-serif;
        font-size: 15px;
      }
    `,
  ],
})
export class EmbeddedMeetingPage implements OnInit, OnDestroy {
  private route = inject(ActivatedRoute);
  private calls = inject(MobileSessionService);
  private api = inject(CommunicationApiService);
  private tokens = inject(CustomerTokenService);
  private joined = false;
  private finished = false;

  /** Cuando la sesión desaparece después de haber entrado, la reunión terminó: se avisa al anfitrión. */
  private watchEnd = effect(() => {
    const session = this.calls.session();
    if (session) this.joined = true;
    else if (this.joined) this.finish(this.calls.error());
  });

  ngOnInit() {
    // `setTokens` avisa al servicio de tiempo real, que renueva la autenticación del socket.
    onHostToken((token) => this.tokens.setTokens(token, ''));
    postToHost({ type: 'ready' });
    void this.enter();
  }

  ngOnDestroy() {
    onHostToken(() => undefined);
  }

  private async enter() {
    const q = this.route.snapshot.queryParamMap;
    const video = q.get('video') !== '0';
    const mic = q.get('mic') !== '0';
    try {
      let meetingId = q.get('meetingId') ?? '';
      const code = q.get('code');
      if (!meetingId && code) {
        // Por código corto: primero se resuelve el id; si no se puede, el servidor acepta el código tal cual
        meetingId = await this.api
          .meetingCode(code)
          .then((r) => r.meetingId)
          .catch(() => code);
      }
      if (!meetingId) throw new Error('Falta la reunión.');
      await this.calls.join(meetingId, q.get('passcode') || undefined, q.get('token') || undefined, video);
      if (!mic && this.calls.audioEnabled()) this.calls.toggleAudio();
    } catch (e) {
      this.finish(e instanceof Error ? e.message : 'No se pudo entrar a la reunión.');
    }
  }

  private finish(error?: string | null) {
    if (this.finished) return;
    this.finished = true;
    postToHost({ type: 'ended', error: error ?? null });
  }
}
