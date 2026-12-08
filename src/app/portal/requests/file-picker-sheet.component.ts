import { Component, EventEmitter, Input, Output, signal } from '@angular/core';
import { Camera, CameraResultType, CameraSource } from '@capacitor/camera';
import { IonIcon, IonModal } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  cameraOutline,
  chevronForwardOutline,
  closeOutline,
  folderOutline,
  imagesOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { RequestUpload } from './requests.model';
import { uploadFraction, uploadLabel } from './requests.logic';
import { REQUESTS_STYLES } from './requests.styles';

/**
 * Hoja inferior con "Tomar foto", "Elegir de fotos" y "Elegir de archivos" (`HojaElegirArchivoSolicitud` del iPhone).
 * Entrega los archivos elegidos; con `upload` muestra el avance en lugar de las opciones.
 */
@Component({
  selector: 'app-file-picker-sheet',
  standalone: true,
  imports: [IonModal, IonIcon, InfinityLoaderComponent],
  template: `<ion-modal
    [isOpen]="open"
    [initialBreakpoint]="1"
    [breakpoints]="[0, 1]"
    [handle]="false"
    [backdropDismiss]="!upload"
    [canDismiss]="!upload"
    style="--height: auto; --border-radius: 32px 32px 0 0; --background: transparent"
    (didDismiss)="closed.emit()"
  >
    <ng-template>
      <div class="v2-sheet rq-sheet">
        <div class="rq-sheet__head">
          <h2 class="rq-sheet__title">{{ title }}</h2>
          @if (!upload) {
          <button type="button" class="rq-sheet__close" aria-label="Cerrar" (click)="closed.emit()">
            <ion-icon name="close-outline" aria-hidden="true" />
          </button>
          }
        </div>
        @if (localError() || error; as message) {
        <div class="v2-banner" role="alert"><ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span></div>
        }
        @if (upload; as current) {
        <div class="rq-upload" role="status">
          <div class="rq-upload__row">
            <span class="rq-upload__name">{{ current.fileName }}</span>
            <span class="rq-upload__state">{{ label(current) }}</span>
          </div>
          <div class="rq-progress"><span [style.width.%]="fraction(current)"></span></div>
        </div>
        } @else if (reading()) {
        <div class="rq-busy" role="status"><app-infinity-loader [size]="28" /><span>Preparando el archivo…</span></div>
        } @else {
        <div class="rq-stack rq-stack--tight">
          <button type="button" class="rq-option" (click)="takePhoto()">
            <span class="v2-tile" aria-hidden="true"><ion-icon name="camera-outline" /></span>
            <span>Tomar foto</span>
            <ion-icon name="chevron-forward-outline" aria-hidden="true" />
          </button>
          <button type="button" class="rq-option" (click)="photos.click()">
            <span class="v2-tile lilac" aria-hidden="true"><ion-icon name="images-outline" /></span>
            <span>Elegir de fotos</span>
            <ion-icon name="chevron-forward-outline" aria-hidden="true" />
          </button>
          <button type="button" class="rq-option" (click)="files.click()">
            <span class="v2-tile neutral" aria-hidden="true"><ion-icon name="folder-outline" /></span>
            <span>Elegir de archivos</span>
            <ion-icon name="chevron-forward-outline" aria-hidden="true" />
          </button>
        </div>
        }
        @if (hint) {
        <p class="rq-caption">{{ hint }}</p>
        } @if (note) {
        <p class="rq-text rq-text--muted">{{ note }}</p>
        }
        <input #photos class="rq-hidden-input" type="file" accept="image/*" tabindex="-1" aria-hidden="true" [multiple]="multiple" (change)="onInput(photos)" />
        <input #files class="rq-hidden-input" type="file" tabindex="-1" aria-hidden="true" [attr.accept]="accept || null" [multiple]="multiple" (change)="onInput(files)" />
      </div>
    </ng-template>
  </ion-modal>`,
  styles: [REQUESTS_STYLES],
})
export class FilePickerSheetComponent {
  @Input() open = false;
  @Input() title = 'Agregar archivos';
  @Input() hint: string | null = null;
  @Input() note: string | null = null;
  @Input() error: string | null = null;
  /** Permite elegir varios a la vez (campos de archivo con `maxFiles` > 1). */
  @Input() multiple = false;
  /** Tipos que ofrece el selector de archivos (`accept`); vacío = cualquiera. */
  @Input() accept = '';
  @Input() upload: RequestUpload | null = null;
  @Output() picked = new EventEmitter<File[]>();
  @Output() closed = new EventEmitter<void>();

  readonly reading = signal(false);
  readonly localError = signal<string | null>(null);
  readonly label = uploadLabel;
  readonly fraction = uploadFraction;

  constructor() {
    addIcons({ alertCircleOutline, cameraOutline, chevronForwardOutline, closeOutline, folderOutline, imagesOutline });
  }

  onInput(input: HTMLInputElement): void {
    const chosen = Array.from(input.files ?? []);
    input.value = '';
    this.localError.set(null);
    if (chosen.length) this.picked.emit(this.multiple ? chosen : chosen.slice(0, 1));
  }

  async takePhoto(): Promise<void> {
    this.localError.set(null);
    let base64: string | undefined;
    let format = 'jpeg';
    try {
      const photo = await Camera.getPhoto({
        quality: 85,
        resultType: CameraResultType.Base64,
        source: CameraSource.Camera,
        correctOrientation: true,
      });
      base64 = photo.base64String;
      format = (photo.format || 'jpeg').toLowerCase();
    } catch (error) {
      const text = String((error as { message?: unknown } | null)?.message ?? error ?? '').toLowerCase();
      // Cerrar la cámara sin tomar la foto no es un error
      if (text.includes('cancel')) return;
      this.localError.set(
        text.includes('denied') || text.includes('permission')
          ? 'Permite el acceso a la cámara en Ajustes para tomar la foto.'
          : 'No pudimos abrir la cámara. Elige una foto o un archivo.',
      );
      return;
    }
    if (!base64) {
      this.localError.set('No pudimos leer esa foto. Prueba con otra.');
      return;
    }
    this.reading.set(true);
    try {
      const binary = atob(base64);
      const bytes = new Uint8Array(binary.length);
      for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
      const png = format === 'png';
      const file = new File([bytes], photoName(png ? 'png' : 'jpg'), { type: png ? 'image/png' : 'image/jpeg' });
      this.picked.emit([file]);
    } catch {
      this.localError.set('No pudimos leer esa foto. Prueba con otra.');
    } finally {
      this.reading.set(false);
    }
  }
}

/** "Foto-20261124-153012.jpg". */
function photoName(extension: string): string {
  const now = new Date();
  const two = (value: number) => String(value).padStart(2, '0');
  const stamp = `${now.getFullYear()}${two(now.getMonth() + 1)}${two(now.getDate())}-${two(now.getHours())}${two(now.getMinutes())}${two(now.getSeconds())}`;
  return `Foto-${stamp}.${extension}`;
}
