import { HttpErrorResponse } from '@angular/common/http';

import {
  CalendarFormat,
  addDays,
  civilKey,
  dayKey,
  daysFrom,
  fullDay,
  hourOfDay,
  monthGrid,
  parseInstant,
  shiftMonth,
  startOfWeek,
  todayKey,
  zonedStartUtc,
} from './calendar-dates';
import {
  AttendeeResponse,
  BookingSlot,
  CalendarEntry,
  CalendarMeeting,
  CalendarView,
  DatedTask,
  LIMITS,
  NextEvent,
  PortalAppointment,
  SearchStatus,
  UnavailableReason,
  isCancelled,
  isPending,
} from './calendar.models';

// ---- Vistas ----

/** Días visibles de cada vista a partir del día ancla. */
export function visibleDays(view: CalendarView, anchor: string): string[] {
  if (view === 'week') return daysFrom(startOfWeek(anchor), 7);
  if (view === 'month') return monthGrid(anchor);
  return daysFrom(anchor, LIMITS.agendaDays);
}

/** Ancla siguiente (`direction` 1) o anterior (−1) según la vista. */
export function shiftAnchor(view: CalendarView, anchor: string, direction: number): string {
  if (view === 'week') return addDays(anchor, 7 * direction);
  if (view === 'agenda') return addDays(anchor, LIMITS.agendaDays * direction);
  return shiftMonth(anchor, direction);
}

// ---- Entradas ----

export const appointmentKey = (a: PortalAppointment) => `a:${a.id}:${a.originalStartUtc ?? a.startUtc}`;

/** Ya terminó. */
export function hasPassed(a: { endUtc: string }, now: Date = new Date()): boolean {
  const end = parseInstant(a.endUtc);
  return !!end && end.getTime() < now.getTime();
}

/**
 * Citas + reuniones de Communication + pendientes con fecha, en orden de inicio. La sala de una cita
 * virtual también llega como reunión: se muestra solo la cita.
 */
export function buildEntries(
  appointments: PortalAppointment[],
  meetings: CalendarMeeting[],
  requests: DatedTask[],
  forms: DatedTask[]
): CalendarEntry[] {
  const linked = new Set(appointments.filter((a) => !isCancelled(a) && a.meetingId).map((a) => a.meetingId as string));
  const entries: CalendarEntry[] = appointments.map((a) => ({
    key: appointmentKey(a),
    kind: 'appointment',
    resourceId: a.id,
    title: a.title,
    startUtc: a.startUtc,
    endUtc: a.endUtc,
    cancelled: isCancelled(a),
    pending: isPending(a),
    live: false,
    isForm: false,
    appointment: a,
    scheduledMinutes: null,
  }));
  const base = { cancelled: false, pending: false, live: false, isForm: false, appointment: null, scheduledMinutes: null };
  for (const m of meetings) {
    if (linked.has(m.id) || (m.status !== 'Scheduled' && m.status !== 'Live')) continue;
    const start = m.scheduledForUtc || m.startedAtUtc;
    if (!start) continue;
    entries.push({
      ...base,
      key: `m:${m.id}`,
      kind: 'meeting',
      resourceId: m.id,
      title: m.title ?? '',
      startUtc: start,
      endUtc: m.endsAtUtc ?? null,
      live: m.status === 'Live',
      scheduledMinutes: m.scheduledDurationMinutes ?? null,
    });
  }
  for (const r of requests) {
    if (r.status !== 'Pending' || !r.dueAtUtc) continue;
    entries.push({ ...base, key: `r:${r.id}`, kind: 'deadline', resourceId: r.id, title: r.title ?? '', startUtc: r.dueOn || r.dueAtUtc, endUtc: null });
  }
  for (const f of forms) {
    if ((f.status !== 'Pending' && f.status !== 'Returned') || !f.dueAtUtc) continue;
    entries.push({
      ...base,
      key: `f:${f.id}`,
      kind: 'deadline',
      resourceId: f.id,
      title: f.title ?? '',
      startUtc: f.dueOn || f.dueAtUtc,
      endUtc: null,
      isForm: true,
    });
  }
  // Orden estable por inicio; lo que no tiene fecha legible se descarta.
  return entries
    .map((entry, index) => ({ entry, index, at: parseInstant(entry.startUtc)?.getTime() }))
    .filter((x): x is { entry: CalendarEntry; index: number; at: number } => x.at !== undefined)
    .sort((a, b) => a.at - b.at || a.index - b.index)
    .map((x) => x.entry);
}

/** Día de una entrada. Un vencimiento es una fecha civil: va en su día tal cual, sin pasar por la zona. */
export function entryDayKey(entry: CalendarEntry, zone: string): string {
  if (entry.kind === 'deadline') return civilKey(entry.startUtc);
  const start = parseInstant(entry.startUtc);
  return start ? dayKey(start, zone) : '';
}

/** Entradas por día, en orden. */
export function groupByDay(entries: CalendarEntry[], zone: string): Map<string, CalendarEntry[]> {
  const days = new Map<string, CalendarEntry[]>();
  for (const entry of entries) {
    const key = entryDayKey(entry, zone);
    const list = days.get(key);
    if (list) list.push(entry);
    else days.set(key, [entry]);
  }
  return days;
}

/** Minutos entre inicio y fin; null en los vencimientos y si no hay fin. */
export function entryMinutes(entry: CalendarEntry): number | null {
  if (entry.kind === 'deadline') return null;
  const start = parseInstant(entry.startUtc);
  const end = parseInstant(entry.endUtc);
  if (start && end && end > start) return Math.round((end.getTime() - start.getTime()) / 60_000);
  return entry.scheduledMinutes;
}

/** Una cita virtual confirmada con sala se pinta como la reunión que es. */
export function isVideoCall(entry: CalendarEntry): boolean {
  if (entry.kind === 'meeting') return true;
  const a = entry.appointment;
  return !!a && a.isVirtual && !!a.meetingId && !isCancelled(a) && !isPending(a);
}

/** Segunda línea de una tarjeta: "Marta Peña · Videollamada", "Marta Peña · Pendiente de confirmar"… */
export function entrySubtitle(entry: CalendarEntry): string {
  if (entry.kind === 'meeting') return entry.live ? 'Reunión · En vivo ahora' : 'Reunión · Videollamada';
  if (entry.kind === 'deadline') return entry.isForm ? 'Formulario pedido por tu oficina' : 'Solicitud de documentos';
  const a = entry.appointment;
  if (!a) return 'Cita';
  const state = isCancelled(a)
    ? 'Cancelada'
    : isPending(a)
    ? 'Pendiente de confirmar'
    : a.isVirtual
    ? 'Videollamada'
    : a.typeName || 'En persona';
  return [a.preparerDisplayName, state].filter(Boolean).join(' · ');
}

/** Lectura de una entrada para lectores de pantalla. */
export function entryAria(entry: CalendarEntry, format: CalendarFormat): string {
  const kind = entry.kind === 'appointment' ? 'Cita' : entry.kind === 'meeting' ? 'Reunión' : 'Vencimiento';
  if (entry.kind === 'deadline') return `${kind}: ${entry.title}, ${fullDay(civilKey(entry.startUtc))}`;
  const state = entry.cancelled ? ', cancelada' : entry.pending ? ', pendiente de confirmar' : '';
  const start = parseInstant(entry.startUtc);
  return `${kind}${state}: ${entry.title}, ${format.longDay(start)} a las ${format.time(start)}`;
}

/** Pregunta o estado del RSVP. */
export function responseLabel(response: AttendeeResponse | string | null): string {
  if (response === 'Accepted') return 'Vas a asistir';
  if (response === 'Tentative') return 'Quizás asistas';
  if (response === 'Declined') return 'No vas a asistir';
  return '¿Vas a asistir?';
}

export const modalityLabel = (isVirtual: boolean) => (isVirtual ? 'Videollamada' : 'En persona');

/** Color de un tipo de cita ("#8B5CF6"); null si el texto no es un hexadecimal RGB. */
export const safeHex = (text: string | null | undefined) => (text && /^#[0-9a-fA-F]{6}$/.test(text) ? text : null);

// ---- Horarios ----

export interface DaySlots {
  key: string;
  slots: BookingSlot[];
}

export interface SlotBand {
  title: string;
  slots: BookingSlot[];
}

/** Huecos repartidos en los días visibles (los que caen fuera se descartan). */
export function slotsByDay(slots: BookingSlot[], days: string[], zone: string): DaySlots[] {
  const map = new Map<string, BookingSlot[]>();
  const sorted = slots
    .map((slot) => ({ slot, at: parseInstant(slot.startUtc) }))
    .filter((x): x is { slot: BookingSlot; at: Date } => !!x.at)
    .sort((a, b) => a.at.getTime() - b.at.getTime());
  for (const { slot, at } of sorted) {
    const key = dayKey(at, zone);
    const list = map.get(key);
    if (list) list.push(slot);
    else map.set(key, [slot]);
  }
  return days.map((key) => ({ key, slots: map.get(key) ?? [] }));
}

/** Mañana (< 12 h) / Tarde (< 17 h) / Noche, en la zona de la oficina; las franjas vacías no se devuelven. */
export function slotBands(slots: BookingSlot[], zone: string): SlotBand[] {
  const bands: SlotBand[] = [
    { title: 'Mañana', slots: [] },
    { title: 'Tarde', slots: [] },
    { title: 'Noche', slots: [] },
  ];
  for (const slot of slots) {
    const start = parseInstant(slot.startUtc);
    if (!start) continue;
    const hour = hourOfDay(start, zone);
    bands[hour < 12 ? 0 : hour < 17 ? 1 : 2].slots.push(slot);
  }
  return bands.filter((b) => b.slots.length > 0);
}

// ---- Búsqueda ----

/** Con "Todas" hace falta texto; con otro filtro el chip solo ya alcanza. */
export function canSearch(text: string, status: SearchStatus): boolean {
  return text.trim().length >= LIMITS.minSearchLetters || status !== 'All';
}

// ---- Resumen (lo próximo) ----

function entryMoment(entry: CalendarEntry, zone: string): Date | null {
  if (entry.kind === 'deadline') {
    const key = civilKey(entry.startUtc);
    return key ? zonedStartUtc(key, zone) : null;
  }
  return parseInstant(entry.startUtc);
}

/** Sigue vigente: una cita o reunión que no terminó, o un vencimiento de hoy en adelante. */
function isCurrent(entry: CalendarEntry, zone: string, now: Date): boolean {
  if (entry.cancelled) return false;
  if (entry.kind === 'deadline') return entryDayKey(entry, zone) >= todayKey(zone, now);
  if (entry.live) return true;
  const start = parseInstant(entry.startUtc);
  if (!start) return false;
  return (parseInstant(entry.endUtc) ?? start).getTime() >= now.getTime();
}

/** La próxima entrada vigente (la más cercana). */
export function nextEvent(entries: CalendarEntry[], zone: string, now: Date = new Date()): NextEvent | null {
  const format = new CalendarFormat(zone);
  const today = format.today(now);
  let best: { at: number; entry: CalendarEntry } | null = null;
  for (const entry of entries) {
    if (!isCurrent(entry, zone, now)) continue;
    const at = entryMoment(entry, zone)?.getTime();
    if (at === undefined) continue;
    if (!best || at < best.at) best = { at, entry };
  }
  if (!best) return null;
  const entry = best.entry;
  const day = entryDayKey(entry, zone);
  const start = parseInstant(entry.startUtc);
  let when: string;
  if (entry.kind === 'deadline') when = `Vence ${format.relativeDue(day, now)}`;
  else if (entry.live) when = 'En vivo ahora';
  else if (day === today) when = `Hoy, ${format.time(start)}`;
  else if (day === addDays(today, 1)) when = `Mañana, ${format.time(start)}`;
  else when = format.dayAndTime(start);
  return { entry, title: entry.title, when, isToday: day === today };
}

// ---- Acceso (módulo del plan + permisos) ----

export interface PortalAccess {
  /** Permisos efectivos; null = todavía no se sabe. */
  permissions: Set<string> | null;
  /** Módulos del plan; null = no se conoce el plan (no se esconde nada por un plan desconocido). */
  modules: Set<string> | null;
}

export const UNKNOWN_ACCESS: PortalAccess = { permissions: null, modules: null };

export const hasPermission = (access: PortalAccess, permission: string) => access.permissions?.has(permission) ?? true;

/** null = disponible. El plan se mira primero: es la explicación más honesta. */
export function accessState(access: PortalAccess, module: string, anyOf: string[]): UnavailableReason | null {
  if (access.modules && !access.modules.has(module)) return 'plan';
  // Sin respuesta del servidor no se bloquea la pantalla: quien autoriza es el backend.
  if (!access.permissions) return null;
  return anyOf.length === 0 || anyOf.some((p) => access.permissions!.has(p)) ? null : 'permission';
}

// ---- Errores ----

export const SLOT_TAKEN = 'Calendar.SlotTaken';
const OFFLINE = 'No hay conexión. Revisa tu internet e inténtalo de nuevo.';

export function errorStatus(err: unknown): number | null {
  return err instanceof HttpErrorResponse ? err.status : null;
}

/** Código de error de Calendar, o null. */
export function errorCode(err: unknown): string | null {
  if (!(err instanceof HttpErrorResponse)) return null;
  const body = err.error as { code?: unknown } | null;
  return body && typeof body === 'object' && typeof body.code === 'string' ? body.code : null;
}

/** Texto para el cliente; los códigos conocidos no usan el mensaje del backend. */
export function errorMessage(err: unknown, fallback = 'No se pudo completar la solicitud.'): string {
  if (errorStatus(err) === 0) return OFFLINE;
  switch (errorCode(err)) {
    case SLOT_TAKEN:
      return 'Esa hora se acaba de ocupar. Elige otra.';
    case 'Calendar.ChangeTooLate':
      return 'Falta muy poco para la cita y ya no se puede cambiar en línea. Contacta a la oficina.';
    case 'Calendar.BookingNotAvailable':
      return 'La reserva no está disponible en este momento.';
    case 'Calendar.DailyCapReached':
      return 'Llegaste al límite de reservas de hoy. Prueba otro día o contacta a la oficina.';
    case 'Calendar.RangeTooLong':
      return 'Ese rango es demasiado largo. Elige uno más corto.';
    default:
      return fallback;
  }
}

/** Texto del error de la búsqueda (429 = demasiadas búsquedas seguidas). */
export function searchErrorMessage(err: unknown): string {
  const status = errorStatus(err);
  if (status === 0) return OFFLINE;
  if (status === 429) return 'Estás buscando muy rápido. Inténtalo de nuevo en un momento.';
  return 'No pudimos buscar tus citas.';
}

/** UUID v4 para `Idempotency-Key`; `randomUUID` solo existe en contextos seguros. */
export function newIdempotencyKey(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID();
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}
