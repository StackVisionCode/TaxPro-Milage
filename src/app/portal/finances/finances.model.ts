import { HttpErrorResponse } from '@angular/common/http';

// Finanzas del cliente: envíos de estados de cuenta a la oficina (`/financial/portal/import-batches`).
// Mismos modelos, reglas y textos que la app de iPhone (`ModelosFinanzas.swift`) y el portal web
// (`core/financial/portal-financial.model.ts`).

/** Estado de un estado de cuenta; el servidor lo manda como texto (versiones previas, como índice). */
export type ImportStatus =
  | 'AwaitingScan'
  | 'Ready'
  | 'Processing'
  | 'Completed'
  | 'NeedsReview'
  | 'Rejected'
  | 'Failed';

export const IMPORT_STATUSES: readonly ImportStatus[] = [
  'AwaitingScan',
  'Ready',
  'Processing',
  'Completed',
  'NeedsReview',
  'Rejected',
  'Failed',
];

export type FinanceTone = 'neutral' | 'info' | 'success' | 'warning' | 'danger';

export interface ImportDocument {
  id: string;
  fileId?: string | null;
  status: ImportStatus;
  /** Código interno del fallo; nunca se muestra tal cual (ver `documentFailureMessage`). */
  failureReason?: string | null;
  updatedAtUtc?: string | null;
}

export interface ImportBatch {
  id: string;
  customerId?: string | null;
  createdAtUtc: string;
  documents: ImportDocument[];
}

export interface ImportDocumentCounts {
  total: number;
  awaitingScan: number;
  ready: number;
  processing: number;
  completed: number;
  needsReview: number;
  rejected: number;
  failed: number;
}

export interface ImportBatchSummary {
  id: string;
  customerId?: string | null;
  customerDisplayName?: string | null;
  createdBy?: string | null;
  createdAtUtc: string;
  documentCounts: ImportDocumentCounts;
}

export interface ImportBatchPage {
  items: ImportBatchSummary[];
  page?: number;
  size?: number;
  totalCount?: number;
  totalPages?: number;
  hasMore?: boolean;
  hasPrevious?: boolean;
}

/** Por qué Finanzas no está disponible: la oficina no contrató el módulo, o no le dio ese acceso al cliente. */
export type FinanceAvailability = 'available' | 'plan' | 'permission';

/** Estado local de un archivo elegido para enviar. */
export type SelectedState = 'ready' | 'uploading' | 'uploaded';

/** Estado de cuenta elegido. Conserva el `fileId` si ya subió, para no repetir la subida al reintentar. */
export interface SelectedStatement {
  key: number;
  file: File;
  fileId: string | null;
  state: SelectedState;
}

// ---------- Estados ----------

const STATUS_LABELS: Readonly<Record<ImportStatus, string>> = {
  AwaitingScan: 'Revisión de seguridad',
  Ready: 'En cola',
  Processing: 'Procesando',
  Completed: 'Recibido',
  NeedsReview: 'Con tu oficina',
  Rejected: 'No aceptado',
  Failed: 'No se pudo leer',
};

const STATUS_TONES: Readonly<Record<ImportStatus, FinanceTone>> = {
  AwaitingScan: 'neutral',
  Ready: 'info',
  Processing: 'info',
  Completed: 'success',
  NeedsReview: 'success',
  Rejected: 'danger',
  Failed: 'danger',
};

const PENDING: ReadonlySet<ImportStatus> = new Set<ImportStatus>(['AwaitingScan', 'Ready', 'Processing']);

/** Texto (sin distinguir mayúsculas) o índice; lo desconocido cuenta como fallido. */
export function toImportStatus(value: unknown): ImportStatus {
  if (typeof value === 'number') return IMPORT_STATUSES[value] ?? 'Failed';
  const text = String(value ?? '').toLowerCase();
  return IMPORT_STATUSES.find((status) => status.toLowerCase() === text) ?? 'Failed';
}

export const statusLabel = (status: ImportStatus): string => STATUS_LABELS[status];
export const statusTone = (status: ImportStatus): FinanceTone => STATUS_TONES[status];
export const isPendingStatus = (status: ImportStatus): boolean => PENDING.has(status);

const count = (value: unknown): number => (typeof value === 'number' && Number.isFinite(value) ? value : 0);

export function normalizeCounts(raw: Partial<ImportDocumentCounts> | null | undefined): ImportDocumentCounts {
  return {
    total: count(raw?.total),
    awaitingScan: count(raw?.awaitingScan),
    ready: count(raw?.ready),
    processing: count(raw?.processing),
    completed: count(raw?.completed),
    needsReview: count(raw?.needsReview),
    rejected: count(raw?.rejected),
    failed: count(raw?.failed),
  };
}

export function normalizeBatch(raw: ImportBatch): ImportBatch {
  return {
    ...raw,
    documents: (raw?.documents ?? []).map((doc) => ({ ...doc, status: toImportStatus(doc.status) })),
  };
}

export function normalizeSummary(raw: ImportBatchSummary): ImportBatchSummary {
  return { ...raw, documentCounts: normalizeCounts(raw?.documentCounts) };
}

export function hasPendingDocuments(counts: ImportDocumentCounts): boolean {
  return counts.awaitingScan + counts.ready + counts.processing > 0;
}

export function batchHasPending(batch: ImportBatch | null): boolean {
  return batch?.documents.some((doc) => isPendingStatus(doc.status)) ?? false;
}

/** Estado general de un envío para la lista. */
export function batchOverallStatus(counts: ImportDocumentCounts): { label: string; tone: FinanceTone } {
  if (hasPendingDocuments(counts)) return { label: 'Procesando', tone: 'info' };
  if (counts.failed + counts.rejected > 0) return { label: 'Requiere atención', tone: 'danger' };
  return { label: 'Recibido', tone: 'success' };
}

// ---------- Presentación ----------

/** Clase de color de `.v2-tile` / `.v2-badge` para un tono ('' = cielo, el color por defecto). */
export function toneClass(tone: FinanceTone): string {
  switch (tone) {
    case 'neutral':
      return 'neutral';
    case 'success':
      return 'mint';
    case 'warning':
      return 'butter';
    case 'danger':
      return 'rose';
    default:
      return '';
  }
}

/** Modificador de `.v2-row__note` para un tono. */
export function toneNoteClass(tone: FinanceTone): string {
  switch (tone) {
    case 'neutral':
      return 'muted';
    case 'info':
      return 'primary';
    case 'danger':
      return 'danger';
    default:
      return '';
  }
}

export function toneIcon(tone: FinanceTone): string {
  switch (tone) {
    case 'neutral':
      return 'ellipse-outline';
    case 'info':
      return 'sync-outline';
    case 'success':
      return 'checkmark-circle-outline';
    case 'warning':
      return 'warning-outline';
    default:
      return 'close-circle-outline';
  }
}

// ---------- Reglas ----------

export const FINANCE_RULES = {
  accept: '.pdf,.png,.jpg,.jpeg,.csv,.xlsx',
  acceptImages: 'image/png,image/jpeg',
  maxBytes: 25 * 1024 * 1024,
  maxPerSubmission: 20,
  pageSize: 10,
  /** Refresco automático mientras hay estados de cuenta en curso. */
  listPollMs: 15_000,
  detailPollMs: 10_000,
} as const;

export function fileExtension(name: string): string {
  const dot = name.lastIndexOf('.');
  return dot > 0 ? name.slice(dot + 1).toLowerCase() : '';
}

export function statementFileValid(file: File): boolean {
  return file.size > 0 && file.size <= FINANCE_RULES.maxBytes && /\.(pdf|png|jpe?g|csv|xlsx)$/i.test(file.name);
}

const CONTENT_TYPES: Readonly<Record<string, string>> = {
  pdf: 'application/pdf',
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  csv: 'text/csv',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};

/** MIME por extensión, solo para este flujo. */
export function statementContentType(name: string): string | null {
  return CONTENT_TYPES[fileExtension(name)] ?? null;
}

/** Qué impide añadir estos archivos a los ya elegidos; null si se pueden añadir. */
export function selectionRejection(files: File[], alreadySelected: number): string | null {
  if (alreadySelected + files.length > FINANCE_RULES.maxPerSubmission) return FINANCE_MESSAGES.tooMany;
  if (files.some((file) => !statementFileValid(file))) return FINANCE_MESSAGES.typeOrSize;
  return null;
}

export type FileKind = 'spreadsheet' | 'image' | 'document';

export function fileKind(name: string): FileKind {
  const ext = fileExtension(name);
  if (['xls', 'xlsx', 'csv'].includes(ext)) return 'spreadsheet';
  if (['jpg', 'jpeg', 'png', 'gif', 'bmp', 'svg', 'webp', 'heic'].includes(ext)) return 'image';
  return 'document';
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

// ---------- Textos ----------

const BLOCKED = 'Tu oficina no ha habilitado el envío de estados de cuenta para ti.';
const NO_PLAN = 'Finanzas no está disponible para tu cuenta. Contacta a tu oficina si lo necesitas.';
const GENERIC = 'No pudimos completar la acción. Inténtalo de nuevo.';
const UPSTREAM_DOWN = 'Este servicio no está disponible temporalmente. Inténtalo de nuevo en un momento.';

export const FINANCE_MESSAGES = {
  tooMany: `Elige como máximo ${FINANCE_RULES.maxPerSubmission} archivos.`,
  typeOrSize: 'Usa archivos PDF, PNG, JPG, CSV o XLSX de hasta 25 MB cada uno.',
  types: `PDF, PNG, JPG, CSV o XLSX · hasta ${FINANCE_RULES.maxPerSubmission} archivos de 25 MB`,
  notice: 'Finanzas encuentra posibles transacciones para que tu oficina las revise. No es un resultado fiscal final.',
  sent: 'Tus estados de cuenta se enviaron. Tu oficina revisará las transacciones que encontremos.',
  processing: 'Estamos procesando tus estados de cuenta. Esta pantalla se actualiza sola.',
  review: 'Tu oficina revisa las transacciones que encontramos. No es un resultado fiscal final.',
  blocked: BLOCKED,
  noPlan: NO_PLAN,
  listLoad: 'No pudimos cargar tus envíos.',
  detailLoad: 'No pudimos cargar este envío.',
  noCustomer: 'Inicia sesión con una cuenta de cliente para enviar estados de cuenta.',
  unreadableFiles: 'No pudimos leer algunos archivos. Elígelos de nuevo.',
  cameraFailed: 'No pudimos usar la cámara. Inténtalo de nuevo.',
} as const;

const ERROR_MESSAGES: Readonly<Record<string, string>> = {
  'Import.InvalidBatch': 'Elige entre 1 y 20 estados de cuenta e inténtalo de nuevo.',
  'Tenant.Inactive': 'La cuenta de tu oficina no está activa en este momento. Contacta a tu oficina.',
  'Financial.ModuleUnavailable': NO_PLAN,
  'Financial.PermissionDenied': `${BLOCKED} Contacta a tu oficina.`,
  'Import.BatchNotFound': 'No encontramos ese envío.',
  'Import.DocumentNotFound': 'No encontramos ese estado de cuenta.',
  'Import.CustomerNotFound': 'No encontramos tu perfil de cliente. Contacta a tu oficina.',
  'Import.FileAlreadyRegistered': 'Uno de estos archivos ya se envió para su análisis.',
  'Import.NotRetryable': 'Este estado de cuenta no se puede volver a enviar por ahora.',
  'Import.InferenceAlreadyAttempted': 'Este estado de cuenta ya fue analizado.',
  'Import.FileNotEligible':
    'Uno de los archivos no se puede analizar. Usa archivos PDF, PNG, JPG, CSV o XLSX de hasta 25 MB que hayan pasado la revisión de seguridad.',
  'Import.FileStatusUnavailable':
    'No pudimos confirmar la revisión de seguridad de tus archivos. Están a salvo en Documentos; inténtalo de nuevo en un momento.',
  'Import.EntitlementsUnavailable': UPSTREAM_DOWN,
  // Rechazos definitivos de la subida.
  'File.UnsupportedType': 'El archivo no es un tipo de archivo que tu oficina acepte.',
  'File.TooLarge': 'El archivo pesa más de lo que tu oficina permite.',
  'File.InvalidSize': 'El archivo está vacío. Elige un archivo con contenido.',
  'StorageQuota.Exceeded':
    'El almacenamiento de tu oficina está lleno, así que este archivo no se puede enviar. Contacta a tu oficina.',
};

/** Error con un mensaje ya listo para el cliente. */
export class FinanceError extends Error {}

/** Fallo del POST firmado al almacenamiento (fuera del API, sin cuerpo de error propio). */
export class SignedUploadError extends Error {
  constructor(readonly status: number) {
    super('signed upload failed');
  }
}

/** Código de error del backend (`code`, o `error` en algunos guards del Gateway); null si no viene. */
export function errorCode(error: unknown): string | null {
  if (!(error instanceof HttpErrorResponse)) return null;
  let body: unknown = error.error;
  if (typeof body === 'string' && body.trim().startsWith('{')) {
    try {
      body = JSON.parse(body);
    } catch {
      body = null;
    }
  }
  if (body && typeof body === 'object') {
    const { code, error: alt } = body as { code?: unknown; error?: unknown };
    if (typeof code === 'string' && code) return code;
    if (typeof alt === 'string' && alt) return alt;
  }
  return null;
}

export function errorStatus(error: unknown): number | null {
  if (error instanceof HttpErrorResponse) return error.status;
  if (error instanceof SignedUploadError) return error.status;
  return null;
}

/** Un 403 dice que la cuenta no tiene Finanzas: por plan de la oficina o por permiso del cliente. */
export function deniedAvailability(error: unknown): FinanceAvailability | null {
  if (errorStatus(error) !== 403 || !(error instanceof HttpErrorResponse)) return null;
  const code = errorCode(error);
  return code === 'Authz.ModuleUnavailable' || code === 'Financial.ModuleUnavailable' ? 'plan' : 'permission';
}

/** Mensaje amable para el cliente; nunca el texto técnico del servidor. */
export function financeErrorMessage(error: unknown): string {
  if (error instanceof FinanceError) return error.message;
  const status = errorStatus(error);
  if (status === null) return GENERIC;
  const code = errorCode(error);
  if (code && ERROR_MESSAGES[code]) return ERROR_MESSAGES[code];
  if (status === 0) return 'No hay conexión con el servidor. Revisa tu internet.';
  if (status === 403) return code === 'Authz.ModuleUnavailable' ? NO_PLAN : `${BLOCKED} Contacta a tu oficina.`;
  if (status === 500) return 'Algo falló de nuestro lado. Inténtalo de nuevo.';
  if (status === 429 && (!code || code === 'RateLimit.Exceeded')) {
    return 'Estás haciendo solicitudes demasiado rápido. Espera un momento e inténtalo de nuevo.';
  }
  if ([502, 503, 504].includes(status) && (!code || code === 'LoadShedding.Active')) return UPSTREAM_DOWN;
  return GENERIC;
}

const OFFICE_CAN_RETRY = 'No pudimos analizar este estado de cuenta por ahora. Tu oficina puede intentarlo de nuevo.';
const TOO_LONG = 'Este estado de cuenta es demasiado largo. Divídelo en archivos más pequeños y envíalos de nuevo.';
const UNSUPPORTED_TYPE = 'Este tipo de archivo no es compatible. Usa PDF, PNG, JPG, CSV o XLSX.';

const DOCUMENT_FAILURE_MESSAGES: Readonly<Record<string, string>> = {
  LocalOcrUnavailable: OFFICE_CAN_RETRY,
  LocalOcrTimeout: OFFICE_CAN_RETRY,
  StorageAuth: OFFICE_CAN_RETRY,
  StorageMetadata: OFFICE_CAN_RETRY,
  StorageDownloadUrl: OFFICE_CAN_RETRY,
  StorageDownload: OFFICE_CAN_RETRY,
  OpenAiKeyMissing: OFFICE_CAN_RETRY,
  OpenAiModelMissing: OFFICE_CAN_RETRY,
  OpenAiRequestFailed: OFFICE_CAN_RETRY,
  OpenAiEmpty: OFFICE_CAN_RETRY,
  OpenAiInvalid: OFFICE_CAN_RETRY,
  OpenAiIncomplete: TOO_LONG,
  DocumentLimit: TOO_LONG,
  TenantAiLimit: 'Tu oficina revisará este estado de cuenta.',
  LocalOcrFailed:
    'No pudimos abrir este archivo. Comprueba que no esté dañado ni protegido con contraseña y envíalo de nuevo.',
  InvalidPdf: 'No pudimos abrir este PDF. Comprueba que no esté dañado ni protegido con contraseña y envíalo de nuevo.',
  InvalidSpreadsheet: 'No pudimos abrir esta hoja de cálculo. Guárdala otra vez como .xlsx y envíala de nuevo.',
  FileType: UNSUPPORTED_TYPE,
  VisionMediaType: UNSUPPORTED_TYPE,
  FileSize: 'Este archivo pesa más de 25 MB.',
  VisionPageLimit: 'Demasiadas páginas son fotos o escaneos. Si puedes, envía el estado de cuenta digital de tu banco.',
  NoReadableContent: 'No encontramos texto legible en este archivo. Envía una copia más clara.',
  StorageEligibility: 'Este archivo ya no está disponible. Súbelo de nuevo.',
};

/** Motivo del fallo de un estado de cuenta en palabras del cliente; null si no falló. */
export function documentFailureMessage(reason: string | null | undefined): string | null {
  if (!reason) return null;
  return (
    DOCUMENT_FAILURE_MESSAGES[reason] ?? 'No pudimos analizar este estado de cuenta. Tu oficina puede ayudarte.'
  );
}

// ---------- Fechas ----------

const LOCALE = 'es-US';
const dayFormat = new Intl.DateTimeFormat(LOCALE, { day: 'numeric', month: 'short' });
const dayYearFormat = new Intl.DateTimeFormat(LOCALE, { day: 'numeric', month: 'short', year: 'numeric' });
const fullFormat = new Intl.DateTimeFormat(LOCALE, {
  day: 'numeric',
  month: 'short',
  year: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
  hour12: true,
});

function parseDate(value: string | null | undefined): Date | null {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

/** "17 nov" (con año si no es el actual). */
export function formatDay(value: string | null | undefined): string {
  const date = parseDate(value);
  if (!date) return '—';
  const sameYear = date.getFullYear() === new Date().getFullYear();
  return (sameYear ? dayFormat : dayYearFormat).format(date).replace(/\./g, '');
}

export function formatFull(value: string | null | undefined): string {
  const date = parseDate(value);
  return date ? fullFormat.format(date) : '—';
}

export function statementsLabel(n: number): string {
  return `${n} ${n === 1 ? 'estado de cuenta' : 'estados de cuenta'}`;
}
