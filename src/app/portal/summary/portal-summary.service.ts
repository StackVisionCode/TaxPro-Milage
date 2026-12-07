import { Injectable, computed, inject, signal } from '@angular/core';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';

import { environment } from '../../../environments/environment';
import { CustomerAuthService } from '../../services/customer-auth.service';
import { CustomerTokenService } from '../../services/customer-token.service';
import { parseUtcDateOrNull } from '../../communication/utc-date.util';
import {
  LockReason,
  NextEvent,
  NextStep,
  PortalAccess,
  PortalAction,
  PortalAppointment,
  PortalClientRequest,
  PortalFormSummary,
  PortalMeeting,
  PortalSection,
  actionAllowed,
  agendaRange,
  dueInfo,
  hasPermission,
  lockMessage,
  nextCalendarEvent,
  nextSteps,
  requestsCounts,
  requestsProgress,
  sectionLock,
} from './portal-summary.logic';

/** Estado de la bandeja de solicitudes para quien la pinta. */
export type RequestsState = 'loading' | 'ready' | 'error';

const SECTIONS: PortalSection[] = [
  'requests',
  'documents',
  'finances',
  'calendar',
  'meetings',
  'calls',
  'support',
  'messages',
];

type Settled<T> = { ok: true; value: T } | { ok: false; reason: unknown };

/** Espera una promesa sin dejar que su fallo se propague. */
function settle<T>(promise: Promise<T>): Promise<Settled<T>> {
  return promise.then(
    (value) => ({ ok: true as const, value }),
    (reason: unknown) => ({ ok: false as const, reason })
  );
}

function isForbidden(error: unknown): boolean {
  return error instanceof HttpErrorResponse && error.status === 403;
}

/** Días hacia adelante que mira "lo próximo" del calendario (igual que la agenda de iPhone). */
const AGENDA_DAYS = 30;
/** Tope real de la lista global de archivos: con 100 se muestra "100+". */
const FILES_PAGE = 100;

/**
 * Contadores del portal para Inicio y "Más" (lo que `ResumenPortal` lee en la app de iPhone).
 *
 * Solo lectura. Cada contador se pide por separado y falla por separado y en silencio: una ruta
 * caída conserva el último valor conocido y no toca los demás. Un 403 no es un error: marca la
 * sección como no disponible para la cuenta (`lockReason`).
 *
 * Rutas (todas `GET`, sobre `environment.apiUrl`):
 * - `/auth/me/access` — permisos efectivos y módulos del plan
 * - `/tasks/portal/client-requests?onlyOpen=false`, `/tasks/portal/forms?onlyOpen=false`
 * - `/communication/conversations?page=1&size=1` — `unreadByKind` (Direct, Group, Support)
 * - `/communication/notifications/unread-count`
 * - `/communication/meetings?scope=upcoming`
 * - `/communication/calls?page=1&size=20`
 * - `/calendar/portal/appointments?from=&to=`
 * - `/storage/files?skip=0&take=100`
 */
@Injectable({ providedIn: 'root' })
export class PortalSummaryService {
  private http = inject(HttpClient);
  private tokens = inject(CustomerTokenService);
  private auth = inject(CustomerAuthService);
  private base = environment.apiUrl;

  /** Cuenta dueña de lo cargado: al cambiar se borra todo antes de volver a pedir. */
  private account: string | null = null;
  private inFlight: Promise<void> | null = null;

  private readonly _loading = signal(false);
  private readonly _loaded = signal(false);
  private readonly _access = signal<PortalAccess | null>(null);
  /** Secciones a las que el servidor contestó 403. */
  private readonly _forbidden = signal<Partial<Record<PortalSection, LockReason>>>({});
  private readonly _requests = signal<PortalClientRequest[]>([]);
  private readonly _forms = signal<PortalFormSummary[]>([]);
  private readonly _requestsState = signal<RequestsState>('loading');
  private readonly _unreadMessages = signal(0);
  private readonly _unreadSupport = signal(0);
  private readonly _unreadNotifications = signal(0);
  private readonly _meetings = signal<PortalMeeting[]>([]);
  private readonly _appointments = signal<PortalAppointment[] | null>(null);
  private readonly _missedCalls = signal(0);
  private readonly _documents = signal<string | null>(null);
  /** Cambia en cada carga para que lo que depende de "ahora" se recalcule. */
  private readonly _stamp = signal(0);

  // ---- Estado general -------------------------------------------------------

  /** Hay una carga en curso. */
  readonly loading = this._loading.asReadonly();
  /** Ya terminó al menos una carga para esta cuenta. */
  readonly loaded = this._loaded.asReadonly();

  // ---- Disponibilidad por sección -------------------------------------------

  /** Por qué cada sección no está disponible para la cuenta; `null` = disponible (o aún no se sabe). */
  readonly locks = computed<Record<PortalSection, LockReason | null>>(() => {
    const access = this._access();
    const forbidden = this._forbidden();
    const out = {} as Record<PortalSection, LockReason | null>;
    for (const section of SECTIONS) out[section] = sectionLock(access, section) ?? forbidden[section] ?? null;
    return out;
  });

  lockReason(section: PortalSection): LockReason | null {
    return this.locks()[section];
  }

  isAvailable(section: PortalSection): boolean {
    return this.locks()[section] === null;
  }

  /** Explicación para la persona; `null` si la sección está disponible. */
  lockMessage(section: PortalSection): string | null {
    const reason = this.locks()[section];
    return reason ? lockMessage(section, reason) : null;
  }

  /** Acciones que dependen de un permiso propio (llamar, reservar, subir, iniciar un chat). */
  can(action: PortalAction): boolean {
    return actionAllowed(this._access(), action);
  }

  // ---- Solicitudes ----------------------------------------------------------

  readonly requestsState = this._requestsState.asReadonly();
  /** "X de N completas": documentos aceptados + formularios enviados o completados, sobre lo no cancelado. */
  readonly progress = computed(() => requestsProgress(this._requests(), this._forms()));
  /** Documentos por enviar, formularios por completar, "con cambios" y el total "por hacer". */
  readonly counts = computed(() => requestsCounts(this._requests(), this._forms()));
  /** El primer paso pendiente (vencidos, con fecha, sin fecha, rechazados); `null` = al día. */
  readonly nextStep = computed<NextStep | null>(() => {
    this._stamp();
    return nextSteps(this._requests(), this._forms())[0] ?? null;
  });
  /** Vencimiento del siguiente paso en días civiles de la oficina; `null` si no tiene fecha. */
  readonly nextStepDue = computed(() => {
    const step = this.nextStep();
    return step ? dueInfo(step.due, this.timeZone()) : null;
  });

  // ---- Comunicación ---------------------------------------------------------

  /** Mensajes de chat sin leer (directos + grupos). */
  readonly unreadMessages = this._unreadMessages.asReadonly();
  /** Respuestas de soporte sin leer. */
  readonly unreadSupport = this._unreadSupport.asReadonly();
  readonly unreadNotifications = this._unreadNotifications.asReadonly();
  /** Reuniones en curso. */
  readonly liveMeetings = computed(() => this._meetings().filter((m) => m.status === 'Live').length);
  /** Llamadas perdidas desde la última vez que se abrió Llamadas desde "Más" (`markCallsSeen`). */
  readonly missedCalls = this._missedCalls.asReadonly();

  // ---- Documentos y calendario ----------------------------------------------

  /** Documentos cargados ("48", o "100+" si el servidor tiene más); `null` mientras no se sepa. */
  readonly documents = this._documents.asReadonly();
  /** Las citas ya se pidieron al menos una vez (para distinguir "sin citas" de "cargando"). */
  readonly calendarReady = computed(() => this._appointments() !== null);
  /** Lo próximo en 30 días: cita, reunión o vencimiento; `null` si no hay nada o no se cargó. */
  readonly nextEvent = computed<NextEvent | null>(() => {
    this._stamp();
    const appointments = this._appointments();
    if (appointments === null || !this.isAvailable('calendar')) return null;
    return nextCalendarEvent(
      {
        appointments,
        meetings: this.isAvailable('meetings') ? this._meetings() : [],
        requests: this._requests(),
        forms: this._forms(),
      },
      this.timeZone()
    );
  });

  /** Insignia de la pestaña "Más": notificaciones nuevas + solicitudes por hacer. */
  readonly pendingInMore = computed(() => this._unreadNotifications() + this.counts().todo);

  // ---- Carga ----------------------------------------------------------------

  /**
   * Vuelve a pedir todo. Nunca lanza. Llamadas simultáneas comparten la misma carga.
   */
  refresh(): Promise<void> {
    if (!this.inFlight) {
      this.inFlight = this.load()
        .catch(() => undefined)
        .finally(() => (this.inFlight = null));
    }
    return this.inFlight;
  }

  /** La persona abrió Llamadas: las perdidas quedan vistas. */
  markCallsSeen(): void {
    this._missedCalls.set(0);
    const key = this.callsSeenKey();
    if (!key) return;
    try {
      localStorage.setItem(key, String(Date.now()));
    } catch {
      /* sin almacenamiento: el contador vuelve en la próxima carga */
    }
  }

  /** Zona de la oficina (los vencimientos y "hoy" son días de la oficina); `null` = la del teléfono. */
  timeZone(): string | null {
    return this.auth.getCurrentCustomer()?.tenant?.defaultTimeZoneId || null;
  }

  private accountKey(): string | null {
    const claims = this.tokens.decodeToken();
    if (!claims) return null;
    return `${claims.tenant_id ?? ''}:${claims.customer_id ?? claims.sub ?? ''}`;
  }

  private callsSeenKey(): string | null {
    const account = this.accountKey();
    return account ? `portal.summary.callsSeen.${account}` : null;
  }

  private reset(): void {
    this._loaded.set(false);
    this._access.set(null);
    this._forbidden.set({});
    this._requests.set([]);
    this._forms.set([]);
    this._requestsState.set('loading');
    this._unreadMessages.set(0);
    this._unreadSupport.set(0);
    this._unreadNotifications.set(0);
    this._meetings.set([]);
    this._appointments.set(null);
    this._missedCalls.set(0);
    this._documents.set(null);
  }

  private async load(): Promise<void> {
    const account = this.accountKey();
    if (account !== this.account) {
      this.reset();
      this.account = account;
    }
    if (!account) return;
    this._loading.set(true);
    try {
      await this.loadAccess(account);
      if (!this.owns(account)) return;
      // Cada contador va por su cuenta: el fallo de uno no toca a los demás.
      await Promise.all(
        [
          this.loadRequests(account),
          this.loadMeetings(account),
          this.loadAppointments(account),
          this.loadUnread(account),
          this.loadNotifications(account),
          this.loadCalls(account),
          this.loadDocuments(account),
        ].map(settle)
      );
    } finally {
      if (this.owns(account)) {
        this._stamp.update((n) => n + 1);
        this._loaded.set(true);
      }
      this._loading.set(false);
    }
  }

  /** La respuesta sigue siendo de la cuenta que la pidió. */
  private owns(account: string): boolean {
    return this.account === account && this.accountKey() === account;
  }

  private get<T>(path: string, params?: Record<string, string>): Promise<T> {
    return firstValueFrom(this.http.get<T>(this.base + path, { params }));
  }

  /** Un 403 marca la sección como no disponible; cualquier otro fallo se ignora. */
  private noteFailure(section: PortalSection, error: unknown): boolean {
    if (!(error instanceof HttpErrorResponse) || error.status !== 403) return false;
    const body = error.error as { code?: unknown; errorCode?: unknown; title?: unknown } | null;
    const code = String(body?.code ?? body?.errorCode ?? body?.title ?? '').toLowerCase();
    const reason: LockReason = code.includes('module') ? 'plan' : 'permission';
    this._forbidden.update((current) => ({ ...current, [section]: reason }));
    return true;
  }

  private noteSuccess(section: PortalSection): void {
    if (this._forbidden()[section]) {
      this._forbidden.update((current) => {
        const next = { ...current };
        delete next[section];
        return next;
      });
    }
  }

  private static list<T>(data: unknown): T[] {
    if (Array.isArray(data)) return data as T[];
    const items = (data as { items?: unknown } | null)?.items;
    return Array.isArray(items) ? (items as T[]) : [];
  }

  private async loadAccess(account: string): Promise<void> {
    try {
      const data = await this.get<{ effectivePermissions?: string[] | null; modules?: string[] | null }>(
        '/auth/me/access'
      );
      if (!this.owns(account)) return;
      this._access.set({
        permissions: Array.isArray(data?.effectivePermissions) ? new Set(data.effectivePermissions) : null,
        modules: Array.isArray(data?.modules) ? new Set(data.modules) : null,
      });
      // Con el acceso al día, los 403 anteriores se vuelven a comprobar en esta misma carga.
      this._forbidden.set({});
    } catch {
      // Un fallo conserva lo último conocido: sin saberlo no se esconde nada.
    }
  }

  private async loadRequests(account: string): Promise<void> {
    const access = this._access();
    if (sectionLock(access, 'requests')) {
      this._requests.set([]);
      this._forms.set([]);
      this._requestsState.set('ready');
      return;
    }
    const withDocuments = hasPermission(access, 'tasks.portal.client_requests');
    const withForms = hasPermission(access, 'tasks.portal.forms');
    const hadData = this._requestsState() === 'ready';
    const params = { onlyOpen: 'false' };

    const [forms, documents] = await Promise.all([
      settle(withForms ? this.get<unknown>('/tasks/portal/forms', params) : Promise.resolve(null)),
      settle(withDocuments ? this.get<unknown>('/tasks/portal/client-requests', params) : Promise.resolve(null)),
    ]);
    if (!this.owns(account)) return;

    let ok = 0;
    let denied = 0;
    let failed = 0;
    if (!withForms) this._forms.set([]);
    else if (forms.ok) {
      this._forms.set(PortalSummaryService.list<PortalFormSummary>(forms.value));
      ok++;
    } else if (isForbidden(forms.reason)) {
      this._forms.set([]);
      denied++;
    } else failed++;

    if (!withDocuments) this._requests.set([]);
    else if (documents.ok) {
      this._requests.set(PortalSummaryService.list<PortalClientRequest>(documents.value));
      ok++;
    } else if (isForbidden(documents.reason)) {
      this._requests.set([]);
      denied++;
    } else failed++;

    if (ok > 0) {
      this.noteSuccess('requests');
      this._requestsState.set('ready');
    } else if (denied > 0 && failed === 0) {
      // Ninguna de las dos listas está permitida: la sección no es de esta cuenta.
      this.noteFailure('requests', !forms.ok ? forms.reason : !documents.ok ? documents.reason : null);
      this._requestsState.set('ready');
    } else if (!hadData) {
      // Una recarga fallida no tumba lo que ya se veía.
      this._requestsState.set('error');
    }
  }

  private async loadUnread(account: string): Promise<void> {
    const access = this._access();
    const messages = !sectionLock(access, 'messages');
    const support = !sectionLock(access, 'support');
    if (!messages) this._unreadMessages.set(0);
    if (!support) this._unreadSupport.set(0);
    if (!messages && !support) return;
    try {
      const data = await this.get<{ unreadByKind?: Record<string, number> | null }>(
        '/communication/conversations',
        { page: '1', size: '1' }
      );
      if (!this.owns(account)) return;
      const byKind = data?.unreadByKind;
      if (!byKind) return;
      if (messages) {
        this.noteSuccess('messages');
        this._unreadMessages.set(Math.max(0, (byKind['Direct'] ?? 0) + (byKind['Group'] ?? 0)));
      }
      if (support) this._unreadSupport.set(Math.max(0, byKind['Support'] ?? 0));
    } catch (error) {
      if (this.owns(account) && messages && this.noteFailure('messages', error)) this._unreadMessages.set(0);
    }
  }

  private async loadNotifications(account: string): Promise<void> {
    try {
      const data = await this.get<{ unreadCount?: number | null; count?: number | null }>(
        '/communication/notifications/unread-count'
      );
      if (!this.owns(account)) return;
      const value = data?.unreadCount ?? data?.count;
      if (typeof value === 'number') this._unreadNotifications.set(Math.max(0, value));
    } catch {
      /* conserva el último valor */
    }
  }

  private async loadMeetings(account: string): Promise<void> {
    if (sectionLock(this._access(), 'meetings')) {
      this._meetings.set([]);
      return;
    }
    try {
      const data = await this.get<unknown>('/communication/meetings', { scope: 'upcoming' });
      if (!this.owns(account)) return;
      this.noteSuccess('meetings');
      this._meetings.set(PortalSummaryService.list<PortalMeeting>(data));
    } catch (error) {
      if (this.owns(account) && this.noteFailure('meetings', error)) this._meetings.set([]);
    }
  }

  private async loadAppointments(account: string): Promise<void> {
    if (sectionLock(this._access(), 'calendar')) {
      this._appointments.set(null);
      return;
    }
    try {
      const range = agendaRange(this.timeZone(), AGENDA_DAYS);
      const data = await this.get<unknown>('/calendar/portal/appointments', range);
      if (!this.owns(account)) return;
      this.noteSuccess('calendar');
      this._appointments.set(PortalSummaryService.list<PortalAppointment>(data));
    } catch (error) {
      if (this.owns(account) && this.noteFailure('calendar', error)) this._appointments.set(null);
    }
  }

  private async loadCalls(account: string): Promise<void> {
    if (sectionLock(this._access(), 'calls')) {
      this._missedCalls.set(0);
      return;
    }
    try {
      const data = await this.get<unknown>('/communication/calls', { page: '1', size: '20' });
      if (!this.owns(account)) return;
      this.noteSuccess('calls');
      let seen = 0;
      try {
        seen = Number(localStorage.getItem(this.callsSeenKey() ?? '')) || 0;
      } catch {
        seen = 0;
      }
      const calls = PortalSummaryService.list<{ status?: string; direction?: string; ringingAtUtc?: string | null }>(data);
      // Perdida para el cliente: la oficina llamó y no contestó.
      this._missedCalls.set(
        calls.filter(
          (c) =>
            c.status === 'MissedCall' &&
            c.direction === 'incoming' &&
            (parseUtcDateOrNull(c.ringingAtUtc)?.getTime() ?? 0) > seen
        ).length
      );
    } catch (error) {
      if (this.owns(account) && this.noteFailure('calls', error)) this._missedCalls.set(0);
    }
  }

  private async loadDocuments(account: string): Promise<void> {
    if (sectionLock(this._access(), 'documents')) {
      this._documents.set(null);
      return;
    }
    try {
      const data = await this.get<unknown>('/storage/files', { skip: '0', take: String(FILES_PAGE) });
      if (!this.owns(account)) return;
      this.noteSuccess('documents');
      const count = PortalSummaryService.list<unknown>(data).length;
      this._documents.set(`${count}${count >= FILES_PAGE ? '+' : ''}`);
    } catch (error) {
      if (this.owns(account) && this.noteFailure('documents', error)) this._documents.set(null);
    }
  }
}
