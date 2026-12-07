/**
 * Días de calendario en una zona IANA, como claves "YYYY-MM-DD", y los textos en español de fechas y horas.
 * La aritmética de días se hace sobre la clave (en UTC) y solo se pasa a un instante al pedir datos: así el
 * teléfono no mete su propia zona. Todo lo que se muestra va en la zona de la oficina.
 */

const DAY_MS = 86_400_000;
export const DEFAULT_ZONE = 'Etc/UTC';
const LOCALE = 'es-US';

// ---- Instantes y zonas ----

/** Instante del backend; un texto sin zona se toma como UTC. */
export function parseInstant(text: string | null | undefined): Date | null {
  if (!text) return null;
  const hasZone = /(Z|[+-]\d{2}:?\d{2})$/i.test(text);
  const iso = hasZone || !text.includes('T') ? text : `${text}Z`;
  const date = new Date(iso);
  return Number.isNaN(date.getTime()) ? null : date;
}

/** Zona IANA de la oficina, o `Etc/UTC` si falta o el sistema no la conoce. */
export function validZone(candidate: string | null | undefined): string {
  const clean = (candidate ?? '').trim();
  if (!clean) return DEFAULT_ZONE;
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: clean });
    return clean;
  } catch {
    return DEFAULT_ZONE;
  }
}

const formatters = new Map<string, Intl.DateTimeFormat>();

function formatter(locale: string, zone: string, options: Intl.DateTimeFormatOptions): Intl.DateTimeFormat {
  const key = `${locale}|${zone}|${JSON.stringify(options)}`;
  let f = formatters.get(key);
  if (!f) {
    f = new Intl.DateTimeFormat(locale, { ...options, timeZone: zone });
    formatters.set(key, f);
  }
  return f;
}

function parts(date: Date, zone: string, options: Intl.DateTimeFormatOptions, locale = LOCALE): Record<string, string> {
  const out: Record<string, string> = {};
  for (const p of formatter(locale, zone, options).formatToParts(date)) {
    if (p.type !== 'literal') out[p.type] = p.value;
  }
  return out;
}

// ---- Claves de día ----

/** "YYYY-MM-DD" del instante en la zona dada. */
export function dayKey(date: Date, zone: string): string {
  const p = parts(date, zone, { year: 'numeric', month: '2-digit', day: '2-digit' }, 'en-CA');
  return `${p['year']}-${p['month']}-${p['day']}`;
}

export function todayKey(zone: string, now: Date = new Date()): string {
  return dayKey(now, zone);
}

/** "YYYY-MM-DD" de una fecha civil ("YYYY-MM-DD" o su medianoche UTC del backend); "" si no hay. */
export function civilKey(text: string | null | undefined): string {
  return /^(\d{4}-\d{2}-\d{2})/.exec(text ?? '')?.[1] ?? '';
}

function keyToUtc(key: string): number {
  const [y, m, d] = key.split('-').map(Number);
  return Date.UTC(y || 1970, (m || 1) - 1, d || 1);
}

function utcToKey(ms: number): string {
  return new Date(ms).toISOString().slice(0, 10);
}

/** Desfase de la zona en ese instante (local − UTC), en ms. */
function offsetMs(date: Date, zone: string): number {
  const p = parts(
    date,
    zone,
    { year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false },
    'en-US'
  );
  const asUtc = Date.UTC(
    Number(p['year']),
    Number(p['month']) - 1,
    Number(p['day']),
    Number(p['hour']) % 24,
    Number(p['minute']),
    Number(p['second'])
  );
  return asUtc - Math.floor(date.getTime() / 1000) * 1000;
}

/** Instante UTC de la medianoche local de `key` en la zona (respeta el cambio de hora). */
export function zonedStartUtc(key: string, zone: string): Date {
  const guess = keyToUtc(key);
  const first = offsetMs(new Date(guess), zone);
  let result = guess - first;
  // Si el desfase cambia entre la suposición y el resultado (DST), se corrige una vez.
  const second = offsetMs(new Date(result), zone);
  if (second !== first) result = guess - second;
  return new Date(result);
}

export function addDays(key: string, days: number): string {
  return utcToKey(keyToUtc(key) + days * DAY_MS);
}

/** Días civiles de `from` a `to` (negativo si `to` es anterior). */
export function daysBetween(from: string, to: string): number {
  return Math.round((keyToUtc(to) - keyToUtc(from)) / DAY_MS);
}

/** 0 = domingo. */
export function dayOfWeek(key: string): number {
  return new Date(keyToUtc(key)).getUTCDay();
}

/** Domingo de la semana de `key` (convención de EE. UU., la misma del portal). */
export function startOfWeek(key: string): string {
  return addDays(key, -dayOfWeek(key));
}

/** `count` claves consecutivas desde `start`. */
export function daysFrom(start: string, count: number): string[] {
  return Array.from({ length: Math.max(0, count) }, (_, i) => addDays(start, i));
}

/** Primer día del mes siguiente (o anterior) a `key`. */
export function shiftMonth(key: string, months: number): string {
  const [y, m] = key.split('-').map(Number);
  return utcToKey(Date.UTC(y, m - 1 + months, 1));
}

/** Semanas completas (domingo–sábado) que cubren el mes de `key`. */
export function monthGrid(key: string): string[] {
  const first = `${key.slice(0, 7)}-01`;
  const start = startOfWeek(first);
  const last = addDays(shiftMonth(first, 1), -1);
  const end = addDays(startOfWeek(last), 6);
  return daysFrom(start, daysBetween(start, end) + 1);
}

/** Rango [medianoche de `firstKey`, medianoche del día después de `lastKey`) en ISO UTC. */
export function rangeUtc(firstKey: string, lastKey: string, zone: string): { from: string; to: string } {
  return {
    from: zonedStartUtc(firstKey, zone).toISOString(),
    to: zonedStartUtc(addDays(lastKey, 1), zone).toISOString(),
  };
}

/** Hora del día (0–23) en la zona. */
export function hourOfDay(date: Date, zone: string): number {
  return Number(parts(date, zone, { hour: '2-digit', hour12: false }, 'en-US')['hour']) % 24;
}

// ---- Textos ----

const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const noDots = (s: string) => s.replace(/\./g, '');
const noon = (key: string) => new Date(keyToUtc(key) + DAY_MS / 2);
const keyParts = (key: string, options: Intl.DateTimeFormatOptions) => parts(noon(key), 'UTC', options);

/** "Lun" */
export const weekdayShort = (key: string) => capitalize(noDots(keyParts(key, { weekday: 'short' })['weekday'] ?? ''));
/** "20" */
export const dayNumber = (key: string) => String(Number(key.slice(8, 10)) || 0);
/** "Viernes 20" */
export const weekdayAndNumber = (key: string) =>
  `${capitalize(keyParts(key, { weekday: 'long' })['weekday'] ?? '')} ${dayNumber(key)}`;
/** "20 nov" */
export const dayAndMonth = (key: string) => `${dayNumber(key)} ${noDots(keyParts(key, { month: 'short' })['month'] ?? '')}`;
/** "Viernes, 20 nov" */
export const dayWithMonth = (key: string) =>
  `${capitalize(keyParts(key, { weekday: 'long' })['weekday'] ?? '')}, ${dayAndMonth(key)}`;
/** "viernes, 20 de noviembre" (lectores de pantalla). */
export function fullDay(key: string): string {
  const p = keyParts(key, { weekday: 'long', month: 'long' });
  return `${p['weekday']}, ${dayNumber(key)} de ${p['month']}`;
}
/** "Noviembre 2026" */
export const monthAndYear = (key: string) => `${capitalize(keyParts(key, { month: 'long' })['month'] ?? '')} ${key.slice(0, 4)}`;

/** "16 – 22 nov, 2026" / "30 nov – 6 dic, 2026". */
export function rangeLabel(first: string, last: string): string {
  const sameMonth = first.slice(0, 7) === last.slice(0, 7);
  return `${sameMonth ? dayNumber(first) : dayAndMonth(first)} – ${dayAndMonth(last)}, ${last.slice(0, 4)}`;
}

/** "30 min", "1 h", "1 h 30 min". */
export function durationLabel(minutes: number): string {
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest === 0 ? `${hours} h` : `${hours} h ${rest} min`;
}

/** Textos de fecha y hora en la zona de la oficina. */
export class CalendarFormat {
  readonly zone: string;

  constructor(zone: string) {
    this.zone = validZone(zone);
  }

  dayKey(date: Date): string {
    return dayKey(date, this.zone);
  }

  today(now: Date = new Date()): string {
    return todayKey(this.zone, now);
  }

  private clock(date: Date): { time: string; suffix: string } {
    const p = parts(date, this.zone, { hour: 'numeric', minute: '2-digit', hour12: true }, 'en-US');
    const pm = (p['dayPeriod'] ?? '').toUpperCase().startsWith('P');
    return { time: `${p['hour']}:${p['minute']}`, suffix: pm ? 'p. m.' : 'a. m.' };
  }

  /** "3:00 p. m." */
  time(date: Date | null): string {
    if (!date) return '';
    const c = this.clock(date);
    return `${c.time} ${c.suffix}`;
  }

  /** "3:00" (la franja Mañana / Tarde / Noche o el sufijo ya dicen el resto). */
  shortTime(date: Date | null): string {
    return date ? this.clock(date).time : '';
  }

  /** "a. m." / "p. m." */
  timeSuffix(date: Date | null): string {
    return date ? this.clock(date).suffix : '';
  }

  /** "viernes, 20 de noviembre" */
  longDay(date: Date | null): string {
    return date ? fullDay(this.dayKey(date)) : '';
  }

  /** "vie, 20 nov" (con el año si no es el actual). */
  shortDay(date: Date | null, now: Date = new Date()): string {
    if (!date) return '';
    const key = this.dayKey(date);
    const weekday = noDots(keyParts(key, { weekday: 'short' })['weekday'] ?? '');
    const sameYear = key.slice(0, 4) === this.today(now).slice(0, 4);
    return `${weekday}, ${dayAndMonth(key)}${sameYear ? '' : ` ${key.slice(0, 4)}`}`;
  }

  /** "mar 24, 11:00 a. m." — para el botón "Continuar · …". */
  dayAndTime(date: Date | null): string {
    if (!date) return '';
    const key = this.dayKey(date);
    const weekday = noDots(keyParts(key, { weekday: 'short' })['weekday'] ?? '');
    return `${weekday} ${dayNumber(key)}, ${this.time(date)}`;
  }

  /** "Viernes, 20 de noviembre · 3:00 p. m. – 4:00 p. m." */
  when(start: Date | null, end: Date | null): string {
    if (!start) return '';
    const day = capitalize(this.longDay(start));
    return end ? `${day} · ${this.time(start)} – ${this.time(end)}` : `${day} · ${this.time(start)}`;
  }

  /** "hora del este (ET)"; si el sistema no conoce el nombre, el id IANA tal cual. */
  get zoneName(): string {
    if (this.zone === DEFAULT_ZONE) return 'UTC';
    try {
      const now = new Date();
      const name = parts(now, this.zone, { timeZoneName: 'longGeneric' })['timeZoneName'] ?? '';
      if (!name || /^(GMT|UTC)/i.test(name)) return this.zone;
      const short = parts(now, this.zone, { timeZoneName: 'shortGeneric' }, 'en-US')['timeZoneName'] ?? '';
      return short && !short.startsWith('GMT') && short.length <= 5 ? `${name} (${short})` : name;
    } catch {
      return this.zone;
    }
  }

  /** "Horas en hora del este (ET)". */
  get zoneLegend(): string {
    return `Horas en ${this.zoneName}`;
  }

  /** Para un vencimiento: "hoy", "mañana", "ayer", "en 3 días", "hace 2 días". */
  relativeDue(key: string, now: Date = new Date()): string {
    const days = daysBetween(this.today(now), key);
    if (days === 0) return 'hoy';
    if (days === 1) return 'mañana';
    if (days === -1) return 'ayer';
    return days > 1 ? `en ${days} días` : `hace ${-days} días`;
  }
}
