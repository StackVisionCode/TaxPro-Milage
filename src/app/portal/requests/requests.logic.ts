import { HttpErrorResponse } from '@angular/common/http';

import {
  DocumentRequest,
  DueInfo,
  FormSummary,
  RequestFilter,
  RequestItem,
  RequestUpload,
  UploadPolicy,
} from './requests.model';

// Lógica pura de Solicitudes: fechas civiles, filtros, orden, progreso y textos de subida.
// Espejo de `LogicaSolicitudes.swift` (iPhone) y de `customer-requests/requests.logic.ts` (portal web).

export const PAGE_SIZE = 10;

// ---------- Fechas civiles (días en la zona de la oficina) ----------

/** Los primeros `YYYY-MM-DD` de una fecha del API (`dueOn`, o `dueAtUtc` en datos antiguos). */
export function civilKey(value: string | null | undefined): string | null {
  const match = /^\d{4}-\d{2}-\d{2}/.exec(value ?? '');
  return match ? match[0] : null;
}

/** `YYYY-MM-DD` de hoy en esa zona; con una zona desconocida, el día UTC. */
export function todayKey(zone: string | null | undefined, now: Date = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: zone || 'UTC',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(now);
    const pick = (type: string) => parts.find((part) => part.type === type)?.value ?? '';
    const key = `${pick('year')}-${pick('month')}-${pick('day')}`;
    if (/^\d{4}-\d{2}-\d{2}$/.test(key)) return key;
  } catch {
    // zona no válida: cae al día UTC
  }
  return now.toISOString().slice(0, 10);
}

/** Medianoche UTC (ms) de una clave civil; null si la fecha no existe (30 de febrero). */
export function keyToUtc(key: string): number | null {
  const parts = key.split('-').map((part) => Number(part));
  if (parts.length !== 3 || parts.some((part) => !Number.isInteger(part))) return null;
  const time = Date.UTC(parts[0], parts[1] - 1, parts[2]);
  const date = new Date(time);
  if (date.getUTCFullYear() !== parts[0] || date.getUTCMonth() !== parts[1] - 1 || date.getUTCDate() !== parts[2]) {
    return null;
  }
  return time;
}

/** 0 vence hoy, -1 venció ayer. null si no hay fecha. */
export function daysUntilDue(due: string | null | undefined, zone: string, now: Date = new Date()): number | null {
  const key = civilKey(due);
  const until = key ? keyToUtc(key) : null;
  const from = keyToUtc(todayKey(zone, now));
  if (until === null || from === null) return null;
  return Math.round((until - from) / 86_400_000);
}

const MONTHS = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/** "28 nov". */
export function shortDate(value: string | null | undefined): string | null {
  const key = civilKey(value);
  if (!key || keyToUtc(key) === null) return null;
  const [, month, day] = key.split('-').map((part) => Number(part));
  return `${day} ${MONTHS[month - 1]}`;
}

/** "28 nov 2026". */
export function mediumDate(value: string | null | undefined): string | null {
  const short = shortDate(value);
  return short ? `${short} ${civilKey(value)!.slice(0, 4)}` : null;
}

function instant(value: string | null | undefined): number | null {
  if (!value) return null;
  const time = Date.parse(value);
  return Number.isNaN(time) ? null : time;
}

// ---------- Cálculos de la bandeja ----------

/** Vencimiento relativo con su fecha corta. `due` = `dueOn ?? dueAtUtc`. */
export function dueInfo(due: string | null | undefined, zone: string, now: Date = new Date()): DueInfo | null {
  const days = daysUntilDue(due, zone, now);
  const date = shortDate(due);
  if (days === null || !date) return null;
  if (days < 0) return { days, date, tone: 'danger', label: `Vencida hace ${-days} ${days === -1 ? 'día' : 'días'}` };
  if (days === 0) return { days, date, tone: 'warning', label: 'Vence hoy' };
  if (days === 1) return { days, date, tone: 'warning', label: 'Vence mañana' };
  return { days, date, tone: 'neutral', label: `Vence en ${days} días` };
}

/** Recién enviada cuenta como "en revisión" hasta la próxima carga. */
export function effectiveStatus(request: DocumentRequest, sent: ReadonlySet<string>): string {
  return sent.has(request.id) && request.status === 'Pending' ? 'Submitted' : request.status;
}

function formMatches(form: FormSummary, filter: RequestFilter): boolean {
  if (filter === 'all') return true;
  if (filter === 'submitted') return form.status === 'Submitted' || form.status === 'Completed';
  return form.status === 'Pending' || form.status === 'Returned';
}

function documentMatches(status: string, filter: RequestFilter): boolean {
  if (filter === 'all') return true;
  if (filter === 'submitted') return status === 'Submitted' || status === 'Accepted';
  return status === 'Pending' || status === 'Rejected';
}

/** Formularios y documentos del filtro: lo vencido primero y luego por vencimiento (orden estable). */
export function visibleItems(
  requests: DocumentRequest[],
  forms: FormSummary[],
  filter: RequestFilter,
  sent: ReadonlySet<string>,
  zone: string,
  now: Date = new Date(),
): RequestItem[] {
  const items: { urgency: number; item: RequestItem }[] = [];
  for (const form of forms) {
    if (!formMatches(form, filter)) continue;
    const urgency = form.isOverdue ? -Infinity : instant(form.dueAtUtc) ?? Infinity;
    items.push({ urgency, item: { kind: 'form', id: `form:${form.id}`, form } });
  }
  for (const request of requests) {
    if (!documentMatches(effectiveStatus(request, sent), filter)) continue;
    const overdue = !!request.dueAtUtc && (daysUntilDue(request.dueOn ?? request.dueAtUtc, zone, now) ?? 0) < 0;
    const urgency = overdue ? -Infinity : instant(request.dueAtUtc) ?? Infinity;
    items.push({ urgency, item: { kind: 'document', id: `documents:${request.id}`, request } });
  }
  return items
    .map((entry, index) => ({ ...entry, index }))
    .sort((a, b) => (a.urgency !== b.urgency ? (a.urgency < b.urgency ? -1 : 1) : a.index - b.index))
    .map((entry) => entry.item);
}

/** "X de N completas": documentos aceptados + formularios enviados o completados, sobre todo lo no cancelado. */
export function progressOf(requests: DocumentRequest[], forms: FormSummary[]): { done: number; total: number } {
  let done = 0;
  let total = 0;
  for (const request of requests) {
    if (request.status === 'Cancelled') continue;
    total += 1;
    if (request.status === 'Accepted') done += 1;
  }
  for (const form of forms) {
    if (form.status === 'Cancelled') continue;
    total += 1;
    if (form.status === 'Completed' || form.status === 'Submitted') done += 1;
  }
  return { done, total };
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function uploadLabel(upload: RequestUpload): string {
  return upload.phase === 'uploading' ? `Subiendo ${upload.percent}%` : 'Buscando virus…';
}

export function uploadFraction(upload: RequestUpload): number {
  return upload.phase === 'uploading' ? upload.percent : 100;
}

// ---------- Errores del API ----------

export function httpStatus(error: unknown): number | null {
  return error instanceof HttpErrorResponse ? error.status : null;
}

/** Código de negocio del cuerpo del error (`code`; algunos guards del gateway usan `error`). */
export function apiCode(error: unknown): string | null {
  if (!(error instanceof HttpErrorResponse)) return null;
  const body = error.error as { code?: unknown; error?: unknown } | null;
  if (!body || typeof body !== 'object') return null;
  if (typeof body.code === 'string') return body.code;
  return typeof body.error === 'string' ? body.error : null;
}

// ---------- Textos de subida (`upload-policy.service.ts`) ----------

export const NO_CONNECTION = 'No hay conexión. Revisa tu internet e inténtalo de nuevo.';
export const UPLOAD_NOT_AVAILABLE =
  'Tu oficina no ha habilitado las subidas para ti. Comunícate con ella para enviar esto.';

const emptyFile = (name: string) => `${name} está vacío. Elige un archivo con contenido.`;
const unsupportedType = (name: string) => `${name} no es un tipo de archivo que tu oficina acepte.`;

export function fileContentType(file: File): string {
  return file.type || 'application/octet-stream';
}

/** Por qué un archivo no se puede subir con esta política (null = se puede). El servidor valida de nuevo. */
export function uploadRejection(file: File, policy: UploadPolicy | null): string | null {
  if (file.size === 0) return emptyFile(file.name);
  if (!policy) return null;
  const dot = file.name.lastIndexOf('.');
  const extension = dot >= 0 ? file.name.slice(dot).toLowerCase() : '';
  const type = fileContentType(file).toLowerCase();
  const extensions = (policy.allowedExtensions ?? []).map((item) => item.toLowerCase());
  const types = (policy.allowedContentTypes ?? []).map((item) => item.toLowerCase());
  if (!extensions.includes(extension) || !types.includes(type)) return unsupportedType(file.name);
  if (file.size > policy.maxFileSizeBytes) return `${file.name} pesa más de ${formatBytes(policy.maxFileSizeBytes)}.`;
  return null;
}

/** Rechazo del servidor que no se arregla reintentando. */
export function definitiveRejection(error: unknown, name: string): string | null {
  switch (apiCode(error)) {
    case 'File.UnsupportedType':
      return unsupportedType(name);
    case 'File.TooLarge':
      return `${name} pesa más de lo que tu oficina permite.`;
    case 'File.InvalidSize':
      return emptyFile(name);
    case 'StorageQuota.Exceeded':
      return 'El almacenamiento de tu oficina está lleno, así que este archivo no se puede enviar. Comunícate con tu oficina.';
    default:
      return null;
  }
}

/** Sin conexión, límite de peticiones (429) o sobrecarga (503); si no, el texto de reserva. */
export function failureMessage(error: unknown, fallback: string): string {
  const status = httpStatus(error);
  if (status === null) return fallback;
  const code = apiCode(error);
  if (status === 0) return NO_CONNECTION;
  if (status === 429 && (code === null || code === 'RateLimit.Exceeded')) {
    return 'Estás haciendo solicitudes muy rápido. Espera un momento e inténtalo de nuevo.';
  }
  if (status === 503 && (code === null || code === 'LoadShedding.Active')) {
    return 'Estamos recibiendo más solicitudes de lo normal. Inténtalo de nuevo en un momento.';
  }
  return fallback;
}

/** "PDF, JPG, PNG y 3 más · hasta 25.0 MB". */
export function uploadHint(policy: UploadPolicy | null): string | null {
  if (!policy || !policy.allowedExtensions?.length) return null;
  const names = policy.allowedExtensions.map((item) => item.replace(/\./g, '').toUpperCase());
  const rest = names.length > 6 ? ` y ${names.length - 6} más` : '';
  return `${names.slice(0, 6).join(', ')}${rest} · hasta ${formatBytes(policy.maxFileSizeBytes)}`;
}
