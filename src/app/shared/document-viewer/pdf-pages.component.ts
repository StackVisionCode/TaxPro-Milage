import { ChangeDetectionStrategy, Component, ElementRef, OnDestroy, effect, inject, input, output } from '@angular/core';
import type { PDFDocumentLoadingTask, PDFPageProxy, RenderTask } from 'pdfjs-dist';

import { loadPdfEngine, pdfAssets } from './pdf-engine';

/** Tope de píxeles por página: más agota la memoria de los teléfonos sencillos. */
const MAX_PIXELS = 12_000_000;

interface PageSlot {
  readonly page: PDFPageProxy;
  readonly element: HTMLElement;
  near: boolean;
  scale: number;
  canvas: HTMLCanvasElement | null;
  task: RenderTask | null;
}

/** Páginas de un PDF, una debajo de otra. Solo se pintan las cercanas a lo que se ve. */
@Component({
  selector: 'app-pdf-pages',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: '',
  styles: [':host { display: flex; flex-direction: column; gap: 10px; }'],
})
export class PdfPagesComponent implements OnDestroy {
  readonly blob = input.required<Blob>();
  readonly name = input('');
  readonly zoom = input(1);
  readonly ready = output<void>();
  readonly failed = output<void>();

  private readonly host = inject<ElementRef<HTMLElement>>(ElementRef).nativeElement;
  private readonly slots = new Map<Element, PageSlot>();
  private loading: PDFDocumentLoadingTask | null = null;
  private observer: IntersectionObserver | null = null;
  private run = 0;
  private repaint?: ReturnType<typeof setTimeout>;

  constructor() {
    effect(() => void this.load(this.blob()));
    effect(() => {
      this.zoom();
      // Se repinta nítido cuando el zoom se queda quieto
      clearTimeout(this.repaint);
      this.repaint = setTimeout(() => this.slots.forEach((slot) => slot.near && this.draw(slot)), 220);
    });
  }

  ngOnDestroy(): void {
    this.run++;
    clearTimeout(this.repaint);
    this.observer?.disconnect();
    this.slots.forEach((slot) => this.discard(slot));
    void this.loading?.destroy();
  }

  private async load(blob: Blob): Promise<void> {
    const run = ++this.run;
    try {
      const lib = await loadPdfEngine();
      const data = new Uint8Array(await blob.arrayBuffer());
      if (run !== this.run) return;
      this.loading = lib.getDocument({ data, ...pdfAssets() });
      const pdf = await this.loading.promise;
      if (run !== this.run) return;
      this.observer = new IntersectionObserver((entries) => this.onIntersect(entries), {
        root: this.host.closest('[data-scroller]'),
        rootMargin: '60% 0px',
      });
      for (let number = 1; number <= pdf.numPages; number++) {
        const page = await pdf.getPage(number);
        if (run !== this.run) return;
        const size = page.getViewport({ scale: 1 });
        const element = document.createElement('div');
        element.style.cssText = `width:100%;aspect-ratio:${size.width}/${size.height};background:#fff;overflow:hidden`;
        element.setAttribute('role', 'img');
        element.setAttribute('aria-label', `${this.name()}, página ${number} de ${pdf.numPages}`);
        this.host.appendChild(element);
        this.slots.set(element, { page, element, near: false, scale: 0, canvas: null, task: null });
        this.observer.observe(element);
        if (number === 1) this.ready.emit();
      }
    } catch {
      if (run === this.run) this.failed.emit();
    }
  }

  private onIntersect(entries: IntersectionObserverEntry[]): void {
    for (const entry of entries) {
      const slot = this.slots.get(entry.target);
      if (!slot) continue;
      slot.near = entry.isIntersecting;
      if (slot.near) this.draw(slot);
      else this.discard(slot);
    }
  }

  private draw(slot: PageSlot): void {
    const size = slot.page.getViewport({ scale: 1 });
    const wanted = (this.host.clientWidth / size.width) * this.zoom() * Math.min(window.devicePixelRatio || 1, 3);
    const scale = Math.min(wanted, Math.sqrt(MAX_PIXELS / (size.width * size.height)));
    if (!(scale > 0) || Math.abs(scale - slot.scale) < 0.01) return;
    slot.task?.cancel();
    const viewport = slot.page.getViewport({ scale });
    const canvas = document.createElement('canvas');
    canvas.width = Math.floor(viewport.width);
    canvas.height = Math.floor(viewport.height);
    canvas.style.cssText = 'display:block;width:100%;height:100%';
    slot.scale = scale;
    const task = slot.page.render({ canvas, viewport });
    slot.task = task;
    task.promise.then(
      () => {
        if (slot.task !== task) return;
        slot.task = null;
        const before = slot.canvas;
        slot.canvas = canvas;
        slot.element.replaceChildren(canvas);
        if (before) before.width = before.height = 0;
      },
      () => {
        if (slot.task !== task) return;
        slot.task = null;
        slot.scale = 0;
      },
    );
  }

  private discard(slot: PageSlot): void {
    const task = slot.task;
    slot.task = null;
    slot.scale = 0;
    task?.cancel();
    if (!slot.canvas) return;
    slot.canvas.width = slot.canvas.height = 0;
    slot.canvas.remove();
    slot.canvas = null;
  }
}
