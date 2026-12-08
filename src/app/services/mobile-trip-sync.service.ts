import { Injectable, inject } from '@angular/core';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { BehaviorSubject, Subject, firstValueFrom } from 'rxjs';
import { MobileTrackingPlatform } from './mobile-tracking-platform.service';
import { environment } from '../../environments/environment';
import { captureBlockedMessage, MobileAccessRejection, mobileAccessRejection } from './application-access';
import { CustomerDecodedToken, CustomerTokenService } from './customer-token.service';
import { GpsPoint, TrackingState, TripStatus, Trip } from '../models/interfaces';
import { MobilePoint, MobileTrip } from '../models/mobile-api';

type Action = 'tracking' | 'pause' | 'resume' | 'complete' | 'cancel';
interface Operation {
  kind: 'start' | Action | 'edit' | 'delete';
  body: Record<string, unknown>;
}
interface JournalTrip {
  clientTripId: string;
  serverId?: string;
  vehicleId: string;
  revision: number;
  pointSequence: number;
  routeCount: number;
  observedAt: number;
  status: TripStatus;
  operations: Operation[];
  ack?: MobileTrip;
  local?: Trip;
  // Rechazo comercial de Mobile: la operación se conserva y la cola sigue con los demás viajes.
  held?: MobileAccessRejection & { atUtc: string };
}
interface Journal {
  version: 1;
  trips: Record<string, JournalTrip>;
}

/** Viaje que sigue en el teléfono sin sincronizar (para exportar). */
export interface PendingTripRecord {
  clientTripId: string;
  startedAt: string;
  vehicle: string;
  purpose: string;
  miles: number | null;
  notes: string;
  held: boolean;
}

/** Cola de cada cuenta: oficina, cliente y usuario; null si no es un token de cliente. */
export function journalScope(claims: Partial<CustomerDecodedToken> | null | undefined): string | null {
  if (!claims?.tenant_id || !claims.customer_id || !claims.sub || claims.actor_type !== 'CustomerPortal') return null;
  return `${claims.tenant_id}:${claims.customer_id}:${claims.sub}`;
}

const REFUSED_TRIP_MESSAGE =
  'Un recorrido no se pudo sincronizar. Sigue guardado en tu teléfono y lo intentaremos de nuevo.';

const RATE_LIMIT_WAIT_MS = 60_000;
const REFUSED_CHANGE_MESSAGE = 'El servidor no aceptó el cambio. Actualiza la lista e inténtalo de nuevo.';

/** El servidor no acepta esta operación: reintentarla ahora no sirve y no debe frenar a los demás viajes. */
function refusedByServer(error: unknown): boolean {
  return error instanceof HttpErrorResponse && [400, 404, 409, 422].includes(error.status);
}

/** Durable per-account journal. HTTP acknowledgements are persisted before an operation is removed. */
@Injectable({ providedIn: 'root' })
export class MobileTripSyncService {
  private http = inject(HttpClient);
  private tokens = inject(CustomerTokenService);
  private platform = inject(MobileTrackingPlatform);
  private mutex: Promise<unknown> = Promise.resolve();
  private flights = new Map<string, Promise<void>>();
  readonly acknowledged$ = new Subject<MobileTrip>();
  readonly pendingCount$ = new BehaviorSubject(0);
  readonly pendingTripCount$ = new BehaviorSubject(0);
  readonly error$ = new BehaviorSubject<string | null>(null);
  // Último rechazo comercial visto al sincronizar; null cuando nada queda apartado.
  readonly access$ = new BehaviorSubject<MobileAccessRejection | null>(null);
  private readonly url = `${environment.apiUrl}/mobile/trips`;

  constructor() {
    this.tokens.token$.subscribe((token) => {
      if (token) this.schedule();
      else {
        this.pendingCount$.next(0);
        this.pendingTripCount$.next(0);
        this.access$.next(null);
      }
    });
    void this.platform.onReconnect(() => this.schedule());
    void this.platform.onResume(() => this.schedule());
  }

  scope(): string {
    const scope = journalScope(this.tokens.decodeToken());
    if (!scope) throw new Error('Inicia sesion con una cuenta de cliente para sincronizar recorridos.');
    return scope;
  }
  trackingKey(): string {
    return `mobile_tracking_v1:${this.scope()}`;
  }
  private key(scope: string): string {
    return `mobile_sync_v1:${scope}`;
  }
  private exclusive<T>(job: () => Promise<T>): Promise<T> {
    const next = this.mutex.then(job, job);
    this.mutex = next.catch(() => undefined);
    return next;
  }
  private async read(scope: string): Promise<Journal> {
    const value = await this.platform.read(this.key(scope));
    if (!value) return { version: 1, trips: {} };
    const journal = JSON.parse(value) as Journal;
    if (journal.version !== 1 || !journal.trips)
      throw new Error('No se puede leer la cola de recorridos.');
    return journal;
  }
  private async save(scope: string, journal: Journal): Promise<void> {
    await this.platform.write(this.key(scope), JSON.stringify(journal));
    if (this.sameAccount(scope)) {
      this.pendingCount$.next(
        Object.values(journal.trips).reduce((n, t) => n + t.operations.length, 0)
      );
      this.pendingTripCount$.next(Object.values(journal.trips).filter((t) => t.operations.length).length);
    }
  }
  private sameAccount(scope: string): boolean {
    try {
      return this.scope() === scope;
    } catch {
      return false;
    }
  }
  private schedule(): void {
    void this.flush().catch((error) => {
      this.error$.next(error?.error?.message ?? error?.message ?? 'Sincronizacion pendiente.');
      // Tras horas sin red la cola puede pasar el límite por minuto: sigue sola al minuto
      if (error?.status === 429) setTimeout(() => this.schedule(), RATE_LIMIT_WAIT_MS);
    });
  }
  private point(p: GpsPoint, sequence: number): MobilePoint {
    return {
      sequence,
      observedAt: new Date(p.timestamp).toISOString(),
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyMeters: p.accuracy ?? 0,
      speedMetersPerSecond: p.speed !== undefined && p.speed >= 0 ? p.speed : undefined,
      altitudeMeters: p.altitude,
      heading: p.heading !== undefined && p.heading >= 0 ? p.heading : undefined,
    };
  }

  /**
   * Resolves once the immutable request is durable; being offline does not erase the trip.
   * `at`: cuándo ocurrió la acción, si no es ahora (viaje que terminó con la app cerrada).
   */
  async record(state: TrackingState, action: Action = 'tracking', at = Date.now()): Promise<void> {
    const scope = this.scope();
    await this.exclusive(async () => {
      if (!this.sameAccount(scope)) throw new Error('La cuenta cambio durante el guardado.');
      const journal = await this.read(scope);
      if (!state.tripId || !state.vehicleId || !state.routePoints.length)
        throw new Error('El recorrido necesita un vehiculo y un punto inicial.');
      let trip = journal.trips[state.tripId];
      if (!trip) {
        const first = state.routePoints[0];
        trip = {
          clientTripId: state.tripId,
          vehicleId: state.vehicleId,
          revision: 1,
          pointSequence: 0,
          routeCount: 1,
          observedAt: first.timestamp,
          status: 'InProgress',
          operations: [
            {
              kind: 'start',
              body: {
                clientTripId: state.tripId,
                vehicleId: state.vehicleId,
                purpose: state.purpose ?? 'business',
                startedAt: new Date(first.timestamp).toISOString(),
                startPoint: this.point(first, 0),
              },
            },
          ],
        };
        journal.trips[state.tripId] = trip;
      }
      if (trip.status === 'Completed' || trip.status === 'Cancelled') return;
      if (trip.status === 'InProgress') {
        let lastTime = trip.observedAt;
        const fresh = state.routePoints.slice(trip.routeCount).filter((p) => {
          if (p.timestamp < lastTime) return false;
          lastTime = p.timestamp;
          return true;
        });
        for (let offset = 0; offset < fresh.length; offset += 256) {
          const points = fresh
            .slice(offset, offset + 256)
            .map((p) => this.point(p, ++trip.pointSequence));
          trip.observedAt = Date.parse(points[points.length - 1].observedAt);
          trip.operations.push({
            kind: 'tracking',
            body: {
              sequence: ++trip.revision,
              observedAt: new Date(trip.observedAt).toISOString(),
              points,
            },
          });
        }
      }
      trip.routeCount = state.routePoints.length;
      if (action !== 'tracking') {
        if (
          (action === 'pause' && trip.status === 'Paused') ||
          (action === 'resume' && trip.status === 'InProgress')
        ) {
          await this.save(scope, journal);
          return;
        }
        trip.observedAt = Math.max(at, trip.observedAt);
        const body: Record<string, unknown> = {
          sequence: ++trip.revision,
          observedAt: new Date(trip.observedAt).toISOString(),
        };
        if (action === 'complete') body['points'] = [];
        trip.operations.push({ kind: action, body });
        trip.status =
          action === 'pause'
            ? 'Paused'
            : action === 'resume'
            ? 'InProgress'
            : action === 'complete'
            ? 'Completed'
            : 'Cancelled';
      }
      if (action === 'complete')
        trip.local = {
          id: trip.serverId ?? state.tripId,
          clientTripId: state.tripId,
          vehicleId: state.vehicleId,
          status: 'Completed',
          purpose: state.purpose ?? 'business',
          route: state.routePoints,
          startLocation: state.routePoints[0],
          endLocation: state.routePoints[state.routePoints.length - 1],
          startTime: new Date(state.startTime!).toISOString(),
          endTime: new Date(trip.observedAt).toISOString(),
          distanceMiles: state.currentDistance,
          distanceKm: state.currentDistance * 1.609344,
          durationSeconds: state.elapsedTime,
          createdAt: new Date(state.startTime!).toISOString(),
          updatedAt: new Date().toISOString(),
          estimatedAmount: null,
          syncState: 'pending',
        };
      await this.save(scope, journal);
    });
    this.schedule();
  }

  /** Editing/deleting also keeps a stable sequence and timestamp across uncertain HTTP failures. */
  async mutate(
    dto: MobileTrip,
    kind: 'edit' | 'delete',
    fields: Record<string, unknown> = {}
  ): Promise<MobileTrip | undefined> {
    const scope = this.scope();
    await this.exclusive(async () => {
      const journal = await this.read(scope);
      let trip = journal.trips[dto.clientTripId];
      if (!trip)
        trip = journal.trips[dto.clientTripId] = {
          clientTripId: dto.clientTripId,
          serverId: dto.id,
          vehicleId: dto.vehicleId,
          revision: dto.revision,
          pointSequence: dto.lastAcceptedPointSequence,
          routeCount: 0,
          observedAt: Date.parse(dto.updatedAt),
          status: dto.status,
          operations: [],
          ack: dto,
        };
      if (trip.operations.length)
        throw new Error('Sincroniza los cambios pendientes antes de editar.');
      trip.revision = dto.revision;
      trip.operations.push({
        kind,
        body: { ...fields, sequence: ++trip.revision, observedAt: new Date().toISOString() },
      });
      await this.save(scope, journal);
    });
    await this.flush();
    const pending = await this.exclusive(async () => (await this.read(scope)).trips[dto.clientTripId]);
    if (pending?.operations.length && !pending.held) throw new Error(REFUSED_CHANGE_MESSAGE);
    return this.latest(dto.clientTripId);
  }
  async latest(clientTripId: string): Promise<MobileTrip | undefined> {
    const scope = this.scope();
    return this.exclusive(async () => (await this.read(scope)).trips[clientTripId]?.ack);
  }
  async pendingTrips(): Promise<Trip[]> {
    const scope = this.scope();
    return this.exclusive(async () =>
      Object.values((await this.read(scope)).trips)
        .filter((t) => t.operations.length > 0 && t.local)
        .map((t) => t.local!)
    );
  }
  /** Lo pendiente de una cuenta (la actual por defecto); solo lee, nunca borra. */
  async pendingSnapshot(scope?: string): Promise<PendingTripRecord[]> {
    let target = scope;
    if (!target) {
      try {
        target = this.scope();
      } catch {
        return [];
      }
    }
    const key = target;
    const journal = await this.exclusive(() => this.read(key));
    return Object.values(journal.trips)
      .filter((t) => t.operations.length > 0)
      .map((t) => {
        const start = t.operations.find((op) => op.kind === 'start')?.body ?? {};
        const startedAt = t.local?.startTime ?? t.ack?.startTime ?? String(start['startedAt'] ?? '');
        return {
          clientTripId: t.clientTripId,
          startedAt: startedAt || new Date(t.observedAt).toISOString(),
          vehicle: t.ack?.vehiclePlate || t.vehicleId,
          purpose: String(t.local?.purpose ?? t.ack?.purpose ?? start['purpose'] ?? ''),
          miles: t.local?.distanceMiles ?? t.ack?.distanceMiles ?? null,
          notes: t.local?.notes ?? t.ack?.notes ?? '',
          held: !!t.held,
        };
      });
  }
  async plannedStatus(clientTripId: string): Promise<TripStatus | undefined> {
    const scope = this.scope();
    return this.exclusive(async () => (await this.read(scope)).trips[clientTripId]?.status);
  }
  flush(): Promise<void> {
    let scope: string;
    try {
      scope = this.scope();
    } catch {
      return Promise.resolve();
    }
    const existing = this.flights.get(scope);
    if (existing) return existing;
    const flight = this.drain(scope).finally(() => this.flights.delete(scope));
    this.flights.set(scope, flight);
    return flight;
  }
  private async drain(scope: string): Promise<void> {
    // Viajes apartados en esta pasada; se reintentan en la siguiente (reconexión, regreso a la app, sesión nueva).
    const skipped = new Set<string>();
    let rejection: MobileAccessRejection | null = null;
    let refused = false;
    while (this.sameAccount(scope)) {
      const next = await this.exclusive(async () => {
        const journal = await this.read(scope);
        const trip = Object.values(journal.trips).find(
          (t) => t.operations.length && !skipped.has(t.clientTripId)
        );
        await this.save(scope, journal);
        return trip
          ? { trip: structuredClone(trip), op: structuredClone(trip.operations[0]) }
          : null;
      });
      if (!next) {
        this.access$.next(rejection);
        this.error$.next(captureBlockedMessage(rejection) ?? (refused ? REFUSED_TRIP_MESSAGE : null));
        return;
      }
      if (!this.sameAccount(scope)) return;
      const { trip, op } = next;
      let response: MobileTrip | undefined;
      try {
        response = await this.send(trip, op);
      } catch (error) {
        const rejected = mobileAccessRejection(error);
        if (!rejected) {
          if (!refusedByServer(error)) throw error;
          refused = true;
          skipped.add(trip.clientTripId);
          continue;
        }
        rejection = rejected;
        skipped.add(trip.clientTripId);
        await this.hold(scope, trip.clientTripId, op, rejected);
        continue;
      }
      // Even if logout happened during HTTP, acknowledge only the original account's journal.
      await this.exclusive(async () => {
        const journal = await this.read(scope);
        const current = journal.trips[trip.clientTripId];
        if (JSON.stringify(current.operations[0]) !== JSON.stringify(op))
          throw new Error('La cola cambio inesperadamente.');
        if (response) {
          current.serverId = response.id;
          current.ack = response;
        }
        delete current.held;
        current.operations.shift();
        if (current.operations.length === 0) delete current.local;
        if (op.kind === 'delete') delete journal.trips[trip.clientTripId];
        await this.save(scope, journal);
      });
      if (response && this.sameAccount(scope)) this.acknowledged$.next(response);
    }
  }

  private async send(trip: JournalTrip, op: Operation): Promise<MobileTrip | undefined> {
    const path = `${this.url}/${encodeURIComponent(trip.serverId ?? '')}`;
    if (op.kind === 'start') return firstValueFrom(this.http.post<MobileTrip>(this.url, op.body));
    if (!trip.serverId) throw new Error('El servidor no confirmo el inicio del recorrido.');
    if (op.kind === 'delete') {
      await firstValueFrom(
        this.http.delete<void>(path, {
          params: {
            sequence: String(op.body['sequence']),
            observedAt: String(op.body['observedAt']),
          },
        })
      );
      return undefined;
    }
    if (op.kind === 'edit') return firstValueFrom(this.http.patch<MobileTrip>(path, op.body));
    if (op.kind === 'tracking') return firstValueFrom(this.http.put<MobileTrip>(`${path}/tracking`, op.body));
    return firstValueFrom(this.http.post<MobileTrip>(`${path}/${op.kind}`, op.body));
  }

  /** Marca el viaje como apartado sin quitar ni cambiar su operación. */
  private hold(scope: string, clientTripId: string, op: Operation, rejected: MobileAccessRejection): Promise<void> {
    return this.exclusive(async () => {
      const journal = await this.read(scope);
      const current = journal.trips[clientTripId];
      if (!current || JSON.stringify(current.operations[0]) !== JSON.stringify(op)) return;
      current.held = { ...rejected, atUtc: new Date().toISOString() };
      await this.save(scope, journal);
    });
  }
}
