import { HttpErrorResponse } from '@angular/common/http';
import { ChatMessage } from '../../communication/communication.model';
import { parseUtcDateOrNull } from '../../communication/utc-date.util';

// Modelos y reglas de Soporte. Reflejan `ModelosSoporte.swift` (iPhone) y `support-inbox.logic.ts` (portal web).
// Los tickets van al soporte de la plataforma.

export type SupportTicketCategory = 'Billing' | 'Technical' | 'Account' | 'Other';
export type SupportTicketStatus =
  | 'Open'
  | 'Claimed'
  | 'WaitingCustomer'
  | 'WaitingAgent'
  | 'Resolved'
  | 'Closed';
export type SupportTone = '' | 'mint' | 'butter' | 'neutral';

export const SUBJECT_MAX = 200;
export const MESSAGE_MAX = 4000;

export const TICKET_CATEGORIES: { value: SupportTicketCategory; label: string }[] = [
  { value: 'Billing', label: 'Facturación' },
  { value: 'Technical', label: 'Técnico' },
  { value: 'Account', label: 'Cuenta' },
  { value: 'Other', label: 'Otro' },
];

const TICKET_STATUS: Record<SupportTicketStatus, { label: string; tone: SupportTone }> = {
  Open: { label: 'Abierto', tone: '' },
  Claimed: { label: 'En progreso', tone: '' },
  WaitingCustomer: { label: 'Esperando tu respuesta', tone: 'butter' },
  WaitingAgent: { label: 'Esperando a soporte', tone: '' },
  Resolved: { label: 'Resuelto', tone: 'mint' },
  Closed: { label: 'Cerrado', tone: 'neutral' },
};

/** Último mensaje de un ticket, para la vista previa de la fila. */
export interface SupportLastMessage {
  fromMe?: boolean | null;
  kind?: string | null;
  preview?: string | null;
  isDeleted?: boolean | null;
  createdAtUtc?: string | null;
}

/** Un ticket de soporte (`SupportTicketDto`). */
export interface SupportTicket {
  id: string;
  conversationId: string;
  subject: string;
  category: string;
  priority?: string | null;
  status: string;
  openedAtUtc: string;
  claimedAtUtc?: string | null;
  resolvedAtUtc?: string | null;
  closedAtUtc?: string | null;
  unreadCount?: number | null;
  lastMessage?: SupportLastMessage | null;
}

/** `POST /communication/support` (`OpenTicketRequest`). */
export interface OpenTicketRequest {
  subject: string;
  category: SupportTicketCategory;
  priority: 'Normal';
  initialMessage?: string;
}

/** Mensaje del hilo; el socket añade el tipo de conversación. */
export type SupportMessage = ChatMessage & { conversationKind?: string | null };

/** Conversación del ticket abierto. Los mensajes van del más viejo al más nuevo. */
export interface SupportThread {
  ticketId: string;
  conversationId: string;
  messages: SupportMessage[];
  loading: boolean;
  error: string | null;
  /** La conversación quedó archivada (ticket cerrado): solo lectura. */
  archived: boolean;
  /** Cursor para pedir mensajes anteriores; null = no hay más. */
  olderCursor: string | null;
  loadingOlder: boolean;
}

/** Acceso al módulo: disponible, o apagado por la oficina para esta cuenta. */
export type SupportAccess = 'available' | 'noPermission';

export type SupportInboxFilter = 'active' | 'closed';

export function statusLabel(ticket: Pick<SupportTicket, 'status'>): string {
  return TICKET_STATUS[ticket.status as SupportTicketStatus]?.label ?? ticket.status;
}

export function statusTone(ticket: Pick<SupportTicket, 'status'>): SupportTone {
  return TICKET_STATUS[ticket.status as SupportTicketStatus]?.tone ?? 'neutral';
}

export function categoryLabel(value: string): string {
  return TICKET_CATEGORIES.find((c) => c.value === value)?.label ?? value;
}

/** Resuelto o cerrado. */
export function isTicketFinished(ticket: Pick<SupportTicket, 'status'>): boolean {
  return ticket.status === 'Resolved' || ticket.status === 'Closed';
}

export function unreadOf(ticket: Pick<SupportTicket, 'unreadCount'>): number {
  return ticket.unreadCount ?? 0;
}

export function unreadTotal(tickets: SupportTicket[]): number {
  return tickets.reduce((sum, t) => sum + unreadOf(t), 0);
}

/** Última actividad: el último mensaje o, si no hay, la apertura. */
export function ticketActivityAt(ticket: SupportTicket): string {
  return ticket.lastMessage?.createdAtUtc ?? ticket.openedAtUtc;
}

function time(value: string | null | undefined): number {
  return parseUtcDateOrNull(value)?.getTime() ?? 0;
}

/** Referencia visible de la fila ("#1A2B3C4D"): los primeros caracteres del id. */
export function ticketReference(ticket: Pick<SupportTicket, 'id'>): string {
  return '#' + ticket.id.slice(0, 8).toUpperCase();
}

/** Vista previa de la fila: quién habló y qué dijo. */
export function ticketPreview(ticket: SupportTicket): string {
  const last = ticket.lastMessage;
  if (!last) return 'Aún no hay mensajes';
  const who = last.fromMe ? 'Tú' : 'Soporte';
  if (last.isDeleted) return `${who}: mensaje eliminado`;
  if (last.kind === 'Attachment') return `${who}: compartió un archivo`;
  if (last.kind === 'System') return last.preview ?? '';
  return `${who}: ${last.preview ?? ''}`;
}

export function newRepliesLabel(count: number): string {
  return count === 1 ? '1 respuesta nueva' : `${count} respuestas nuevas`;
}

/** Filas de la pestaña: primero las que traen respuestas nuevas, luego por última actividad. */
export function inboxRows(
  tickets: SupportTicket[],
  filter: SupportInboxFilter,
  search: string
): SupportTicket[] {
  const term = search.trim().toLowerCase();
  const idTerm = term.replace(/#/g, '');
  const wantFinished = filter === 'closed';
  return tickets
    .filter((t) => isTicketFinished(t) === wantFinished)
    .filter(
      (t) =>
        !term ||
        t.subject.toLowerCase().includes(term) ||
        (!!idTerm && t.id.toLowerCase().startsWith(idTerm))
    )
    .sort((a, b) => {
      const unread = Number(unreadOf(b) > 0) - Number(unreadOf(a) > 0);
      return unread !== 0 ? unread : time(ticketActivityAt(b)) - time(ticketActivityAt(a));
    });
}

/**
 * Un mensaje en vivo de un ticket: actualiza su vista previa y, si no es mío ni es el ticket abierto, suma a sus
 * no leídos. Devuelve la lista nueva, o null si el mensaje no es de ningún ticket conocido.
 */
export function applyIncoming(
  tickets: SupportTicket[],
  message: SupportMessage,
  myId: string,
  openTicketId: string | null
): SupportTicket[] | null {
  const ticket = tickets.find((t) => t.conversationId === message.conversationId);
  if (!ticket) return null;
  const fromMe = message.senderId === myId;
  const counts = !fromMe && ticket.id !== openTicketId;
  return tickets.map((t) =>
    t.id !== ticket.id
      ? t
      : {
          ...t,
          unreadCount: unreadOf(t) + (counts ? 1 : 0),
          lastMessage: {
            fromMe,
            kind: message.kind,
            preview: message.isDeleted ? null : message.body,
            isDeleted: message.isDeleted,
            createdAtUtc: message.createdAtUtc,
          },
        }
  );
}

/** Texto de la línea de un mensaje. */
export function messageText(message: SupportMessage): string {
  if (message.isDeleted) return 'Este mensaje fue eliminado';
  if (message.kind === 'Attachment') return 'Compartió un archivo';
  return message.body ?? '';
}

export function isPlainText(message: SupportMessage): boolean {
  return (message.kind ?? 'Text') === 'Text';
}

/** Hoy: la hora; antes: el día ("18 nov", o "18 nov 2025" si es de otro año). */
export function timeOrDay(value: string | null | undefined, now = new Date()): string {
  const at = parseUtcDateOrNull(value);
  if (!at) return '';
  if (at.toDateString() === now.toDateString()) {
    return at.toLocaleTimeString('es', { hour: 'numeric', minute: '2-digit' });
  }
  const sameYear = at.getFullYear() === now.getFullYear();
  return at
    .toLocaleDateString('es', {
      day: 'numeric',
      month: 'short',
      ...(sameYear ? {} : { year: 'numeric' }),
    })
    .replace(/\./g, '');
}

// ---------- Mensajes de error ----------

const THROTTLED = 'Demasiados intentos. Espera un momento e inténtalo de nuevo.';
const OFFLINE = 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';

export function httpStatus(error: unknown): number | null {
  return error instanceof HttpErrorResponse ? error.status : null;
}

function httpMessage(error: unknown, fallback: string): string {
  const status = httpStatus(error);
  if (status === 0) return OFFLINE;
  if (status === 429) return THROTTLED;
  return fallback;
}

export function loadErrorMessage(error: unknown): string {
  return httpMessage(error, 'No pudimos cargar tus solicitudes.');
}

export function threadErrorMessage(error: unknown): string {
  return httpMessage(error, 'No pudimos cargar esta conversación.');
}

export function createErrorMessage(error: unknown): string {
  return httpMessage(error, 'No se pudo abrir tu solicitud. Inténtalo de nuevo.');
}

export function reopenErrorMessage(error: unknown): string {
  return httpMessage(error, 'No se pudo reabrir esta solicitud.');
}

export function sendErrorMessage(error: unknown): string {
  const code = String((error as { code?: unknown } | null)?.code ?? '');
  if (code === 'Chat.Conversation.Archived') return 'Esta solicitud está cerrada.';
  if (/ratelimit|throttl/i.test(code)) return 'Vas muy rápido. Espera un momento e inténtalo de nuevo.';
  const text = error instanceof Error ? error.message : '';
  if (code === 'Socket.NotConnected' || code === 'Socket.Timeout' || /sin conexi/i.test(text)) {
    return 'Sin conexión con soporte. Revisa tu internet e inténtalo de nuevo.';
  }
  return 'No se pudo enviar el mensaje.';
}
