import { ChangeDetectionStrategy, Component, ElementRef, Input, OnDestroy, OnInit, inject, signal, viewChild } from '@angular/core';
import { IonIcon, ModalController } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { addOutline, alertCircleOutline, closeOutline, documentOutline, downloadOutline, removeOutline } from 'ionicons/icons';

import { InfinityLoaderComponent } from '../infinity-loader.component';
import { DocumentFilesService } from './document-files.service';
import { DocumentKind, documentKind } from './document-kind';
import type { ViewableDocument } from './document-viewer.service';
import { PdfPagesComponent } from './pdf-pages.component';

const MAX_ZOOM = 5;
const MAX_ROWS = 2000;

interface Sheet {
  name: string;
  rows: string[][];
  cut: boolean;
}

/** Visor de archivos de la app: PDF, imágenes, Word, Excel, texto, video y audio, sin navegador ni enlaces a la vista. */
@Component({
  selector: 'app-document-viewer',
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [IonIcon, InfinityLoaderComponent, PdfPagesComponent],
  templateUrl: './document-viewer.component.html',
  styleUrl: './document-viewer.component.scss',
})
export class DocumentViewerComponent implements OnInit, OnDestroy {
  @Input({ required: true }) document!: ViewableDocument;

  private readonly files = inject(DocumentFilesService);
  private readonly modals = inject(ModalController);
  private readonly scroller = viewChild<ElementRef<HTMLElement>>('scroller');

  protected readonly maxZoom = MAX_ZOOM;
  protected readonly maxRows = MAX_ROWS;
  protected kind: DocumentKind = 'other';
  protected zoomable = false;
  protected readonly state = signal<'loading' | 'ready' | 'error'>('loading');
  protected readonly saving = signal(false);
  protected readonly saveError = signal(false);
  protected readonly zoom = signal(1);
  protected readonly pdf = signal<Blob | null>(null);
  protected readonly image = signal<string | null>(null);
  protected readonly html = signal<string | null>(null);
  protected readonly text = signal<string | null>(null);
  protected readonly sheets = signal<Sheet[]>([]);
  protected readonly mediaUrl = signal<string | null>(null);

  private pinch: { distance: number; zoom: number } | null = null;
  private lastTap = { at: 0, x: 0, y: 0 };
  private alive = true;

  constructor() {
    addIcons({ addOutline, alertCircleOutline, closeOutline, documentOutline, downloadOutline, removeOutline });
  }

  ngOnInit(): void {
    this.kind = documentKind(this.document.name, this.document.contentType);
    this.zoomable = !['video', 'audio', 'other'].includes(this.kind);
    void this.load();
  }

  ngOnDestroy(): void {
    this.alive = false;
    this.releaseImage();
  }

  protected async load(): Promise<void> {
    if (this.kind === 'other') {
      this.state.set('ready');
      return;
    }
    this.state.set('loading');
    this.pdf.set(null);
    this.mediaUrl.set(null);
    this.releaseImage();
    try {
      const url = await this.document.viewUrl();
      if (!this.alive) return;
      if (this.kind === 'video' || this.kind === 'audio') {
        this.mediaUrl.set(url);
        return;
      }
      const blob = await this.files.read(url);
      if (this.alive) await this.show(blob);
    } catch {
      this.fail();
    }
  }

  private async show(blob: Blob): Promise<void> {
    switch (this.kind) {
      case 'pdf':
        this.pdf.set(blob);
        return;
      case 'image': {
        // El almacén puede mandar el SVG sin su tipo, y así no se pinta
        const svg = /\.svg$/i.test(this.document.name);
        this.image.set(URL.createObjectURL(svg ? new Blob([blob], { type: 'image/svg+xml' }) : blob));
        return;
      }
      case 'word': {
        const module = await import('mammoth');
        const mammoth = (module as unknown as { default?: typeof module }).default ?? module;
        // Angular limpia este HTML al pintarlo
        this.html.set((await mammoth.convertToHtml({ arrayBuffer: await blob.arrayBuffer() })).value || '<p></p>');
        break;
      }
      case 'sheet': {
        const { default: readSheets } = await import('read-excel-file/browser');
        const sheets = await readSheets(blob);
        this.sheets.set(
          sheets.map(({ sheet, data }) => ({
            name: sheet,
            rows: data.slice(0, MAX_ROWS).map((row) => row.map(cellText)),
            cut: data.length > MAX_ROWS,
          })),
        );
        break;
      }
      default:
        this.text.set((await blob.text()) || ' ');
    }
    this.state.set('ready');
  }

  protected fail(): void {
    if (this.alive) this.state.set('error');
  }

  protected async save(): Promise<void> {
    if (!this.document.downloadUrl || this.saving()) return;
    this.saving.set(true);
    this.saveError.set(false);
    try {
      await this.files.save(await this.document.downloadUrl(), this.document.name, this.document.contentType);
    } catch {
      this.saveError.set(true);
    } finally {
      this.saving.set(false);
    }
  }

  protected close(): void {
    void this.modals.dismiss();
  }

  // ---------- Zoom: dos dedos, doble toque o botones ----------

  protected zoomBy(factor: number): void {
    const box = this.scroller()?.nativeElement.getBoundingClientRect();
    if (box) this.zoomTo(this.zoom() * factor, box.left + box.width / 2, box.top + box.height / 2);
  }

  protected pinchStart(event: TouchEvent): void {
    this.pinch = event.touches.length === 2 ? { distance: spread(event), zoom: this.zoom() } : null;
    if (this.pinch) this.lastTap.at = 0;
  }

  protected pinchMove(event: TouchEvent): void {
    this.lastTap.at = 0;
    if (!this.pinch || event.touches.length !== 2) return;
    event.preventDefault();
    const [a, b] = [event.touches[0], event.touches[1]];
    this.zoomTo((this.pinch.zoom * spread(event)) / this.pinch.distance, (a.clientX + b.clientX) / 2, (a.clientY + b.clientY) / 2);
  }

  protected pinchEnd(event: TouchEvent): void {
    if (this.pinch) {
      if (!event.touches.length) this.pinch = null;
      return;
    }
    const touch = event.changedTouches[0];
    const close = Math.hypot(touch.clientX - this.lastTap.x, touch.clientY - this.lastTap.y) < 30;
    if (close && event.timeStamp - this.lastTap.at < 300) {
      this.lastTap.at = 0;
      this.zoomTo(this.zoom() > 1 ? 1 : 2.5, touch.clientX, touch.clientY);
    } else {
      this.lastTap = { at: event.timeStamp, x: touch.clientX, y: touch.clientY };
    }
  }

  /** Cambia el zoom sin mover el punto que se está mirando. */
  private zoomTo(value: number, clientX: number, clientY: number): void {
    const scroller = this.scroller()?.nativeElement;
    const paper = scroller?.firstElementChild as HTMLElement | null;
    const next = Math.min(MAX_ZOOM, Math.max(1, value));
    if (!scroller || !paper || next === this.zoom()) return;
    const box = scroller.getBoundingClientRect();
    const [x, y] = [clientX - box.left, clientY - box.top];
    const ratio = next / this.zoom();
    const [left, top] = [(scroller.scrollLeft + x) * ratio - x, (scroller.scrollTop + y) * ratio - y];
    this.zoom.set(next);
    paper.style.setProperty('--zoom', String(next));
    scroller.scrollTo(left, top);
  }

  private releaseImage(): void {
    const url = this.image();
    if (url) URL.revokeObjectURL(url);
    this.image.set(null);
  }
}

const spread = (event: TouchEvent) =>
  Math.hypot(event.touches[0].clientX - event.touches[1].clientX, event.touches[0].clientY - event.touches[1].clientY);

function cellText(value: unknown): string {
  if (value === null || value === undefined) return '';
  // Excel guarda las fechas sin zona: en UTC no se corren un día
  if (value instanceof Date) return value.toLocaleDateString('es', { timeZone: 'UTC' });
  return String(value);
}
