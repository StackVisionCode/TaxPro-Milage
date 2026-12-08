import { Component, ElementRef, OnDestroy, OnInit, ViewChild, computed, inject, input, output, signal } from '@angular/core';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  arrowBack,
  downloadOutline,
  lockClosedOutline,
  hourglassOutline,
  alertCircleOutline,
  playCircleOutline,
} from 'ionicons/icons';
import { DocumentFilesService } from '../shared/document-viewer/document-files.service';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { RecordingDetail, TranscriptRow } from './communication.model';
import { COMM_HOST, COMM_STYLES } from './communication-styles';
import {
  activeTranscriptRow,
  durationLabel,
  loadTranscript,
  timeOf,
  transcriptTime,
} from './communication-format';

export interface RecordingSource {
  type: 'call' | 'meeting';
  id: string;
  title: string;
}

const NOT_SHARED = 'Tu oficina no ha compartido esta grabación.';

/** Grabación de una llamada o de una reunión, con su transcripción (`PantallaGrabacion` del iPhone). */
@Component({
  selector: 'app-recording-view',
  standalone: true,
  imports: [IonIcon, InfinityLoaderComponent],
  template: `
    <div class="top">
      <button type="button" class="v2-glass-btn" aria-label="Volver" (click)="closed.emit()">
        <ion-icon name="arrow-back" aria-hidden="true" />
      </button>
    </div>
    <header class="v2-header">
      <div class="v2-header__text">
        <h1 class="v2-title">{{ source().title }}</h1>
        <p class="v2-subtitle">{{ subtitle() }}</p>
      </div>
    </header>
    @if(loading()){
    <div class="skeleton-list" role="status" aria-label="Cargando la grabación">
      <div class="v2-skeleton tall"></div>
      <div class="v2-skeleton"></div>
      <div class="v2-skeleton"></div>
    </div>
    }@else if(loadError(); as message){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="lock-closed-outline" aria-hidden="true" />
        <h3>Grabación no disponible</h3>
        <p>{{ message }}</p>
        @if(message !== notShared){
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="load()">Reintentar</button>
        }
      </div>
    </div>
    }@else if(detail(); as current){
    @if(all().length > 1){
    <div class="v2-chips" role="group" aria-label="Grabaciones de esta reunión">
      @for(item of all(); track $index){
      <button
        type="button"
        class="v2-chip"
        [class.is-active]="item.recordingId === current.recordingId"
        (click)="choose(item)"
      >
        Grabación {{ item.sequence ?? $index + 1 }}
      </button>
      }
    </div>
    }
    @if(current.state !== 'Ready'){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon
          [name]="current.state === 'Failed' ? 'alert-circle-outline' : 'hourglass-outline'"
          aria-hidden="true"
        />
        <h3>{{ current.state === 'Failed' ? 'No se pudo procesar' : 'Procesando…' }}</h3>
        <p>
          {{
            current.state === 'Failed'
              ? 'No se pudo procesar esta grabación.'
              : 'Esta grabación todavía se está procesando. Inténtalo de nuevo en unos minutos.'
          }}
        </p>
        @if(current.state !== 'Failed'){
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="load()">Actualizar</button>
        }
      </div>
    </div>
    }@else if(playUrl(); as url){
    <video
      #player
      class="player"
      controls
      playsinline
      preload="metadata"
      aria-label="Reproductor de la grabación"
      [src]="url"
      (timeupdate)="positionMs.set(player.currentTime * 1000)"
      (error)="renewAfterFailure()"
    ></video>
    @if(playError(); as message){
    <p role="alert" class="v2-banner"><ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span></p>
    }
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="downloading()" (click)="download()">
      @if(downloading()){<app-infinity-loader [size]="28" aria-hidden="true" />}@else{
      <ion-icon name="download-outline" aria-hidden="true" />}Descargar
    </button>
    @if(current.transcript; as transcript){
    <section class="v2-section">
      <h2 class="v2-section-title">Transcripción</h2>
      @if(transcript.state === 'Processing'){
      <p class="v2-banner info">La transcripción se está preparando…</p>
      }@else if(transcript.state !== 'Ready' || transcriptError()){
      <p class="v2-banner info">Transcripción no disponible.</p>
      }@else if(loadingTranscript()){
      <div class="v2-skeleton tall" role="status" aria-label="Cargando la transcripción"></div>
      }@else if(!rows().length){
      <p class="v2-banner info">No se detectó voz en esta grabación.</p>
      }@else{
      <div class="v2-list-card">
        @for(row of rows(); track $index){
        <button
          type="button"
          class="v2-row line"
          [class.is-active]="$index === activeRow()"
          [attr.aria-current]="$index === activeRow() ? 'true' : null"
          [attr.aria-label]="'Reproducir desde ' + stamp(row.startMs) + '. ' + (row.speaker ? row.speaker + ': ' : '') + row.text"
          (click)="seek(row)"
        >
          <span class="line__time">{{ stamp(row.startMs) }}</span>
          <span class="line__body">
            @if(row.speaker){<strong>{{ row.speaker }}</strong>}
            <span>{{ row.text }}</span>
          </span>
        </button>
        }
      </div>
      }
    </section>
    } }@else{
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="play-circle-outline" aria-hidden="true" />
        <h3>Grabación no disponible</h3>
        <p>Esta grabación no está disponible en este momento.</p>
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="load()">Reintentar</button>
      </div>
    </div>
    } }
  `,
  styles: [
    COMM_HOST,
    COMM_STYLES,
    `
      .v2-skeleton.tall {
        min-height: 180px;
      }
      .player {
        display: block;
        width: 100%;
        aspect-ratio: 16 / 9;
        border-radius: var(--v2-radius-card);
        background: #000;
      }
      .line {
        align-items: flex-start;
        cursor: pointer;
      }
      .line__time {
        flex: 0 0 auto;
        min-width: 44px;
        font-size: 12px;
        font-weight: 600;
        font-variant-numeric: tabular-nums;
        color: var(--v2-primary);
        line-height: 20px;
      }
      .line__body {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
        font-size: 14px;
        line-height: 1.4;
        color: var(--v2-sub);
        overflow-wrap: anywhere;
      }
      .line__body strong {
        font-size: 12px;
        font-weight: 600;
        color: var(--v2-muted);
      }
      .line.is-active .line__body {
        color: var(--v2-ink);
        font-weight: 600;
      }
    `,
  ],
})
export class RecordingViewComponent implements OnInit, OnDestroy {
  private api = inject(CommunicationApiService);
  private files = inject(DocumentFilesService);
  readonly source = input.required<RecordingSource>();
  readonly closed = output<void>();
  @ViewChild('player') private player?: ElementRef<HTMLVideoElement>;
  readonly notShared = NOT_SHARED;
  readonly response = signal<RecordingDetail | null>(null);
  readonly chosenId = signal<string | null>(null);
  readonly loading = signal(true);
  readonly loadError = signal<string | null>(null);
  readonly playError = signal<string | null>(null);
  readonly rows = signal<TranscriptRow[]>([]);
  readonly loadingTranscript = signal(false);
  readonly transcriptError = signal(false);
  readonly positionMs = signal(0);
  readonly downloading = signal(false);
  private renewals = 0;
  private alive = true;
  readonly all = computed(() => {
    const response = this.response();
    if (!response) return [];
    return response.recordings?.length ? response.recordings : [response];
  });
  readonly detail = computed(() => {
    const id = this.chosenId();
    return this.all().find((r) => !!r.recordingId && r.recordingId === id) ?? this.response();
  });
  readonly playUrl = computed(() => {
    const detail = this.detail();
    const url = detail?.state === 'Ready' ? detail.playback?.url : null;
    return url && /^https?:/i.test(url) ? url : null;
  });
  readonly subtitle = computed(() => {
    const duration = durationLabel(this.detail()?.durationSeconds);
    return duration ? `Grabación · ${duration}` : 'Grabación';
  });
  readonly activeRow = computed(() => activeTranscriptRow(this.rows(), this.positionMs()));
  constructor() {
    addIcons({ arrowBack, downloadOutline, lockClosedOutline, hourglassOutline, alertCircleOutline, playCircleOutline });
  }
  ngOnInit() {
    void this.load();
  }
  ngOnDestroy() {
    this.alive = false;
    this.player?.nativeElement.pause();
  }
  stamp(ms: number) {
    return transcriptTime(ms);
  }
  private fetchDetail() {
    const source = this.source();
    return source.type === 'call' ? this.api.callRecording(source.id) : this.api.meetingRecording(source.id);
  }
  async load() {
    this.loading.set(true);
    this.loadError.set(null);
    this.playError.set(null);
    try {
      const response = await this.fetchDetail();
      if (!this.alive) return;
      this.response.set(response);
      this.renewals = 0;
      this.positionMs.set(0);
      this.loading.set(false);
      await this.loadRows();
    } catch (e) {
      if (!this.alive) return;
      const status = (e as { status?: number })?.status;
      this.loadError.set(
        status === 0
          ? 'Sin conexión. Revisa tu internet e inténtalo de nuevo.'
          : status === 403
          ? NOT_SHARED
          : status === 404
          ? 'Esta grabación ya no está disponible.'
          : 'No pudimos cargar esta grabación. Inténtalo de nuevo.'
      );
      this.loading.set(false);
    }
  }
  choose(item: RecordingDetail) {
    if (!item.recordingId || item.recordingId === this.detail()?.recordingId) return;
    this.chosenId.set(item.recordingId);
    this.rows.set([]);
    this.transcriptError.set(false);
    this.playError.set(null);
    this.positionMs.set(0);
    this.renewals = 0;
    void this.loadRows();
  }
  private async loadRows() {
    const detail = this.detail();
    if (detail?.state !== 'Ready' || detail.transcript?.state !== 'Ready') return;
    this.loadingTranscript.set(true);
    this.transcriptError.set(false);
    try {
      const rows = await loadTranscript(detail.transcript);
      if (this.alive && this.detail() === detail) this.rows.set(rows);
    } catch {
      if (this.alive) this.transcriptError.set(true);
    } finally {
      this.loadingTranscript.set(false);
    }
  }
  seek(row: TranscriptRow) {
    const video = this.player?.nativeElement;
    if (!video) return;
    this.playError.set(null);
    this.positionMs.set(row.startMs);
    video.currentTime = row.startMs / 1000;
    void video.play().catch(() => undefined);
  }
  /** El enlace firmado caduca: ante un fallo se pide uno nuevo (hasta dos veces) y se sigue donde iba. */
  async renewAfterFailure() {
    const giveUp = 'No pudimos reproducir esta grabación. Prueba a descargarla.';
    if (this.renewals >= 2) {
      this.playError.set(giveUp);
      return;
    }
    this.renewals++;
    const resumeAt = this.positionMs() / 1000;
    try {
      const response = await this.fetchDetail();
      if (!this.alive) return;
      this.response.set(response);
      setTimeout(() => {
        const video = this.player?.nativeElement;
        if (video && resumeAt > 0) video.currentTime = resumeAt;
      }, 0);
    } catch {
      this.playError.set(giveUp);
    }
  }
  private fileName(url: string) {
    const extension = /\.(mp4|webm|m4a|mp3|ogg)$/i.exec(new URL(url).pathname)?.[0].toLowerCase() ?? '.mp4';
    const now = new Date();
    const day = [now.getFullYear(), now.getMonth() + 1, now.getDate()].map((n) => String(n).padStart(2, '0')).join('-');
    return `Grabación ${day}${extension}`;
  }
  async download() {
    this.downloading.set(true);
    try {
      let link = this.detail()?.playback;
      const expires = timeOf(link?.expiresAtUtc);
      if (!link || (expires && Date.now() >= expires - 15000)) {
        const fresh = await this.fetchDetail();
        const id = this.chosenId();
        link = (fresh.recordings?.find((r) => !!r.recordingId && r.recordingId === id) ?? fresh).playback;
      }
      if (!link?.url || !/^https?:/i.test(link.url)) throw new Error('sin enlace');
      await this.files.save(link.url, this.fileName(link.url));
    } catch {
      this.playError.set('No pudimos descargar esta grabación. Inténtalo de nuevo.');
    } finally {
      this.downloading.set(false);
    }
  }
}
