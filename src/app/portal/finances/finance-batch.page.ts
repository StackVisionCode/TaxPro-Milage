import { Component, OnDestroy, computed, inject, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { IonBackButton, IonContent, IonIcon, IonRefresher, IonRefresherContent } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  checkmarkCircleOutline,
  documentTextOutline,
  informationCircleOutline,
  refreshOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  FINANCE_MESSAGES,
  FINANCE_RULES,
  ImportBatch,
  batchHasPending,
  documentFailureMessage,
  financeErrorMessage,
  formatFull,
  statusLabel,
  statusTone,
  toneClass,
} from './finances.model';
import { FinancesService } from './finances.service';

interface DocumentRow {
  id: string;
  title: string;
  label: string;
  tone: string;
  reason: string | null;
}

/**
 * Detalle de un envío de estados de cuenta (lo mismo que `PantallaDetalleEnvioFinanzas` en la app de
 * iPhone): el estado de cada uno y, si falló, el motivo. Se actualiza sola cada 10 s mientras haya
 * alguno en curso.
 */
@Component({
  selector: 'app-portal-finance-batch',
  standalone: true,
  imports: [IonContent, IonBackButton, IonIcon, IonRefresher, IonRefresherContent, InfinityLoaderComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
    <ion-refresher slot="fixed" (ionRefresh)="pulled($event)">
      <ion-refresher-content />
    </ion-refresher>
    <main class="v2-page">
      <div class="portal-top">
        <ion-back-button
          class="portal-back"
          defaultHref="/portal/finances"
          text=""
          icon="arrow-back"
          aria-label="Todos los envíos"
        />
        <div class="portal-top__actions">
          <button
            type="button"
            class="v2-glass-btn"
            aria-label="Actualizar"
            [disabled]="loading() || refreshing()"
            (click)="refresh()"
          >
            @if (refreshing()) {
              <app-infinity-loader [size]="28" label="Actualizando" />
            } @else {
              <ion-icon name="refresh-outline" aria-hidden="true" />
            }
          </button>
        </div>
      </div>
      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">Envío</h1>
          <p class="v2-subtitle">{{ subtitle() }}</p>
        </div>
      </header>

      @if (justSent) {
        <div class="v2-banner info" role="status">
          <ion-icon name="checkmark-circle-outline" aria-hidden="true" /><span>{{ messages.sent }}</span>
        </div>
      }

      @if (batch(); as current) {
        @if (error(); as message) {
          <div class="v2-banner" role="alert">
            <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
          </div>
        }
        <section class="v2-section">
          <h2 class="v2-section-title">Estados de cuenta · {{ current.documents.length }}</h2>
          @if (rows().length) {
            <ul class="v2-list-card fin-docs">
              @for (row of rows(); track row.id) {
                <li class="v2-row fin-doc">
                  <span class="v2-tile" [class]="'v2-tile ' + row.tone" aria-hidden="true"
                    ><ion-icon name="document-text-outline"
                  /></span>
                  <strong class="v2-row__title fin-doc__title">{{ row.title }}</strong>
                  <span class="v2-badge" [class]="'v2-badge ' + row.tone">{{ row.label }}</span>
                  @if (row.reason) {
                    <span class="fin-doc__reason">
                      <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ row.reason }}</span>
                    </span>
                  }
                </li>
              }
            </ul>
          }
        </section>
        <div class="v2-banner info">
          <ion-icon name="information-circle-outline" aria-hidden="true" />
          <span>{{ pending() ? messages.processing : messages.review }}</span>
        </div>
      } @else if (loading()) {
        <div class="fin-skeletons" role="status" aria-label="Cargando envío">
          <div class="v2-skeleton"></div>
          <div class="v2-skeleton"></div>
          <div class="v2-skeleton"></div>
        </div>
      } @else {
        <div class="v2-card">
          <div class="v2-empty">
            <ion-icon name="alert-circle-outline" aria-hidden="true" />
            <h3>{{ messages.detailLoad }}</h3>
            @if (error(); as message) {
              <p>{{ message }}</p>
            }
            <button type="button" class="v2-btn v2-btn--sm fin-retry" (click)="retry()">Reintentar</button>
          </div>
        </div>
      }
    </main>
  </ion-content>`,
  styles: [
    `
      .v2-glass-btn:disabled {
        opacity: 0.6;
      }
      .fin-docs {
        margin: 0;
        list-style: none;
      }
      .fin-doc {
        flex-wrap: wrap;
        min-height: 68px;
      }
      .fin-doc__title {
        flex: 1 1 0;
        min-width: 0;
      }
      .fin-doc .v2-badge {
        flex: 0 0 auto;
      }
      .fin-doc .v2-badge.neutral {
        background: var(--v2-bg);
        color: var(--v2-muted);
      }
      .fin-doc__reason {
        display: flex;
        align-items: flex-start;
        gap: 6px;
        width: 100%;
        padding-left: 56px;
        font-size: 13px;
        line-height: 1.4;
        color: var(--v2-red);
      }
      .fin-doc__reason ion-icon {
        flex: 0 0 auto;
        margin-top: 1px;
        font-size: 16px;
      }
      .fin-skeletons {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .fin-retry {
        width: auto;
        margin-top: 8px;
        padding: 0 28px;
      }
    `,
  ],
})
export class FinanceBatchPage implements OnDestroy {
  private readonly finances = inject(FinancesService);
  private readonly batchId = inject(ActivatedRoute).snapshot.paramMap.get('batchId') ?? '';
  private timer: ReturnType<typeof setTimeout> | null = null;
  private active = false;
  /** Descarta la respuesta de una carga que ya fue reemplazada por otra. */
  private request = 0;

  readonly messages = FINANCE_MESSAGES;
  /** Se llega aquí justo después de enviar: muestra el aviso "Tus estados de cuenta se enviaron". */
  readonly justSent = (window.history.state as { sent?: unknown } | null)?.sent === true;

  readonly batch = signal<ImportBatch | null>(null);
  readonly loading = signal(true);
  readonly refreshing = signal(false);
  readonly error = signal<string | null>(null);

  readonly pending = computed(() => batchHasPending(this.batch()));
  readonly subtitle = computed(() => {
    const current = this.batch();
    return current ? `Enviado el ${formatFull(current.createdAtUtc)}` : 'Estados de cuenta enviados a tu oficina';
  });
  readonly rows = computed<DocumentRow[]>(() =>
    (this.batch()?.documents ?? []).map((doc, index) => ({
      id: doc.id,
      title: `Estado de cuenta ${index + 1}`,
      label: statusLabel(doc.status),
      tone: toneClass(statusTone(doc.status)),
      reason: documentFailureMessage(doc.failureReason),
    })),
  );

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      checkmarkCircleOutline,
      documentTextOutline,
      informationCircleOutline,
      refreshOutline,
    });
  }

  ionViewWillEnter(): void {
    this.active = true;
    void this.load(this.batch() !== null);
  }

  ionViewWillLeave(): void {
    this.active = false;
    this.stopPolling();
  }

  ngOnDestroy(): void {
    this.active = false;
    this.stopPolling();
  }

  refresh(): void {
    void this.load(true);
  }

  retry(): void {
    void this.load(false);
  }

  async pulled(event: Event): Promise<void> {
    await this.load(true);
    void (event.target as HTMLIonRefresherElement).complete();
  }

  private async load(silent: boolean): Promise<void> {
    this.stopPolling();
    const request = ++this.request;
    if (silent) this.refreshing.set(true);
    else this.loading.set(true);
    try {
      const batch = await this.finances.batch(this.batchId);
      if (request !== this.request) return;
      this.batch.set(batch);
      this.error.set(null);
    } catch (error) {
      if (request !== this.request) return;
      this.error.set(financeErrorMessage(error));
    } finally {
      if (request === this.request) {
        this.loading.set(false);
        this.refreshing.set(false);
        if (this.active && this.pending()) {
          this.timer = setTimeout(() => void this.load(true), FINANCE_RULES.detailPollMs);
        }
      }
    }
  }

  private stopPolling(): void {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
  }
}
