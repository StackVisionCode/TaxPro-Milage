import { Injectable, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { ToastController } from '@ionic/angular';

import { DocumentViewer } from '../../shared/document-viewer/document-viewer.service';
import { DocumentRequest, RequestDocument } from './requests.model';
import { RequestsService } from './requests.service';

/** Lo que comparten las pantallas de Solicitudes: aviso pasajero, abrir archivos y escribir a la oficina. */
@Injectable({ providedIn: 'root' })
export class RequestsUi {
  private toasts = inject(ToastController);
  private router = inject(Router);
  private service = inject(RequestsService);
  private viewer = inject(DocumentViewer);
  private current: HTMLIonToastElement | null = null;

  /** Mensaje pasajero al pie de la pantalla (4 s; 5 s si es un error). */
  async toast(message: string, isError = false): Promise<void> {
    await this.current?.dismiss().catch(() => undefined);
    const toast = await this.toasts.create({
      message,
      duration: isError ? 5000 : 4000,
      position: 'bottom',
      color: isError ? 'danger' : 'dark',
    });
    this.current = toast;
    await toast.present();
  }

  /** Abre dentro de la app un archivo ya enviado; desde ahí se puede descargar. */
  async openDocument(document: Pick<RequestDocument, 'fileId' | 'displayName' | 'contentType'>): Promise<void> {
    const url = () => this.service.downloadUrl(document.fileId);
    await this.viewer.open({ name: document.displayName, contentType: document.contentType, viewUrl: url, downloadUrl: url });
  }

  /** La solicitud rechazada está cerrada: la conversación sigue en el chat con la oficina. */
  writeToOffice(): void {
    void this.router.navigate(['/communication'], { queryParams: { section: 'chat' } });
  }
}

/** Subida de un archivo a una solicitud de documento desde la hoja de selección. */
export class DocumentUploadFlow {
  /** Solicitud para la que está abierta la hoja. */
  readonly target = signal<DocumentRequest | null>(null);
  readonly error = signal<string | null>(null);

  constructor(
    private readonly service: RequestsService,
    private readonly ui: RequestsUi,
  ) {}

  start(request: DocumentRequest): void {
    this.error.set(null);
    this.target.set(request);
  }

  close(): void {
    const target = this.target();
    // Con una subida en curso la hoja no se cierra
    if (target && this.service.uploads()[target.id]) return;
    this.target.set(null);
    this.error.set(null);
  }

  async send(files: File[]): Promise<void> {
    const request = this.target();
    const file = files[0];
    if (!request || !file) return;
    this.error.set(null);
    const result = await this.service.upload(file, request.id);
    const sheetOpen = this.target()?.id === request.id;
    if (result.linked) {
      if (sheetOpen) this.target.set(null);
      void this.ui.toast(result.message, result.isError);
    } else if (sheetOpen) {
      this.error.set(result.message);
    } else {
      void this.ui.toast(result.message, true);
    }
  }
}
