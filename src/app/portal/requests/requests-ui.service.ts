import { Injectable, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { Browser } from '@capacitor/browser';
import { ToastController } from '@ionic/angular';

import { DocumentRequest, RequestDocument } from './requests.model';
import { RequestsService } from './requests.service';

/** Lo que comparten las pantallas de Solicitudes: aviso pasajero, abrir archivos y escribir a la oficina. */
@Injectable({ providedIn: 'root' })
export class RequestsUi {
  private toasts = inject(ToastController);
  private router = inject(Router);
  private service = inject(RequestsService);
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

  async openUrl(url: string): Promise<void> {
    try {
      await Browser.open({ url });
    } catch {
      window.open(url, '_blank', 'noopener');
    }
  }

  /** Abre un archivo ya enviado con un enlace temporal de descarga. */
  async openDocument(document: RequestDocument): Promise<void> {
    try {
      await this.openUrl(await this.service.downloadUrl(document.fileId));
    } catch {
      await this.toast('No pudimos abrir ese archivo.', true);
    }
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
