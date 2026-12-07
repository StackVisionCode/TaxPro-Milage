import { Component, ElementRef, OnDestroy, computed, inject, viewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Camera, CameraResultType, CameraSource } from '@capacitor/camera';
import { Capacitor } from '@capacitor/core';
import {
  ActionSheetController,
  IonBackButton,
  IonContent,
  IonIcon,
  IonRefresher,
  IonRefresherContent,
} from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  businessOutline,
  cameraOutline,
  checkmarkCircleOutline,
  chevronBackOutline,
  chevronForwardOutline,
  closeCircleOutline,
  documentTextOutline,
  ellipseOutline,
  fileTrayOutline,
  folderOutline,
  gridOutline,
  imageOutline,
  imagesOutline,
  lockClosedOutline,
  syncOutline,
  warningOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  FINANCE_MESSAGES,
  FINANCE_RULES,
  ImportBatchSummary,
  SelectedStatement,
  batchOverallStatus,
  fileKind,
  formatBytes,
  formatDay,
  statementsLabel,
  toneClass,
  toneIcon,
  toneNoteClass,
} from './finances.model';
import { FinancesService } from './finances.service';

interface BatchRow {
  id: string;
  title: string;
  meta: string;
  label: string;
  icon: string;
  tile: string;
  note: string;
}

interface SelectedRow {
  key: number;
  name: string;
  size: string;
  icon: string;
  tile: string;
  state: SelectedStatement['state'];
}

/**
 * Finanzas (lo mismo que `PantallaFinanzas` en la app de iPhone): elegir estados de cuenta y enviarlos a la
 * oficina, y la lista paginada de envíos con su estado. Mientras haya alguno en curso se refresca sola.
 */
@Component({
  selector: 'app-portal-finances',
  standalone: true,
  imports: [IonContent, IonBackButton, IonIcon, IonRefresher, IonRefresherContent, InfinityLoaderComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
    <ion-refresher slot="fixed" (ionRefresh)="refresh($event)">
      <ion-refresher-content />
    </ion-refresher>
    <main class="v2-page">
      <div class="portal-top">
        <ion-back-button class="portal-back" defaultHref="/tabs/more" text="" icon="arrow-back" aria-label="Volver" />
      </div>
      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">Finanzas</h1>
          <p class="v2-subtitle">Comparte tus estados de cuenta con tu oficina</p>
        </div>
      </header>

      @switch (finances.availability()) {
        @case ('plan') {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="lock-closed-outline" aria-hidden="true" />
              <h3>Finanzas no está disponible</h3>
              <p>{{ messages.noPlan }}</p>
            </div>
          </div>
        }
        @case ('permission') {
          <div class="v2-card">
            <div class="v2-empty">
              <ion-icon name="lock-closed-outline" aria-hidden="true" />
              <h3>Aún no hay nada aquí</h3>
              <p>{{ messages.blocked }}</p>
            </div>
          </div>
        }
        @default {
          @if (finances.canSend()) {
            <section class="v2-card fin-send" aria-label="Enviar estados de cuenta">
              <button type="button" class="fin-drop" [disabled]="finances.sending()" (click)="choose()">
                <ion-icon name="business-outline" aria-hidden="true" />
                <strong>Elegir estados de cuenta</strong>
                <span>{{ messages.types }}</span>
              </button>
              <input
                #fileInput
                type="file"
                class="fin-input"
                multiple
                tabindex="-1"
                aria-hidden="true"
                [accept]="rules.accept"
                (change)="filesChosen($event)"
              />
              <input
                #photoInput
                type="file"
                class="fin-input"
                multiple
                tabindex="-1"
                aria-hidden="true"
                [accept]="rules.acceptImages"
                (change)="filesChosen($event)"
              />

              @if (finances.sendError(); as error) {
                <div class="v2-banner" role="alert">
                  <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ error }}</span>
                </div>
              }

              @if (selectedRows().length) {
                <ul class="fin-selected" aria-label="Archivos elegidos">
                  @for (row of selectedRows(); track row.key) {
                    <li class="v2-row">
                      <span class="v2-tile" [class]="'v2-tile ' + row.tile" aria-hidden="true"
                        ><ion-icon [name]="row.icon"
                      /></span>
                      <span class="v2-row__body">
                        <strong class="v2-row__title fin-selected__name">{{ row.name }}</strong>
                        @if (row.state === 'uploading') {
                          <span class="fin-progress" role="progressbar" aria-label="Subiendo"><span></span></span>
                        } @else {
                          <span class="v2-row__meta">{{
                            row.state === 'ready' ? row.size + ' · Listo para enviar' : row.size
                          }}</span>
                        }
                      </span>
                      @if (row.state === 'uploaded') {
                        <span class="v2-row__note">Subido</span>
                      }
                      @if (!finances.sending()) {
                        <button
                          type="button"
                          class="fin-remove"
                          [attr.aria-label]="'Quitar ' + row.name"
                          (click)="finances.remove(row.key)"
                        >
                          Quitar
                        </button>
                      }
                    </li>
                  }
                </ul>
              }

              <button
                type="button"
                class="v2-btn"
                [disabled]="!selectedRows().length || finances.sending()"
                (click)="send()"
              >
                @if (finances.sending()) {
                  <app-infinity-loader [size]="28" [light]="true" label="Enviando" />
                }
                {{ finances.sending() ? 'Enviando…' : 'Enviar a mi oficina' }}
              </button>
              <p class="fin-note">{{ messages.notice }}</p>
            </section>
          }

          <section class="v2-section">
            <h2 class="v2-section-title">Tus envíos</h2>
            @if (loading()) {
              <div class="fin-skeletons" role="status" aria-label="Cargando envíos">
                <div class="v2-skeleton"></div>
                <div class="v2-skeleton"></div>
                <div class="v2-skeleton"></div>
              </div>
            } @else if (finances.listError(); as error) {
              <div class="v2-banner" role="alert">
                <ion-icon name="alert-circle-outline" aria-hidden="true" />
                <span>{{ messages.listLoad }} {{ error }}</span>
              </div>
              <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="retry()">Reintentar</button>
            } @else if (!rows().length) {
              <div class="v2-card">
                <div class="v2-empty">
                  <ion-icon name="file-tray-outline" aria-hidden="true" />
                  <h3>Aún no has enviado estados de cuenta</h3>
                  <p>
                    {{ finances.canSend() ? 'Elige tus estados de cuenta arriba para empezar.' : messages.blocked }}
                  </p>
                </div>
              </div>
            } @else {
              <div class="v2-list-card" [class.fin-list--busy]="finances.loadingList()">
                @for (row of rows(); track row.id) {
                  <button type="button" class="v2-row fin-batch" (click)="open(row.id)">
                    <span class="v2-tile" [class]="'v2-tile ' + row.tile" aria-hidden="true"
                      ><ion-icon [name]="row.icon"
                    /></span>
                    <span class="v2-row__body">
                      <strong class="v2-row__title">{{ row.title }}</strong>
                      <span class="v2-row__meta">{{ row.meta }}</span>
                    </span>
                    <span class="v2-row__note" [class]="'v2-row__note ' + row.note">{{ row.label }}</span>
                    <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
                  </button>
                }
                @if (finances.totalPages() > 1) {
                  <nav class="v2-row fin-pages" aria-label="Páginas de envíos">
                    <button type="button" [disabled]="finances.page() <= 1" (click)="goToPage(finances.page() - 1)">
                      <ion-icon name="chevron-back-outline" aria-hidden="true" /> Anterior
                    </button>
                    <span>Página {{ finances.page() }} de {{ finances.totalPages() }}</span>
                    <button
                      type="button"
                      [disabled]="finances.page() >= finances.totalPages()"
                      (click)="goToPage(finances.page() + 1)"
                    >
                      Siguiente <ion-icon name="chevron-forward-outline" aria-hidden="true" />
                    </button>
                  </nav>
                }
              </div>
            }
          </section>
        }
      }
    </main>
  </ion-content>`,
  styles: [
    `
      .fin-send {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .fin-drop {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 8px;
        width: 100%;
        padding: 24px 14px;
        border: 0;
        border-radius: 16px;
        background: var(--v2-sky);
        color: var(--v2-sub);
        font-family: inherit;
        font-size: 13px;
        line-height: 1.4;
        text-align: center;
        cursor: pointer;
      }
      .fin-drop ion-icon {
        font-size: 26px;
        color: #1d4fb8;
      }
      .fin-drop strong {
        font-size: 16px;
        font-weight: 600;
        color: var(--v2-sky-ink);
      }
      .fin-drop:active {
        filter: brightness(0.97);
      }
      .fin-drop:disabled {
        opacity: 0.6;
      }
      .fin-input {
        position: absolute;
        width: 1px;
        height: 1px;
        opacity: 0;
        overflow: hidden;
        pointer-events: none;
      }
      .fin-selected {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .fin-selected .v2-row {
        padding: 10px 0;
      }
      .fin-selected__name {
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .fin-progress {
        display: block;
        height: 4px;
        margin-top: 6px;
        border-radius: 2px;
        background: var(--v2-primary-soft);
        overflow: hidden;
      }
      .fin-progress span {
        display: block;
        width: 40%;
        height: 100%;
        border-radius: 2px;
        background: var(--v2-primary);
        animation: fin-progress 1.1s ease-in-out infinite;
      }
      @keyframes fin-progress {
        from {
          transform: translateX(-100%);
        }
        to {
          transform: translateX(250%);
        }
      }
      .fin-remove {
        flex: 0 0 auto;
        min-height: 44px;
        padding: 0 4px;
        border: 0;
        background: none;
        color: var(--v2-red);
        font-family: inherit;
        font-size: 13px;
        font-weight: 600;
      }
      .fin-note {
        margin: 0;
        font-size: 13px;
        line-height: 1.4;
        color: var(--v2-muted);
      }
      .fin-skeletons {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .fin-batch {
        min-height: 68px;
        cursor: pointer;
      }
      .fin-batch .v2-row__note {
        flex: 0 0 auto;
        max-width: 38%;
        text-align: right;
      }
      .fin-list--busy {
        opacity: 0.6;
      }
      .fin-pages {
        justify-content: space-between;
        min-height: 52px;
        font-size: 13px;
        font-weight: 600;
        color: var(--v2-muted);
        font-variant-numeric: tabular-nums;
      }
      .fin-pages button {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        min-height: 44px;
        padding: 0;
        border: 0;
        background: none;
        color: var(--v2-primary);
        font: inherit;
      }
      .fin-pages button:disabled {
        opacity: 0.4;
      }
    `,
  ],
})
export class FinanzasPage implements OnDestroy {
  readonly finances = inject(FinancesService);
  private readonly router = inject(Router);
  private readonly actionSheets = inject(ActionSheetController);

  private readonly fileInput = viewChild<ElementRef<HTMLInputElement>>('fileInput');
  private readonly photoInput = viewChild<ElementRef<HTMLInputElement>>('photoInput');
  private timer: ReturnType<typeof setTimeout> | null = null;
  private active = false;

  readonly messages = FINANCE_MESSAGES;
  readonly rules = FINANCE_RULES;

  readonly loading = computed(
    () => !this.finances.items().length && (this.finances.loadingList() || !this.finances.loaded()),
  );
  readonly rows = computed<BatchRow[]>(() => this.finances.items().map(toBatchRow));
  readonly selectedRows = computed<SelectedRow[]>(() => this.finances.selected().map(toSelectedRow));

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      businessOutline,
      cameraOutline,
      checkmarkCircleOutline,
      chevronBackOutline,
      chevronForwardOutline,
      closeCircleOutline,
      documentTextOutline,
      ellipseOutline,
      fileTrayOutline,
      folderOutline,
      gridOutline,
      imageOutline,
      imagesOutline,
      lockClosedOutline,
      syncOutline,
      warningOutline,
    });
  }

  ionViewWillEnter(): void {
    this.active = true;
    void this.reload(this.finances.loaded());
  }

  ionViewWillLeave(): void {
    this.active = false;
    this.stopPolling();
  }

  ngOnDestroy(): void {
    this.active = false;
    this.stopPolling();
  }

  async refresh(event: Event): Promise<void> {
    await this.reload(true);
    void (event.target as HTMLIonRefresherElement).complete();
  }

  retry(): void {
    void this.reload(false);
  }

  async goToPage(page: number): Promise<void> {
    this.stopPolling();
    await this.finances.goToPage(page);
    this.schedulePoll();
  }

  open(id: string, sent = false): void {
    void this.router.navigate(['/portal/finances', id], sent ? { state: { sent: true } } : undefined);
  }

  // ---------- Nuevo envío ----------

  /** "Tomar foto / Elegir fotos / Elegir archivos", como en la app de iPhone. */
  async choose(): Promise<void> {
    if (this.finances.sending()) return;
    const buttons = [
      { text: 'Elegir fotos', icon: 'images-outline', handler: () => this.photoInput()?.nativeElement.click() },
      { text: 'Elegir archivos', icon: 'folder-outline', handler: () => this.fileInput()?.nativeElement.click() },
      { text: 'Cancelar', role: 'cancel' },
    ];
    if (Capacitor.isNativePlatform()) {
      buttons.unshift({ text: 'Tomar foto', icon: 'camera-outline', handler: () => void this.takePhoto() });
    }
    const sheet = await this.actionSheets.create({ header: 'Elegir estados de cuenta', buttons });
    await sheet.present();
  }

  filesChosen(event: Event): void {
    const input = event.target as HTMLInputElement;
    const files = Array.from(input.files ?? []);
    input.value = '';
    this.finances.add(files);
  }

  async send(): Promise<void> {
    const created = await this.finances.send();
    if (created && this.active) this.open(created.id, true);
  }

  private async takePhoto(): Promise<void> {
    let path: string | undefined;
    let format = 'jpeg';
    try {
      const photo = await Camera.getPhoto({ quality: 85, resultType: CameraResultType.Uri, source: CameraSource.Camera });
      path = photo.webPath;
      format = (photo.format || 'jpeg').toLowerCase();
    } catch (error) {
      // Cerrar la cámara sin tomar la foto no es un error.
      const text = String((error as { message?: unknown })?.message ?? error).toLowerCase();
      if (!text.includes('cancel')) this.finances.reportSendError(FINANCE_MESSAGES.cameraFailed);
      return;
    }
    if (!path) return;
    try {
      const blob = await (await fetch(path)).blob();
      const extension = format === 'png' ? 'png' : 'jpg';
      const type = extension === 'png' ? 'image/png' : 'image/jpeg';
      this.finances.add([new File([blob], `Foto ${photoStamp()}.${extension}`, { type })]);
    } catch {
      this.finances.reportSendError(FINANCE_MESSAGES.unreadableFiles);
    }
  }

  // ---------- Carga ----------

  private async reload(silent: boolean): Promise<void> {
    this.stopPolling();
    await this.finances.load(silent);
    this.schedulePoll();
  }

  /** Mientras haya estados de cuenta en curso, la lista se refresca sola cada 15 s. */
  private schedulePoll(): void {
    this.stopPolling();
    if (!this.active || !this.finances.hasPendingBatches()) return;
    this.timer = setTimeout(() => void this.reload(true), FINANCE_RULES.listPollMs);
  }

  private stopPolling(): void {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
  }
}

function toBatchRow(item: ImportBatchSummary): BatchRow {
  const state = batchOverallStatus(item.documentCounts);
  return {
    id: item.id,
    title: `Enviado el ${formatDay(item.createdAtUtc)}`,
    meta: statementsLabel(item.documentCounts.total),
    label: state.label,
    icon: state.tone === 'danger' ? 'warning-outline' : toneIcon(state.tone),
    tile: toneClass(state.tone),
    note: toneNoteClass(state.tone),
  };
}

function toSelectedRow(item: SelectedStatement): SelectedRow {
  const kind = fileKind(item.file.name);
  return {
    key: item.key,
    name: item.file.name,
    size: formatBytes(item.file.size),
    icon: kind === 'spreadsheet' ? 'grid-outline' : kind === 'image' ? 'image-outline' : 'document-text-outline',
    tile: kind === 'spreadsheet' ? 'mint' : 'rose',
    state: item.state,
  };
}

function photoStamp(): string {
  const now = new Date();
  const two = (n: number) => String(n).padStart(2, '0');
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())} ${two(now.getHours())}.${two(now.getMinutes())}.${two(now.getSeconds())}`;
}
