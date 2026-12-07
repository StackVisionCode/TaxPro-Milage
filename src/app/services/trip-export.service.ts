import { inject, Injectable } from '@angular/core';
import { Capacitor } from '@capacitor/core';
import { Share } from '@capacitor/share';

import { t } from '../i18n/app-messages';
import { MobileTripSyncService, PendingTripRecord } from './mobile-trip-sync.service';

export type TripExportResult = 'shared' | 'downloaded' | 'empty';

/** Exporta a CSV los viajes que siguen en el teléfono sin sincronizar; solo lee la cola. */
@Injectable({ providedIn: 'root' })
export class TripExportService {
  private sync = inject(MobileTripSyncService);

  /** Sin `scope`, la cuenta de la sesión actual; con `scope`, la de una sesión ya cerrada. */
  async exportPending(scope?: string): Promise<TripExportResult> {
    const trips = await this.sync.pendingSnapshot(scope);
    if (!trips.length) return 'empty';
    return this.deliver(this.fileName(), this.buildCsv(trips));
  }

  buildCsv(trips: PendingTripRecord[]): string {
    const header = [t('export.date'), t('export.vehicle'), t('export.purpose'), t('export.miles'), t('export.notes')];
    const rows = trips.map((trip) => [
      localDate(new Date(trip.startedAt)),
      trip.vehicle,
      trip.purpose,
      trip.miles == null ? '' : trip.miles.toFixed(2),
      trip.notes,
    ]);
    return [header, ...rows].map((row) => row.map(csvCell).join(',')).join('\r\n');
  }

  fileName(now: Date = new Date()): string {
    return `taxoffix-trips-${localDate(now)}.csv`;
  }

  /**
   * Teléfono: hoja de compartir del sistema con el CSV como texto (sin Filesystem no hay archivo adjunto).
   * Navegador: descarga del archivo.
   */
  async deliver(fileName: string, csv: string): Promise<'shared' | 'downloaded'> {
    if (Capacitor.isNativePlatform()) {
      await Share.share({ title: fileName, text: csv, dialogTitle: t('sync.export') });
      return 'shared';
    }
    const url = URL.createObjectURL(new Blob([`﻿${csv}`], { type: 'text/csv;charset=utf-8' }));
    const link = document.createElement('a');
    link.href = url;
    link.download = fileName;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 0);
    return 'downloaded';
  }
}

function localDate(date: Date): string {
  if (Number.isNaN(date.getTime())) return '';
  const pad = (value: number) => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

/** Comillas RFC 4180 y sin fórmulas de hoja de cálculo. */
function csvCell(value: string): string {
  const safe = /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
  return /[",\r\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}
