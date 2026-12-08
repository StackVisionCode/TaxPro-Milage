import { Component, EventEmitter, Input, Output } from '@angular/core';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  banOutline,
  cameraOutline,
  chatbubbleOutline,
  checkmarkCircleOutline,
  closeCircleOutline,
  cloudUploadOutline,
  documentTextOutline,
  hourglassOutline,
} from 'ionicons/icons';

import { DocumentRequest, DueInfo, RequestDocument, RequestUpload, Tone } from './requests.model';
import { UPLOAD_NOT_AVAILABLE, formatBytes, uploadFraction, uploadLabel } from './requests.logic';
import { REQUESTS_STYLES } from './requests.styles';

const BADGE_CLASS: Record<Tone, string> = { info: '', danger: 'rose', warning: 'butter', success: 'mint', neutral: 'neutral' };

/** Tarjeta de una solicitud de documento (`TarjetaDocumentoSolicitud` del iPhone). */
@Component({
  selector: 'app-document-request-card',
  standalone: true,
  imports: [IonIcon],
  template: `<article class="v2-card rq-stack">
    <div class="rq-head">
      <span [class]="'v2-tile ' + tile.tone" aria-hidden="true"><ion-icon [name]="tile.icon" /></span>
      <div class="rq-head__body">
        @if (link) {
        <h3 class="rq-head__title"><button type="button" class="rq-title-link" (click)="opened.emit()">{{ request.title }}</button></h3>
        } @else {
        <h3 class="rq-head__title">{{ request.title }}</h3>
        }
        <span class="rq-head__meta"
          >Documento @if (status === 'Rejected') { · <span class="tone-danger">no aceptado</span> } @else if (dueText; as text) { ·
          <span [class]="text.tone">{{ text.label }}</span> }</span
        >
      </div>
      @if (badge; as item) {
      <span [class]="'v2-badge ' + item.tone">{{ item.label }}</span>
      }
    </div>
    @if (request.details) {
    <p class="rq-text">{{ request.details }}</p>
    }
    @switch (status) { @case ('Rejected') { @if (request.resolutionNote) {
    <div class="rq-box rq-box--rose">Motivo: {{ request.resolutionNote }}</div>
    } @if (documents.length) {
    <div class="rq-stack rq-stack--tight">
      @for (document of documents; track document.id) {
      <div class="rq-file">
        <ion-icon name="document-text-outline" aria-hidden="true" />
        <span class="rq-file__body"><span class="rq-file__name is-struck">{{ document.displayName }}</span></span>
        <span [class]="'rq-file__state ' + fileState(document).tone">{{ fileState(document).label }}</span>
      </div>
      }
    </div>
    }
    <p class="rq-caption">Esta solicitud está cerrada. Escríbele a tu oficina si necesitas que te pida otra subida.</p>
    <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="write.emit()">
      <ion-icon name="chatbubble-outline" aria-hidden="true" />Escribir a mi oficina
    </button>
    } @case ('Pending') { @if (upload; as current) {
    <div class="rq-upload" role="status">
      <div class="rq-upload__row">
        <span class="rq-upload__name">{{ current.fileName }}</span>
        <span class="rq-upload__state">{{ uploadLabel(current) }}</span>
      </div>
      <div class="rq-progress"><span [style.width.%]="uploadFraction(current)"></span></div>
    </div>
    } @else if (canUpload) {
    <button type="button" class="v2-btn v2-btn--sm" [attr.aria-label]="'Tomar foto o elegir archivo para ' + request.title" (click)="uploadRequested.emit()">
      <ion-icon name="camera-outline" aria-hidden="true" />Tomar foto o elegir archivo
    </button>
    } @else {
    <div class="rq-box">{{ uploadNotAvailable }}</div>
    } } @default { @if (documents.length) {
    <div class="rq-stack rq-stack--tight">
      @for (document of documents; track document.id) {
      <button type="button" class="rq-file" [attr.aria-label]="'Abrir ' + document.displayName" (click)="fileOpened.emit(document)">
        <ion-icon name="document-text-outline" aria-hidden="true" />
        <span class="rq-file__body">
          <span class="rq-file__name">{{ document.displayName }}</span>
          <span class="rq-file__meta">{{ size(document.sizeBytes) }}</span>
        </span>
        <span [class]="'rq-file__state ' + fileState(document).tone">{{ fileState(document).label }}</span>
      </button>
      }
    </div>
    } @if (status === 'Accepted' && request.resolutionNote) {
    <p class="rq-text">{{ request.resolutionNote }}</p>
    } @if (status === 'Cancelled') {
    <p class="rq-text rq-text--muted">Tu oficina ya no necesita esta solicitud.</p>
    } } }
  </article>`,
  styles: [
    REQUESTS_STYLES,
    `
      :host { display: block; }
      .rq-title-link {
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        text-align: left;
      }
    `,
  ],
})
export class DocumentRequestCardComponent {
  @Input({ required: true }) request!: DocumentRequest;
  /** Estado con el que se muestra (recién enviada cuenta como "en revisión"). */
  @Input({ required: true }) status = 'Pending';
  @Input() due: DueInfo | null = null;
  @Input() upload: RequestUpload | null = null;
  @Input() canUpload = true;
  /** El título abre el detalle de la solicitud. */
  @Input() link = false;
  @Output() uploadRequested = new EventEmitter<void>();
  @Output() write = new EventEmitter<void>();
  @Output() opened = new EventEmitter<void>();
  @Output() fileOpened = new EventEmitter<RequestDocument>();

  readonly uploadNotAvailable = UPLOAD_NOT_AVAILABLE;
  readonly uploadLabel = uploadLabel;
  readonly uploadFraction = uploadFraction;
  readonly size = formatBytes;

  constructor() {
    addIcons({
      banOutline,
      cameraOutline,
      chatbubbleOutline,
      checkmarkCircleOutline,
      closeCircleOutline,
      cloudUploadOutline,
      documentTextOutline,
      hourglassOutline,
    });
  }

  get documents(): RequestDocument[] {
    return this.request.documents ?? [];
  }

  get tile(): { icon: string; tone: string } {
    switch (this.status) {
      case 'Submitted': return { icon: 'hourglass-outline', tone: '' };
      case 'Accepted': return { icon: 'checkmark-circle-outline', tone: 'mint' };
      case 'Rejected': return { icon: 'close-circle-outline', tone: 'rose' };
      case 'Cancelled': return { icon: 'ban-outline', tone: 'neutral' };
      default: return { icon: 'cloud-upload-outline', tone: 'butter' };
    }
  }

  get badge(): { label: string; tone: string } | null {
    switch (this.status) {
      case 'Pending': return { label: 'Pendiente', tone: BADGE_CLASS.warning };
      case 'Submitted': return { label: 'En revisión', tone: BADGE_CLASS.info };
      case 'Accepted': return { label: 'Aceptada', tone: BADGE_CLASS.success };
      case 'Cancelled': return { label: 'Ya no se necesita', tone: BADGE_CLASS.neutral };
      default: return null;
    }
  }

  /** Con margen se lee la fecha; si urge, el plazo relativo. */
  get dueText(): { label: string; tone: string } | null {
    return this.status === 'Pending' ? dueLine(this.due, false) : null;
  }

  fileState(document: RequestDocument): { label: string; tone: string } {
    switch (document.status) {
      case 'Pending': return { label: 'Revisando…', tone: 'tone-neutral' };
      case 'Available': return { label: 'Listo', tone: 'tone-success' };
      case 'Rejected': return { label: 'Rechazado', tone: 'tone-danger' };
      case 'Detached': return { label: 'Quitado', tone: 'tone-neutral' };
      // "En revisión" ya nombra a la solicitud enviada; el archivo usa otra palabra para no confundir
      case 'UnderReview': return { label: 'Revisión de contenido', tone: 'tone-warning' };
      default: return { label: '', tone: 'tone-neutral' };
    }
  }
}

/** Texto del vencimiento en la cabecera de una tarjeta (`CabeceraTarjetaSolicitud`). */
export function dueLine(due: DueInfo | null, overdue: boolean): { label: string; tone: string } | null {
  if (!due) return null;
  if (due.tone === 'neutral' && !overdue) return { label: `vence el ${due.date}`, tone: 'tone-neutral' };
  const label = due.days >= 0 && overdue ? `Vencida · ${due.date}` : `${due.label} · ${due.date}`;
  return { label, tone: due.days < 0 || overdue ? 'tone-danger' : 'tone-warning' };
}

export { BADGE_CLASS };
