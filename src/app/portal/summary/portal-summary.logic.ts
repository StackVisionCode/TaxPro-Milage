/**
 * Lógica pura del resumen del portal (Inicio y "Más").
 *
 * Espejo de la app de iPhone: `LogicaSolicitudes` (progreso, pendientes, "siguiente paso"),
 * `LogicaCalendario.proximo` (lo próximo del calendario) y las reglas de acceso por módulo
 * (`portal-features.ts` del portal web). Sin Angular ni HTTP: solo cálculos.
 */
import { parseUtcDateOrNull } from '../../communication/utc-date.util';

// ---------------------------------------------------------------------------
// DTOs (solo los campos que el resumen lee)
// ---------------------------------------------------------------------------

/** `PortalClientRequestResponse` — GET /tasks/portal/client-requests */
export interface PortalClientRequest {
  id: string;
  title?: string | null;
  /** Pending | Submitted | Accepted | Rejected | Cancelled */
  status: string;
  dueAtUtc?: string | null;
  dueOn?: string | null;
  createdAtUtc?: string | null;
}

/** `PortalFormRequestSummary` — GET /tasks/portal/forms */
export interface PortalFormSummary {
  id: string;
  title?: string | null;
  /** Pending | Submitted | Returned | Completed | Cancelled */
  status: string;
  dueAtUtc?: string | null;
  dueOn?: string | null;
  isOverdue?: boolean;
  progressPercent?: number | null;
}

/** GET /calendar/portal/appointments */
export interface PortalAppointment {
  id: string;
  startUtc: string;
  endUtc?: string | null;
  title?: string | null;
  isVirtual?: boolean;
  meetingId?: string | null;
  /** Confirmed | Requested | Cancelled */
  status?: string | null;
}

/** GET /communication/meetings?scope=upcoming */
export interface PortalMeeting {
  id: string;
  title?: string | null;
  /** Scheduled | Live | … */
  status: string;
  scheduledForUtc?: string | null;
  startedAtUtc?: string | null;
  endsAtUtc?: string | null;
}

// ---------------------------------------------------------------------------
// Acceso por módulo
// ---------------------------------------------------------------------------

export type PortalSection =
  | 'requests'
  | 'documents'
  | 'finances'
  | 'calendar'
  | 'meetings'
  | 'calls'
  | 'support'
  | 'messages';

export type PortalAction = 'callAudio' | 'callVideo' | 'bookAppointment' | 'upload' | 'startChat';

/** Por qué una sección no está disponible: la oficina no la contrató, o le quitó el permiso al cliente. */
export type LockReason = 'plan' | 'permission';

/** Lo que se sabe de `GET /auth/me/access`. `null` = no se sabe: no se esconde nada (decide el servidor). */
export interface PortalAccess {
  permissions: Set<string> | null;
  modules: Set<string> | null;
}

interface Requirement {
  modules: string[];
  anyOf: string[];
  allOf?: string[];
}

const SECTION_REQUIREMENTS: Record<PortalSection, Requirement> = {
  requests: { modules: ['planner'], anyOf: ['tasks.portal.client_requests', 'tasks.portal.forms'] },
  documents: { modules: ['documents'], anyOf: ['cloudstorage.file.view'] },
  finances: {
    modules: ['financial_insights', 'documents'],
    anyOf: ['financial.portal.import'],
    allOf: ['cloudstorage.file.upload'],
  },
  calendar: { modules: ['planner'], anyOf: ['calendar.portal.read'] },
  meetings: { modules: ['meetings'], anyOf: ['communication.meeting.join'] },
  calls: { modules: ['comms'], anyOf: ['communication.call.start', 'communication.videocall.start'] },
  // Soporte está exento del plan a propósito.
  support: { modules: [], anyOf: ['communication.support.open'] },
  messages: { modules: ['comms'], anyOf: ['communication.chat.start', 'communication.chat.reply'] },
};

const ACTION_REQUIREMENTS: Record<PortalAction, Requirement> = {
  callAudio: { modules: ['comms'], anyOf: ['communication.call.start'], allOf: ['portal.calls.use'] },
  callVideo: { modules: ['comms'], anyOf: ['communication.videocall.start'], allOf: ['portal.calls.use'] },
  bookAppointment: { modules: ['planner'], anyOf: ['calendar.portal.book'] },
  upload: { modules: ['documents'], anyOf: ['cloudstorage.file.upload'] },
  startChat: { modules: ['comms'], anyOf: ['communication.chat.start'] },
};

/** Primero el plan (es la explicación más honesta), luego el permiso. Sin datos no se bloquea nada. */
function evaluate(access: PortalAccess | null, req: Requirement): LockReason | null {
  if (!access) return null;
  const { modules, permissions } = access;
  if (modules && req.modules.some((m) => !modules.has(m))) return 'plan';
  if (!permissions) return null;
  const any = req.anyOf.length === 0 || req.anyOf.some((p) => permissions.has(p));
  const all = (req.allOf ?? []).every((p) => permissions.has(p));
  return any && all ? null : 'permission';
}

export function sectionLock(access: PortalAccess | null, section: PortalSection): LockReason | null {
  return evaluate(access, SECTION_REQUIREMENTS[section]);
}

export function actionAllowed(access: PortalAccess | null, action: PortalAction): boolean {
  return evaluate(access, ACTION_REQUIREMENTS[action]) === null;
}

export function hasPermission(access: PortalAccess | null, permission: string): boolean {
  return access?.permissions ? access.permissions.has(permission) : true;
}

/** Texto para la persona cuando una sección está bloqueada. Nunca nombra planes ni precios. */
export function lockMessage(section: PortalSection, reason: LockReason): string {
  const plan = reason === 'plan';
  const generic = (what: string) =>
    plan
      ? `Tu oficina no tiene activado ${what}. Habla con tu oficina si lo necesitas.`
      : `Tu oficina no te ha dado acceso a ${what}. Escríbele para pedirlo.`;
  const comms = (name: string) =>
    plan
      ? `${name} no está incluido en el plan de tu oficina. Habla con tu oficina si lo necesitas.`
      : `Tu oficina desactivó ${name.toLowerCase()} para tu cuenta. Habla con tu oficina si lo necesitas.`;
  switch (section) {
    case 'requests':
      return generic('las solicitudes');
    case 'documents':
      return generic('los documentos');
    case 'finances':
      return generic('el envío de estados de cuenta');
    case 'calendar':
      return plan
        ? 'Tu oficina no tiene activado el calendario. Escríbele si necesitas agendar una cita.'
        : 'Tu oficina no te ha dado acceso al calendario. Escríbele para pedirlo.';
    case 'meetings':
      return comms('Reuniones');
    case 'calls':
      return comms('Llamadas');
    case 'support':
      return comms('Soporte');
    case 'messages':
      return comms('Mensajes');
  }
}

// ---------------------------------------------------------------------------
// Fechas
// ---------------------------------------------------------------------------

const DAY_MS = 86_400_000;

function instant(value: string | null | undefined): number | null {
  return parseUtcDateOrNull(value)?.getTime() ?? null;
}

/** Una zona IANA que `Intl` no conoce cae a la del teléfono. */
function safeZone(zone: string | null | undefined): string | undefined {
  if (!zone) return undefined;
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: zone });
    return zone;
  } catch {
    return undefined;
  }
}

/** `YYYY-MM-DD` de un instante leído en la zona. */
export function dayKey(at: Date, zone?: string | null): string {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: safeZone(zone),
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(at);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? '';
  return `${get('year')}-${get('month')}-${get('day')}`;
}

/** Los primeros `YYYY-MM-DD` de una fecha del API (`dueOn`, o `dueAtUtc` en datos antiguos). */
export function civilKey(value: string | null | undefined): string | null {
  const match = /^\d{4}-\d{2}-\d{2}/.exec(value ?? '');
  return match ? match[0] : null;
}

function keyToUtc(key: string): number {
  const [y, m, d] = key.split('-').map(Number);
  return Date.UTC(y, m - 1, d);
}

function daysBetween(fromKey: string, toKey: string): number {
  return Math.round((keyToUtc(toKey) - keyToUtc(fromKey)) / DAY_MS);
}

function addDays(key: string, days: number): string {
  return new Date(keyToUtc(key) + days * DAY_MS).toISOString().slice(0, 10);
}

function zoneOffsetMs(at: number, zone?: string): number {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: zone,
    hour12: false,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  }).formatToParts(new Date(at));
  const get = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  // Con `hour12: false` algunos motores escriben la medianoche como "24".
  const asUtc = Date.UTC(get('year'), get('month') - 1, get('day'), get('hour') % 24, get('minute'), get('second'));
  return asUtc - Math.floor(at / 1000) * 1000;
}

/** Instante UTC de la medianoche de ese día en la zona. */
export function zonedStartOfDay(key: string, zone?: string | null): Date {
  const tz = safeZone(zone);
  const utc = keyToUtc(key);
  let at = utc - zoneOffsetMs(utc, tz);
  at = utc - zoneOffsetMs(at, tz);
  return new Date(at);
}

function clean(text: string): string {
  return text.replace(/\./g, '').trim();
}

/** "28 nov" (día-mes fijo). */
function shortDate(key: string): string {
  return clean(
    new Intl.DateTimeFormat('es', { day: 'numeric', month: 'short', timeZone: 'UTC' }).format(
      new Date(keyToUtc(key))
    )
  );
}

/** "10:00 a. m." en la zona de la oficina. */
function hourLabel(at: Date, zone?: string | null): string {
  return new Intl.DateTimeFormat('es-US', {
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
    timeZone: safeZone(zone),
  }).format(at);
}

/** "mar 24, 11:00 a. m." */
function dayAndHour(at: Date, zone?: string | null): string {
  const parts = new Intl.DateTimeFormat('es-US', {
    weekday: 'short',
    day: 'numeric',
    timeZone: safeZone(zone),
  }).formatToParts(at);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? '';
  return `${clean(get('weekday'))} ${get('day')}, ${hourLabel(at, zone)}`;
}

// ---------------------------------------------------------------------------
// Solicitudes: progreso, pendientes y "siguiente paso"
// ---------------------------------------------------------------------------

export interface RequestsProgress {
  /** Documentos aceptados + formularios enviados o completados. */
  completed: number;
  /** Todo lo no cancelado. */
  total: number;
  inReview: number;
  rejected: number;
  /** 0–1 */
  fraction: number;
  /** 0–100 */
  percent: number;
}

export function requestsProgress(requests: PortalClientRequest[], forms: PortalFormSummary[]): RequestsProgress {
  let completed = 0;
  let total = 0;
  let inReview = 0;
  let rejected = 0;
  for (const r of requests) {
    if (r.status === 'Cancelled') continue;
    total++;
    if (r.status === 'Accepted') completed++;
    else if (r.status === 'Submitted') inReview++;
    else if (r.status === 'Rejected') rejected++;
  }
  for (const f of forms) {
    if (f.status === 'Cancelled') continue;
    total++;
    if (f.status === 'Completed') completed++;
    else if (f.status === 'Submitted') {
      completed++;
      inReview++;
    }
  }
  const fraction = total > 0 ? completed / total : 0;
  return { completed, total, inReview, rejected, fraction, percent: Math.round(fraction * 100) };
}

export interface RequestsCounts {
  /** Solicitudes de documento que el cliente aún no envió. */
  pendingDocuments: number;
  /** Formularios por completar (pendientes + devueltos). */
  pendingForms: number;
  /** Formularios que la oficina devolvió ("con cambios"). */
  returnedForms: number;
  /** Solicitudes de documento que la oficina no aceptó. */
  rejectedDocuments: number;
  /** Lo mismo que el filtro "Por hacer": pendientes + rechazadas + formularios por completar. */
  todo: number;
}

export function requestsCounts(requests: PortalClientRequest[], forms: PortalFormSummary[]): RequestsCounts {
  const pendingDocuments = requests.filter((r) => r.status === 'Pending').length;
  const rejectedDocuments = requests.filter((r) => r.status === 'Rejected').length;
  const returnedForms = forms.filter((f) => f.status === 'Returned').length;
  const pendingForms = forms.filter((f) => f.status === 'Pending').length + returnedForms;
  return {
    pendingDocuments,
    pendingForms,
    returnedForms,
    rejectedDocuments,
    todo: pendingDocuments + rejectedDocuments + pendingForms,
  };
}

export interface DueInfo {
  /** 0 vence hoy, -1 venció ayer. */
  days: number;
  /** "Vence hoy", "Vence mañana", "Vence en N días" o "Vencida hace N días". */
  label: string;
  /** "28 nov" */
  date: string;
  overdue: boolean;
}

/** Vencimiento relativo: días civiles en la zona de la oficina. `due` = `dueOn ?? dueAtUtc`. */
export function dueInfo(due: string | null | undefined, zone?: string | null, now = new Date()): DueInfo | null {
  const key = civilKey(due);
  if (!key || Number.isNaN(keyToUtc(key))) return null;
  const days = daysBetween(dayKey(now, zone), key);
  let label: string;
  if (days < 0) label = `Vencida hace ${-days} ${days === -1 ? 'día' : 'días'}`;
  else if (days === 0) label = 'Vence hoy';
  else if (days === 1) label = 'Vence mañana';
  else label = `Vence en ${days} días`;
  return { days, label, date: shortDate(key), overdue: days < 0 };
}

export type NextStepKind = 'upload' | 'form' | 'rejected';

export interface NextStep {
  kind: NextStepKind;
  /** Id de la solicitud de documento o del formulario. */
  id: string;
  /** "Sube W-2 2025", "Completa …", "Revisa los cambios de …", "Mira por qué no se aceptó …". */
  title: string;
  /** Línea de detalle bajo el título. */
  meta: string;
  /** Texto del botón principal. */
  actionTitle: string;
  /** Estado corto a la derecha: "Pendiente", "Vencida", "Con cambios", "No aceptado". */
  note: string;
  /** `dueOn ?? dueAtUtc`; null si no tiene fecha (o es una rechazada). */
  due: string | null;
  overdue: boolean;
}

function uploadStep(r: PortalClientRequest, overdue: boolean): NextStep {
  return {
    kind: 'upload',
    id: r.id,
    title: `Sube ${r.title ?? ''}`.trim(),
    meta: 'Lo pidió tu oficina',
    actionTitle: 'Subir documento',
    note: overdue ? 'Vencida' : 'Pendiente',
    due: r.dueOn ?? r.dueAtUtc ?? null,
    overdue,
  };
}

function formStep(f: PortalFormSummary, overdue: boolean): NextStep {
  const returned = f.status === 'Returned';
  const percent = Math.round(f.progressPercent ?? 0);
  const name = f.title ?? '';
  return {
    kind: 'form',
    id: f.id,
    title: (returned ? `Revisa los cambios de ${name}` : `Completa ${name}`).trim(),
    meta: returned
      ? 'Tu oficina pidió cambios'
      : percent > 0
      ? `Llevas el ${percent}% · Lo pidió tu oficina`
      : 'Lo pidió tu oficina',
    actionTitle: returned ? 'Revisar cambios' : percent > 0 ? 'Continuar formulario' : 'Empezar',
    note: overdue ? 'Vencido' : returned ? 'Con cambios' : 'Pendiente',
    due: f.dueOn ?? f.dueAtUtc ?? null,
    overdue,
  };
}

/**
 * Pasos pendientes en el orden del panel: vencidos (el más vencido primero), con fecha (el más
 * próximo), sin fecha (formularios devueltos, formularios, documentos por antigüedad) y rechazados.
 */
export function nextSteps(
  requests: PortalClientRequest[],
  forms: PortalFormSummary[],
  now = new Date()
): NextStep[] {
  const pending = requests.filter((r) => r.status === 'Pending');
  const toFill = forms.filter((f) => f.status === 'Pending' || f.status === 'Returned');
  const at = (value: string | null | undefined) => instant(value) ?? Number.POSITIVE_INFINITY;

  const dated: { at: number; build: (overdue: boolean) => NextStep }[] = [];
  for (const r of pending) if (r.dueAtUtc) dated.push({ at: at(r.dueAtUtc), build: (o) => uploadStep(r, o) });
  for (const f of toFill) if (f.dueAtUtc) dated.push({ at: at(f.dueAtUtc), build: (o) => formStep(f, o) });
  dated.sort((a, b) => a.at - b.at || 0); // `sort` es estable: los empates conservan el orden

  const current = now.getTime();
  const steps: NextStep[] = [
    ...dated.filter((d) => d.at < current).map((d) => d.build(true)),
    ...dated.filter((d) => d.at >= current).map((d) => d.build(false)),
  ];
  const undated = toFill.filter((f) => !f.dueAtUtc);
  steps.push(...undated.filter((f) => f.status === 'Returned').map((f) => formStep(f, false)));
  steps.push(...undated.filter((f) => f.status !== 'Returned').map((f) => formStep(f, false)));
  steps.push(
    ...pending
      .filter((r) => !r.dueAtUtc)
      .sort((a, b) => at(a.createdAtUtc) - at(b.createdAtUtc) || 0)
      .map((r) => uploadStep(r, false))
  );
  steps.push(
    ...requests
      .filter((r) => r.status === 'Rejected')
      .map<NextStep>((r) => ({
        kind: 'rejected',
        id: r.id,
        title: `Mira por qué no se aceptó ${r.title ?? ''}`.trim(),
        meta: 'Tu oficina no lo aceptó',
        actionTitle: 'Ver motivo',
        note: 'No aceptado',
        due: null,
        overdue: false,
      }))
  );
  return steps;
}

// ---------------------------------------------------------------------------
// Calendario: lo próximo
// ---------------------------------------------------------------------------

export type NextEventKind = 'appointment' | 'meeting' | 'due';

export interface NextEvent {
  kind: NextEventKind;
  /** Id de la cita, de la reunión o de la solicitud/formulario que vence. */
  id: string;
  title: string;
  /** "Hoy, 3:00 p. m." / "Mañana, 9:00 a. m." / "mar 24, 11:00 a. m." / "En vivo ahora" / "Vence hoy". */
  when: string;
  isToday: boolean;
  /** Cita virtual o reunión: se entra por videollamada. */
  virtual: boolean;
  live: boolean;
  /** Sala de la cita virtual o la propia reunión; null si no hay. */
  meetingId: string | null;
}

interface Entry {
  kind: NextEventKind;
  id: string;
  title: string;
  /** Instante de inicio; en un vencimiento, la medianoche de la oficina de ese día. */
  at: number;
  end: number | null;
  /** Solo vencimientos: su día civil. */
  day: string | null;
  cancelled: boolean;
  live: boolean;
  virtual: boolean;
  meetingId: string | null;
}

/**
 * La próxima entrada vigente entre citas, reuniones de Communication y pendientes con fecha.
 * La sala de una cita virtual también llega como reunión: se muestra solo la cita.
 */
export function nextCalendarEvent(
  sources: {
    appointments: PortalAppointment[];
    meetings: PortalMeeting[];
    requests: PortalClientRequest[];
    forms: PortalFormSummary[];
  },
  zone?: string | null,
  now = new Date()
): NextEvent | null {
  const entries: Entry[] = [];
  const linked = new Set(
    sources.appointments.filter((a) => a.status !== 'Cancelled' && a.meetingId).map((a) => a.meetingId as string)
  );
  for (const a of sources.appointments) {
    const at = instant(a.startUtc);
    if (at === null) continue;
    entries.push({
      kind: 'appointment',
      id: a.id,
      title: a.title ?? '',
      at,
      end: instant(a.endUtc) ?? at,
      day: null,
      cancelled: a.status === 'Cancelled',
      live: false,
      virtual: !!a.isVirtual,
      meetingId: a.meetingId ?? null,
    });
  }
  for (const m of sources.meetings) {
    if (linked.has(m.id) || (m.status !== 'Scheduled' && m.status !== 'Live')) continue;
    const at = instant(m.scheduledForUtc || m.startedAtUtc);
    if (at === null) continue;
    entries.push({
      kind: 'meeting',
      id: m.id,
      title: m.title ?? '',
      at,
      end: instant(m.endsAtUtc),
      day: null,
      cancelled: false,
      live: m.status === 'Live',
      virtual: true,
      meetingId: m.id,
    });
  }
  const due = (id: string, title: string | null | undefined, on: string | null | undefined) => {
    const day = civilKey(on);
    if (!day || Number.isNaN(keyToUtc(day))) return;
    entries.push({
      kind: 'due',
      id,
      title: title ?? '',
      at: zonedStartOfDay(day, zone).getTime(),
      end: null,
      day,
      cancelled: false,
      live: false,
      virtual: false,
      meetingId: null,
    });
  };
  for (const r of sources.requests) if (r.status === 'Pending' && r.dueAtUtc) due(r.id, r.title, r.dueOn ?? r.dueAtUtc);
  for (const f of sources.forms)
    if ((f.status === 'Pending' || f.status === 'Returned') && f.dueAtUtc) due(f.id, f.title, f.dueOn ?? f.dueAtUtc);

  const today = dayKey(now, zone);
  const current = now.getTime();
  // Vigente: una cita o reunión que no terminó, o un vencimiento de hoy en adelante.
  const valid = entries.filter((e) => {
    if (e.cancelled) return false;
    if (e.day) return e.day >= today;
    if (e.live) return true;
    return (e.end ?? e.at) >= current;
  });
  if (valid.length === 0) return null;
  const next = valid.reduce((best, e) => (e.at < best.at ? e : best));

  const day = next.day ?? dayKey(new Date(next.at), zone);
  const start = new Date(next.at);
  let when: string;
  if (next.kind === 'due') {
    const days = daysBetween(today, day);
    when = `Vence ${days === 0 ? 'hoy' : days === 1 ? 'mañana' : `en ${days} días`}`;
  } else if (next.live) when = 'En vivo ahora';
  else if (day === today) when = `Hoy, ${hourLabel(start, zone)}`;
  else if (day === addDays(today, 1)) when = `Mañana, ${hourLabel(start, zone)}`;
  else when = dayAndHour(start, zone);

  return {
    kind: next.kind,
    id: next.id,
    title: next.title,
    when,
    isToday: day === today,
    virtual: next.virtual,
    live: next.live,
    meetingId: next.meetingId,
  };
}

/** Rango `from`/`to` (UTC) de hoy a `days` días en la zona de la oficina, para pedir las citas. */
export function agendaRange(zone: string | null | undefined, days: number, now = new Date()): { from: string; to: string } {
  const today = dayKey(now, zone);
  return {
    from: zonedStartOfDay(today, zone).toISOString(),
    to: zonedStartOfDay(addDays(today, days), zone).toISOString(),
  };
}
