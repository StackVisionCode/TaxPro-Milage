import { HttpClient, HttpHeaders, HttpParams } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { firstValueFrom } from 'rxjs';

import { environment } from '../../../environments/environment';
import { IMeResponse } from '../../models/customer-login.interface';
import { CustomerAuthService } from '../../services/customer-auth.service';
import { CustomerTokenService } from '../../services/customer-token.service';
import { CalendarFormat, DEFAULT_ZONE, addDays, rangeUtc, todayKey, validZone } from './calendar-dates';
import {
  PortalAccess,
  UNKNOWN_ACCESS,
  accessState,
  buildEntries,
  errorStatus,
  hasPassed,
  hasPermission,
  nextEvent,
} from './calendar.logic';
import {
  BookingOptions,
  BookingSlot,
  CalendarMeeting,
  DatedTask,
  LIMITS,
  NextEvent,
  PortalAppointment,
  REASON_NO_PREPARER,
  RsvpChoice,
  STATUS_CANCELLED,
  SearchResult,
  SearchStatus,
  UnavailableReason,
  isCancelled,
  isPending,
  normalizeAppointment,
  normalizeBookingOptions,
} from './calendar.models';

const PATHS = {
  appointments: '/calendar/portal/appointments',
  search: '/calendar/portal/appointments/search',
  options: '/calendar/portal/booking/options',
  slots: '/calendar/portal/booking/slots',
  bookings: '/calendar/portal/bookings',
  access: '/auth/me/access',
  officeProfile: '/tenants/current/client-profile',
  meetings: '/communication/meetings',
  requests: '/tasks/portal/client-requests',
  forms: '/tasks/portal/forms',
} as const;

interface AccessResponse {
  effectivePermissions?: string[] | null;
  modules?: string[] | null;
}

interface OfficeProfile {
  timeZoneId?: string | null;
  bookingUrl?: string | null;
}

/** El backend puede paginar (`{ items }`) o devolver el arreglo crudo. */
function itemsOf<T>(body: T[] | { items?: T[] | null } | null | undefined): T[] {
  if (Array.isArray(body)) return body;
  return body?.items ?? [];
}

/**
 * Calendario del portal del cliente (`/calendar/portal`): citas con la oficina, reuniones y vencimientos, y la
 * reserva en línea. El cliente sale del token: nunca viaja su id. Todo se muestra en la zona de la oficina.
 */
@Injectable({ providedIn: 'root' })
export class CalendarService {
  private http = inject(HttpClient);
  private tokens = inject(CustomerTokenService);
  private auth = inject(CustomerAuthService);

  /** `prepare()` ya terminó al menos una vez para la sesión actual. */
  readonly accessReady = signal(false);
  /** Zona IANA de la oficina (`tenant.defaultTimeZoneId`); `Etc/UTC` si falta o no es válida. */
  readonly timeZone = signal(DEFAULT_ZONE);
  /** Citas del último rango pedido con `load()`. */
  readonly appointments = signal<PortalAppointment[]>([]);
  readonly bookingOptions = signal<BookingOptions | null>(null);
  /** Enlace de reserva externo del perfil de la oficina, ya validado como http(s). */
  readonly officeBookingUrl = signal<string | null>(null);

  private readonly access = signal<PortalAccess>(UNKNOWN_ACCESS);
  /** El backend contestó 403 aunque el acceso decía que sí. */
  private readonly forbidden = signal(false);
  private readonly meetings = signal<CalendarMeeting[]>([]);
  private readonly requests = signal<DatedTask[]>([]);
  private readonly forms = signal<DatedTask[]>([]);

  /** Cita recién reservada que el calendario debe abrir al volver de la reserva. */
  private bookedAppointment: PortalAppointment | null = null;
  private preparedIdentity: string | null = null;
  private zoneConfirmed = false;
  private preparing: Promise<void> | null = null;
  private sourcesLoadedAt = 0;
  private generation = 0;

  /** null = disponible; si no, por qué (plan de la oficina o permiso). */
  readonly unavailable = computed<UnavailableReason | null>(() => {
    const state = accessState(this.access(), 'planner', ['calendar.portal.read']);
    return state ?? (this.forbidden() ? 'plan' : null);
  });
  /** Puede reservar, cancelar y mover sus citas (`planner` + `calendar.portal.book`). */
  readonly canBook = computed(() => accessState(this.access(), 'planner', ['calendar.portal.book']) === null);
  /** Puede entrar a reuniones (módulo `meetings` + `communication.meeting.join`). */
  readonly canUseMeetings = computed(() => accessState(this.access(), 'meetings', ['communication.meeting.join']) === null);
  readonly format = computed(() => new CalendarFormat(this.timeZone()));
  /** Citas + reuniones + vencimientos, con la misma mezcla y el mismo orden que el portal web. */
  readonly entries = computed(() =>
    buildEntries(this.appointments(), this.canUseMeetings() ? this.meetings() : [], this.requests(), this.forms())
  );
  /** La oficina reserva en línea desde el portal y este cliente puede hacerlo. */
  readonly internalBooking = computed(() => this.canBook() && this.bookingOptions()?.enabled === true);
  /** Enlace externo de reserva: solo cuando no hay reserva interna. */
  readonly externalBookingUrl = computed(() => (this.internalBooking() ? null : this.officeBookingUrl()));
  /** La oficina reserva en línea pero nadie tiene horario para este cliente: se dice, no se esconde. */
  readonly bookingNotOpen = computed(
    () => this.canBook() && this.bookingOptions()?.reason === REASON_NO_PREPARER && !this.externalBookingUrl()
  );

  private url(path: string): string {
    return `${environment.apiUrl}${path}`;
  }

  private appointmentUrl(id: string, action?: string): string {
    return this.url(`${PATHS.appointments}/${encodeURIComponent(id)}${action ? `/${action}` : ''}`);
  }

  private identity(): string | null {
    const c = this.tokens.decodeToken();
    return c ? `${c.tenant_id}:${c.customer_id ?? ''}:${c.sub}` : null;
  }

  /** Otra cuenta (o cierre de sesión): nada de la anterior puede quedar a la vista. */
  private reset() {
    this.preparing = null;
    this.preparedIdentity = null;
    this.zoneConfirmed = false;
    this.sourcesLoadedAt = 0;
    this.generation++;
    this.accessReady.set(false);
    this.access.set(UNKNOWN_ACCESS);
    this.forbidden.set(false);
    this.timeZone.set(DEFAULT_ZONE);
    this.appointments.set([]);
    this.meetings.set([]);
    this.requests.set([]);
    this.forms.set([]);
    this.bookingOptions.set(null);
    this.officeBookingUrl.set(null);
    this.bookedAppointment = null;
  }

  private async tryGet<T>(path: string, params?: Record<string, string>): Promise<T | null> {
    try {
      return await firstValueFrom(this.http.get<T>(this.url(path), { params }));
    } catch {
      return null;
    }
  }

  // ---- Acceso y zona ----

  /**
   * Carga el acceso (permisos y módulos), la zona de la oficina y su enlace de reserva. No lanza: si algo
   * falla queda el respaldo (sin bloquear la pantalla) y se reintenta en la siguiente llamada.
   */
  async prepare(): Promise<void> {
    const owner = this.identity();
    if (this.preparedIdentity !== null && this.preparedIdentity !== owner) this.reset();
    if (this.accessReady() && this.zoneConfirmed && this.preparedIdentity === owner) return;
    if (!this.preparing) {
      const task = this.loadAccess(owner).finally(() => {
        if (this.preparing === task) this.preparing = null;
      });
      this.preparing = task;
    }
    return this.preparing;
  }

  private async loadAccess(owner: string | null) {
    const [bootstrap, me, office] = await Promise.all([
      this.tryGet<AccessResponse>(PATHS.access),
      this.tryGet<IMeResponse>(environment.endpoints.userProfile),
      this.tryGet<OfficeProfile>(PATHS.officeProfile),
    ]);
    if (this.identity() !== owner) return;

    // Permisos efectivos del bootstrap; si no contestó, los del perfil de sesión (mismo respaldo que el web).
    const cached = this.auth.currentCustomerSubject.value;
    const permissions = bootstrap?.effectivePermissions ?? me?.permissions ?? cached?.permissions ?? null;
    const previous = this.access();
    this.access.set({
      permissions: permissions ? new Set(permissions) : previous.permissions,
      modules: bootstrap?.modules ? new Set(bootstrap.modules) : previous.modules,
    });
    if (bootstrap) this.forbidden.set(false);

    // Zona de negocio: la de la oficina. El perfil público de la oficina trae la misma y sirve de respaldo.
    const zone = [me?.tenant?.defaultTimeZoneId, cached?.tenant?.defaultTimeZoneId, office?.timeZoneId].find((z) => !!z);
    if (zone) {
      this.timeZone.set(validZone(zone));
      this.zoneConfirmed = true;
    } else if (me) {
      this.timeZone.set(DEFAULT_ZONE);
      this.zoneConfirmed = true;
    }
    if (office) {
      const link = (office.bookingUrl ?? '').trim();
      this.officeBookingUrl.set(/^https?:\/\/\S+$/i.test(link) ? link : null);
    }
    this.preparedIdentity = owner;
    this.accessReady.set(true);
  }

  // ---- Carga ----

  /** Carga las entradas entre dos días (claves "YYYY-MM-DD" de la oficina, ambos incluidos; máx. 62 días). */
  async load(fromKey: string, toKey: string): Promise<void> {
    await this.prepare();
    if (this.unavailable()) {
      this.appointments.set([]);
      return;
    }
    const turn = ++this.generation;
    const sources = this.loadSources(false);
    const options = this.loadOptionsIfMissing();
    let list: PortalAppointment[];
    try {
      list = await this.list(fromKey, toKey);
    } catch (err) {
      if (errorStatus(err) === 403) {
        // La oficina no tiene el calendario activado para esta cuenta.
        this.forbidden.set(true);
        this.appointments.set([]);
        return;
      }
      throw err;
    }
    await Promise.all([sources, options]);
    // Una respuesta vieja (la persona ya cambió de semana) no pisa a la nueva.
    if (turn === this.generation) this.appointments.set(list);
  }

  private async list(fromKey: string, toKey: string): Promise<PortalAppointment[]> {
    const range = rangeUtc(fromKey, toKey, this.timeZone());
    const raw = await firstValueFrom(
      this.http.get<PortalAppointment[] | { items?: PortalAppointment[] }>(this.url(PATHS.appointments), {
        params: new HttpParams().set('from', range.from).set('to', range.to),
      })
    );
    return itemsOf(raw).map(normalizeAppointment);
  }

  /** Reuniones próximas y pendientes con fecha. Cada fuente falla por separado y conserva lo último conocido. */
  private async loadSources(force: boolean): Promise<void> {
    if (!force && Date.now() - this.sourcesLoadedAt < 60_000) return;
    this.sourcesLoadedAt = Date.now();
    const owner = this.identity();
    const access = this.access();
    type Page<T> = T[] | { items?: T[] };
    const [meetings, requests, forms] = await Promise.all([
      this.canUseMeetings() ? this.tryGet<Page<CalendarMeeting>>(PATHS.meetings, { scope: 'upcoming' }) : Promise.resolve([]),
      hasPermission(access, 'tasks.portal.client_requests')
        ? this.tryGet<Page<DatedTask>>(PATHS.requests, { onlyOpen: 'false' })
        : Promise.resolve([]),
      hasPermission(access, 'tasks.portal.forms')
        ? this.tryGet<Page<DatedTask>>(PATHS.forms, { onlyOpen: 'false' })
        : Promise.resolve([]),
    ]);
    if (this.identity() !== owner) return;
    if (meetings) this.meetings.set(itemsOf(meetings));
    if (requests) this.requests.set(itemsOf(requests));
    if (forms) this.forms.set(itemsOf(forms));
  }

  private async loadOptionsIfMissing(): Promise<void> {
    if (!this.canBook() || this.bookingOptions()) return;
    try {
      await this.loadBookingOptions();
    } catch {
      // Sin opciones no se ofrece la reserva interna; se reintenta en la siguiente carga.
    }
  }

  /** Lo próximo del calendario (hoy + 30 días); null si no hay nada o si no se pudo consultar. */
  async nextUp(): Promise<NextEvent | null> {
    await this.prepare();
    if (this.unavailable()) return null;
    const zone = this.timeZone();
    const today = todayKey(zone);
    try {
      const [list] = await Promise.all([this.list(today, addDays(today, LIMITS.agendaDays - 1)), this.loadSources(true)]);
      const entries = buildEntries(list, this.canUseMeetings() ? this.meetings() : [], this.requests(), this.forms());
      return nextEvent(entries, zone);
    } catch {
      return null;
    }
  }

  // ---- Citas ----

  /** Busca solo entre mis citas (título y lugar). Sin texto, `q` no viaja. */
  async search(text: string, status: SearchStatus): Promise<SearchResult> {
    let params = new HttpParams().set('status', status).set('take', String(LIMITS.searchResults));
    const q = text.trim();
    if (q) params = params.set('q', q);
    const raw = await firstValueFrom(this.http.get<Partial<SearchResult>>(this.url(PATHS.search), { params }));
    return {
      items: (raw?.items ?? []).map((i) => ({
        ...i,
        endUtc: i.endUtc ?? i.startUtc,
        title: i.title ?? '',
        status: i.status ?? 'Confirmed',
        isUpcoming: i.isUpcoming ?? false,
        isVirtual: i.isVirtual ?? false,
        isRecurring: i.isRecurring ?? false,
      })),
      hasMore: raw?.hasMore ?? false,
    };
  }

  async appointment(id: string): Promise<PortalAppointment> {
    return normalizeAppointment(await firstValueFrom(this.http.get<PortalAppointment>(this.appointmentUrl(id))));
  }

  /** RSVP: Aceptar / Quizás / Rechazar. Devuelve la cita con `myResponse` al día. */
  async respond(appointment: PortalAppointment, response: RsvpChoice): Promise<PortalAppointment> {
    await firstValueFrom(this.http.post<void>(this.appointmentUrl(appointment.id, 'respond'), { response }));
    const updated = { ...appointment, myResponse: response };
    this.replace(appointment, updated);
    return updated;
  }

  /** Cancela la cita o retira la solicitud (`Requested`). El motivo es opcional (máx. 500). */
  async cancel(appointment: PortalAppointment, reason: string): Promise<PortalAppointment> {
    const clean = reason.trim().slice(0, LIMITS.maxReasonLength);
    // `{ "reason": null }` viaja con la clave, igual que en el portal web.
    await firstValueFrom(this.http.post<void>(this.appointmentUrl(appointment.id, 'cancel'), { reason: clean || null }));
    const updated = { ...appointment, status: STATUS_CANCELLED, canCancel: false, canReschedule: false };
    this.replace(appointment, updated);
    return updated;
  }

  /** Mueve la cita a un hueco de `slots(…, rescheduleId)`. */
  async reschedule(appointment: PortalAppointment, startUtc: string): Promise<PortalAppointment> {
    const moved = normalizeAppointment(
      await firstValueFrom(this.http.post<PortalAppointment>(this.appointmentUrl(appointment.id, 'reschedule'), { startUtc }))
    );
    this.replace(appointment, moved);
    return moved;
  }

  /** Actualiza la cita en la lista sin volver a pedirla (una serie repite el id: se casa también el inicio). */
  private replace(old: PortalAppointment, updated: PortalAppointment) {
    this.appointments.update((list) => list.map((a) => (a.id === old.id && a.startUtc === old.startUtc ? updated : a)));
  }

  /** Una cita con sala a la que se puede entrar ahora: virtual, confirmada, con sala, sin terminar. */
  canJoin(a: PortalAppointment, now: Date = new Date()): boolean {
    return a.isVirtual && !!a.meetingId && this.canUseMeetings() && !isCancelled(a) && !isPending(a) && !hasPassed(a, now);
  }

  // ---- Reserva ----

  /** La reserva deja aquí la cita para que el calendario salte a su día y abra el detalle. */
  showAfterBooking(appointment: PortalAppointment) {
    this.bookedAppointment = appointment;
  }

  takeBookedAppointment(): PortalAppointment | null {
    const appointment = this.bookedAppointment;
    this.bookedAppointment = null;
    return appointment;
  }

  async loadBookingOptions(): Promise<BookingOptions> {
    const options = normalizeBookingOptions(await firstValueFrom(this.http.get<BookingOptions>(this.url(PATHS.options))));
    this.bookingOptions.set(options);
    return options;
  }

  /**
   * Huecos libres de 7 días desde `fromKey`. `preparerUserId` vacío = "Cualquiera disponible".
   * Con `rescheduleId`, la propia cita no cuenta como ocupada.
   */
  async slots(typeId: string, preparerUserId: string | null, fromKey: string, rescheduleId: string | null): Promise<BookingSlot[]> {
    await this.prepare();
    const range = rangeUtc(fromKey, addDays(fromKey, LIMITS.slotDays - 1), this.timeZone());
    let params = new HttpParams().set('typeId', typeId).set('from', range.from).set('to', range.to);
    if (preparerUserId) params = params.set('preparerUserId', preparerUserId);
    if (rescheduleId) params = params.set('rescheduleAppointmentId', rescheduleId);
    const raw = await firstValueFrom(this.http.get<{ slots?: BookingSlot[] | null }>(this.url(PATHS.slots), { params }));
    return (raw?.slots ?? []).map((s) => ({ startUtc: s.startUtc, endUtc: s.endUtc ?? s.startUtc }));
  }

  /**
   * Reserva (o envía la solicitud, si la oficina aprueba cada reserva: la cita vuelve `Requested`).
   * La misma `idempotencyKey` en un reintento devuelve la misma cita.
   */
  async book(typeId: string, preparerUserId: string | null, startUtc: string, idempotencyKey: string): Promise<PortalAppointment> {
    // Sin preparador la clave `preparerUserId` no viaja.
    const body = preparerUserId ? { typeId, preparerUserId, startUtc } : { typeId, startUtc };
    const raw = await firstValueFrom(
      this.http.post<PortalAppointment>(this.url(PATHS.bookings), body, {
        headers: new HttpHeaders({ 'Idempotency-Key': idempotencyKey }),
      })
    );
    return normalizeAppointment(raw);
  }
}
