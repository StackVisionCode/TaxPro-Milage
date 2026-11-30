import { TestBed } from '@angular/core/testing';
import { HttpErrorResponse } from '@angular/common/http';
import { of, throwError } from 'rxjs';
import { TrackingApiService } from './tracking-api.service';
import { VehiclePhotoCacheService } from './vehicle-photo-cache.service';

describe('VehiclePhotoCacheService', () => {
  let service: VehiclePhotoCacheService;
  let getVehiclePhoto: jasmine.Spy;
  let download: jasmine.Spy;
  let signed = 0;

  beforeEach(() => {
    signed = 0;
    getVehiclePhoto = jasmine.createSpy('getVehiclePhoto').and.callFake((vehicleId: string) =>
      of({
        fileId: 'file-' + vehicleId,
        url: `https://signed/${++signed}`,
        expiresAtUtc: new Date(Date.now() + 300_000).toISOString(),
      })
    );
    TestBed.configureTestingModule({ providers: [{ provide: TrackingApiService, useValue: { getVehiclePhoto } }] });
    service = TestBed.inject(VehiclePhotoCacheService);
    download = spyOn(service as unknown as { download: (url: string) => Promise<Blob> }, 'download').and.callFake(
      async () => new Blob(['image'], { type: 'image/webp' })
    );
  });

  afterEach(() => jasmine.clock().uninstall());

  it('asks for a url only when the file id is not cached', async () => {
    const first = await service.url('vehicle-1', 'file-1');
    const second = await service.url('vehicle-1', 'file-1');
    expect(first).toMatch(/^blob:/);
    expect(second).toBe(first);
    expect(getVehiclePhoto).toHaveBeenCalledTimes(1);
    await service.url('vehicle-1', 'file-2');
    expect(getVehiclePhoto).toHaveBeenCalledTimes(2);
  });

  it('shares one request while the same photo is loading', async () => {
    const [a, b] = await Promise.all([service.url('vehicle-1', 'file-1'), service.url('vehicle-1', 'file-1')]);
    expect(a).toBe(b);
    expect(getVehiclePhoto).toHaveBeenCalledTimes(1);
  });

  it('returns null when the photo is not available and tries again later', async () => {
    getVehiclePhoto.and.returnValue(throwError(() => new HttpErrorResponse({ status: 404 })));
    expect(await service.url('vehicle-1', 'file-1')).toBeNull();
    expect(await service.url('vehicle-1', 'file-1')).toBeNull();
    expect(getVehiclePhoto).toHaveBeenCalledTimes(2);
  });

  it('uses the signed url until it expires when the image cannot be downloaded', async () => {
    jasmine.clock().install();
    jasmine.clock().mockDate(new Date('2026-11-30T17:00:00Z'));
    download.and.rejectWith(new TypeError('Failed to fetch'));
    expect(await service.url('vehicle-1', 'file-1')).toBe('https://signed/1');
    expect(await service.url('vehicle-1', 'file-1')).toBe('https://signed/1');
    expect(getVehiclePhoto).toHaveBeenCalledTimes(1);
    jasmine.clock().mockDate(new Date('2026-11-30T17:10:00Z'));
    expect(await service.url('vehicle-1', 'file-1')).toBe('https://signed/2');
  });
});
