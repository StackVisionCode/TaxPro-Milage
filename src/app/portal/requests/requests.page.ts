import { Component, OnDestroy, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { IonBackButton, IonContent, IonIcon, IonRefresher, IonRefresherContent } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  banOutline,
  checkmarkCircleOutline,
  clipboardOutline,
  filterOutline,
  hourglassOutline,
  lockClosedOutline,
  refreshOutline,
  warningOutline,
} from 'ionicons/icons';

import { BADGE_CLASS, DocumentRequestCardComponent, dueLine } from './document-request-card.component';
import { FilePickerSheetComponent } from './file-picker-sheet.component';
import { DocumentRequest, DueInfo, FormSummary, RequestFilter, RequestItem } from './requests.model';
import { PAGE_SIZE, dueInfo, effectiveStatus, uploadHint, visibleItems } from './requests.logic';
import { RequestsService } from './requests.service';
import { REQUESTS_STYLES } from './requests.styles';
import { DocumentUploadFlow, RequestsUi } from './requests-ui.service';

interface FormCardView {
  badge: { label: string; tone: string } | null;
  action: string | null;
  icon: string;
  tone: string;
}

/**
 * Solicitudes: lo que la oficina pidió — documentos por subir y formularios por llenar
 * (`PantallaSolicitudes` de la app de iPhone).
 */
@Component({
  selector: 'app-portal-requests',
  standalone: true,
  imports: [
    IonContent,
    IonBackButton,
    IonIcon,
    IonRefresher,
    IonRefresherContent,
    DocumentRequestCardComponent,
    FilePickerSheetComponent,
  ],
  template: `<ion-content class="v2-content" [fullscreen]="true">
      <ion-refresher slot="fixed" (ionRefresh)="refresh($event)">
        <ion-refresher-content />
      </ion-refresher>
      <main class="v2-page">
        <div class="portal-top">
          <ion-back-button class="portal-back" defaultHref="/tabs/more" text="" icon="arrow-back" aria-label="Volver" />
        </div>
        <header class="v2-header">
          <div class="v2-header__text rq-grow">
            <h1 class="v2-title">Solicitudes</h1>
            <p class="v2-subtitle">{{ subtitle() }}</p>
          </div>
        </header>
        @if (service.state() === 'ready' && service.progress().total > 0) {
        <div
          class="rq-progress rq-progress--glass rq-overall"
          role="progressbar"
          aria-label="Avance"
          aria-valuemin="0"
          [attr.aria-valuemax]="service.progress().total"
          [attr.aria-valuenow]="service.progress().done"
          [attr.aria-valuetext]="service.progress().done + ' de ' + service.progress().total + ' solicitudes completas'"
        >
          <span [style.width.%]="(service.progress().done / service.progress().total) * 100"></span>
        </div>
        }
        @if (service.state() !== 'denied') {
        <div class="v2-chips" role="tablist" aria-label="Filtro de solicitudes">
          @for (option of filters; track option) {
          <button
            type="button"
            class="v2-chip"
            role="tab"
            [class.is-active]="filter() === option"
            [attr.aria-selected]="filter() === option"
            (click)="setFilter(option)"
          >
            {{ filterLabel(option) }}
          </button>
          }
        </div>
        }

        @switch (service.state()) { @case ('loading') {
        <div class="rq-stack" role="status" aria-label="Cargando tus solicitudes">
          @for (item of [1, 2, 3]; track item) {
          <div class="v2-skeleton rq-skeleton"></div>
          }
        </div>
        } @case ('denied') {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="lock-closed-outline" aria-hidden="true" />
            <h3>Esta sección no está disponible</h3>
            <p>{{ deniedMessage() }}</p>
          </div>
        </div>
        } @case ('error') {
        <div class="rq-retry">
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>No pudimos cargar tus solicitudes.</span>
          </div>
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="reload()">
            <ion-icon name="refresh-outline" aria-hidden="true" />Reintentar
          </button>
        </div>
        } @default {
        <div class="rq-stack">
          @if (service.documentsFailed() || service.formsFailed()) {
          <div class="v2-banner info" role="status">
            <ion-icon name="warning-outline" aria-hidden="true" />
            <span>Algunas solicitudes no se pudieron cargar. Abajo se muestran las disponibles.</span>
          </div>
          }
          @if (!service.requests().length && !service.forms().length) {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="checkmark-circle-outline" aria-hidden="true" />
              <h3>Estás al día</h3>
              <p>Por ahora no hay solicitudes de tu oficina de impuestos.</p>
            </div>
          </div>
          } @else if (!items().length) {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="filter-outline" aria-hidden="true" />
              <h3>No hay solicitudes en esta vista</h3>
              <p>Prueba con otro filtro.</p>
            </div>
          </div>
          } @else {
            @for (item of shownItems(); track item.id) {
              @if (item.kind === 'document') {
              <app-document-request-card
                [request]="item.request"
                [status]="statusOf(item.request)"
                [due]="dueOf(item.request)"
                [upload]="service.uploads()[item.request.id] ?? null"
                [canUpload]="service.canUpload()"
                [link]="true"
                (opened)="openRequest(item.request)"
                (uploadRequested)="uploads.start(item.request)"
                (write)="ui.writeToOffice()"
                (fileOpened)="ui.openDocument($event)"
              />
              } @else {
              <article class="v2-card rq-stack">
                <div class="rq-head">
                  <span [class]="'v2-tile ' + formView(item.form).tone" aria-hidden="true"
                    ><ion-icon [name]="formView(item.form).icon"
                  /></span>
                  <div class="rq-head__body">
                    <h3 class="rq-head__title">{{ item.form.title }}</h3>
                    <span class="rq-head__meta"
                      >Formulario @if (formDue(item.form); as due) { · <span [class]="due.tone">{{ due.label }}</span> }</span
                    >
                  </div>
                  @if (formView(item.form).badge; as badge) {
                  <span [class]="'v2-badge ' + badge.tone">{{ badge.label }}</span>
                  }
                </div>
                @if (item.form.status !== 'Cancelled') {
                <div
                  class="rq-progress-row"
                  role="progressbar"
                  aria-label="Avance"
                  aria-valuemin="0"
                  aria-valuemax="100"
                  [attr.aria-valuenow]="percent(item.form)"
                  [attr.aria-valuetext]="percent(item.form) + ' por ciento'"
                >
                  <div class="rq-progress"><span [style.width.%]="percent(item.form)"></span></div>
                  <strong>{{ percent(item.form) }}%</strong>
                </div>
                } @else {
                <p class="rq-text rq-text--muted">Tu oficina ya no necesita este formulario.</p>
                }
                @if (formView(item.form).action; as action) {
                <button
                  type="button"
                  class="v2-btn v2-btn--soft v2-btn--sm"
                  [attr.aria-label]="action + ': ' + item.form.title"
                  (click)="openForm(item.form)"
                >
                  {{ action }}
                </button>
                }
              </article>
              }
            }
            <!-- Ningún endpoint pagina: se muestran de a 10, como en el portal web -->
            @if (items().length > pageSize) {
            <div class="rq-footer-row">
              <span class="rq-caption">Mostrando {{ shownItems().length }} de {{ items().length }}</span>
              @if (shown() < items().length) {
              <button type="button" class="rq-link" (click)="showMore()">Cargar más</button>
              }
            </div>
            }
          }
        </div>
        } }
      </main>
    </ion-content>
    <app-file-picker-sheet
      [open]="!!uploads.target()"
      [title]="'Subir ' + (uploads.target()?.title ?? '')"
      [hint]="hint()"
      [upload]="targetUpload()"
      [error]="uploads.error()"
      note="Tu oficina recibe un aviso cuando termina la subida."
      (picked)="uploads.send($event)"
      (closed)="uploads.close()"
    />`,
  styles: [
    REQUESTS_STYLES,
    `
      .rq-overall { flex: 0 0 auto; margin: -6px 4px 0; }
      .rq-skeleton { min-height: 150px; }
      .v2-chips { margin: 0 calc(var(--v2-gutter) * -1); padding: 0 var(--v2-gutter); }
    `,
  ],
})
export class SolicitudesPage implements OnDestroy {
  readonly service = inject(RequestsService);
  readonly ui = inject(RequestsUi);
  private router = inject(Router);

  readonly uploads = new DocumentUploadFlow(this.service, this.ui);
  readonly filters: RequestFilter[] = ['todo', 'submitted', 'all'];
  readonly pageSize = PAGE_SIZE;
  readonly filter = signal<RequestFilter>('todo');
  readonly shown = signal(PAGE_SIZE);

  private itemsFor(filter: RequestFilter): RequestItem[] {
    return visibleItems(this.service.requests(), this.service.forms(), filter, this.service.recentlySent(), this.service.timeZone);
  }
  readonly items = computed(() => this.itemsFor(this.filter()));
  readonly shownItems = computed(() => this.items().slice(0, this.shown()));
  private readonly todoCount = computed(() => this.itemsFor('todo').length);

  readonly subtitle = computed(() => {
    const progress = this.service.progress();
    if (this.service.state() !== 'ready' || progress.total === 0) return 'Lo que tu oficina te pidió';
    return `Lo que tu oficina te pidió · ${progress.done} de ${progress.total} completas`;
  });
  readonly deniedMessage = computed(() =>
    this.service.unavailableReason() === 'plan'
      ? 'Tu oficina no tiene habilitada esta sección. Comunícate con tu oficina de impuestos.'
      : 'Tu cuenta todavía no tiene habilitada esta sección. Comunícate con tu oficina de impuestos.',
  );
  readonly hint = computed(() => uploadHint(this.service.uploadPolicy()));
  readonly targetUpload = computed(() => {
    const target = this.uploads.target();
    return target ? this.service.uploads()[target.id] ?? null : null;
  });

  private readonly onVisible = () => {
    // Al volver a la app: la oficina pudo crear o revisar una solicitud mientras tanto
    if (document.visibilityState === 'visible' && this.service.state() !== 'loading') void this.service.load(true);
  };

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      banOutline,
      checkmarkCircleOutline,
      clipboardOutline,
      filterOutline,
      hourglassOutline,
      lockClosedOutline,
      refreshOutline,
      warningOutline,
    });
    document.addEventListener('visibilitychange', this.onVisible);
  }

  ionViewWillEnter(): void {
    void this.service.load(this.service.state() === 'ready');
  }

  ngOnDestroy(): void {
    document.removeEventListener('visibilitychange', this.onVisible);
  }

  async refresh(event: Event): Promise<void> {
    await this.service.load(this.service.state() === 'ready');
    void (event.target as HTMLIonRefresherElement | null)?.complete();
  }

  reload(): void {
    void this.service.load(false);
  }

  setFilter(filter: RequestFilter): void {
    this.filter.set(filter);
    this.shown.set(PAGE_SIZE);
  }

  showMore(): void {
    this.shown.set(this.shown() + PAGE_SIZE);
  }

  filterLabel(filter: RequestFilter): string {
    if (filter === 'submitted') return 'Enviadas';
    if (filter === 'all') return 'Todas';
    const count = this.todoCount();
    return this.service.state() === 'ready' && count > 0 ? `Por hacer · ${count}` : 'Por hacer';
  }

  statusOf(request: DocumentRequest): string {
    return effectiveStatus(request, this.service.recentlySent());
  }

  dueOf(request: DocumentRequest): DueInfo | null {
    return dueInfo(request.dueOn ?? request.dueAtUtc, this.service.timeZone);
  }

  formDue(form: FormSummary): { label: string; tone: string } | null {
    if (form.status !== 'Pending' && form.status !== 'Returned') return null;
    return dueLine(dueInfo(form.dueOn ?? form.dueAtUtc, this.service.timeZone), !!form.isOverdue);
  }

  percent(form: FormSummary): number {
    return Math.max(0, Math.min(100, Math.round(form.progressPercent ?? 0)));
  }

  /** Etiqueta, tono y acción de cada estado (`formStatus` del portal web). */
  formView(form: FormSummary): FormCardView {
    switch (form.status) {
      case 'Returned':
        return { badge: { label: 'Cambios solicitados', tone: BADGE_CLASS.warning }, action: 'Revisar cambios', icon: 'clipboard-outline', tone: 'butter' };
      case 'Submitted':
        return { badge: { label: 'Enviado', tone: BADGE_CLASS.info }, action: 'Ver', icon: 'hourglass-outline', tone: '' };
      case 'Completed':
        return { badge: { label: 'Completado', tone: BADGE_CLASS.success }, action: 'Ver', icon: 'checkmark-circle-outline', tone: 'mint' };
      case 'Cancelled':
        return { badge: { label: 'Cancelado', tone: BADGE_CLASS.neutral }, action: null, icon: 'ban-outline', tone: 'neutral' };
      default:
        return this.percent(form) > 0
          ? { badge: null, action: 'Continuar formulario', icon: 'clipboard-outline', tone: '' }
          : { badge: { label: 'Por hacer', tone: BADGE_CLASS.warning }, action: 'Empezar', icon: 'clipboard-outline', tone: '' };
    }
  }

  openForm(form: FormSummary): void {
    void this.router.navigate(['/portal/requests/forms', form.id]);
  }

  openRequest(request: DocumentRequest): void {
    void this.router.navigate(['/portal/requests', request.id]);
  }
}
