import { ChangeDetectionStrategy, Component, Input } from '@angular/core';

/**
 * Loader infinito de Taxoffix (el mismo trazo y tiempos que el splash de la web).
 *
 *   <app-infinity-loader />                      72 px, a color
 *   <app-infinity-loader [size]="32" />          para botones
 *   <app-infinity-loader [light]="true" />       blanco, para fondos azules u oscuros
 */
@Component({
  selector: 'app-infinity-loader',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <svg
      viewBox="0 0 64 32"
      [style.width.px]="size"
      [style.height.px]="size / 2"
      [class.light]="light"
      role="status"
      [attr.aria-label]="label"
    >
      <path class="il-base" [attr.d]="path" pathLength="100" />
      <path class="il-trail" [attr.d]="path" pathLength="100" />
      <path class="il-head" [attr.d]="path" pathLength="100" />
    </svg>
  `,
  styles: [
    `
      :host {
        display: inline-flex;
        line-height: 0;
      }
      svg {
        overflow: visible;
        fill: none;
        stroke-width: 3;
        stroke-linecap: round;
        stroke-linejoin: round;
      }
      .il-base {
        stroke: #057bc1;
        opacity: 0.18;
      }
      .il-trail {
        stroke: #057bc1;
        opacity: 0.55;
        stroke-dasharray: 26 74;
        animation: il-run 1.6s cubic-bezier(0.45, 0, 0.35, 1) infinite;
      }
      .il-head {
        stroke: #4dd8ff;
        stroke-dasharray: 8 92;
        filter: drop-shadow(0 0 3px rgba(77, 216, 255, 0.95));
        animation: il-run 1.6s cubic-bezier(0.45, 0, 0.35, 1) infinite;
      }
      .light .il-base {
        stroke: #fff;
        opacity: 0.28;
      }
      .light .il-trail {
        stroke: #fff;
        opacity: 0.6;
      }
      .light .il-head {
        stroke: #fff;
        filter: drop-shadow(0 0 3px rgba(255, 255, 255, 0.8));
      }
      @keyframes il-run {
        from {
          stroke-dashoffset: 0;
        }
        to {
          stroke-dashoffset: -100;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .il-trail,
        .il-head {
          animation: none;
          stroke-dasharray: 100 0;
          opacity: 0.7;
        }
      }
    `,
  ],
})
export class InfinityLoaderComponent {
  @Input() size = 72;
  @Input() light = false;
  @Input() label = 'Cargando';

  readonly path =
    'M32 16 C24 4 14 4 10 4 C5 4 2 9 2 16 C2 23 5 28 10 28 C14 28 24 28 32 16 C40 4 50 4 54 4 C59 4 62 9 62 16 C62 23 59 28 54 28 C50 28 40 28 32 16 Z';
}
