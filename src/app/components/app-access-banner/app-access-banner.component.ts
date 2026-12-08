import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';

import { t, tCount } from '../../i18n/app-messages';
import { ApplicationAccessStore, graceBannerMessage, sessionExpiryNotice } from '../../services/application-access';
import { CustomerTokenService } from '../../services/customer-token.service';
import { MobileTripSyncService } from '../../services/mobile-trip-sync.service';
import { TripExportService } from '../../services/trip-export.service';

/** Avisos de acceso: gracia, viajes sin sincronizar (con exportar), rechazo de Mobile y fin de la sesión de 90 días. */
@Component({
  selector: 'app-access-banner',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.Eager,
  template: `
    @if (messages().length || pendingTrips() > 0) {
      <div class="access-banner" role="status">
        @for (message of messages(); track message) {
          <p>{{ message }}</p>
        }
        @if (pendingTrips() > 0) {
          <p>{{ pendingText() }}</p>
        }
        @if (pendingTrips() > 0 || grace()) {
          <button type="button" (click)="exportTrips()">{{ exportLabel() }}</button>
        }
        @if (exportNotice(); as notice) {
          <p class="export-notice">{{ notice }}</p>
        }
      </div>
    }
  `,
  styles: `
    .access-banner { display: flex; flex-direction: column; align-items: flex-start; gap: 8px; padding: 12px 14px;
      border-radius: 16px; font-size: 13px; font-weight: 500; line-height: 1.4; overflow-wrap: anywhere;
      color: var(--v2-sky-ink); background: var(--v2-sky); }
    .access-banner p { margin: 0; }
    .access-banner button { min-height: 44px; padding: 0 16px; border: 0; border-radius: 22px; background: #fff;
      font: inherit; font-weight: 600; color: var(--v2-primary); }
  `,
})
export class AppAccessBannerComponent {
  private store = inject(ApplicationAccessStore);
  private sync = inject(MobileTripSyncService);
  private tokens = inject(CustomerTokenService);
  private exporter = inject(TripExportService);

  private access = toSignal(this.store.access$, { initialValue: null });
  private syncError = toSignal(this.sync.error$, { initialValue: null });
  readonly pendingTrips = toSignal(this.sync.pendingTripCount$, { initialValue: 0 });
  readonly exportNotice = signal<string | null>(null);

  grace(): boolean {
    return this.access()?.state === 'Grace';
  }

  messages(): string[] {
    const list = [
      graceBannerMessage(this.access()),
      this.syncError(),
      sessionExpiryNotice(this.tokens.sessionExpiresAtUtc),
    ];
    return list.filter((message): message is string => !!message);
  }

  pendingText(): string {
    return tCount('sync.pending', this.pendingTrips());
  }

  exportLabel(): string {
    return t('sync.export');
  }

  async exportTrips(): Promise<void> {
    try {
      const result = await this.exporter.exportPending();
      this.exportNotice.set(result === 'empty' ? t('sync.exportEmpty') : null);
    } catch {
      this.exportNotice.set(t('sync.exportFailed'));
    }
  }
}
