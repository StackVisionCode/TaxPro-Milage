import { Injectable, inject } from '@angular/core';
import { ModalController } from '@ionic/angular';

export interface ViewableDocument {
  name: string;
  contentType?: string | null;
  /** Enlace temporal para verlo. */
  viewUrl: () => Promise<string>;
  /** Enlace temporal para guardarlo; sin él, el archivo solo se puede ver. */
  downloadUrl?: () => Promise<string>;
}

/** Abre un archivo a pantalla completa dentro de la app. */
@Injectable({ providedIn: 'root' })
export class DocumentViewer {
  private readonly modals = inject(ModalController);
  private opening = false;

  async open(document: ViewableDocument): Promise<void> {
    if (this.opening) return;
    this.opening = true;
    try {
      const { DocumentViewerComponent } = await import('./document-viewer.component');
      const modal = await this.modals.create({
        component: DocumentViewerComponent,
        componentProps: { document },
        cssClass: 'document-viewer-modal',
      });
      await modal.present();
    } finally {
      this.opening = false;
    }
  }
}
