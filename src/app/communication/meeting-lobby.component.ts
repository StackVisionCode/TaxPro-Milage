import { Component, ElementRef, OnDestroy, OnInit, ViewChild, computed, inject, input, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { closeOutline, keyOutline, mic, micOff, videocam, videocamOff } from 'ionicons/icons';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { MobileSessionService } from './mobile-session.service';
import { COMM_HOST, COMM_STYLES } from './communication-styles';
import { dayAndTime, generalError } from './communication-format';

/** A qué reunión se quiere entrar: por id, por código corto o con una invitación (id + token). */
export interface MeetingDestination {
  id?: string;
  code?: string;
  token?: string;
}
export type MeetingLobbyState = 'live' | 'waiting' | 'unconfirmed' | 'ended' | 'cancelled' | 'expired' | 'notFound';
/** Lo que se sabe de la reunión antes de entrar. */
export interface MeetingCheck {
  title: string;
  host: string | null;
  state: MeetingLobbyState;
  requiresPasscode: boolean;
  participants: number | null;
  date: string | null;
}
export const MEETING_NOT_FOUND =
  'No encontramos esta reunión. Ábrela desde tu lista de Reuniones o pide a tu oficina que reenvíe la invitación.';

/**
 * Antesala de una reunión (`PantallaAntesalaReunion` del iPhone): vista previa de la cámara y elección de
 * micrófono y cámara antes de entrar. Al entrar, la sala la muestra el motor de reuniones de la app.
 */
@Component({
  selector: 'app-meeting-lobby',
  standalone: true,
  imports: [FormsModule, IonIcon, InfinityLoaderComponent],
  template: `
    <div class="lobby" role="dialog" aria-modal="true" aria-label="Antesala de la reunión">
      <div class="lobby__top">
        <button type="button" class="round" aria-label="Cerrar" (click)="closed.emit()">
          <ion-icon name="close-outline" aria-hidden="true" />
        </button>
      </div>
      <div class="preview">
        <video #preview autoplay muted playsinline [hidden]="!cameraOn()"></video>
        @if(!cameraOn()){
        <div class="preview__off">
          <ion-icon name="videocam-off" aria-hidden="true" />
          <span>{{ cameraNote() || 'Cámara apagada' }}</span>
        </div>
        }
        <span class="preview__name">Tú</span>
      </div>
      <div class="lobby__foot">
        @if(check(); as info){
        <div>
          <h2>{{ heading() }}</h2>
          <p>{{ blocked() ?? line() }}</p>
        </div>
        @if(error(); as message){
        <p class="lobby__error" role="alert">{{ message }}</p>
        } @if(!blocked()){ @if(askPasscode()){
        <label class="passcode">
          <span>
            {{
              wrongPasscode()
                ? 'El código es incorrecto. Inténtalo de nuevo.'
                : 'Esta reunión pide un código de acceso. Te lo dio tu oficina con la invitación.'
            }}
          </span>
          <span class="passcode__field">
            <ion-icon name="key-outline" aria-hidden="true" />
            <input
              type="password"
              name="passcode"
              aria-label="Código de acceso"
              placeholder="Código de acceso"
              autocomplete="off"
              [(ngModel)]="passcode"
              (keyup.enter)="join()"
            />
          </span>
        </label>
        }
        <div class="controls">
          <button
            type="button"
            class="toggle"
            [class.is-off]="!micOn()"
            [attr.aria-pressed]="micOn()"
            [attr.aria-label]="micOn() ? 'Entrar con el micrófono apagado' : 'Entrar con el micrófono encendido'"
            (click)="micOn.set(!micOn())"
          >
            <ion-icon [name]="micOn() ? 'mic' : 'mic-off'" aria-hidden="true" />
          </button>
          <button
            type="button"
            class="toggle"
            [class.is-off]="!cameraOn()"
            [attr.aria-pressed]="cameraOn()"
            [attr.aria-label]="cameraOn() ? 'Apagar la cámara' : 'Encender la cámara'"
            [disabled]="joining()"
            (click)="toggleCamera()"
          >
            <ion-icon [name]="cameraOn() ? 'videocam' : 'videocam-off'" aria-hidden="true" />
          </button>
          <button type="button" class="v2-btn join" [disabled]="joining() || (askPasscode() && !passcode.trim())" (click)="join()">
            @if(joining()){<app-infinity-loader [size]="28" [light]="true" aria-hidden="true" />}Unirse ahora
          </button>
        </div>
        }@else{
        <button type="button" class="v2-btn v2-btn--ghost" (click)="closed.emit()">Volver</button>
        } }@else{
        <div class="checking" role="status">
          <app-infinity-loader [size]="32" [light]="true" aria-hidden="true" />
          <span>Comprobando la reunión…</span>
        </div>
        }
      </div>
    </div>
  `,
  styles: [
    COMM_HOST,
    COMM_STYLES,
    `
      .lobby {
        position: fixed;
        inset: 0;
        z-index: 950;
        display: flex;
        flex-direction: column;
        gap: 16px;
        padding: calc(var(--ion-safe-area-top, 0px) + 12px) var(--v2-gutter)
          max(20px, var(--ion-safe-area-bottom, env(safe-area-inset-bottom, 0px)));
        background: #0d1420;
        color: #fff;
      }
      .lobby__top {
        display: flex;
      }
      .round {
        display: grid;
        place-items: center;
        width: 44px;
        height: 44px;
        padding: 0;
        border: 0;
        border-radius: 22px;
        background: rgba(255, 255, 255, 0.16);
        color: #fff;
        font-size: 22px;
      }
      .preview {
        position: relative;
        flex: 1 1 auto;
        min-height: 0;
        overflow: hidden;
        border-radius: 28px;
        background: #1b2433;
      }
      .preview video {
        width: 100%;
        height: 100%;
        object-fit: cover;
        transform: scaleX(-1);
      }
      .preview__off {
        position: absolute;
        inset: 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 10px;
        padding: 24px;
        text-align: center;
        font-size: 14px;
        color: rgba(255, 255, 255, 0.75);
      }
      .preview__off ion-icon {
        font-size: 40px;
      }
      .preview__name {
        position: absolute;
        left: 12px;
        bottom: 12px;
        padding: 5px 12px;
        border-radius: 14px;
        background: rgba(13, 20, 32, 0.6);
        font-size: 13px;
        font-weight: 600;
      }
      .lobby__foot {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .lobby__foot h2 {
        font-size: 24px;
        line-height: 1.2;
        font-weight: 600;
        letter-spacing: -0.5px;
      }
      .lobby__foot p {
        margin-top: 6px;
        font-size: 14px;
        line-height: 1.4;
        color: rgba(255, 255, 255, 0.78);
        overflow-wrap: anywhere;
      }
      .lobby__foot .lobby__error {
        margin: 0;
        padding: 10px 14px;
        border-radius: 16px;
        background: rgba(220, 38, 38, 0.22);
        color: #fff;
      }
      .passcode {
        display: flex;
        flex-direction: column;
        gap: 8px;
        font-size: 13px;
        color: rgba(255, 255, 255, 0.78);
      }
      .passcode__field {
        display: flex;
        align-items: center;
        gap: 10px;
        height: 52px;
        padding: 0 16px;
        border-radius: 18px;
        background: rgba(255, 255, 255, 0.12);
      }
      .passcode__field input {
        flex: 1 1 auto;
        min-width: 0;
        border: 0;
        outline: 0;
        background: transparent;
        color: #fff;
        font-family: inherit;
        font-size: 16px;
      }
      .passcode__field input::placeholder {
        color: rgba(255, 255, 255, 0.55);
      }
      .controls {
        display: flex;
        align-items: center;
        gap: 12px;
      }
      .toggle {
        flex: 0 0 auto;
        display: grid;
        place-items: center;
        width: 56px;
        height: 56px;
        padding: 0;
        border: 0;
        border-radius: 28px;
        background: rgba(255, 255, 255, 0.16);
        color: #fff;
        font-size: 24px;
      }
      .toggle.is-off {
        background: #fff;
        color: #0d1420;
      }
      .join {
        flex: 1 1 auto;
        width: auto;
      }
      .checking {
        display: flex;
        align-items: center;
        gap: 12px;
        min-height: 56px;
        font-size: 15px;
      }
    `,
  ],
})
export class MeetingLobbyComponent implements OnInit, OnDestroy {
  private api = inject(CommunicationApiService);
  private session = inject(MobileSessionService);
  readonly destination = input.required<MeetingDestination>();
  readonly check = input<MeetingCheck | null>(null);
  readonly closed = output<void>();
  @ViewChild('preview') private preview?: ElementRef<HTMLVideoElement>;
  readonly micOn = signal(true);
  readonly cameraOn = signal(false);
  readonly cameraNote = signal('');
  readonly joining = signal(false);
  readonly error = signal<string | null>(null);
  readonly needsPasscode = signal(false);
  readonly wrongPasscode = signal(false);
  /** Resultado del intento de entrar que impide seguir (no encontrada, terminada). */
  readonly outcome = signal<string | null>(null);
  passcode = '';
  private stream: MediaStream | null = null;
  private alive = true;
  readonly askPasscode = computed(() => this.needsPasscode() || !!this.check()?.requiresPasscode);
  readonly blocked = computed(() => {
    const state = this.check()?.state;
    return state === 'ended'
      ? 'Esta reunión ya terminó.'
      : state === 'cancelled'
      ? 'Tu oficina canceló esta reunión.'
      : state === 'expired'
      ? 'Esta reunión no llegó a realizarse.'
      : state === 'notFound'
      ? MEETING_NOT_FOUND
      : this.outcome();
  });
  readonly heading = computed(() => (this.blocked() ? 'No se puede entrar' : '¿Listo para unirte?'));
  readonly line = computed(() => {
    const info = this.check();
    if (!info) return '';
    const parts = [info.title];
    if (info.state === 'live') {
      const n = info.participants ?? 0;
      parts.push(n > 0 ? (n === 1 ? '1 participante dentro' : `${n} participantes dentro`) : 'En vivo ahora');
    } else if (info.state === 'waiting') {
      parts.push(info.date ? `Empieza ${dayAndTime(info.date)}` : 'Aún no ha empezado');
    } else if (info.host) parts.push(`Con ${info.host}`);
    if (info.requiresPasscode) parts.push('Pide código de acceso');
    return parts.join(' · ');
  });
  constructor() {
    addIcons({ closeOutline, keyOutline, mic, micOff, videocam, videocamOff });
  }
  ngOnInit() {
    void this.startCamera();
  }
  ngOnDestroy() {
    this.alive = false;
    this.stopCamera();
  }
  private async startCamera() {
    if (!navigator.mediaDevices?.getUserMedia) {
      this.cameraNote.set('Este dispositivo no tiene cámara: entrarás solo con audio.');
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' }, audio: false });
      if (!this.alive || this.joining()) {
        stream.getTracks().forEach((t) => t.stop());
        return;
      }
      this.stream = stream;
      this.cameraNote.set('');
      this.cameraOn.set(true);
      setTimeout(() => {
        const video = this.preview?.nativeElement;
        if (video && this.stream) video.srcObject = this.stream;
      }, 0);
    } catch (e) {
      const name = (e as { name?: string })?.name;
      this.cameraNote.set(
        name === 'NotAllowedError' || name === 'SecurityError'
          ? 'Permite el acceso a la cámara en los ajustes del teléfono para entrar con video.'
          : 'Este dispositivo no tiene cámara: entrarás solo con audio.'
      );
      this.cameraOn.set(false);
    }
  }
  private stopCamera() {
    this.stream?.getTracks().forEach((t) => t.stop());
    this.stream = null;
    const video = this.preview?.nativeElement;
    if (video) video.srcObject = null;
  }
  toggleCamera() {
    if (this.cameraOn()) {
      this.stopCamera();
      this.cameraOn.set(false);
    } else void this.startCamera();
  }
  /** El código corto se resuelve al id de la reunión; si el servidor no lo resuelve, se envía tal cual. */
  private async meetingId(): Promise<string> {
    const destination = this.destination();
    if (destination.id) return destination.id;
    const code = destination.code ?? '';
    try {
      return (await this.api.meetingCode(code)).meetingId || code;
    } catch {
      return code;
    }
  }
  async join() {
    if (this.joining() || this.blocked()) return;
    const passcode = this.passcode.trim();
    if (this.askPasscode() && !passcode) return;
    const withCamera = this.cameraOn();
    const withMic = this.micOn();
    this.joining.set(true);
    this.error.set(null);
    // La cámara de la vista previa se suelta: la sala abre la suya.
    this.stopCamera();
    // El motor entra siempre con el micrófono abierto; si se eligió apagado, se silencia en cuanto existe.
    const mute = withMic
      ? undefined
      : setInterval(() => {
          if (this.session.local() && this.session.audioEnabled()) this.session.toggleAudio();
        }, 40);
    try {
      const id = await this.meetingId();
      await this.session.join(id, passcode || undefined, this.destination().token, withCamera);
      if (!withMic && this.session.local() && this.session.audioEnabled()) this.session.toggleAudio();
      if (this.session.session()?.type === 'meeting') {
        this.closed.emit();
      } else this.outcome.set('Esta reunión ya terminó.');
    } catch (e) {
      const code = (e as { code?: string })?.code;
      if (code === 'Meeting.InvalidPasscode') {
        this.wrongPasscode.set(!!passcode);
        this.needsPasscode.set(true);
        this.passcode = '';
      } else if (code === 'Meeting.NotFound' || code === 'Meeting.Invitation.NotFound') {
        this.outcome.set(MEETING_NOT_FOUND);
      } else {
        const own = e instanceof Error && e.message && !code ? e.message : null;
        this.error.set(own ?? generalError(e, 'No se pudo entrar a la reunión.'));
      }
    } finally {
      clearInterval(mute);
      this.joining.set(false);
    }
    // No se entró: vuelve la vista previa de la cámara.
    if (withCamera && this.alive && !this.blocked() && !this.session.session()) void this.startCamera();
  }
}
