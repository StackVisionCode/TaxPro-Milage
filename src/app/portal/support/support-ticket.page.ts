import { Component, ViewChild, computed, effect, inject, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { IonBackButton, IonContent, IonFooter, IonIcon, NavController } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  arrowUndoOutline,
  arrowUp,
  chatbubblesOutline,
  helpBuoyOutline,
  helpCircleOutline,
  lockClosedOutline,
  person,
} from 'ionicons/icons';
import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { CustomerTokenService } from '../../services/customer-token.service';
import { SupportService } from './support.service';
import {
  MESSAGE_MAX,
  SupportMessage,
  categoryLabel,
  isPlainText,
  isTicketFinished,
  messageText,
  reopenErrorMessage,
  sendErrorMessage,
  statusLabel,
  statusTone,
  threadErrorMessage,
  ticketReference,
  timeOrDay,
} from './support.model';

/**
 * Conversación de una solicitud de soporte: mensajes en lista plana firmados "Tú" / "Soporte", compositor y
 * —si está resuelta o cerrada— solo lectura con "Reabrir". Equivale a `PantallaTicketSoporte` del iPhone.
 */
@Component({
  selector: 'app-portal-support-ticket',
  standalone: true,
  imports: [FormsModule, IonContent, IonFooter, IonBackButton, IonIcon, InfinityLoaderComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <main class="v2-page">
        <div class="portal-top">
          <ion-back-button class="portal-back" defaultHref="/portal/support" text="" icon="arrow-back" aria-label="Volver" />
        </div>

        @if (ticket(); as t) {
          <header class="st-head">
            <h1 class="v2-section-title st-subject">{{ t.subject }}</h1>
            <div class="st-head__meta">
              <span [class]="'v2-badge st-badge ' + tone()">{{ status() }}</span>
              <span class="st-ref">{{ reference() }} · {{ category() }}</span>
            </div>
          </header>
        } @else if (support.loaded()) {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="help-circle-outline" aria-hidden="true" />
              <h3>Solicitud no encontrada</h3>
              <p>Esta solicitud ya no está en tu bandeja.</p>
              <button type="button" class="v2-btn v2-btn--sm st-empty-action" (click)="back()">Volver</button>
            </div>
          </div>
        } @else if (support.access() !== 'available') {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="help-buoy-outline" aria-hidden="true" />
              <h3>No tienes acceso a soporte</h3>
              <p>Tu oficina desactivó soporte para tu cuenta. Habla con tu oficina si lo necesitas.</p>
            </div>
          </div>
        } @else if (support.loadError()) {
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" />
            <span>{{ support.loadError() }}</span>
          </div>
          <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="support.loading()" (click)="retryInbox()">
            Reintentar
          </button>
        } @else {
          <div class="v2-skeleton st-skeleton" aria-hidden="true"></div>
          <div class="st-loading"><app-infinity-loader [size]="28" /></div>
        }

        @if (thread(); as th) {
          @if (th.error && !th.messages.length) {
            <div class="v2-banner" role="alert">
              <ion-icon name="alert-circle-outline" aria-hidden="true" />
              <span>{{ th.error }}</span>
            </div>
            <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="retryThread()">Reintentar</button>
          } @else if (th.loading && !th.messages.length) {
            <div class="v2-skeleton st-skeleton" aria-hidden="true"></div>
            <div class="v2-skeleton st-skeleton" aria-hidden="true"></div>
            <div class="v2-skeleton st-skeleton" aria-hidden="true"></div>
            <div class="st-loading"><app-infinity-loader [size]="28" label="Cargando conversación" /></div>
          } @else if (!th.messages.length) {
            <div class="v2-card">
              <div class="v2-empty">
                <ion-icon name="chatbubbles-outline" aria-hidden="true" />
                <h3>Aún no hay mensajes</h3>
                <p>Escríbele a soporte aquí abajo.</p>
              </div>
            </div>
          } @else {
            @if (th.olderCursor) {
              <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="th.loadingOlder" (click)="older()">
                @if (th.loadingOlder) {
                  <app-infinity-loader [size]="28" />
                } @else {
                  Ver mensajes anteriores
                }
              </button>
            }
            <ol class="v2-card st-list" aria-label="Mensajes">
              @for (m of th.messages; track m.id) {
                <li class="st-msg">
                  @if (mine(m)) {
                    <span class="v2-tile round neutral st-avatar" aria-hidden="true"><ion-icon name="person" /></span>
                  } @else {
                    <span class="v2-tile round st-avatar" aria-hidden="true"><ion-icon name="help-buoy-outline" /></span>
                  }
                  <div class="st-msg__body">
                    <p class="st-msg__who">
                      <strong>{{ who(m) }}</strong>
                      <span>{{ when(m) }}{{ m.isEdited ? ' · editado' : '' }}</span>
                    </p>
                    <p class="st-msg__text" [class.is-muted]="!plain(m)" [class.is-deleted]="m.isDeleted">{{ text(m) }}</p>
                  </div>
                </li>
              }
            </ol>
          }
        }
      </main>
    </ion-content>

    @if (ticket()) {
      <ion-footer class="st-footer">
        <div class="st-foot">
          @if (error()) {
            <div class="v2-banner" role="alert">
              <ion-icon name="alert-circle-outline" aria-hidden="true" />
              <span>{{ error() }}</span>
            </div>
          }
          @if (closed()) {
            <p class="st-closed">
              <ion-icon name="lock-closed-outline" aria-hidden="true" />
              <span>Esta solicitud está cerrada. Reábrela para seguir escribiendo.</span>
            </p>
            <button type="button" class="v2-btn v2-btn--sm" [disabled]="reopening()" (click)="reopen()">
              @if (reopening()) {
                <app-infinity-loader [size]="28" [light]="true" label="Reabriendo" />
              } @else {
                <ion-icon name="arrow-undo-outline" aria-hidden="true" />
                Reabrir solicitud
              }
            </button>
          } @else {
            <form class="st-composer" (ngSubmit)="send()">
              <div class="st-field">
                <textarea
                  name="draft"
                  rows="1"
                  placeholder="Escribe un mensaje…"
                  aria-label="Mensaje"
                  [attr.maxlength]="messageMax"
                  [ngModel]="draft()"
                  (ngModelChange)="draft.set($event)"
                  (focus)="scrollToEnd()"
                ></textarea>
              </div>
              @if (sending()) {
                <span class="st-sending"><app-infinity-loader [size]="36" label="Enviando" /></span>
              } @else {
                <button type="submit" class="st-send" [disabled]="!draft().trim()" aria-label="Enviar mensaje">
                  <ion-icon name="arrow-up" aria-hidden="true" />
                </button>
              }
            </form>
          }
        </div>
      </ion-footer>
    }`,
  styles: [
    `
      .st-head {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 0 4px;
      }
      .st-subject {
        padding: 0;
        overflow-wrap: anywhere;
      }
      .st-head__meta {
        display: flex;
        align-items: center;
        flex-wrap: wrap;
        gap: 8px;
      }
      .st-badge.neutral {
        background: var(--v2-card);
        color: var(--v2-sub);
      }
      .st-ref {
        font-size: 12px;
        font-weight: 600;
        color: var(--v2-muted);
      }
      .st-skeleton {
        min-height: 64px;
      }
      .st-loading {
        display: flex;
        justify-content: center;
      }
      .st-empty-action {
        margin-top: 8px;
      }
      .st-list {
        display: flex;
        flex-direction: column;
        gap: 18px;
        margin: 0;
        list-style: none;
      }
      .st-msg {
        display: flex;
        align-items: flex-start;
        gap: 12px;
      }
      .st-avatar {
        width: 34px;
        height: 34px;
        border-radius: 17px;
      }
      .st-avatar ion-icon {
        font-size: 17px;
      }
      .st-msg__body {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .st-msg__who {
        margin: 0;
        display: flex;
        align-items: baseline;
        flex-wrap: wrap;
        gap: 8px;
        font-size: 12px;
        color: var(--v2-muted);
      }
      .st-msg__who strong {
        font-size: 13px;
        font-weight: 600;
        color: var(--v2-ink);
      }
      .st-msg__text {
        margin: 0;
        font-size: 16px;
        line-height: 1.45;
        color: var(--v2-ink);
        white-space: pre-wrap;
        overflow-wrap: anywhere;
        -webkit-user-select: text;
        user-select: text;
      }
      .st-msg__text.is-muted,
      .st-msg__text.is-deleted {
        color: var(--v2-muted);
      }
      .st-msg__text.is-deleted {
        font-style: italic;
      }

      /* ---------- Pie: compositor o "Reabrir" ---------- */
      .st-footer {
        background: rgba(255, 255, 255, 0.78);
        -webkit-backdrop-filter: blur(20px);
        backdrop-filter: blur(20px);
        box-shadow: none;
      }
      .st-footer::before {
        display: none;
      }
      .st-foot {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 10px var(--v2-gutter) calc(var(--ion-safe-area-bottom, 0px) + 10px);
        font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
      }
      .st-closed {
        margin: 0;
        display: flex;
        align-items: flex-start;
        gap: 8px;
        font-size: 13px;
        font-weight: 600;
        line-height: 1.4;
        color: var(--v2-sub);
      }
      .st-closed ion-icon {
        flex: 0 0 auto;
        font-size: 16px;
        margin-top: 1px;
      }
      .st-composer {
        display: flex;
        align-items: flex-end;
        gap: 10px;
      }
      .st-field {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        border-radius: 24px;
        background: var(--v2-card);
        padding: 0 18px;
      }
      .st-field textarea {
        flex: 1 1 auto;
        min-width: 0;
        min-height: 48px;
        max-height: 128px;
        padding: 13px 0;
        border: 0;
        outline: 0;
        resize: none;
        background: transparent;
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        line-height: 22px;
        field-sizing: content;
      }
      .st-field textarea::placeholder {
        color: var(--v2-muted);
      }
      .st-send,
      .st-sending {
        flex: 0 0 auto;
        display: grid;
        place-items: center;
        width: 48px;
        height: 48px;
      }
      .st-send {
        padding: 0;
        border: 0;
        border-radius: 24px;
        background: var(--v2-primary);
        color: #fff;
        font-size: 20px;
      }
      .st-send:disabled {
        opacity: 0.4;
      }
    `,
  ],
})
export class SoporteTicketPage {
  readonly support = inject(SupportService);
  private route = inject(ActivatedRoute);
  private nav = inject(NavController);
  private tokens = inject(CustomerTokenService);

  @ViewChild(IonContent) private content?: IonContent;

  readonly messageMax = MESSAGE_MAX;
  private readonly ticketId = this.route.snapshot.paramMap.get('id') ?? '';
  private visible = false;

  readonly ticket = computed(() => this.support.ticket(this.ticketId));
  readonly thread = computed(() => {
    const open = this.support.thread();
    return open && open.ticketId === this.ticketId ? open : null;
  });
  /** Cerrado o resuelto según la lista; la conversación archivada también lo apaga. */
  readonly closed = computed(() => {
    const t = this.ticket();
    return (!!t && isTicketFinished(t)) || !!this.thread()?.archived;
  });
  readonly status = computed(() => (this.ticket() ? statusLabel(this.ticket()!) : ''));
  readonly tone = computed(() => (this.ticket() ? statusTone(this.ticket()!) : 'neutral'));
  readonly reference = computed(() => (this.ticket() ? ticketReference(this.ticket()!) : ''));
  readonly category = computed(() => categoryLabel(this.ticket()?.category ?? ''));

  readonly draft = signal('');
  readonly sending = signal(false);
  readonly reopening = signal(false);
  readonly error = signal<string | null>(null);

  private readonly lastMessageId = computed(() => {
    const messages = this.thread()?.messages ?? [];
    return messages.length ? messages[messages.length - 1].id : null;
  });
  private readonly conversationId = computed(() => this.ticket()?.conversationId ?? null);

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      arrowUndoOutline,
      arrowUp,
      chatbubblesOutline,
      helpBuoyOutline,
      helpCircleOutline,
      lockClosedOutline,
      person,
    });
    // Abre la conversación en cuanto el ticket está en la lista (entrada directa: la bandeja carga primero).
    effect(() => {
      if (this.conversationId()) untracked(() => this.openIfNeeded());
    });
    // Con cada mensaje nuevo el hilo queda en el último (pedir anteriores no cambia el último: no se mueve).
    effect(() => {
      if (this.lastMessageId()) this.scrollToEnd();
    });
  }

  ionViewWillEnter(): void {
    this.visible = true;
    if (this.ticket()) this.openIfNeeded();
    else if (!this.support.loaded() && !this.support.loading()) void this.support.load(false);
  }

  ionViewWillLeave(): void {
    this.visible = false;
    this.support.closeThread(this.ticketId);
  }

  private openIfNeeded(): void {
    const ticket = this.ticket();
    if (!this.visible || !ticket || this.support.thread()?.ticketId === ticket.id) return;
    void this.support.openThread(ticket);
  }

  back(): void {
    void this.nav.navigateBack('/portal/support');
  }

  retryInbox(): void {
    void this.support.load(false);
  }

  retryThread(): void {
    void this.support.reloadThread();
  }

  async older(): Promise<void> {
    this.error.set(null);
    try {
      await this.support.loadOlder();
    } catch (e) {
      this.error.set(threadErrorMessage(e));
    }
  }

  async send(): Promise<void> {
    const text = this.draft().trim();
    if (!text || this.sending()) return;
    this.sending.set(true);
    this.error.set(null);
    try {
      await this.support.send(text);
      // Solo se limpia si no se siguió escribiendo mientras tanto.
      if (this.draft().trim() === text) this.draft.set('');
    } catch (e) {
      this.error.set(sendErrorMessage(e));
    } finally {
      this.sending.set(false);
    }
  }

  async reopen(): Promise<void> {
    if (this.reopening()) return;
    this.reopening.set(true);
    this.error.set(null);
    try {
      await this.support.reopen(this.ticketId);
    } catch (e) {
      this.error.set(reopenErrorMessage(e));
    } finally {
      this.reopening.set(false);
    }
  }

  scrollToEnd(): void {
    setTimeout(() => void this.content?.scrollToBottom(200), 60);
  }

  // ---------- Presentación de un mensaje ----------

  mine(m: SupportMessage): boolean {
    return m.senderId === (this.tokens.decodeToken()?.sub ?? '');
  }
  who(m: SupportMessage): string {
    return this.mine(m) ? 'Tú' : m.senderDisplayName?.trim() || 'Soporte';
  }
  when(m: SupportMessage): string {
    return timeOrDay(m.createdAtUtc);
  }
  text(m: SupportMessage): string {
    return messageText(m);
  }
  plain(m: SupportMessage): boolean {
    return isPlainText(m);
  }
}
