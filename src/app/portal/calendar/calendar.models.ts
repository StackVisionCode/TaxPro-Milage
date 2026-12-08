// Modelos del calendario del portal (mismos nombres que el JSON del backend `/calendar/portal`).
// Las fechas viajan como texto ISO; un texto sin zona se lee como UTC (ver `parseInstant`).

export type AttendeeResponse = 'NeedsAction' | 'Accepted' | 'Declined' | 'Tentative';
export type RsvpChoice = Exclude<AttendeeResponse, 'NeedsAction'>;

/** Las tres que el cliente puede elegir, en el orden del portal. */
export const RSVP_CHOICES: { value: RsvpChoice; title: string; icon: string; tone: string }[] = [
  { value: 'Accepted', title: 'Aceptar', icon: 'checkmark', tone: 'mint' },
  { value: 'Tentative', title: 'Quizás', icon: 'help', tone: 'butter' },
  { value: 'Declined', title: 'Rechazar', icon: 'close', tone: 'rose' },
];

/** Estados de una cita. El servidor puede mandar otros: por eso `status` es texto. */
export const STATUS_CONFIRMED = 'Confirmed';
export const STATUS_REQUESTED = 'Requested';
export const STATUS_CANCELLED = 'Cancelled';

/** Una cita como la ve el cliente. Las series llegan expandidas (cada ocurrencia trae `originalStartUtc`). */
export interface PortalAppointment {
  id: string;
  originalStartUtc: string | null;
  startUtc: string;
  endUtc: string;
  timeZoneId: string;
  title: string;
  typeName: string | null;
  location: string | null;
  isVirtual: boolean;
  meetingId: string | null;
  preparerDisplayName: string;
  /** `Requested`: aparta la hora pero la oficina todavía no la confirmó. */
  status: string;
  myResponse: string | null;
  canCancel: boolean;
  canReschedule: boolean;
  /** Para pedir los huecos al mover la cita: mismo tipo y mismo preparador. */
  typeId: string;
  preparerUserId: string;
}

/** Rellena lo que el backend puede omitir, igual que el decodificador del iPhone. */
export function normalizeAppointment(raw: Partial<PortalAppointment> & { id: string; startUtc: string }): PortalAppointment {
  return {
    id: String(raw.id),
    originalStartUtc: raw.originalStartUtc ?? null,
    startUtc: raw.startUtc,
    endUtc: raw.endUtc ?? raw.startUtc,
    timeZoneId: raw.timeZoneId ?? '',
    title: raw.title ?? '',
    typeName: raw.typeName ?? null,
    location: raw.location ?? null,
    isVirtual: raw.isVirtual ?? false,
    meetingId: raw.meetingId ?? null,
    preparerDisplayName: raw.preparerDisplayName ?? '',
    status: raw.status ?? STATUS_CONFIRMED,
    myResponse: raw.myResponse ?? null,
    canCancel: raw.canCancel ?? false,
    canReschedule: raw.canReschedule ?? false,
    typeId: raw.typeId ?? '',
    preparerUserId: raw.preparerUserId ?? '',
  };
}

export const isCancelled = (a: { status: string }) => a.status === STATUS_CANCELLED;
export const isPending = (a: { status: string }) => a.status === STATUS_REQUESTED;

export interface BookableType {
  id: string;
  name: string;
  durationMinutes: number;
  isVirtual: boolean;
  colorHex: string;
}

export interface BookablePreparer {
  userId: string;
  displayName: string;
}

/** GET /calendar/portal/booking/options. */
export interface BookingOptions {
  enabled: boolean;
  /** `NotEnabled` | `NoPreparer` | otro | null. */
  reason: string | null;
  types: BookableType[];
  preparers: BookablePreparer[];
  timeZoneId: string | null;
  customerChangeCutoffMinutes: number;
  /** La oficina aprueba cada reserva: permite "Cualquiera disponible" y la cita nace `Requested`. */
  requiresApproval: boolean;
  /** `Assigned` (sus preparadores) u `Office` (la oficina, si no tiene ninguno asignado). */
  preparerSource: string | null;
}

export function normalizeBookingOptions(raw: Partial<BookingOptions> | null | undefined): BookingOptions {
  return {
    enabled: raw?.enabled ?? false,
    reason: raw?.reason ?? null,
    types: (raw?.types ?? []).map((t) => ({
      id: String(t.id),
      name: t.name ?? '',
      durationMinutes: t.durationMinutes ?? 0,
      isVirtual: t.isVirtual ?? false,
      colorHex: t.colorHex ?? '',
    })),
    preparers: raw?.preparers ?? [],
    timeZoneId: raw?.timeZoneId ?? null,
    customerChangeCutoffMinutes: raw?.customerChangeCutoffMinutes ?? 0,
    requiresApproval: raw?.requiresApproval === true,
    preparerSource: raw?.preparerSource ?? null,
  };
}

export const REASON_NO_PREPARER = 'NoPreparer';

/** El asistente solo arranca con reserva activa, al menos un tipo y al menos un preparador. */
export const canStartBooking = (o: BookingOptions) => o.enabled && o.types.length > 0 && o.preparers.length > 0;

/** Hueco libre (GET /calendar/portal/booking/slots). */
export interface BookingSlot {
  startUtc: string;
  endUtc: string;
}

/** Filtro de la búsqueda; `All` excluye las canceladas. */
export type SearchStatus = 'All' | 'Upcoming' | 'Past' | 'Requests' | 'Cancelled';

export const SEARCH_STATUSES: { value: SearchStatus; title: string }[] = [
  { value: 'All', title: 'Todas' },
  { value: 'Upcoming', title: 'Próximas' },
  { value: 'Past', title: 'Pasadas' },
  { value: 'Requests', title: 'Pendientes' },
  { value: 'Cancelled', title: 'Canceladas' },
];

/** Fila de GET /calendar/portal/appointments/search. En una serie, `startUtc` es su próxima ocurrencia. */
export interface FoundAppointment {
  id: string;
  startUtc: string;
  endUtc: string;
  title: string;
  location: string | null;
  typeName: string | null;
  colorHex: string | null;
  status: string;
  isUpcoming: boolean;
  isVirtual: boolean;
  isRecurring: boolean;
}

/** Ya viene ordenada: próximas primero (la más cercana), luego pasadas (la más reciente). */
export interface SearchResult {
  items: FoundAppointment[];
  hasMore: boolean;
}

/** Límites que impone el backend. */
export const LIMITS = {
  minSearchLetters: 2,
  maxSearchLetters: 100,
  searchResults: 20,
  /** Días que cubre la vista Agenda. */
  agendaDays: 30,
  /** Días que muestra el selector de horarios. */
  slotDays: 7,
  maxReasonLength: 500,
} as const;

// ---- Fuentes que el calendario suma (solo los campos que usa) ----

/** Reunión de Communication (GET /communication/meetings?scope=upcoming). */
export interface CalendarMeeting {
  id: string;
  title: string;
  status: string;
  scheduledForUtc?: string | null;
  startedAtUtc?: string | null;
  endsAtUtc?: string | null;
  scheduledDurationMinutes?: number | null;
}

/** Pendiente con fecha: un pedido de documentos o un formulario. `dueOn` es la fecha civil. */
export interface DatedTask {
  id: string;
  title: string;
  status: string;
  dueAtUtc?: string | null;
  dueOn?: string | null;
}

export type EntryKind = 'appointment' | 'meeting' | 'deadline';

/** Una entrada del calendario: cita, reunión o vencimiento. */
export interface CalendarEntry {
  /** Única aunque una serie repita el id en cada ocurrencia. */
  key: string;
  kind: EntryKind;
  resourceId: string;
  title: string;
  startUtc: string;
  endUtc: string | null;
  cancelled: boolean;
  /** Solicitud que la oficina todavía no confirmó. */
  pending: boolean;
  live: boolean;
  /** Un vencimiento de formulario (si no, de documentos). */
  isForm: boolean;
  appointment: PortalAppointment | null;
  /** Duración programada de una reunión sin hora de fin. */
  scheduledMinutes: number | null;
}

export type CalendarView = 'week' | 'month' | 'agenda';

export const CALENDAR_VIEWS: { value: CalendarView; title: string }[] = [
  { value: 'week', title: 'Semana' },
  { value: 'month', title: 'Mes' },
  { value: 'agenda', title: 'Agenda' },
];

/** Por qué el calendario no está disponible: decide qué se le dice al cliente. */
export type UnavailableReason = 'plan' | 'permission';

/** Texto de "módulo no disponible"; nunca nombra planes ni precios. */
export function unavailableMessage(reason: UnavailableReason): string {
  return reason === 'plan'
    ? 'Tu oficina no tiene activado el calendario. Escríbele si necesitas agendar una cita.'
    : 'Tu oficina no te ha dado acceso al calendario. Escríbele para pedirlo.';
}

/** Lo próximo del calendario (para un resumen en el inicio). */
export interface NextEvent {
  entry: CalendarEntry;
  title: string;
  /** "Hoy, 3:00 p. m." / "mar 24, 11:00 a. m." / "Vence hoy". */
  when: string;
  isToday: boolean;
}
