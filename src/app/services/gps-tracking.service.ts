/**
 * TaxOffix - Servicio de GPS y Tracking MEJORADO
 * =====================================================
 * Compatible con cualquier versión de environment.ts
 */

import { Injectable, inject, NgZone } from '@angular/core';
import { BehaviorSubject, Observable, Subject, interval, Subscription } from 'rxjs';
import { takeUntil } from 'rxjs/operators';
import { Geolocation, Position } from '@capacitor/geolocation';
import { Preferences } from '@capacitor/preferences';
import { LocalNotifications } from '@capacitor/local-notifications';

import { environment } from '../../environments/environment';
import {
  GpsPoint,
  TrackingState,
  Trip,
  TripPurpose,
  FinishTripData
} from '../models/interfaces';
import { TripService } from './trip.service';
import { TrackingApiService } from './tracking-api.service';
import { MobileTripSyncService } from './mobile-trip-sync.service';
import { CustomerTokenService } from './customer-token.service';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import { tripRecorder } from './trip-recorder';
import { extendsRoute, metersBetween } from './trip-route';

const METERS_PER_MILE = 1609.344;

// Configuración por defecto (usada si no está en environment)
const DEFAULT_GPS_CONFIG = {
  updateInterval: 5000,
  minimumAccuracy: 50,
  minimumSpeedForDriving: 2.2,
  drivingDetectionSpeed: 4.2,
  stopTrackingTimeout: 300000,
  minimumStopTime: 120000,
  minimumDistance: 10,
  enableDrivingDetection: true,
  drivingDetectionTime: 30000,
};

@Injectable({
  providedIn: 'root'
})
export class GpsTrackingService {
  private tripService = inject(TripService);
  private trackingApiService = inject(TrackingApiService);
  private ngZone = inject(NgZone);
  private sync = inject(MobileTripSyncService);
  private tokens = inject(CustomerTokenService);

  // Configuración combinada (environment + defaults)
  private readonly config = {
    ...DEFAULT_GPS_CONFIG,
    ...environment.gpsConfig
  };

  // Estado del tracking
  private trackingStateSubject = new BehaviorSubject<TrackingState>({
    isTracking: false,
    isPaused: false,
    routePoints: [],
    elapsedTime: 0,
    currentDistance: 0,
    currentSpeed: 0
  });
  public trackingState$ = this.trackingStateSubject.asObservable();

  // Detección de conducción
  private drivingDetectionSubject = new BehaviorSubject<boolean>(false);
  public drivingDetected$ = this.drivingDetectionSubject.asObservable();

  // ID del watcher de posición
  private watchId: string | null = null;

  // Suscripción al timer
  private timerSubscription: Subscription | null = null;

  // Subject para detener el tracking
  private stopTracking$ = new Subject<void>();

  // Flag para indicar si está temporalmente detenido
  private isTemporarilyStopped: boolean = false;

  // Timeout para auto-stop
  private autoStopTimeout: ReturnType<typeof setTimeout> | null = null;

  // Watcher para detección de conducción
  private drivingDetectionWatchId: string | null = null;
  private drivingStartTime: number = 0;
  private consecutiveDrivingPoints: number = 0;

  // Configuración de auto-stop (puede ser modificada por el usuario)
  private autoStopMinutes: number = 5;

  // Control de logs para evitar spam
  private lastLogTime: number = 0;
  private readonly LOG_INTERVAL_MS = 10000; // Solo log cada 10 segundos máximo

  // Sync periódico con el API
  private apiSyncSubscription: Subscription | null = null;
  private readonly API_SYNC_INTERVAL_MS = 30000; // Sync cada 30 segundos

  savedTrip = {} as Trip;

  // Android cerró el servicio a mitad de un viaje: la pantalla explica cómo evitarlo.
  private interruptedSubject = new BehaviorSubject(false);
  public interrupted$ = this.interruptedSubject.asObservable();
  private draining: Promise<void> = Promise.resolve();

  private platform = inject(MobileTrackingPlatform);
  private accountScope: string|null = null;
  constructor() {
    this.tokens.token$.subscribe(token=> {
      const next=token ? this.sync.scope() : null;
      if(this.accountScope!==next) {
        // Al abrir la app no hay cuenta anterior: el servicio puede estar grabando un viaje y no se toca
        if(this.accountScope) void this.stopPositionWatcher();
        void this.stopDrivingDetection();this.stopTimer();this.stopApiSync();this.resetTrackingState();
        this.accountScope=next;
        if(next) void this.restoreTrackingState();
      }
    });
    this.loadAutoStopSetting();
    if(tripRecorder.available()) {
      tripRecorder.onChange(() => void this.collectRecorded());
      void this.platform.onResume(() => void this.collectRecorded());
    }
  }

  /**
   * Carga la configuración de auto-stop del usuario
   */
  private async loadAutoStopSetting(): Promise<void> {
    try {
      const { value } = await Preferences.get({ key: 'autoStopMinutes' });
      if (value) {
        this.autoStopMinutes = parseInt(value, 10);
      }
    } catch (error) {
      console.error('Error cargando configuración de auto-stop:', error);
    }
  }

  /**
   * Establece el tiempo de auto-stop en minutos
   */
  async setAutoStopMinutes(minutes: number): Promise<void> {
    this.autoStopMinutes = minutes;
    await Preferences.set({
      key: 'autoStopMinutes',
      value: minutes.toString()
    });
  }

  /**
   * Obtiene el tiempo de auto-stop actual
   */
  getAutoStopMinutes(): number {
    return this.autoStopMinutes;
  }

  // ===========================================
  // DETECCIÓN AUTOMÁTICA DE CONDUCCIÓN
  // ===========================================

  /**
   * Inicia la detección de conducción en segundo plano
   * Solo emite eventos cuando detecta conducción real
   */
  async startDrivingDetection(): Promise<void> {
    if (this.drivingDetectionWatchId) return;
    if (!this.config.enableDrivingDetection) return;

    try {
      await this.checkAndRequestPermissions();

      this.drivingDetectionWatchId = await Geolocation.watchPosition(
        {
          enableHighAccuracy: true,
          timeout: 10000,
          maximumAge: 5000
        },
        (position, err) => {
          if (err) {
            // Solo log de errores críticos
            return;
          }

          if (position) {
            this.ngZone.run(() => {
              this.checkIfDriving(position);
            });
          }
        }
      );
    } catch (error) {
      console.error('Error iniciando detección de conducción:', error);
    }
  }

  /**
   * Detiene la detección de conducción
   */
  async stopDrivingDetection(): Promise<void> {
    if (this.drivingDetectionWatchId) {
      await Geolocation.clearWatch({ id: this.drivingDetectionWatchId });
      this.drivingDetectionWatchId = null;
      this.drivingDetectionSubject.next(false);
      this.consecutiveDrivingPoints = 0;
    }
  }

  /**
   * Verifica si el usuario está conduciendo
   * Solo emite log cuando hay cambio de estado significativo
   */
  private checkIfDriving(position: Position): void {
    const speed = position.coords.speed || 0;
    const speedMph = speed * 2.237;
    const drivingThreshold = this.config.drivingDetectionSpeed;

    if (speed >= drivingThreshold) {
      this.consecutiveDrivingPoints++;

      if (this.consecutiveDrivingPoints === 1) {
        this.drivingStartTime = Date.now();
      }

      const drivingTime = Date.now() - this.drivingStartTime;
      const detectionTime = this.config.drivingDetectionTime;

      if (drivingTime >= detectionTime && !this.drivingDetectionSubject.value) {
        // Solo log cuando realmente detecta conducción
        this.logThrottled(`🚗 Conducción detectada (${speedMph.toFixed(0)} MPH)`);
        this.drivingDetectionSubject.next(true);
        this.sendDrivingNotification();
      }
    } else {
      // Reset sin log
      this.consecutiveDrivingPoints = 0;
      this.drivingStartTime = 0;

      if (this.drivingDetectionSubject.value) {
        this.drivingDetectionSubject.next(false);
      }
    }
  }

  /**
   * Envía notificación de conducción detectada
   */
  private async sendDrivingNotification(): Promise<void> {
    try {
      await LocalNotifications.schedule({
        notifications: [{
          title: '🚗 ¿Iniciar tracking?',
          body: 'Parece que estás conduciendo. ¿Quieres registrar este viaje?',
          id: 1,
          actionTypeId: 'DRIVING_DETECTED',
          extra: { action: 'start_tracking' }
        }]
      });
    } catch (error) {
      console.log('Notificaciones no disponibles:', error);
    }
  }

  // ===========================================
  // CONTROL DE TRACKING
  // ===========================================

  /**
   * Inicia el tracking de un nuevo recorrido
   */
  async startTracking(purpose: TripPurpose = 'business'): Promise<void> {
    const scope=this.sync.scope();
    try {
      if(!await this.checkAndRequestPermissions()) throw new Error('Se necesita permiso de ubicacion.');
      await this.stopDrivingDetection();

      const initialPosition = await this.getStartPosition();

      if (!initialPosition) {
        throw new Error('No se pudo obtener la ubicación inicial');
      }

      const startPoint = this.toPoint(initialPosition);

      const newState: TrackingState = {
        tripId: this.generateTripId(),
        purpose,
        isTracking: true,
        isPaused: false,
        routePoints: [startPoint],
        currentPosition: startPoint,
        startTime: startPoint.timestamp,
        elapsedTime: 0,
        elapsedBefore: 0,
        activeSince: Date.now(),
        currentDistance: 0,
        currentSpeed: (initialPosition.coords.speed || 0) * 2.237,
        lastUpdate: Date.now()
      };

      const vehicleId = await this.trackingApiService.vehicleForTrip();
      if(!vehicleId) throw new Error('Registra un vehiculo antes de iniciar el recorrido.');
      if(this.sync.scope()!==scope) throw new Error('La cuenta cambio durante el inicio.');
      newState.vehicleId = vehicleId;
      await this.sync.record(newState);
      if(this.sync.scope()!==scope) return;
      this.trackingStateSubject.next(newState);
      await this.saveTrackingState();
      this.isTemporarilyStopped = false;

      try {
        await this.startPositionWatcher();
      } catch (error) {
        // Sin registro de posiciones no hay viaje: no queda abierto uno vacío
        await this.cancelTracking();
        throw error;
      }
      this.startTimer();
      this.startApiSync();
      void this.askForNotifications();

      console.log('Tracking iniciado');

    } catch (error) {
      console.error('❌ Error iniciando tracking:', error);
      throw error;
    }
  }

  /**
   * Pausa el tracking actual (manual)
   */
  async pauseTracking(): Promise<void> {
    const scope=this.sync.scope();
    await this.collectRecorded();
    const currentState = this.trackingStateSubject.value;

    if (!currentState.isTracking || currentState.isPaused) {
      return;
    }

    await this.sync.record(structuredClone(currentState),'pause');
    if(this.sync.scope()!==scope) return;
    this.trackingStateSubject.next({...currentState,isPaused:true,elapsedTime:this.elapsed(currentState)});
    await this.saveTrackingState();

    this.stopPositionWatcher();
    this.stopTimer();
    this.stopApiSync();
    this.clearAutoStopTimeout();
  }

  /**
   * Reanuda el tracking pausado
   */
  async resumeTracking(): Promise<void> {
    const scope=this.sync.scope();
    const currentState = this.trackingStateSubject.value;

    if (!currentState.isTracking || !currentState.isPaused) {
      return;
    }

    await this.sync.record(structuredClone(currentState),'resume');
    if(this.sync.scope()!==scope) return;
    this.trackingStateSubject.next({...currentState,isPaused:false,elapsedBefore:currentState.elapsedTime,activeSince:Date.now(),resumed:true});
    await this.saveTrackingState();

    try {
      await this.startPositionWatcher();
    } catch (error) {
      await this.pauseTracking();
      throw error;
    }
    this.startTimer();
    this.startApiSync();

    this.isTemporarilyStopped = false;
  }

  /**
   * Detiene el tracking y finaliza el recorrido
   */
  async stopTracking(autoStopped: boolean = false, endedAt?: number): Promise<Trip | null> {
    const scope=this.sync.scope();
    // Con `endedAt` el viaje ya terminó y sus posiciones están recogidas
    if(endedAt === undefined) await this.collectRecorded();
    const currentState = this.trackingStateSubject.value;

    if (!currentState.isTracking) {
      return null;
    }

    this.stopPositionWatcher();
    this.stopTimer();
    this.stopApiSync();
    this.clearAutoStopTimeout();
    this.stopTracking$.next();

    try {
      const finalPosition = endedAt === undefined && !currentState.isPaused ? await this.getCurrentPosition() : null;

      if(this.sync.scope()!==scope) return null;
      const finalState = structuredClone(currentState);
      if(!finalState.isPaused) finalState.elapsedTime = this.elapsed(finalState, endedAt);
      if(finalPosition) this.extend(finalState, this.toPoint(finalPosition));
      const savedTrip = await this.tripService.finishTracking(finalState, endedAt);
      this.savedTrip = savedTrip;

      this.resetTrackingState();
      await this.clearSavedTrackingState();
      this.forgetRecorded(finalState.tripId);

      if (this.config.enableDrivingDetection) {
        this.startDrivingDetection();
      }

      // Solo log al finalizar con resumen
      console.log(`✅ Tracking finalizado: ${finalState.currentDistance.toFixed(2)} mi, ${finalState.routePoints.length} puntos`);

      return this.savedTrip || null;

    } catch (error) {
      console.error('❌ Error finalizando tracking:', error);
      await this.saveTrackingState();
      throw error;
    }
  }

  /**
   * Cancela el tracking sin guardar
   */
  async cancelTracking(): Promise<void> {
    const state = this.trackingStateSubject.value;
    if(state.isTracking) await this.sync.record(structuredClone(state),'cancel');
    this.stopPositionWatcher();
    this.stopTimer();
    this.stopApiSync();
    this.clearAutoStopTimeout();
    this.stopTracking$.next();
    this.resetTrackingState();
    await this.clearSavedTrackingState();
    this.forgetRecorded(state.tripId);

    if (this.config.enableDrivingDetection) {
      this.startDrivingDetection();
    }
  }

  // ===========================================
  // WATCHER DE POSICIÓN GPS
  // ===========================================

  /**
   * En el navegador mantiene la pantalla encendida durante el recorrido: al apagarse dejan de llegar
   * posiciones. En Android graba el servicio y no hace falta.
   */
  private wakeLock: { release(): Promise<void> } | null = null;
  private wakeLockWanted = false;
  private readonly onVisible = () => {
    if (document.visibilityState === 'visible' && this.wakeLockWanted) void this.acquireWakeLock();
  };
  private async acquireWakeLock(): Promise<void> {
    this.wakeLockWanted = true;
    const api = (navigator as Navigator & { wakeLock?: { request(type: 'screen'): Promise<{ release(): Promise<void> }> } }).wakeLock;
    if (!api || this.wakeLock) return;
    try {
      const lock = await api.request('screen');
      this.wakeLock = lock;
      (lock as unknown as EventTarget).addEventListener?.('release', () => {
        if (this.wakeLock === lock) this.wakeLock = null;
      });
    } catch {
      /* el sistema lo negó (batería baja, app oculta): se reintenta al volver a primer plano */
    }
  }
  private async releaseWakeLock(): Promise<void> {
    this.wakeLockWanted = false;
    const lock = this.wakeLock;
    this.wakeLock = null;
    await lock?.release().catch(() => undefined);
  }

  private async startPositionWatcher(): Promise<void> {
    if (tripRecorder.available()) {
      await tripRecorder.start(this.trackingStateSubject.value.tripId!, this.autoStopMinutes);
      return;
    }
    document.removeEventListener('visibilitychange', this.onVisible);
    document.addEventListener('visibilitychange', this.onVisible);
    void this.acquireWakeLock();
    const options = {
      enableHighAccuracy: true,
      timeout: 10000,
      maximumAge: 0
    };

    try {
      this.watchId = await Geolocation.watchPosition(options, (position, err) => {
        if (err) {
          // Solo log de errores críticos, no spam
          return;
        }

        if (position) {
          this.ngZone.run(() => {
            this.handlePositionUpdate(position);
          });
        }
      });
    } catch (error) {
      console.error('❌ Error iniciando watcher GPS:', error);
      throw error;
    }
  }

  private async stopPositionWatcher(): Promise<void> {
    document.removeEventListener('visibilitychange', this.onVisible);
    void this.releaseWakeLock();
    if (tripRecorder.available()) await tripRecorder.stop();
    if (this.watchId) {
      await Geolocation.clearWatch({ id: this.watchId });
      this.watchId = null;
    }
  }

  private toPoint(position: Position): GpsPoint {
    return {
      latitude: position.coords.latitude,
      longitude: position.coords.longitude,
      altitude: position.coords.altitude ?? undefined,
      accuracy: position.coords.accuracy ?? undefined,
      speed: position.coords.speed ?? undefined,
      heading: position.coords.heading ?? undefined,
      timestamp: position.timestamp
    };
  }

  /** Agrega el punto a la ruta de `state` si es un avance real. */
  private extend(state: TrackingState, point: GpsPoint): boolean {
    const last = state.routePoints[state.routePoints.length - 1];
    if (!last || !extendsRoute(last, point)) return false;
    state.routePoints.push(point);
    if (!state.resumed) state.currentDistance += metersBetween(last, point) / METERS_PER_MILE;
    state.resumed = false;
    return true;
  }

  /** Posición recibida en el navegador: alarga la ruta o hace correr el auto-stop. */
  private handlePositionUpdate(position: Position): void {
    const currentState = this.trackingStateSubject.value;
    if (!currentState.isTracking || currentState.isPaused) return;

    const point = this.toPoint(position);
    const state = { ...currentState, routePoints: [...currentState.routePoints] };
    const advanced = this.extend(state, point);
    if (!advanced && (point.accuracy ?? 0) > this.config.minimumAccuracy) return;

    state.currentPosition = point;
    state.currentSpeed = (point.speed ?? 0) * 2.237;
    state.lastUpdate = Date.now();
    this.trackingStateSubject.next(state);
    if (advanced) void this.saveTrackingState();

    if (advanced || state.currentSpeed >= 2) {
      this.isTemporarilyStopped = false;
      this.clearAutoStopTimeout();
    } else if (!this.isTemporarilyStopped) {
      this.isTemporarilyStopped = true;
      this.scheduleAutoStop();
    }
  }

  /** El aviso "Recorrido en curso" necesita este permiso; sin él se graba igual. */
  private async askForNotifications(): Promise<void> {
    if (!tripRecorder.available()) return;
    try {
      if ((await LocalNotifications.checkPermissions()).display === 'prompt') await LocalNotifications.requestPermissions();
    } catch {
      /* el viaje no depende del aviso */
    }
  }

  // ===========================================
  // SERVICIO DE ANDROID
  // ===========================================

  /** Recoge en orden lo que grabó el servicio y cierra el viaje si terminó solo. */
  private collectRecorded(): Promise<void> {
    if (!tripRecorder.available()) return Promise.resolve();
    this.draining = this.draining.then(async () => {
      const endedAt = await this.ngZone.run(() => this.applyRecorded());
      if (endedAt) await this.stopTracking(true, endedAt);
    }).catch((error) => console.error('Error recogiendo el recorrido grabado:', error));
    return this.draining;
  }

  dismissInterruption(): void {
    this.interruptedSubject.next(false);
  }

  /** Devuelve la hora en que el viaje terminó solo, o 0. */
  private async applyRecorded(): Promise<number> {
    const { tripId, isTracking, isPaused, recorderCursor } = this.trackingStateSubject.value;
    if (!tripId || !isTracking || isPaused) return 0;
    // Primero el estado: si acaba de terminar, sus últimas posiciones ya están grabadas
    const status = await tripRecorder.status();
    const fixes = await tripRecorder.fixes(tripId, recorderCursor ?? 0);
    const current = this.trackingStateSubject.value;
    if (current.tripId !== tripId || current.isPaused) return 0;
    const latest = fixes[fixes.length - 1];
    if (latest) {
      const state = { ...current, routePoints: [...current.routePoints] };
      for (const { id: _, ...point } of fixes) this.extend(state, point);
      const { id, ...position } = latest;
      state.recorderCursor = id;
      state.currentPosition = position;
      state.currentSpeed = (position.speed ?? 0) * 2.237;
      state.lastUpdate = Date.now();
      this.trackingStateSubject.next(state);
    }
    return status.viaje === tripId ? status.termino : 0;
  }

  /** El viaje ya está en la cola: sus posiciones sobran en la base del servicio. */
  private forgetRecorded(tripId: string | undefined): void {
    if (tripId && tripRecorder.available()) tripRecorder.clear(tripId).catch(() => undefined);
  }

  /**
   * Viaje que seguía abierto al cerrarse la app. Si el servicio lo siguió grabando, continúa; si terminó solo,
   * se cierra a esa hora; si Android lo interrumpió, queda en pausa desde la última posición.
   */
  private async restoreRecorded(saved: TrackingState): Promise<boolean> {
    const status = await tripRecorder.status();
    if (status.viaje !== saved.tripId) return false;
    this.trackingStateSubject.next(saved);
    await this.collectRecorded();
    if (status.termino) return true;
    if (status.activo) {
      this.startTimer();
      this.startApiSync();
      return true;
    }
    const state = this.trackingStateSubject.value;
    const at = state.currentPosition?.timestamp ?? Date.now();
    await this.sync.record(structuredClone(state), 'pause', at);
    this.trackingStateSubject.next({ ...state, isPaused: true, elapsedTime: this.elapsed(state, at) });
    await this.saveTrackingState();
    this.interruptedSubject.next(true);
    return true;
  }

  /**
   * Log con throttling para evitar spam en la consola
   */
  private logThrottled(message: string): void {
    const now = Date.now();
    if (now - this.lastLogTime >= this.LOG_INTERVAL_MS) {
      console.log(message);
      this.lastLogTime = now;
    }
  }

  /**
   * Programa el auto-stop después del tiempo configurado
   */
  private scheduleAutoStop(): void {
    if (this.autoStopMinutes === 0) {
      console.log('⏰ Auto-stop desactivado (modo manual)');
      return;
    }

    this.clearAutoStopTimeout();

    const timeoutMs = this.autoStopMinutes * 60 * 1000;

    console.log(`⏰ Auto-stop programado en ${this.autoStopMinutes} minutos`);

    this.autoStopTimeout = setTimeout(() => {
      if (this.isTemporarilyStopped) {
        console.log('⏰ Tiempo de auto-stop alcanzado');
        this.handleAutoStop();
      }
    }, timeoutMs);
  }

  private clearAutoStopTimeout(): void {
    if (this.autoStopTimeout) {
      clearTimeout(this.autoStopTimeout);
      this.autoStopTimeout = null;
    }
  }

  private async handleAutoStop(): Promise<void> {
    const currentState = this.trackingStateSubject.value;

    if (!currentState.isTracking) {
      return;
    }

    console.log('🚗💤 Auto-stop: Finalizando tracking automáticamente...');

    try {
      await this.stopTracking(true);
    } catch (error) {
      console.error('❌ Error en auto-stop:', error);
    }
  }

  // ===========================================
  // TIMER
  // ===========================================

  private startTimer(): void {
    this.timerSubscription = interval(1000).pipe(
      takeUntil(this.stopTracking$)
    ).subscribe(() => {
      const currentState = this.trackingStateSubject.value;

      if (currentState.isTracking && !currentState.isPaused) {
        this.trackingStateSubject.next({
          ...currentState,
          elapsedTime: this.elapsed(currentState)
        });
      }
    });
  }

  /** Segundos activos hasta `at`; sigue exacto aunque la pantalla web haya estado dormida. */
  private elapsed(state: TrackingState, at = Date.now()): number {
    if (!state.activeSince) return state.elapsedTime;
    return (state.elapsedBefore ?? 0) + Math.max(0, Math.floor((at - state.activeSince) / 1000));
  }

  private stopTimer(): void {
    if (this.timerSubscription) {
      this.timerSubscription.unsubscribe();
      this.timerSubscription = null;
    }
  }

  // ===========================================
  // SYNC PERIÓDICO CON API
  // ===========================================

  private startApiSync(): void {
    this.stopApiSync();
    this.apiSyncSubscription = interval(this.API_SYNC_INTERVAL_MS).pipe(
      takeUntil(this.stopTracking$)
    ).subscribe(() => {
      const currentState = this.trackingStateSubject.value;
      if (currentState.isTracking && !currentState.isPaused && currentState.routePoints.length > 0) {
        void this.saveTrackingState();
        this.trackingApiService.sendTripPayload(currentState).subscribe({
          error: (err) => console.error('Error en sync periódico con API:', err)
        });
      }
    });
  }

  private stopApiSync(): void {
    if (this.apiSyncSubscription) {
      this.apiSyncSubscription.unsubscribe();
      this.apiSyncSubscription = null;
    }
  }

  // ===========================================
  // UTILIDADES
  // ===========================================

  /** La primera posición ancla las millas: si llega muy imprecisa se pide otra. */
  private async getStartPosition(): Promise<Position | null> {
    const first = await this.getCurrentPosition();
    if (!first || first.coords.accuracy <= this.config.minimumAccuracy) return first;
    const second = await this.getCurrentPosition();
    return second && second.coords.accuracy < first.coords.accuracy ? second : first;
  }

  async getCurrentPosition(): Promise<Position | null> {
    try {
      const position = await Geolocation.getCurrentPosition({
        enableHighAccuracy: true,
        timeout: 10000
      });
      return position;
    } catch (error) {
      console.error('❌ Error obteniendo posición:', error);
      return null;
    }
  }

  private milesToKm(miles: number): number {
    return miles * 1.60934;
  }

  private calculateAverageSpeed(miles: number, seconds: number): number {
    if (seconds === 0) return 0;
    return (miles / seconds) * 3600;
  }

  private calculateMaxSpeed(points: GpsPoint[]): number {
    let maxSpeed = 0;

    for (const point of points) {
      if (point.speed) {
        const speedMph = point.speed * 2.237;
        if (speedMph > maxSpeed) {
          maxSpeed = speedMph;
        }
      }
    }

    return maxSpeed;
  }

  /**
   * Genera un UUID v4 único para identificar el trip.
   * Usa crypto.randomUUID() si está disponible, de lo contrario genera uno manualmente.
   */
  private generateTripId(): string {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
      return crypto.randomUUID();
    }
    // Fallback: generar UUID v4 manualmente
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      const v = c === 'x' ? r : (r & 0x3) | 0x8;
      return v.toString(16);
    });
  }

  // ===========================================
  // PERMISOS
  // ===========================================

  async checkAndRequestPermissions(): Promise<boolean> {
    try {
      let permissions = await Geolocation.checkPermissions();

      console.log('📍 Estado de permisos:', permissions.location);

      if (permissions.location !== 'granted') {
        permissions = await Geolocation.requestPermissions();

        if (permissions.location !== 'granted') {
          throw new Error('Permisos de ubicación denegados');
        }
      }

      console.log('✅ Permisos de ubicación concedidos');
      return true;

    } catch (error) {
      console.error('❌ Error con permisos:', error);
      throw error;
    }
  }

  // ===========================================
  // PERSISTENCIA
  // ===========================================

  private async saveTrackingState(): Promise<void> {
    const state = this.trackingStateSubject.value;

    await Preferences.set({
      key: this.sync.trackingKey(),
      value: JSON.stringify(state)
    });
  }

  private async restoreTrackingState(): Promise<void> {
    try {
      const scope=this.sync.scope();
      const { value } = await Preferences.get({
        key: this.sync.trackingKey()
      });

      if(this.sync.scope()!==scope) return;
      if (value) {
        const savedState: TrackingState = JSON.parse(value);
        if(savedState.tripId && ['Completed','Cancelled'].includes(await this.sync.plannedStatus(savedState.tripId) ?? '')) {
          await this.clearSavedTrackingState(); return;
        }

        if (savedState.isTracking) {
          console.log('🔄 Restaurando tracking en progreso...');

          if(this.sync.scope()!==scope) return;
          if(!savedState.isPaused && tripRecorder.available() && await this.restoreRecorded(savedState)) return;
          if(this.sync.scope()!==scope) return;
          if(!savedState.isPaused) {
            // El tiempo con la app cerrada no cuenta: la pausa es a la última hora conocida
            const at = savedState.lastUpdate ?? Date.now();
            await this.sync.record(savedState, 'pause', at);
            savedState.elapsedTime = this.elapsed(savedState, at);
          }
          if(this.sync.scope()!==scope) return;
          savedState.isPaused = true;
          this.trackingStateSubject.next(savedState);
        }
      }
    } catch (error) {
      console.error('❌ Error restaurando estado:', error);
    }
  }

  private async clearSavedTrackingState(): Promise<void> {
    await Preferences.remove({
      key: this.sync.trackingKey()
    });
  }

  async suspendForLogout(): Promise<void> {
    await this.collectRecorded();
    const state=this.trackingStateSubject.value;
    if(state.isTracking && !state.isPaused) await this.sync.record(structuredClone(state),'pause');
    if(state.isTracking) {
      this.trackingStateSubject.next({...state,isPaused:true,elapsedTime:state.isPaused?state.elapsedTime:this.elapsed(state)});
      await this.saveTrackingState();
    }
    await this.stopPositionWatcher();
    await this.stopDrivingDetection();
    this.stopTimer();this.stopApiSync();this.clearAutoStopTimeout();this.resetTrackingState();
  }

  private resetTrackingState(): void {
    this.trackingStateSubject.next({
      isTracking: false,
      isPaused: false,
      routePoints: [],
      elapsedTime: 0,
      currentDistance: 0,
      currentSpeed: 0
    });
    this.isTemporarilyStopped = false;
  }

  // ===========================================
  // GETTERS
  // ===========================================

  getCurrentState(): TrackingState {
    return this.trackingStateSubject.value;
  }

  isTrackingActive(): boolean {
    return this.trackingStateSubject.value.isTracking;
  }

  isVehicleStopped(): boolean {
    return this.isTemporarilyStopped;
  }
}
