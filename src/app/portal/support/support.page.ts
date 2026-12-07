import { Component, OnDestroy, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import {
  IonBackButton,
  IonContent,
  IonIcon,
  IonRefresher,
  IonRefresherContent,
  Platform,
} from '@ionic/angular';
import { Subscription } from 'rxjs';
import { addIcons } from 'ionicons';
import {
  addOutline,
  alertCircleOutline,
  arrowBack,
  checkmarkCircleOutline,
  closeCircle,
  helpBuoyOutline,
  searchOutline,
} from 'ionicons/icons';
import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { SupportService } from './support.service';
import {
  MESSAGE_MAX,
  SUBJECT_MAX,
  SupportInboxFilter,
  SupportTicket,
  SupportTicketCategory,
  TICKET_CATEGORIES,
  categoryLabel,
  createErrorMessage,
  inboxRows,
  isTicketFinished,
  newRepliesLabel,
  statusLabel,
  statusTone,
  ticketActivityAt,
  ticketPreview,
  ticketReference,
  timeOrDay,
  unreadOf,
} from './support.model';

/**
 * Soporte: bandeja de solicitudes activas y cerradas con sus respuestas sin leer, búsqueda, y "Nueva solicitud".
 * Cada solicitud abre su conversación en `ticket/:id`. Equivale a `PantallaSoporte` de la app de iPhone.
 */
@Component({
  selector: 'app-portal-support',
  standalone: true,
  imports: [
    FormsModule,
    IonContent,
    IonBackButton,
    IonIcon,
    IonRefresher,
    IonRefresherContent,
    InfinityLoaderComponent,
  ],
  template: `<ion-content class="v2-content" [fullscreen]="true">
    <ion-refresher slot="fixed" [disabled]="!available() || formOpen()" (ionRefresh)="pull($event)">
      <ion-refresher-content />
    </ion-refresher>

    <main class="v2-page">
      <div class="portal-top">
        <ion-back-button class="portal-back" defaultHref="/tabs/more" text="" icon="arrow-back" aria-label="Volver" />
        @if (available()) {
          <button type="button" class="sp-new" (click)="openForm()" aria-label="Nueva solicitud">
            <ion-icon name="add-outline" aria-hidden="true" />
            Nueva
          </button>
        }
      </div>

      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">Soporte</h1>
          <p class="v2-subtitle">{{ subtitle() }}</p>
        </div>
      </header>

      @if (!available()) {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="help-buoy-outline" aria-hidden="true" />
            <h3>No tienes acceso a soporte</h3>
            <p>Tu oficina desactivó soporte para tu cuenta. Habla con tu oficina si lo necesitas.</p>
          </div>
        </div>
      } @else {
        <label class="v2-search">
          <ion-icon name="search-outline" aria-hidden="true" />
          <input
            type="search"
            enterkeyhint="search"
            autocomplete="off"
            placeholder="Buscar solicitudes"
            aria-label="Buscar solicitudes"
            [ngModel]="search()"
            (ngModelChange)="search.set($event)"
          />
          @if (search()) {
            <button type="button" class="sp-clear" (click)="search.set('')" aria-label="Borrar búsqueda">
              <ion-icon name="close-circle" aria-hidden="true" />
            </button>
          }
        </label>

        <div class="v2-chips" role="tablist" aria-label="Solicitudes">
          <button
            type="button"
            role="tab"
            class="v2-chip sp-chip"
            [class.is-active]="filter() === 'active'"
            [attr.aria-selected]="filter() === 'active'"
            (click)="filter.set('active')"
          >
            Activas · {{ support.active().length }}
            @if (support.activeUnread() > 0) {
              <span class="sp-dot" aria-hidden="true"></span>
              <span class="sp-sr">{{ replies(support.activeUnread()) }}</span>
            }
          </button>
          <button
            type="button"
            role="tab"
            class="v2-chip sp-chip"
            [class.is-active]="filter() === 'closed'"
            [attr.aria-selected]="filter() === 'closed'"
            (click)="filter.set('closed')"
          >
            Cerradas · {{ support.closed().length }}
            @if (support.closedUnread() > 0) {
              <span class="sp-dot" aria-hidden="true"></span>
              <span class="sp-sr">{{ replies(support.closedUnread()) }}</span>
            }
          </button>
        </div>

        @if (!support.loaded() && !support.loadError()) {
          <div class="v2-skeleton sp-skeleton-a" aria-hidden="true"></div>
          <div class="v2-skeleton sp-skeleton-b" aria-hidden="true"></div>
          <div class="sp-loading"><app-infinity-loader [size]="28" label="Cargando solicitudes" /></div>
        } @else if (support.loadError() && !support.tickets().length) {
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" />
            <span>{{ support.loadError() }}</span>
          </div>
          <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="support.loading()" (click)="retry()">
            @if (support.loading()) {
              <app-infinity-loader [size]="28" />
            } @else {
              Reintentar
            }
          </button>
        } @else {
          @if (support.loadError()) {
            <div class="v2-banner" role="alert">
              <ion-icon name="alert-circle-outline" aria-hidden="true" />
              <span>{{ support.loadError() }}</span>
            </div>
          }
          @for (ticket of rows(); track ticket.id) {
            <button type="button" class="v2-card sp-ticket" (click)="open(ticket)">
              <span class="sp-ticket__top">
                <span [class]="'v2-badge sp-badge ' + tone(ticket)">{{ status(ticket) }}</span>
                <span class="sp-ticket__when">{{ when(ticket) }}</span>
              </span>
              <span class="sp-ticket__subject">{{ ticket.subject }}</span>
              <span class="sp-ticket__preview">{{ preview(ticket) }}</span>
              <span class="sp-ticket__meta" [class.is-new]="unread(ticket) > 0">
                {{ reference(ticket) }} · {{ category(ticket) }}
                @if (unread(ticket) > 0) {
                  · {{ replies(unread(ticket)) }}
                }
              </span>
            </button>
          } @empty {
            <div class="v2-card">
              @if (search().trim()) {
                <div class="v2-empty">
                  <ion-icon name="search-outline" aria-hidden="true" />
                  <h3>Sin resultados</h3>
                  <p>Prueba con otro asunto o borra la búsqueda.</p>
                </div>
              } @else if (filter() === 'active') {
                <div class="v2-empty">
                  <ion-icon name="help-buoy-outline" aria-hidden="true" />
                  <h3>No tienes solicitudes activas</h3>
                  <p>Cuéntanos qué necesitas y el equipo de soporte te responderá aquí.</p>
                  <button type="button" class="v2-btn v2-btn--sm sp-empty-action" (click)="openForm()">
                    Nueva solicitud
                  </button>
                </div>
              } @else {
                <div class="v2-empty">
                  <ion-icon name="checkmark-circle-outline" aria-hidden="true" />
                  <h3>Sin solicitudes cerradas</h3>
                  <p>Las solicitudes resueltas o cerradas aparecerán aquí.</p>
                </div>
              }
            </div>
          }
        }
      }
    </main>

    @if (formOpen()) {
      <div slot="fixed" class="sp-backdrop" (click)="closeForm()"></div>
      <form
        slot="fixed"
        class="v2-sheet sp-sheet"
        role="dialog"
        aria-modal="true"
        aria-labelledby="sp-form-title"
        (ngSubmit)="submit()"
      >
        <h2 id="sp-form-title" class="v2-section-title sp-sheet__title">Nueva solicitud</h2>
        <p class="sp-sheet__lead">
          Cuéntanos qué necesitas. El equipo de soporte te responde en esta misma conversación.
        </p>

        <div class="sp-group">
          <div class="sp-label">
            <label for="sp-subject">Asunto</label>
            <span class="sp-count">{{ subject().length }}/{{ subjectMax }}</span>
          </div>
          <div class="v2-field sp-input">
            <input
              id="sp-subject"
              name="subject"
              type="text"
              autocomplete="off"
              enterkeyhint="next"
              placeholder="¿En qué te ayudamos?"
              [attr.maxlength]="subjectMax"
              [attr.aria-invalid]="subjectMissing()"
              [ngModel]="subject()"
              (ngModelChange)="subject.set($event)"
            />
          </div>
          @if (subjectMissing()) {
            <p class="sp-field-error" role="alert">Escribe un asunto.</p>
          }
        </div>

        <div class="sp-group">
          <div class="sp-label"><span id="sp-category">Categoría</span></div>
          <div class="v2-chips" role="radiogroup" aria-labelledby="sp-category">
            @for (c of categories; track c.value) {
              <button
                type="button"
                role="radio"
                class="v2-chip sp-chip--soft"
                [class.is-active]="formCategory() === c.value"
                [attr.aria-checked]="formCategory() === c.value"
                (click)="formCategory.set(c.value)"
              >
                {{ c.label }}
              </button>
            }
          </div>
        </div>

        <div class="sp-group">
          <div class="sp-label">
            <label for="sp-message">Mensaje (opcional)</label>
            <span class="sp-count">{{ message().length }}/{{ messageMax }}</span>
          </div>
          <textarea
            id="sp-message"
            name="message"
            class="sp-textarea"
            rows="4"
            placeholder="Añade los detalles que nos ayuden a entenderlo."
            [attr.maxlength]="messageMax"
            [ngModel]="message()"
            (ngModelChange)="message.set($event)"
          ></textarea>
        </div>

        @if (submitError()) {
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" />
            <span>{{ submitError() }}</span>
          </div>
        }

        <div class="v2-btn-row">
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" [disabled]="submitting()" (click)="closeForm()">
            Cancelar
          </button>
          <button type="submit" class="v2-btn v2-btn--sm" [disabled]="submitting()">
            @if (submitting()) {
              <app-infinity-loader [size]="28" [light]="true" label="Enviando" />
            } @else {
              Enviar
            }
          </button>
        </div>
      </form>
    }
  </ion-content>`,
  styles: [
    `
      .sp-new {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        height: 44px;
        padding: 0 18px;
        border: 0;
        border-radius: 22px;
        background: var(--v2-primary);
        color: #fff;
        font-family: inherit;
        font-size: 14px;
        font-weight: 600;
      }
      .sp-new ion-icon {
        font-size: 18px;
      }
      .sp-new:active {
        filter: brightness(0.94);
      }
      .sp-clear {
        flex: 0 0 auto;
        display: grid;
        place-items: center;
        width: 44px;
        height: 44px;
        margin-right: -14px;
        padding: 0;
        border: 0;
        background: none;
        color: var(--v2-muted);
        font-size: 20px;
      }
      .v2-search input::-webkit-search-cancel-button {
        display: none;
      }
      .sp-chip {
        position: relative;
        min-height: 44px;
        overflow: visible;
      }
      .v2-chips {
        padding-top: 2px;
      }
      .sp-dot {
        position: absolute;
        top: 1px;
        right: 1px;
        width: 10px;
        height: 10px;
        border-radius: 5px;
        background: var(--v2-red);
        border: 1.5px solid #fff;
      }
      .sp-sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
      .sp-skeleton-a {
        min-height: 150px;
      }
      .sp-skeleton-b {
        min-height: 130px;
      }
      .sp-loading {
        display: flex;
        justify-content: center;
      }
      .sp-ticket {
        display: flex;
        flex-direction: column;
        gap: 8px;
        width: 100%;
        border: 0;
        color: var(--v2-ink);
        font-family: inherit;
        text-align: left;
      }
      .sp-ticket:active {
        filter: brightness(0.97);
      }
      .sp-ticket__top {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
      }
      .sp-badge.neutral {
        background: var(--v2-bg);
        color: var(--v2-sub);
      }
      .sp-ticket__when {
        font-size: 12px;
        font-weight: 500;
        color: var(--v2-muted);
      }
      .sp-ticket__subject {
        font-size: 17px;
        line-height: 1.3;
        font-weight: 600;
        letter-spacing: -0.3px;
        overflow-wrap: anywhere;
      }
      .sp-ticket__preview {
        display: -webkit-box;
        -webkit-box-orient: vertical;
        -webkit-line-clamp: 2;
        overflow: hidden;
        font-size: 14px;
        line-height: 1.4;
        color: var(--v2-muted);
        overflow-wrap: anywhere;
      }
      .sp-ticket__meta {
        padding-top: 2px;
        font-size: 12px;
        font-weight: 600;
        color: var(--v2-muted);
      }
      .sp-ticket__meta.is-new {
        color: var(--v2-primary);
      }
      .sp-empty-action {
        margin-top: 8px;
      }

      /* ---------- Hoja "Nueva solicitud" ---------- */
      .sp-backdrop {
        position: absolute;
        inset: 0;
        background: rgba(17, 19, 24, 0.4);
        animation: sp-fade 0.2s ease-out;
      }
      .sp-sheet {
        position: absolute;
        left: 0;
        right: 0;
        bottom: 0;
        max-height: calc(100% - var(--ion-safe-area-top, 0px) - 24px);
        overflow-y: auto;
        overscroll-behavior: contain;
        padding-bottom: calc(var(--ion-safe-area-bottom, 0px) + 20px);
        font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
        color: var(--v2-ink);
        animation: sp-rise 0.24s ease-out;
      }
      .sp-sheet__title {
        padding: 0;
      }
      .sp-sheet__lead {
        margin: -8px 0 0;
        font-size: 15px;
        line-height: 1.45;
        color: var(--v2-sub);
      }
      .sp-group {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .sp-label {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 0 4px;
        font-size: 13px;
        font-weight: 600;
        color: var(--v2-sub);
      }
      .sp-count {
        font-size: 12px;
        font-weight: 400;
        font-variant-numeric: tabular-nums;
        color: var(--v2-muted);
      }
      .sp-input {
        background: var(--v2-bg);
      }
      .sp-chip--soft:not(.is-active) {
        background: var(--v2-bg);
      }
      .sp-chip--soft {
        min-height: 44px;
      }
      .sp-textarea {
        width: 100%;
        min-height: 112px;
        max-height: 240px;
        padding: 16px;
        border: 0;
        outline: 0;
        resize: none;
        border-radius: 20px;
        background: var(--v2-bg);
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        line-height: 1.4;
        field-sizing: content;
      }
      .sp-textarea::placeholder,
      .sp-input input::placeholder {
        color: var(--v2-muted);
      }
      .sp-field-error {
        margin: 0;
        padding: 0 4px;
        font-size: 13px;
        font-weight: 500;
        color: var(--v2-red);
      }
      @keyframes sp-fade {
        from {
          opacity: 0;
        }
      }
      @keyframes sp-rise {
        from {
          transform: translateY(24px);
          opacity: 0;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .sp-backdrop,
        .sp-sheet {
          animation: none;
        }
      }
    `,
  ],
})
export class SoportePage implements OnDestroy {
  readonly support = inject(SupportService);
  private router = inject(Router);
  private route = inject(ActivatedRoute);
  private platform = inject(Platform);

  readonly subjectMax = SUBJECT_MAX;
  readonly messageMax = MESSAGE_MAX;
  readonly categories = TICKET_CATEGORIES;

  readonly filter = signal<SupportInboxFilter>('active');
  readonly search = signal('');
  readonly available = computed(() => this.support.access() === 'available');
  readonly rows = computed(() => inboxRows(this.support.tickets(), this.filter(), this.search()));
  readonly subtitle = computed(() => {
    const base = 'Ayuda con tu cuenta del portal';
    if (!this.available() || !this.support.loaded()) return base;
    const n = this.support.active().length;
    return `${base} · ${n} ${n === 1 ? 'activa' : 'activas'}`;
  });

  // Formulario "Nueva solicitud"
  readonly formOpen = signal(false);
  readonly submitting = signal(false);
  readonly submitError = signal<string | null>(null);
  readonly touched = signal(false);
  readonly subject = signal('');
  readonly formCategory = signal<SupportTicketCategory>('Other');
  readonly message = signal('');
  readonly subjectMissing = computed(() => this.touched() && !this.subject().trim());

  /** Ticket pedido por `?ticket=` (enlace de un aviso): se abre al entrar. */
  private linkedTicket: string | null = this.route.snapshot.queryParamMap.get('ticket');
  private backButton?: Subscription;

  constructor() {
    addIcons({
      addOutline,
      alertCircleOutline,
      arrowBack,
      checkmarkCircleOutline,
      closeCircle,
      helpBuoyOutline,
      searchOutline,
    });
  }

  ionViewWillEnter(): void {
    void this.enter();
  }

  ionViewWillLeave(): void {
    this.releaseBackButton();
  }

  ngOnDestroy(): void {
    this.releaseBackButton();
  }

  private async enter(): Promise<void> {
    const linked = this.linkedTicket;
    this.linkedTicket = null;
    await this.support.refreshAccess();
    if (!this.available()) return;
    // Al volver de una conversación la lista se refresca sin indicador.
    const loading = this.support.load(this.support.loaded());
    if (linked) this.goToTicket(linked);
    await loading;
  }

  async pull(event: Event): Promise<void> {
    try {
      await this.support.load(true);
    } finally {
      void (event.target as HTMLIonRefresherElement).complete();
    }
  }

  retry(): void {
    void this.support.load(false);
  }

  open(ticket: SupportTicket): void {
    this.filter.set(isTicketFinished(ticket) ? 'closed' : 'active');
    this.goToTicket(ticket.id);
  }

  private goToTicket(id: string): void {
    void this.router.navigate(['/portal/support/ticket', id]);
  }

  // ---------- Nueva solicitud ----------

  openForm(): void {
    this.subject.set('');
    this.message.set('');
    this.formCategory.set('Other');
    this.touched.set(false);
    this.submitError.set(null);
    this.formOpen.set(true);
    // El botón físico "atrás" de Android cierra la hoja en vez de salir de Soporte.
    this.backButton ??= this.platform.backButton.subscribeWithPriority(100, () => this.closeForm());
  }

  closeForm(): void {
    if (this.submitting()) return;
    this.formOpen.set(false);
    this.releaseBackButton();
  }

  async submit(): Promise<void> {
    this.touched.set(true);
    if (!this.subject().trim() || this.submitting()) return;
    this.submitting.set(true);
    this.submitError.set(null);
    try {
      const id = await this.support.create(this.subject(), this.formCategory(), this.message());
      this.submitting.set(false);
      this.closeForm();
      // La conversación del ticket nuevo se abre enseguida.
      this.filter.set('active');
      this.goToTicket(id);
    } catch (error) {
      this.submitError.set(createErrorMessage(error));
    } finally {
      this.submitting.set(false);
    }
  }

  private releaseBackButton(): void {
    this.backButton?.unsubscribe();
    this.backButton = undefined;
  }

  // ---------- Presentación de una fila ----------

  status(ticket: SupportTicket): string {
    return statusLabel(ticket);
  }
  tone(ticket: SupportTicket): string {
    return statusTone(ticket);
  }
  when(ticket: SupportTicket): string {
    return timeOrDay(ticketActivityAt(ticket));
  }
  preview(ticket: SupportTicket): string {
    return ticketPreview(ticket);
  }
  reference(ticket: SupportTicket): string {
    return ticketReference(ticket);
  }
  category(ticket: SupportTicket): string {
    return categoryLabel(ticket.category);
  }
  unread(ticket: SupportTicket): number {
    return unreadOf(ticket);
  }
  replies(count: number): string {
    return newRepliesLabel(count);
  }
}
