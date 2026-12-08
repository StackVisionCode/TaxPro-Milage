import { ChangeDetectionStrategy, Component, EventEmitter, Input, Output } from '@angular/core';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  archiveOutline,
  arrowBack,
  arrowUpOutline,
  attachOutline,
  calendarOutline,
  cameraOutline,
  checkmark,
  checkmarkCircle,
  checkmarkCircleOutline,
  chevronForwardOutline,
  clipboardOutline,
  closeCircle,
  closeOutline,
  createOutline,
  documentOutline,
  documentTextOutline,
  documentsOutline,
  downloadOutline,
  easelOutline,
  eyeOffOutline,
  fileTrayOutline,
  folderOutline,
  funnelOutline,
  gridOutline,
  hourglassOutline,
  imageOutline,
  imagesOutline,
  informationCircleOutline,
  listOutline,
  lockClosedOutline,
  mailOutline,
  openOutline,
  radioButtonOffOutline,
  radioButtonOnOutline,
  searchOutline,
  swapVerticalOutline,
  timeOutline,
  warningOutline,
} from 'ionicons/icons';

import {
  Archivo,
  ICONO_TIPO,
  categoria,
  descargaDenegada,
  estadoVisible,
  fechaCorta,
  formatoBytes,
  tipoVisible,
  ubicacion,
} from './documents.models';

let iconosRegistrados = false;

/** Registra (una vez) los iconos que usan las pantallas de Documentos. */
export function registrarIconosDocumentos(): void {
  if (iconosRegistrados) return;
  iconosRegistrados = true;
  addIcons({
    alertCircleOutline,
    archiveOutline,
    arrowBack,
    arrowUpOutline,
    attachOutline,
    calendarOutline,
    cameraOutline,
    checkmark,
    checkmarkCircle,
    checkmarkCircleOutline,
    chevronForwardOutline,
    clipboardOutline,
    closeCircle,
    closeOutline,
    createOutline,
    documentOutline,
    documentTextOutline,
    documentsOutline,
    downloadOutline,
    easelOutline,
    eyeOffOutline,
    fileTrayOutline,
    folderOutline,
    funnelOutline,
    gridOutline,
    hourglassOutline,
    imageOutline,
    imagesOutline,
    informationCircleOutline,
    listOutline,
    lockClosedOutline,
    mailOutline,
    openOutline,
    radioButtonOffOutline,
    radioButtonOnOutline,
    searchOutline,
    swapVerticalOutline,
    timeOutline,
    warningOutline,
  });
}

/** Estilos comunes a las pantallas de Documentos (barra superior, hojas modales, botón con loader). */
export const ESTILOS_DOCUMENTOS = `
  .doc-bar {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .doc-bar__title {
    flex: 1 1 auto;
    min-width: 0;
    margin: 0;
    text-align: center;
    font-size: 20px;
    font-weight: 500;
    letter-spacing: -0.4px;
    color: var(--v2-ink);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .doc-bar__end {
    flex: 0 0 auto;
    display: flex;
    justify-content: flex-end;
    gap: 8px;
    min-width: 44px;
  }
  .doc-retry {
    align-self: center;
    width: auto;
    padding: 0 28px;
  }
  .doc-note {
    margin: 0;
    padding: 0 4px;
    font-size: 13px;
    line-height: 1.4;
    color: var(--v2-muted);
  }
  .doc-modal {
    display: flex;
    flex-direction: column;
    height: 100%;
    background: var(--v2-card);
    color: var(--v2-ink);
    font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
  }
  .doc-modal__head {
    flex: 0 0 auto;
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: calc(var(--ion-safe-area-top, 0px) + 18px) var(--v2-gutter) 12px;
    border-bottom: 1px solid var(--v2-line);
  }
  .doc-modal__title-row {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .doc-modal__title {
    flex: 1 1 auto;
    min-width: 0;
    margin: 0;
    font-size: 20px;
    font-weight: 600;
    letter-spacing: -0.4px;
    overflow-wrap: anywhere;
  }
  .doc-modal__close {
    flex: 0 0 auto;
    display: flex;
    align-items: center;
    justify-content: center;
    width: 44px;
    height: 44px;
    border: 0;
    border-radius: 22px;
    background: var(--v2-bg);
    color: var(--v2-ink);
    font-size: 20px;
  }
  .doc-modal__close:disabled {
    opacity: 0.4;
  }
  .doc-modal__body {
    flex: 1 1 auto;
    min-height: 0;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 14px;
    padding: var(--v2-gutter);
  }
  .doc-modal__foot {
    flex: 0 0 auto;
    display: flex;
    gap: 8px;
    padding: 12px var(--v2-gutter) calc(var(--ion-safe-area-bottom, 0px) + 12px);
    border-top: 1px solid var(--v2-line);
  }
  .doc-modal__foot > * {
    flex: 1 1 0;
  }
`;

/** Fila de un archivo: tipo, nombre, "PDF · 1.2 MB · Para: W-2", fecha y estado. */
@Component({
  selector: 'app-fila-documento',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [IonIcon],
  template: `<button type="button" class="v2-row fila" (click)="abrir.emit()">
    <span class="v2-tile round neutral" aria-hidden="true"><ion-icon [name]="icono" /></span>
    <span class="v2-row__body">
      <strong class="v2-row__title fila__nombre">{{ archivo.originalName }}</strong>
      <span class="v2-row__meta">{{ detalle }}</span>
    </span>
    <span class="v2-row__right">
      <span class="fila__fecha">{{ fecha }}</span>
      @if (estado; as e) {
        <span class="fila__estado" [class]="'fila__estado ' + e.tono">{{ e.corto }}</span>
      } @else if (sinDescarga) {
        <ion-icon class="fila__candado" name="lock-closed-outline" aria-label="Descarga desactivada" />
      }
    </span>
  </button>`,
  styles: [
    `
      :host {
        display: block;
      }
      :host(:last-child) .fila {
        border-bottom: 0;
      }
      .fila {
        min-height: 68px;
        cursor: pointer;
      }
      .fila__nombre {
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .fila__fecha {
        font-size: 13px;
        color: var(--v2-muted);
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      .fila__estado {
        font-size: 12px;
        font-weight: 600;
        white-space: nowrap;
      }
      .fila__estado.info {
        color: var(--v2-primary);
      }
      .fila__estado.aviso {
        color: var(--v2-butter-ink);
      }
      .fila__estado.peligro {
        color: var(--v2-red);
      }
      .fila__estado.exito {
        color: var(--v2-green);
      }
      .fila__candado {
        font-size: 14px;
        color: var(--v2-muted);
      }
    `,
  ],
})
export class FilaDocumentoComponent {
  @Input({ required: true }) archivo!: Archivo;
  /** Título de la solicitud a la que se envió ("Para: …"). */
  @Input() solicitud: string | null = null;
  /** Sin solicitud, muestra la ubicación (la lista global mezcla carpetas). */
  @Input() conUbicacion = false;
  @Output() readonly abrir = new EventEmitter<void>();

  get icono(): string {
    return ICONO_TIPO[categoria(this.archivo.originalName)];
  }
  get detalle(): string {
    const partes = [tipoVisible(this.archivo.originalName), formatoBytes(this.archivo.sizeBytes)];
    if (this.solicitud) partes.push(`Para: ${this.solicitud}`);
    else if (this.conUbicacion) partes.push(ubicacion(this.archivo));
    return partes.join(' · ');
  }
  get fecha(): string {
    return fechaCorta(this.archivo.creado);
  }
  get estado() {
    return estadoVisible(this.archivo);
  }
  get sinDescarga(): boolean {
    return descargaDenegada(this.archivo);
  }
}
