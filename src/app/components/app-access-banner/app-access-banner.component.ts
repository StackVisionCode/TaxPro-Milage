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
    .access-banner { margin: 8px 12px; padding: 10px 12px; border-radius: 8px; font-size: 0.8125rem;
      color: var(--taxpro-text-primary); background: var(--taxpro-card-background); border: 1px solid var(--taxpro-accent); }
    .access-banner p { margin: 0 0 6px; }
    .access-banner button { padding: 6px 10px; border-radius: 6px; border: 1px solid var(--taxpro-accent);
      background: none; font-weight: 600; color: var(--taxpro-accent); }
    .access-banner .export-notice { margin: 6px 0 0; }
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
