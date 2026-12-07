import { NgTemplateOutlet } from '@angular/common';
import { ChangeDetectionStrategy, Component, Input } from '@angular/core';

import { RichTextBlock, RichTextDocument, RichTextInline } from './requests.model';

interface Piece {
  text: string;
  href: string | null;
  bold: boolean;
  italic: boolean;
  underline: boolean;
  color: string | null;
}

const COLORS: Record<string, string> = {
  ink: 'var(--v2-ink)',
  secondary: 'var(--v2-sub)',
  muted: 'var(--v2-muted)',
  brand: 'var(--v2-primary)',
  accent: 'var(--v2-butter-ink)',
  warning: 'var(--v2-butter-ink)',
  success: 'var(--v2-green)',
  danger: 'var(--v2-red)',
  info: 'var(--v2-sky-ink)',
};

function plain(inlines: RichTextInline[] | null | undefined): string {
  return (inlines ?? []).map((inline) => (inline.text ?? '') + plain(inline.children)).join('');
}

/**
 * Texto enriquecido de los formularios (`dc-markdown` / `TextoEnriquecidoFormulario`): párrafos, títulos
 * (nivel 2 y 3) y listas, con negrita, cursiva, subrayado, color y enlaces https. Solo se pinta texto: nada de HTML.
 */
@Component({
  selector: 'app-rich-text',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `@for (block of blocks; track $index) { @switch (block.type) { @case ('heading') {
    <p class="rt-heading" role="heading" [attr.aria-level]="block.level === 3 ? 4 : 3" [class.rt-heading--small]="block.level === 3" [style.text-align]="align(block)">
      <ng-container *ngTemplateOutlet="inline; context: { $implicit: pieces(block.children) }" />
    </p>
    } @case ('bulletList') {
    <ul class="rt-list">
      @for (item of block.items ?? []; track $index) {
      <li><ng-container *ngTemplateOutlet="inline; context: { $implicit: pieces(item) }" /></li>
      }
    </ul>
    } @case ('orderedList') {
    <ol class="rt-list">
      @for (item of block.items ?? []; track $index) {
      <li><ng-container *ngTemplateOutlet="inline; context: { $implicit: pieces(item) }" /></li>
      }
    </ol>
    } @default {
    <p class="rt-paragraph" [style.text-align]="align(block)">
      <ng-container *ngTemplateOutlet="inline; context: { $implicit: pieces(block.children) }" />
    </p>
    } } }
    <ng-template #inline let-items>
      @for (piece of asPieces(items); track $index) { @if (piece.href) {<a
        class="rt-link"
        target="_blank"
        rel="noopener noreferrer"
        [href]="piece.href"
        >{{ piece.text }}</a
      >} @else {<span
        [class.rt-bold]="piece.bold"
        [class.rt-italic]="piece.italic"
        [class.rt-underline]="piece.underline"
        [style.color]="piece.color"
        >{{ piece.text }}</span
      >} }
    </ng-template>`,
  imports: [NgTemplateOutlet],
  styles: [
    `
      :host {
        display: flex;
        flex-direction: column;
        gap: 8px;
        font-size: 13px;
        line-height: 1.45;
        color: var(--v2-sub);
        overflow-wrap: anywhere;
      }
      :host(.rt-small) { font-size: 12px; color: var(--v2-muted); }
      :host(.rt-strong) { font-size: 16px; font-weight: 600; color: var(--v2-ink); }
      p, ul, ol { margin: 0; }
      .rt-paragraph { white-space: pre-line; }
      .rt-heading { font-size: 20px; line-height: 1.25; font-weight: 600; letter-spacing: -0.4px; color: var(--v2-ink); }
      .rt-heading--small { font-size: 16px; letter-spacing: 0; }
      .rt-list { padding-left: 20px; display: flex; flex-direction: column; gap: 4px; }
      .rt-bold { font-weight: 700; }
      .rt-italic { font-style: italic; }
      .rt-underline { text-decoration: underline; }
      .rt-link { color: var(--v2-primary); text-decoration: underline; }
    `,
  ],
})
export class RichTextComponent {
  @Input({ required: true }) document: RichTextDocument | null = null;

  get blocks(): RichTextBlock[] {
    return this.document?.blocks ?? [];
  }

  align(block: RichTextBlock): string | null {
    return block.align === 'center' || block.align === 'right' ? block.align : null;
  }

  asPieces(value: unknown): Piece[] {
    return value as Piece[];
  }

  pieces(inlines: RichTextInline[] | null | undefined): Piece[] {
    const result: Piece[] = [];
    for (const inline of inlines ?? []) {
      if (inline.type === 'link') {
        // Solo https, como el portal web
        const href = (inline.href ?? '').trim();
        const safe = href.toLowerCase().startsWith('https://') ? href : null;
        result.push({ text: plain(inline.children), href: safe, bold: false, italic: false, underline: false, color: null });
      } else if (inline.type === 'text') {
        const marks = inline.marks ?? [];
        result.push({
          text: inline.text ?? '',
          href: null,
          bold: marks.includes('bold'),
          italic: marks.includes('italic'),
          underline: marks.includes('underline'),
          color: inline.color ? COLORS[inline.color] ?? null : null,
        });
      }
    }
    return result;
  }
}
