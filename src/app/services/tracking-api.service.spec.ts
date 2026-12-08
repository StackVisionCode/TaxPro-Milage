import { MobileTripSyncService } from './mobile-trip-sync.service';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TrackingApiService } from './tracking-api.service';
import { CustomerTokenService } from './customer-token.service';
import { environment } from '../../environments/environment';
import { Vehicle } from '../models/interfaces';
import { HttpEventType } from '@angular/common/http';

describe('TrackingApiService vehicle contract', () => {
  let service: TrackingApiService;
  let http: HttpTestingController;
  let store: Map<string, string>;
  const url = `${environment.apiUrl}/mobile/vehicles`;
  const vehicle: Vehicle = { id: 'vehicle-1', plate: 'ABC', currentMileage: 0, isDefault: true, updatedAt: '2026-11-18T00:00:00Z' };
  beforeEach(() => {
    store = new Map();
    const platform = {
      read: async (key: string) => store.get(key) ?? null,
      write: async (key: string, value: string) => void store.set(key, value),
    };
    TestBed.configureTestingModule({ providers: [{provide:MobileTripSyncService,useValue:{scope:()=>'office:customer:user'}},{provide:MobileTrackingPlatform,useValue:platform},provideHttpClient(), provideHttpClientTesting(), { provide: CustomerTokenService, useValue: {} }] });
    service = TestBed.inject(TrackingApiService);
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());
  it('creates a vehicle and sends only editable fields', () => {
    service.createVehicleProfile({ ...vehicle, customerId: 'spoof' } as Vehicle).subscribe(result => expect(result.id).toBe(vehicle.id));
    const request = http.expectOne(url);
    expect(request.request.method).toBe('POST');
    expect(request.request.body.id).toBeUndefined();
    expect(request.request.body.customerId).toBeUndefined();
    request.flush(vehicle, { status: 201, statusText: 'Created' });
  });
  it('loads all pages and selects the default from a typed response', () => {
    service.getProfileVehicle().subscribe(result => expect(result?.id).toBe('default'));
    http.expectOne(`${url}?page=1&size=100`).flush({ items: [{ ...vehicle, isDefault: false }], page: 1, hasMore: true });
    http.expectOne(`${url}?page=2&size=100`).flush({ items: [{ ...vehicle, id: 'default' }], page: 2, hasMore: false });
  });
  it('returns null for an empty list', () => {
    service.getProfileVehicle().subscribe(result => expect(result).toBeNull());
    http.expectOne(`${url}?page=1&size=100`).flush({ items: [], page: 1, hasMore: false });
  });
  it('starts a trip without signal with the last vehicle used', async () => {
    const online = service.vehicleForTrip();
    http.expectOne(`${url}?page=1&size=100`).flush({ items: [vehicle], page: 1, hasMore: false });
    expect(await online).toBe('vehicle-1');
    const offline = service.vehicleForTrip();
    http.expectOne(`${url}?page=1&size=100`).error(new ProgressEvent('error'));
    expect(await offline).toBe('vehicle-1');
  });
  it('does not guess the vehicle when the server rejects the request or none was used before', async () => {
    const unknown = service.vehicleForTrip();
    http.expectOne(`${url}?page=1&size=100`).error(new ProgressEvent('error'));
    await expectAsync(unknown).toBeRejected();
    store.set('mobile_vehicle_v1:office:customer:user', 'vehicle-1');
    const rejected = service.vehicleForTrip();
    http.expectOne(`${url}?page=1&size=100`).flush(null, { status: 403, statusText: 'Forbidden' });
    await expectAsync(rejected).toBeRejected();
  });
  it('updates and deletes using the vehicle resource route', () => {
    service.updateVehicle('vehicle-1', vehicle).subscribe();
    const update = http.expectOne(`${url}/vehicle-1`);
    expect(update.request.method).toBe('PUT');
    update.flush(vehicle);
    service.deleteVehicle('vehicle-1').subscribe();
    const remove = http.expectOne(`${url}/vehicle-1`);
    expect(remove.request.method).toBe('DELETE');
    remove.flush(null, { status: 204, statusText: 'No Content' });
  });
  it('uploads the photo to the vehicle endpoint as multipart', () => {
    const file = new File([new Uint8Array([1, 2, 3])], 'vehicle.jpg', { type: 'image/jpeg' });
    const events: HttpEventType[] = [];
    service.uploadVehiclePhoto('vehicle-1', file).subscribe((event) => events.push(event.type));
    http.expectNone(`${environment.apiUrl}/storage/files/uploads`);
    const request = http.expectOne(`${url}/vehicle-1/photo`);
    expect(request.request.method).toBe('POST');
    expect(request.request.reportProgress).toBeTrue();
    const body = request.request.body as FormData;
    expect(body instanceof FormData).toBeTrue();
    expect((body.get('file') as File).name).toBe('vehicle.jpg');
    request.flush({ fileId: 'file-2', status: 'processing' }, { status: 202, statusText: 'Accepted' });
    expect(events).toContain(HttpEventType.Response);
  });
  it('does not send photo when updating a vehicle', () => {
    service.updateVehicle('vehicle-1', { ...vehicle, photo: 'storage:legacy' } as Vehicle).subscribe();
    const update = http.expectOne(`${url}/vehicle-1`);
    expect('photo' in update.request.body).toBeFalse();
    expect(update.request.body.plate).toBe('ABC');
    update.flush(vehicle);
  });
  it('reads the signed url and removes the photo through the vehicle routes', () => {
    service.getVehiclePhoto('vehicle-1').subscribe((link) => expect(link.url).toBe('https://signed'));
    const read = http.expectOne(`${url}/vehicle-1/photo`);
    expect(read.request.method).toBe('GET');
    read.flush({ fileId: 'file-1', url: 'https://signed', expiresAtUtc: '2026-11-30T17:05:00Z' });
    service.removeVehiclePhoto('vehicle-1').subscribe();
    const remove = http.expectOne(`${url}/vehicle-1/photo`);
    expect(remove.request.method).toBe('DELETE');
    remove.flush(null, { status: 204, statusText: 'No Content' });
  });
});
