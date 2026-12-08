import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

import { TrackingApiService } from './tracking-api.service';

interface CachedPhoto {
  url: string;
  // Solo cuando no se pudo descargar y se usa la URL firmada directa.
  expiresAt: number | null;
}

// Margen para no entregar una URL firmada a punto de vencer.
const EXPIRY_MARGIN_MS = 30_000;

/**
 * Caché en memoria de las fotos de vehículo por `fileId`: la imagen es inmutable
 * por id, así que solo se pide la URL firmada cuando el id no está en caché.
 */
@Injectable({ providedIn: 'root' })
export class VehiclePhotoCacheService {
  private api = inject(TrackingApiService);
  private photos = new Map<string, CachedPhoto>();
  private loading = new Map<string, Promise<string | null>>();

  /** URL lista para `<img src>`; null si la foto no está disponible. */
  url(vehicleId: string, fileId: string): Promise<string | null> {
    const cached = this.photos.get(fileId);
    if (cached && (cached.expiresAt === null || cached.expiresAt - EXPIRY_MARGIN_MS > Date.now()))
      return Promise.resolve(cached.url);
    const pending = this.loading.get(fileId);
    if (pending) return pending;
    const request = this.load(vehicleId, fileId).finally(() => this.loading.delete(fileId));
    this.loading.set(fileId, request);
    return request;
  }

  private async load(vehicleId: string, fileId: string): Promise<string | null> {
    let link;
    try {
      link = await firstValueFrom(this.api.getVehiclePhoto(vehicleId));
    } catch {
      return null;
    }
    try {
      const url = URL.createObjectURL(await this.download(link.url));
      this.photos.set(fileId, { url, expiresAt: null });
      return url;
    } catch {
      // Sin CORS o sin red: se usa la URL firmada hasta que vence.
      const expiresAt = Date.parse(link.expiresAtUtc);
      this.photos.set(fileId, { url: link.url, expiresAt: Number.isNaN(expiresAt) ? Date.now() : expiresAt });
      return link.url;
    }
  }

  protected async download(url: string): Promise<Blob> {
    const response = await fetch(url, { cache: 'no-store' });
    if (!response.ok) throw new Error(`Photo download failed: ${response.status}`);
    return response.blob();
  }
}
