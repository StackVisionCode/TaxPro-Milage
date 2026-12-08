import { Injectable, inject } from '@angular/core';
import { HttpClient, HttpErrorResponse, HttpEvent } from '@angular/common/http';
import { Observable, from, EMPTY, TimeoutError, firstValueFrom } from 'rxjs';
import { expand, map, reduce, timeout } from 'rxjs/operators';

import { environment } from '../../environments/environment';
import {
  TrackingState,
  Vehicle,
  VehicleInput,
  VehiclePage,
  IPersonalData,
  VehiclePhotoLink,
  VehiclePhotoUploadResult,
} from '../models/interfaces';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import { MobileTripSyncService } from './mobile-trip-sync.service';

@Injectable({
  providedIn: 'root',
})
export class TrackingApiService {
  private http = inject(HttpClient);
  private sync = inject(MobileTripSyncService);
  private platform = inject(MobileTrackingPlatform);

  urlVehicle: string = environment.apiUrl + environment.endpoints.profileVehicle;
  urlGetVehicle: string = environment.apiUrl + environment.endpoints.getProfileVehicle;

  dataVehicle = '';

  sendTripPayload(state: TrackingState): Observable<void> {
    return from(this.sync.record(structuredClone(state)));
  }

  createVehicleProfile(payload: VehicleInput): Observable<Vehicle> {
    return this.http.post<Vehicle>(this.urlVehicle, this.vehicleBody(payload));
  }

  getVehicles(): Observable<Vehicle[]> {
    const page = (number: number) =>
      this.http.get<VehiclePage>(this.urlVehicle, {
        params: { page: number, size: 100 },
      });
    return page(1).pipe(
      expand((result) => (result.hasMore ? page(result.page + 1) : EMPTY)),
      reduce((vehicles, result) => [...vehicles, ...result.items], [] as Vehicle[])
    );
  }

  getVehicle(id: string): Observable<Vehicle> {
    return this.http.get<Vehicle>(`${this.urlVehicle}/${encodeURIComponent(id)}`);
  }

  updateVehicle(id: string, payload: VehicleInput): Observable<Vehicle> {
    return this.http.put<Vehicle>(
      `${this.urlVehicle}/${encodeURIComponent(id)}`,
      this.vehicleBody(payload)
    );
  }

  deleteVehicle(id: string): Observable<void> {
    return this.http.delete<void>(`${this.urlVehicle}/${encodeURIComponent(id)}`);
  }

  getProfileVehicle(_data?: IPersonalData): Observable<Vehicle | null> {
    return this.getVehicles().pipe(
      map((vehicles) => vehicles.find((vehicle) => vehicle.isDefault) ?? vehicles[0] ?? null)
    );
  }

  /** Vehículo para iniciar un viaje; sin respuesta del servidor, el último que se usó en esta cuenta. */
  async vehicleForTrip(): Promise<string | null> {
    const key = `mobile_vehicle_v1:${this.sync.scope()}`;
    try {
      const vehicle = await firstValueFrom(this.getProfileVehicle().pipe(timeout(5000)));
      if (vehicle?.id) await this.platform.write(key, vehicle.id);
      return vehicle?.id ?? null;
    } catch (error) {
      const unreachable =
        error instanceof TimeoutError ||
        (error instanceof HttpErrorResponse && (error.status === 0 || error.status >= 500));
      const saved = unreachable ? await this.platform.read(key) : null;
      if (!saved) throw error;
      return saved;
    }
  }

  /** Sube la foto a Mobile (multipart, campo `file`); emite el progreso y el 202. */
  uploadVehiclePhoto(vehicleId: string, file: File): Observable<HttpEvent<VehiclePhotoUploadResult>> {
    const form = new FormData();
    form.append('file', file, file.name);
    return this.http.post<VehiclePhotoUploadResult>(this.photoUrl(vehicleId), form, {
      reportProgress: true,
      observe: 'events',
    });
  }

  /** URL firmada (~5 min) de la foto vigente. */
  getVehiclePhoto(vehicleId: string): Observable<VehiclePhotoLink> {
    return this.http.get<VehiclePhotoLink>(this.photoUrl(vehicleId));
  }

  removeVehiclePhoto(vehicleId: string): Observable<void> {
    return this.http.delete<void>(this.photoUrl(vehicleId));
  }

  // Solo para la foto heredada (`photo = storage:…` sin `vehiclePhoto`).
  async vehiclePhotoUrl(photo: string): Promise<string> {
    if (!photo.startsWith('storage:')) return photo;
    const result = await firstValueFrom(this.http.post<{downloadUrl: string}>(environment.apiUrl + '/storage/files/' + encodeURIComponent(photo.slice(8)) + '/download-url', {}));
    return result.downloadUrl;
  }

  private photoUrl(vehicleId: string): string {
    return `${this.urlVehicle}/${encodeURIComponent(vehicleId)}/photo`;
  }

  // Nunca envía `photo`: el campo heredado no se toca desde la app nueva.
  private vehicleBody(vehicle: VehicleInput): VehicleInput {
    const { plate, make, model, year, color, currentMileage, isDefault } = vehicle;
    return { plate, make, model, year, color, currentMileage, isDefault };
  }
}
