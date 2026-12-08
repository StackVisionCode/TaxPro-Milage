import { Component, computed, inject } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { IonBackButton, IonContent, IonIcon, IonRefresher, IonRefresherContent } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { alertCircleOutline, arrowBack, lockClosedOutline, refreshOutline, searchOutline } from 'ionicons/icons';

import { DocumentRequestCardComponent } from './document-request-card.component';
import { FilePickerSheetComponent } from './file-picker-sheet.component';
import { dueInfo, effectiveStatus, mediumDate, uploadHint } from './requests.logic';
import { RequestsService } from './requests.service';
import { REQUESTS_STYLES } from './requests.styles';
import { DocumentUploadFlow, RequestsUi } from './requests-ui.service';

/**
 * Detalle de una solicitud de documento (`/portal/requests/:id`): la misma tarjeta de la bandeja, sola,
 * con sus archivos, el motivo si no se aceptó y la subida. Sirve también de destino para enlaces directos.
 */
@Component({
  selector: 'app-portal-request-detail',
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
          <ion-back-button class="portal-back" defaultHref="/portal/requests" text="" icon="arrow-back" aria-label="Volver" />
        </div>
        <header class="v2-header">
          <div class="v2-header__text">
            <h1 class="v2-title">Solicitud</h1>
            @if (dates(); as text) {
            <p class="v2-subtitle">{{ text }}</p>
            }
          </div>
        </header>
        @if (request(); as current) {
        <app-document-request-card
          [request]="current"
          [status]="status()"
          [due]="due()"
          [upload]="service.uploads()[current.id] ?? null"
          [canUpload]="service.canUpload()"
          (uploadRequested)="uploads.start(current)"
          (write)="ui.writeToOffice()"
          (fileOpened)="ui.openDocument($event)"
        />
        } @else { @switch (service.state()) { @case ('loading') {
        <div class="v2-skeleton rq-skeleton" role="status" aria-label="Cargando la solicitud"></div>
        } @case ('denied') {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="lock-closed-outline" aria-hidden="true" />
            <h3>Esta sección no está disponible</h3>
            <p>Comunícate con tu oficina de impuestos si crees que deberías tener acceso.</p>
          </div>
        </div>
        } @case ('error') {
        <div class="rq-retry">
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>No pudimos cargar esta solicitud.</span>
          </div>
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="reload()">
            <ion-icon name="refresh-outline" aria-hidden="true" />Reintentar
          </button>
        </div>
        } @default {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="search-outline" aria-hidden="true" />
            <h3>No encontramos esta solicitud</h3>
            <p>Puede que tu oficina la haya quitado. Vuelve a Solicitudes para ver las vigentes.</p>
          </div>
        </div>
        } } }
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
  styles: [REQUESTS_STYLES, `.rq-skeleton { min-height: 180px; }`],
})
export class RequestDetailPage {
  readonly service = inject(RequestsService);
  readonly ui = inject(RequestsUi);
  private readonly id = inject(ActivatedRoute).snapshot.paramMap.get('id') ?? '';

  readonly uploads = new DocumentUploadFlow(this.service, this.ui);
  readonly request = computed(() => this.service.requests().find((item) => item.id === this.id) ?? null);
  readonly status = computed(() => {
    const request = this.request();
    return request ? effectiveStatus(request, this.service.recentlySent()) : 'Pending';
  });
  readonly due = computed(() => {
    const request = this.request();
    return request ? dueInfo(request.dueOn ?? request.dueAtUtc, this.service.timeZone) : null;
  });
  /** "Pedida el 3 nov 2026 · vence el 28 nov 2026". */
  readonly dates = computed(() => {
    const request = this.request();
    if (!request) return null;
    const created = mediumDate(request.createdAtUtc);
    const due = mediumDate(request.dueOn ?? request.dueAtUtc);
    const parts = [created ? `Pedida el ${created}` : null, due ? `vence el ${due}` : null].filter((part) => !!part);
    return parts.length ? parts.join(' · ') : null;
  });
  readonly hint = computed(() => uploadHint(this.service.uploadPolicy()));
  readonly targetUpload = computed(() => {
    const target = this.uploads.target();
    return target ? this.service.uploads()[target.id] ?? null : null;
  });

  constructor() {
    addIcons({ alertCircleOutline, arrowBack, lockClosedOutline, refreshOutline, searchOutline });
  }

  ionViewWillEnter(): void {
    void this.service.load(this.service.state() === 'ready');
  }

  async refresh(event: Event): Promise<void> {
    await this.service.load(this.service.state() === 'ready');
    void (event.target as HTMLIonRefresherElement | null)?.complete();
  }

  reload(): void {
    void this.service.load(false);
  }
}
