import { parseUtcDateOrNull } from './utc-date.util';
import { RecordingTranscript, TranscriptRow } from './communication.model';

/**
 * Formatos de fecha, duración y texto de Comunicaciones, iguales a los del iPhone
 * (`FormatoMensajes`, `FormatoComunicaciones`, `FormatoNotificaciones`, `LectorTranscripcion`).
 * Toda fecha del backend se lee como UTC aunque llegue sin la `Z` final.
 */
const ES = 'es-US';

export function toDate(value: string | null | undefined): Date | null {
  return parseUtcDateOrNull(value);
}
export function timeOf(value: string | null | undefined): number {
  return toDate(value)?.getTime() ?? 0;
}
function clean(text: string): string {
  const plain = text.replace(/[.,]/g, '').replace(/ de /g, ' ');
  return plain.charAt(0).toUpperCase() + plain.slice(1);
}
function startOfDay(date: Date): number {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
}
/** Días desde hoy: 0 = hoy, -1 = ayer, 1 = mañana. */
export function daysFromToday(date: Date, now = new Date()): number {
  return Math.round((startOfDay(date) - startOfDay(now)) / 86400000);
}
/** "3:05 PM". */
export function timeLabel(value: string | null | undefined): string {
  const date = toDate(value);
  return date ? date.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }) : '';
}
/** "Lun 3 nov" (con año si no es el actual). */
export function shortDay(date: Date, now = new Date()): string {
  return clean(
    date.toLocaleDateString(ES, {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
      ...(date.getFullYear() !== now.getFullYear() ? { year: 'numeric' as const } : {}),
    })
  );
}
/** "Lun 3 nov 2026". */
export function dateWithYear(value: string | null | undefined): string {
  const date = toDate(value);
  return date
    ? clean(date.toLocaleDateString(ES, { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' }))
    : '';
}
/** Separador de día del hilo: Hoy, Ayer, día de la semana (última semana) o "lun 3 nov". */
export function threadDay(value: string): string {
  const date = toDate(value);
  if (!date) return '';
  const days = daysFromToday(date);
  if (days === 0) return 'Hoy';
  if (days === -1) return 'Ayer';
  if (days > -7 && days < 0) return clean(date.toLocaleDateString(ES, { weekday: 'long' }));
  return shortDay(date);
}
/** Hora si es de hoy, "Ayer" o "3 nov": columna derecha de las listas. */
export function listLabel(value: string | null | undefined): string {
  const date = toDate(value);
  if (!date) return '';
  const days = daysFromToday(date);
  if (days === 0) return timeLabel(value);
  if (days === -1) return 'Ayer';
  return date
    .toLocaleDateString(ES, {
      day: 'numeric',
      month: 'short',
      ...(date.getFullYear() !== new Date().getFullYear() ? { year: 'numeric' as const } : {}),
    })
    .replace(/\./g, '');
}
/** Título de un grupo por día: Hoy, Ayer o "Lun 3 nov". */
export function dayTitle(date: Date): string {
  const days = daysFromToday(date);
  return days === 0 ? 'Hoy' : days === -1 ? 'Ayer' : shortDay(date);
}
/** "Hoy · 3:05 PM", "Mañana · 10:00 AM"… */
export function dayAndTime(value: string | null | undefined): string {
  const date = toDate(value);
  if (!date) return 'Sin fecha';
  const days = daysFromToday(date);
  const day = days === 0 ? 'Hoy' : days === 1 ? 'Mañana' : days === -1 ? 'Ayer' : shortDay(date);
  return `${day} · ${timeLabel(value)}`;
}
/** Mosaico de fecha: mes abreviado en mayúsculas y día. */
export function dateTile(value: string | null | undefined): { month: string; day: string } | null {
  const date = toDate(value);
  if (!date) return null;
  return {
    month: date.toLocaleDateString(ES, { month: 'short' }).replace(/\./g, '').toUpperCase(),
    day: String(date.getDate()),
  };
}
/** "12 min", "1h 05m"; null si no hubo duración. */
export function durationLabel(seconds: number | null | undefined): string | null {
  if (!seconds || seconds <= 0) return null;
  const minutes = Math.max(1, Math.round(seconds / 60));
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest === 0 ? `${hours}h` : `${hours}h ${String(rest).padStart(2, '0')}m`;
}
/** Tiempo que alguien estuvo en una reunión. */
export function stayLabel(seconds: number | null | undefined): string {
  if (!seconds || seconds <= 0) return '—';
  if (seconds < 60) return `${Math.round(seconds)} s`;
  return durationLabel(seconds) ?? '—';
}
/** "02:07" o "1:02:07". */
export function clock(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const mmss = `${String(Math.floor((s % 3600) / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
  return s >= 3600 ? `${Math.floor(s / 3600)}:${mmss}` : mmss;
}
/** "0:39": duración de una nota de voz. */
export function voiceDuration(seconds: number): string {
  const s = Math.max(0, Math.round(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
/** "2:07" o "1:02:07": marca de tiempo de una transcripción. */
export function transcriptTime(ms: number): string {
  const total = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = String(total % 60).padStart(2, '0');
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`;
}
export function initials(name: string | null | undefined): string {
  const parts = (name ?? '').trim().split(/\s+/).filter(Boolean);
  return ((parts[0]?.[0] ?? '') + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase() || '·';
}
export function bytesLabel(bytes: number | null | undefined): string {
  if (!bytes) return '';
  return bytes < 1024 * 1024
    ? Math.max(1, Math.round(bytes / 1024)) + ' KB'
    : (bytes / (1024 * 1024)).toFixed(1) + ' MB';
}
/** "ahora", "hace 5 min", "hace 2 h", "Ayer", "hace 3 d", "3 nov". */
export function relativeLabel(value: string | null | undefined, now = new Date()): string {
  const date = toDate(value);
  if (!date) return '';
  const minutes = Math.floor((now.getTime() - date.getTime()) / 60000);
  if (minutes < 1) return 'ahora';
  if (minutes < 60) return `hace ${minutes} min`;
  const days = -daysFromToday(date, now);
  if (days === 0 || minutes < 360) return `hace ${Math.floor(minutes / 60)} h`;
  if (days <= 1) return 'Ayer';
  if (days < 7) return `hace ${days} d`;
  return date.toLocaleDateString(ES, { day: 'numeric', month: 'short' }).replace(/\./g, '');
}
/** "3 nov 2026, 3:05 PM". */
export function absoluteLabel(value: string | null | undefined): string {
  const date = toDate(value);
  return date ? `${date
        .toLocaleDateString(ES, { day: 'numeric', month: 'short', year: 'numeric' })
        .replace(/\./g, '')}, ${timeLabel(value)}` : '';
}
/** Grupo de una notificación por antigüedad. */
export function noticeGroup(value: string, now = new Date()): string {
  const date = toDate(value);
  const days = date ? -daysFromToday(date, now) : 99;
  if (days <= 0) return 'Hoy';
  if (days === 1) return 'Ayer';
  return days <= 6 ? 'Esta semana' : 'Anteriores';
}

// ---------- Transcripción de una grabación ----------

/** Documento JSON v2 de la transcripción: `{ version, segments: [{ startMs, speakerName, text }] }`. */
export function transcriptFromJson(raw: string): TranscriptRow[] | null {
  let doc: { version?: number; segments?: { startMs?: number; speakerName?: string; text?: string }[] };
  try {
    doc = JSON.parse(raw);
  } catch {
    return null;
  }
  if (!doc || !Array.isArray(doc.segments)) return null;
  if (doc.version != null && doc.version !== 2) return null;
  const rows: TranscriptRow[] = [];
  for (const segment of doc.segments) {
    const text = (segment.text ?? '').trim();
    if (!text || typeof segment.startMs !== 'number') continue;
    rows.push({ startMs: Math.max(0, segment.startMs), speaker: segment.speakerName?.trim() || null, text });
  }
  return rows.sort((a, b) => a.startMs - b.startMs);
}
/** Texto plano: líneas `[hh:mm:ss] Persona: texto`; lo que no trae marca continúa la línea anterior. */
export function transcriptFromText(raw: string): TranscriptRow[] {
  const rows: TranscriptRow[] = [];
  for (const crude of raw.split(/\r?\n/)) {
    const line = crude.trim();
    if (!line) continue;
    const mark = line.match(/^\[(\d{1,2}):(\d{2}):(\d{2})\]\s*(.*)$/);
    if (!mark) {
      if (rows.length) rows[rows.length - 1].text += ' ' + line;
      else rows.push({ startMs: 0, speaker: null, text: line });
      continue;
    }
    const startMs = (Number(mark[1]) * 3600 + Number(mark[2]) * 60 + Number(mark[3])) * 1000;
    const spoken = mark[4].match(/^([^:]{1,60}):\s+(.*)$/);
    rows.push({ startMs, speaker: spoken ? spoken[1].trim() : null, text: (spoken ? spoken[2] : mark[4]).trim() });
  }
  return rows;
}
/** Descarga la transcripción por sus enlaces firmados: primero el JSON, si no el texto. */
export async function loadTranscript(transcript: RecordingTranscript): Promise<TranscriptRow[]> {
  const read = async (url: string) => {
    const response = await fetch(url);
    if (!response.ok) throw new Error('Transcripción no disponible.');
    return response.text();
  };
  if (transcript.json?.url) {
    try {
      const rows = transcriptFromJson(await read(transcript.json.url));
      if (rows) return rows;
    } catch {
      /* se intenta con el texto */
    }
  }
  if (!transcript.txt?.url) throw new Error('Transcripción no disponible.');
  return transcriptFromText(await read(transcript.txt.url));
}
/** Índice de la fila que suena en ese instante. */
export function activeTranscriptRow(rows: TranscriptRow[], ms: number): number {
  let index = -1;
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].startMs <= ms) index = i;
    else break;
  }
  return index;
}

// ---------- Errores ----------

/** Mensaje legible de un error de red o de socket, con un texto por defecto. */
export function generalError(e: unknown, fallback: string): string {
  const error = e as { status?: number; code?: string };
  if (error?.status === 0) return 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
  if (error?.code === 'Socket.NotConnected')
    return 'Sin conexión con tu oficina. Revisa tu internet e inténtalo de nuevo.';
  if (error?.code === 'Socket.Timeout') return 'El servidor no confirmó. Puedes reintentar.';
  if (error?.status === 429) return 'Vas muy rápido. Espera un momento e inténtalo de nuevo.';
  return fallback;
}
/** Texto de un error al iniciar una llamada (`TextosLlamadas.errorAlIniciar`). */
export function callStartError(e: unknown): string {
  const error = e as { code?: string; message?: string };
  switch (error?.code) {
    case 'Calls.Disabled':
      return 'Las llamadas están desactivadas en esta oficina.';
    case 'Calls.VideoDisabled':
      return 'Las videollamadas están desactivadas en esta oficina. Inicia una llamada de audio.';
    case 'Call.LimitReached':
      return /monthly/i.test(error.message ?? '')
        ? 'Esta oficina ya usó sus minutos de llamadas del mes.'
        : 'Esta oficina alcanzó su límite de llamadas en curso. Inténtalo en unos minutos.';
    case 'Socket.NotConnected':
    case 'Socket.Timeout':
      return 'Sin conexión con el servicio de llamadas. Revisa tu internet e inténtalo de nuevo.';
  }
  // El motor de llamadas ya da mensajes propios (permiso de micrófono, sesión en curso…).
  return e instanceof Error && e.message && !error?.code ? e.message : 'No se pudo iniciar la llamada.';
}
