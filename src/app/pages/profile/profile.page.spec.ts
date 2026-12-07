import { provideZoneChangeDetection } from '@angular/core';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { HttpErrorResponse, HttpResponse } from '@angular/common/http';
import { provideRouter } from '@angular/router';
import { ActionSheetController, AlertController, LoadingController, ToastController } from '@ionic/angular';
import { BehaviorSubject, of, throwError } from 'rxjs';

import { ProfilePage } from './profile.page';
import { Vehicle, VehiclePhotoState } from '../../models/interfaces';
import { setAppLanguage } from '../../i18n/app-messages';
import { CustomerAuthService } from '../../services/customer-auth.service';
import { CustomerTokenService } from '../../services/customer-token.service';
import { GpsTrackingService } from '../../services/gps-tracking.service';
import { TrackingApiService } from '../../services/tracking-api.service';
import { TripService } from '../../services/trip.service';
import { VehiclePhotoCacheService } from '../../services/vehicle-photo-cache.service';
import { VehiclePhotoPickerService } from '../../services/vehicle-photo-picker.service';

type Button = { text?: string; role?: string; handler?: (data?: unknown) => unknown };
type PageInternals = { wait: (ms: number) => Promise<void>; isOnline: () => Promise<boolean> };

const photo = (fileId: string | null, status: VehiclePhotoState['status'], failureCode: VehiclePhotoState['failureCode'] = null) => ({
  fileId,
  status,
  failureCode,
  updatedAt: '2026-11-30T17:00:00Z',
});

// Imagen válida de 1 px: una URL rota dispararía (error) y la tarjeta volvería al icono.
const pixel = (id: string) => 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7#' + id;

const vehicle = (over: Partial<Vehicle> = {}): Vehicle => ({
  id: 'vehicle-1',
  plate: 'ABC123',
  currentMileage: 0,
  isDefault: true,
  updatedAt: '2026-11-30T17:00:00Z',
  vehiclePhoto: photo('file-1', 'ready'),
  ...over,
});

describe('ProfilePage vehicle photo', () => {
  let fixture: ComponentFixture<ProfilePage>;
  let page: ProfilePage;
  let vehicles: Vehicle[];
  let api: jasmine.SpyObj<TrackingApiService>;
  let picker: { pick: jasmine.Spy };
  let cache: { url: jasmine.Spy };
  let toasts: string[];
  let sheets: { header?: string; buttons: Button[] }[];
  let alerts: { header?: string; buttons: Button[] }[];
  let wait: jasmine.Spy;
  let online: jasmine.Spy;
  const file = new File([new Uint8Array([255, 216, 255])], 'vehicle.jpg', { type: 'image/jpeg' });
  const accepted = () => of(new HttpResponse({ status: 202, body: { fileId: 'file-2', status: 'processing' as const } }));

  const settle = async () => {
    for (let i = 0; i < 20; i++) await Promise.resolve();
    await fixture.whenStable();
  };

  const init = async () => {
    fixture = TestBed.createComponent(ProfilePage);
    page = fixture.componentInstance;
    const internals = page as unknown as PageInternals;
    wait = spyOn(internals, 'wait').and.resolveTo();
    online = spyOn(internals, 'isOnline').and.resolveTo(true);
    fixture.detectChanges();
    // ngOnInit carga Preferences (import dinámico en web) antes de pedir los vehículos.
    for (let i = 0; i < 200 && api.getVehicles.calls.count() === 0; i++)
      await new Promise((resolve) => setTimeout(resolve, 5));
    await settle();
    fixture.detectChanges();
  };

  beforeEach(() => {
    setAppLanguage('en');
    localStorage.setItem('CapacitorStorage.language', 'en');
    vehicles = [vehicle()];
    toasts = [];
    sheets = [];
    alerts = [];
    api = jasmine.createSpyObj<TrackingApiService>('TrackingApiService', [
      'getVehicles',
      'getVehicle',
      'uploadVehiclePhoto',
      'removeVehiclePhoto',
      'vehiclePhotoUrl',
      'createVehicleProfile',
      'updateVehicle',
      'deleteVehicle',
    ]);
    api.getVehicles.and.callFake(() => of(vehicles));
    api.getVehicle.and.returnValue(of(vehicle({ vehiclePhoto: photo('file-1', 'processing') })));
    api.uploadVehiclePhoto.and.callFake(accepted);
    api.removeVehiclePhoto.and.returnValue(of(undefined));
    api.vehiclePhotoUrl.and.resolveTo(pixel('legacy'));
    picker = { pick: jasmine.createSpy('pick').and.resolveTo(file) };
    cache = { url: jasmine.createSpy('url').and.callFake(async (_vehicleId: string, fileId: string) => pixel(fileId)) };
    const present = async () => undefined;
    TestBed.configureTestingModule({
      imports: [ProfilePage],
      providers: [
        // Igual que main.ts: la app corre con zone.js.
        provideZoneChangeDetection(),
        provideRouter([]),
        {
          provide: CustomerAuthService,
          useValue: {
            currentCustomer$: of(null),
            currentCustomerSubject: new BehaviorSubject(null),
            getMyCustomerContact: () => of({}),
            checkBiometricAvailability: async () => null,
            isBiometricLoginEnabled: async () => false,
          },
        },
        { provide: GpsTrackingService, useValue: {} },
        { provide: CustomerTokenService, useValue: {} },
        { provide: TripService, useValue: { getMileageConfiguration: () => of({ mileageRate: null, currency: null }) } },
        { provide: TrackingApiService, useValue: api },
        { provide: VehiclePhotoCacheService, useValue: cache },
        { provide: VehiclePhotoPickerService, useValue: picker },
        {
          provide: ToastController,
          useValue: { create: async (o: { message: string }) => (toasts.push(o.message), { present }) },
        },
        {
          provide: ActionSheetController,
          useValue: { create: async (o: { header?: string; buttons: Button[] }) => (sheets.push(o), { present }) },
        },
        {
          provide: AlertController,
          useValue: { create: async (o: { header?: string; buttons: Button[] }) => (alerts.push(o), { present }) },
        },
        { provide: LoadingController, useValue: { create: async () => ({ present, dismiss: present }) } },
      ],
    });
  });

  afterEach(() => {
    setAppLanguage('en');
    localStorage.removeItem('CapacitorStorage.language');
  });

  it('keeps the previous photo while the new one is verifying', async () => {
    await init();
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-1'));
    wait.and.returnValue(new Promise<void>(() => undefined));
    void page.uploadVehiclePhoto(vehicles[0], file);
    await settle();
    fixture.detectChanges();
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-1'));
    expect(page.photoStatusText(vehicles[0])).toBe('Verifying photo…');
    expect(fixture.nativeElement.querySelector('[aria-live="polite"]').textContent).toContain('Verifying photo…');
  });

  it('shows the new photo when the verification finishes', async () => {
    await init();
    api.getVehicle.and.returnValues(
      of(vehicle({ vehiclePhoto: photo('file-1', 'processing') })),
      of(vehicle({ vehiclePhoto: photo('file-2', 'ready') }))
    );
    await page.uploadVehiclePhoto(vehicles[0], file);
    expect(api.getVehicle).toHaveBeenCalledTimes(2);
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-2'));
    expect(page.photoStatusText(vehicles[0])).toBeNull();
    expect(toasts).toContain('Vehicle photo updated.');
  });

  it('polls at most four times after an upload', async () => {
    await init();
    await page.uploadVehiclePhoto(vehicles[0], file);
    expect(api.getVehicle).toHaveBeenCalledTimes(4);
    expect(wait.calls.allArgs()).toEqual([[3000], [6000], [12000], [24000]]);
    expect(page.photoStatusText(vehicles[0])).toBe('Verifying photo…');
  });

  it('shows the message of the error code', async () => {
    await init();
    api.uploadVehiclePhoto.and.returnValue(
      throwError(
        () =>
          new HttpErrorResponse({ status: 413, error: { code: 'Vehicle.Photo.TooLarge', params: { maxBytes: 8388608 } } })
      )
    );
    await page.uploadVehiclePhoto(vehicles[0], file);
    expect(toasts).toContain('This photo is too large. The maximum size is 8 MB.');
    expect(page.photoStatusText(vehicles[0])).toBeNull();
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-1'));
  });

  it('offers retry without reopening the camera', async () => {
    await init();
    api.uploadVehiclePhoto.and.returnValue(throwError(() => new HttpErrorResponse({ status: 0 })));
    await page.startVehiclePhoto(vehicles[0], 'camera');
    expect(api.uploadVehiclePhoto).toHaveBeenCalledTimes(2);
    expect(wait).toHaveBeenCalledWith(5000);
    expect(page.photoStatusText(vehicles[0])).toBe('The upload was interrupted. Check your connection and retry.');
    fixture.detectChanges();
    const retry = fixture.nativeElement.querySelector('.photo-retry') as HTMLElement;
    expect(retry.textContent?.trim()).toBe('Retry');

    api.uploadVehiclePhoto.and.callFake(accepted);
    api.getVehicle.and.returnValue(of(vehicle({ vehiclePhoto: photo('file-2', 'ready') })));
    await page.retryVehiclePhoto(vehicles[0]);
    expect(api.uploadVehiclePhoto).toHaveBeenCalledTimes(3);
    expect(api.uploadVehiclePhoto.calls.mostRecent().args[1]).toBe(file);
    expect(picker.pick).toHaveBeenCalledTimes(1);
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-2'));
  });

  it('shows the reason of a failed verification and keeps the previous photo', async () => {
    vehicles = [vehicle({ vehiclePhoto: photo('file-1', 'failed', 'infected') })];
    await init();
    expect(page.photoSrc(vehicles[0])).toBe(pixel('file-1'));
    expect(page.photoStatusText(vehicles[0])).toBe("This photo didn't pass the security check. Choose another one.");
  });

  it('shows a photo under review', async () => {
    vehicles = [vehicle({ vehiclePhoto: photo(null, 'in_review') })];
    await init();
    expect(page.photoStatusText(vehicles[0])).toBe('Photo under review.');
    expect(cache.url).not.toHaveBeenCalled();
  });

  it('keeps showing a legacy photo when there is no new one', async () => {
    vehicles = [vehicle({ photo: 'storage:legacy', vehiclePhoto: null })];
    await init();
    expect(api.vehiclePhotoUrl).toHaveBeenCalledWith('storage:legacy');
    expect(page.photoSrc(vehicles[0])).toBe(pixel('legacy'));
  });

  it('photo control is a button with the plate in its name', async () => {
    vehicles = [vehicle(), vehicle({ id: 'vehicle-2', plate: 'XYZ789', isDefault: false, vehiclePhoto: null })];
    await init();
    const buttons = fixture.nativeElement.querySelectorAll('.vehicle-photo') as NodeListOf<HTMLElement>;
    expect(buttons.length).toBe(2);
    expect(buttons[0].tagName).toBe('BUTTON');
    expect(buttons[0].getAttribute('aria-label')).toBe('Change photo of vehicle ABC123');
    expect(buttons[1].getAttribute('aria-label')).toBe('Add a photo to vehicle XYZ789');
    expect(buttons[0].querySelector('img')?.getAttribute('alt')).toBe('Photo of vehicle ABC123');
  });

  it('does not open the sheet when offline', async () => {
    await init();
    online.and.resolveTo(false);
    await page.changeVehiclePhoto(vehicles[0]);
    expect(sheets.length).toBe(0);
    expect(toasts).toContain("You're offline. Connect to change the photo.");
  });

  it('offers to remove the photo only when there is one', async () => {
    vehicles = [vehicle(), vehicle({ id: 'vehicle-2', plate: 'XYZ789', vehiclePhoto: null })];
    await init();
    await page.changeVehiclePhoto(vehicles[0]);
    await page.changeVehiclePhoto(vehicles[1]);
    expect(sheets[0].buttons.map((b) => b.text)).toEqual(['Take photo', 'Choose from gallery', 'Remove photo', 'Cancel']);
    expect(sheets[1].buttons.map((b) => b.text)).toEqual(['Take photo', 'Choose from gallery', 'Cancel']);
  });

  it('removes the photo after confirming', async () => {
    await init();
    await page.removeVehiclePhoto(vehicles[0]);
    expect(alerts[0].header).toBe("Remove this vehicle's photo?");
    expect(api.removeVehiclePhoto).not.toHaveBeenCalled();
    await alerts[0].buttons.find((b) => b.role === 'destructive')!.handler!();
    await settle();
    expect(api.removeVehiclePhoto).toHaveBeenCalledWith('vehicle-1');
    expect(page.photoSrc(vehicles[0])).toBeNull();
    expect(toasts).toContain('Vehicle photo removed.');
  });

  it('disables adding a vehicle at the limit of ten', async () => {
    vehicles = Array.from({ length: 10 }, (_, i) => vehicle({ id: `vehicle-${i}`, plate: `P${i}`, vehiclePhoto: null }));
    await init();
    const add = fixture.nativeElement.querySelector('.add-vehicle') as HTMLElement & { disabled: boolean };
    expect(add.disabled).toBeTrue();
    expect(fixture.nativeElement.textContent).toContain("You've reached the limit of 10 vehicles.");
  });

  it('explains the limit when the server refuses a new vehicle', async () => {
    await init();
    api.createVehicleProfile.and.returnValue(
      throwError(() => new HttpErrorResponse({ status: 409, error: { code: 'Vehicle.LimitReached', params: { max: 10 } } }))
    );
    await page.addVehicle();
    alerts[0].buttons[1].handler!({ plate: 'new1' });
    await settle();
    expect(api.createVehicleProfile.calls.mostRecent().args[0]).not.toEqual(jasmine.objectContaining({ photo: jasmine.anything() }));
    expect(toasts).toContain("You've reached the limit of 10 vehicles.");
  });
});
