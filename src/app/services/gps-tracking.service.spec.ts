import { TestBed } from '@angular/core/testing';
import { Preferences } from '@capacitor/preferences';
import { BehaviorSubject, firstValueFrom } from 'rxjs';
import { GpsPoint, TrackingState } from '../models/interfaces';
import { CustomerTokenService } from './customer-token.service';
import { GpsTrackingService } from './gps-tracking.service';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import { MobileTripSyncService } from './mobile-trip-sync.service';
import { TrackingApiService } from './tracking-api.service';
import { TripService } from './trip.service';
import { RecordedFix, RecorderStatus, tripRecorder } from './trip-recorder';

const KEY = 'gps-tracking-spec';
const START = Date.now() - 600_000;
/** Punto a `meters` al norte del inicio, `seconds` después de empezar. */
const point = (meters: number, seconds: number): GpsPoint => ({
  latitude: 25.76 + meters / 111_195,
  longitude: -80.19,
  accuracy: 5,
  speed: 10,
  timestamp: START + seconds * 1000,
});
const fix = (id: number, meters: number, seconds: number): RecordedFix => ({ id, ...point(meters, seconds) });

describe('GpsTrackingService with the Android recorder', () => {
  let recorded: RecordedFix[];
  let status: RecorderStatus;
  let notify: () => void;
  let record: jasmine.Spy;
  let finish: jasmine.Spy;
  let stop: jasmine.Spy;
  let token: BehaviorSubject<string | null>;

  const saved = (): TrackingState => ({
    tripId: 'trip-1',
    vehicleId: 'vehicle-1',
    purpose: 'business',
    isTracking: true,
    isPaused: false,
    routePoints: [point(0, 0)],
    startTime: START,
    activeSince: START,
    elapsedBefore: 0,
    elapsedTime: 0,
    currentDistance: 0,
    currentSpeed: 0,
    lastUpdate: START,
  });

  /** Abre la app con un viaje guardado y espera a que lo restaure. */
  async function open(state = saved()): Promise<GpsTrackingService> {
    await Preferences.set({ key: KEY, value: JSON.stringify(state) });
    const service = TestBed.inject(GpsTrackingService);
    token.next('token');
    await settled();
    return service;
  }
  const settled = () => new Promise((resolve) => setTimeout(resolve, 60));

  beforeEach(() => {
    recorded = [];
    status = { viaje: 'trip-1', activo: true, termino: 0 };
    record = jasmine.createSpy('record').and.resolveTo();
    finish = jasmine.createSpy('finishTracking').and.callFake(async (state: TrackingState) => ({ id: state.tripId }));
    token = new BehaviorSubject<string | null>(null);
    spyOn(tripRecorder, 'available').and.returnValue(true);
    spyOn(tripRecorder, 'status').and.callFake(async () => status);
    spyOn(tripRecorder, 'fixes').and.callFake(async (_trip, after) => recorded.filter((f) => f.id > after));
    spyOn(tripRecorder, 'onChange').and.callFake((listener) => (notify = listener));
    spyOn(tripRecorder, 'clear').and.resolveTo();
    stop = spyOn(tripRecorder, 'stop').and.resolveTo();
    TestBed.configureTestingModule({
      providers: [
        { provide: MobileTrackingPlatform, useValue: { onResume: async () => undefined } },
        { provide: CustomerTokenService, useValue: { token$: token } },
        { provide: TripService, useValue: { finishTracking: finish } },
        { provide: TrackingApiService, useValue: {} },
        {
          provide: MobileTripSyncService,
          useValue: { scope: () => 'account', trackingKey: () => KEY, plannedStatus: async () => 'InProgress', record },
        },
      ],
    });
    spyOn(GpsTrackingService.prototype, 'startDrivingDetection').and.resolveTo();
  });

  afterEach(async () => {
    token.next(null);
    await Preferences.remove({ key: KEY });
  });

  it('keeps going with everything recorded while the app was closed', async () => {
    recorded = [fix(1, 100, 10), fix(2, 200, 20)];
    const service = await open();
    const state = service.getCurrentState();
    expect(state.isPaused).toBeFalse();
    expect(state.routePoints.length).toBe(3);
    expect(state.currentDistance * 1609.344).toBeCloseTo(200, 0);
    expect(stop).not.toHaveBeenCalled();

    recorded.push(fix(3, 300, 30));
    notify();
    await settled();
    expect(service.getCurrentState().routePoints.length).toBe(4);
    expect(record).not.toHaveBeenCalled();
  });

  it('closes a trip that ended by itself at the time it ended', async () => {
    recorded = [fix(1, 100, 10)];
    status = { viaje: 'trip-1', activo: false, termino: START + 300_000 };
    const service = await open();
    const [state, endedAt] = finish.calls.mostRecent().args as [TrackingState, number];
    expect(endedAt).toBe(START + 300_000);
    expect(state.routePoints.length).toBe(2);
    expect(state.elapsedTime).toBe(300);
    expect(service.isTrackingActive()).toBeFalse();
    expect(tripRecorder.clear).toHaveBeenCalledWith('trip-1');
  });

  it('pauses at the last position when Android interrupted the recording', async () => {
    recorded = [fix(1, 100, 10)];
    status = { viaje: 'trip-1', activo: false, termino: 0 };
    const service = await open();
    expect(record.calls.mostRecent().args.slice(1)).toEqual(['pause', START + 10_000]);
    expect(service.getCurrentState().isPaused).toBeTrue();
    expect(service.getCurrentState().elapsedTime).toBe(10);
    expect(await firstValueFrom(service.interrupted$)).toBeTrue();
  });

  it('does not add the distance covered while paused', async () => {
    const start = spyOn(tripRecorder, 'start').and.resolveTo();
    const service = await open({ ...saved(), isPaused: true, elapsedTime: 60 });
    await service.resumeTracking();
    expect(start).toHaveBeenCalled();
    recorded = [fix(1, 5000, 500), fix(2, 5100, 510)];
    notify();
    await settled();
    expect(service.getCurrentState().routePoints.length).toBe(3);
    expect(service.getCurrentState().currentDistance * 1609.344).toBeCloseTo(100, 0);
  });

  it('goes back to pause when the recorder cannot start', async () => {
    spyOn(tripRecorder, 'start').and.rejectWith(new Error('denied'));
    const service = await open({ ...saved(), isPaused: true, elapsedTime: 60 });
    await expectAsync(service.resumeTracking()).toBeRejected();
    expect(service.getCurrentState().isPaused).toBeTrue();
  });
});
