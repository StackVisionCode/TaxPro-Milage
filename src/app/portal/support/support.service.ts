import { Injectable, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../../environments/environment';
import { CommunicationApiService } from '../../communication/communication-api.service';
import { CommunicationRealtimeService } from '../../communication/communication-realtime.service';
import { CustomerTokenService } from '../../services/customer-token.service';
import {
  MESSAGE_MAX,
  OpenTicketRequest,
  SUBJECT_MAX,
  SupportAccess,
  SupportMessage,
  SupportThread,
  SupportTicket,
  SupportTicketCategory,
  applyIncoming,
  httpStatus,
  isTicketFinished,
  loadErrorMessage,
  threadErrorMessage,
  unreadOf,
  unreadTotal,
} from './support.model';

interface MessagesPage {
  items?: SupportMessage[];
  nextBeforeUtc?: string | null;
  conversation?: { isArchived?: boolean | null } | null;
}

/**
 * Soporte: bandeja de solicitudes (activas / cerradas) con sus respuestas sin leer, conversación de una
 * solicitud, crear y reabrir. Equivale a `ServicioSoporteAPI` del iPhone y a `support.service.ts` +
 * `customer-support.component.ts` + `ticket-chat.component.ts` del portal web.
 *
 * La conversación de un ticket es una conversación de Communication: el historial llega por REST y los
 * mensajes se mandan y se reciben por el socket compartido (`chat.message.send` / `chat.message.new`).
 */
@Injectable({ providedIn: 'root' })
export class SupportService {
  private http = inject(HttpClient);
  private api = inject(CommunicationApiService);
  private realtime = inject(CommunicationRealtimeService);
  private tokens = inject(CustomerTokenService);
  private base = environment.apiUrl + '/communication/support';

  readonly access = signal<SupportAccess>('available');
  /** Todas las solicitudes (abiertas y cerradas). */
  readonly tickets = signal<SupportTicket[]>([]);
  readonly loading = signal(false);
  /** Si ya se cargó la lista alguna vez. */
  readonly loaded = signal(false);
  readonly loadError = signal<string | null>(null);
  /** La conversación abierta; null = ninguna. */
  readonly thread = signal<SupportThread | null>(null);
  /** Total del servidor mientras la bandeja no se ha cargado (para una insignia fuera de Soporte). */
  private serverUnread = signal(0);

  readonly active = computed(() => this.tickets().filter((t) => !isTicketFinished(t)));
  readonly closed = computed(() => this.tickets().filter((t) => isTicketFinished(t)));
  readonly activeUnread = computed(() => unreadTotal(this.active()));
  readonly closedUnread = computed(() => unreadTotal(this.closed()));
  /** Respuestas de soporte sin leer: con la bandeja cargada manda ella; si no, el total del servidor. */
  readonly unreadReplies = computed(() =>
    this.loaded() ? unreadTotal(this.tickets()) : this.serverUnread()
  );

  constructor() {
    this.realtime.on<SupportMessage>('chat.message.new').subscribe((m) => this.onMessage(m));
    this.realtime
      .on<{ conversationId: string; isArchived?: boolean }>('chat.conversation.updated')
      .subscribe((u) => this.onConversationUpdated(u));
    this.realtime.reconnected$.subscribe(() => this.afterReconnect());
    this.realtime.accountChanged$.subscribe(() => this.reset());
  }

  ticket(id: string): SupportTicket | null {
    return this.tickets().find((t) => t.id === id) ?? null;
  }

  private myId(): string {
    return this.tokens.decodeToken()?.sub ?? '';
  }

  /** Cuenta con sesión, o null. Sirve para descartar respuestas que llegan tras cambiar de cuenta. */
  private account(): string | null {
    try {
      return this.realtime.scope();
    } catch {
      return null;
    }
  }

  // ---------- Acceso ----------

  /**
   * `GET /auth/me/access`: Soporte no depende del plan; hace falta el permiso `communication.support.open`.
   * Si no se pudo consultar no se esconde nada (el backend decide igual, con un 403).
   */
  async refreshAccess(): Promise<void> {
    const account = this.account();
    if (!account) return;
    try {
      const data = await firstValueFrom(
        this.http.get<{ effectivePermissions?: string[] | null }>(
          environment.apiUrl + '/auth/me/access'
        )
      );
      if (this.account() !== account) return;
      const granted = data?.effectivePermissions;
      if (!Array.isArray(granted)) return;
      this.access.set(granted.includes('communication.support.open') ? 'available' : 'noPermission');
    } catch {
      /* sin respuesta: se deja como está */
    }
  }

  // ---------- Bandeja ----------

  /** `GET /communication/support?view=customer&includeClosed=true&size=100`. */
  async load(silent = false): Promise<void> {
    const account = this.account();
    if (!account) return;
    if (!silent) {
      this.loading.set(true);
      this.loadError.set(null);
    }
    try {
      const res = await firstValueFrom(
        this.http.get<{ items?: SupportTicket[] } | SupportTicket[]>(this.base, {
          params: { view: 'customer', includeClosed: true, size: 100 },
        })
      );
      if (this.account() !== account) return;
      const list = (Array.isArray(res) ? res : res?.items ?? []).filter((t) => !!t?.id);
      // El ticket abierto se da por leído aunque el servidor aún no lo refleje.
      const open = this.thread()?.ticketId;
      this.tickets.set(list.map((t) => (t.id === open ? { ...t, unreadCount: 0 } : t)));
      this.loaded.set(true);
      this.loadError.set(null);
      this.access.set('available');
    } catch (error) {
      if (this.account() !== account) return;
      // 403: la oficina no habilitó Soporte para esta cuenta.
      if (httpStatus(error) === 403) {
        this.access.set('noPermission');
        this.tickets.set([]);
        this.loaded.set(false);
        this.loadError.set(null);
      } else if (!silent) {
        this.loadError.set(loadErrorMessage(error));
      }
    } finally {
      if (!silent) this.loading.set(false);
    }
  }

  /** Solo el contador (`unreadByKind.Support` de `GET /communication/conversations?page=1&size=1`). */
  async refreshCounter(): Promise<void> {
    const account = this.account();
    if (!account) return;
    try {
      const res = await firstValueFrom(
        this.http.get<{ unreadByKind?: Record<string, number> | null }>(
          environment.apiUrl + '/communication/conversations',
          { params: { page: 1, size: 1 } }
        )
      );
      const support = res?.unreadByKind?.['Support'];
      if (this.account() === account && typeof support === 'number') this.serverUnread.set(support);
    } catch {
      /* el contador es informativo */
    }
  }

  /** `POST /communication/support`. Devuelve el id del ticket nuevo (la lista ya queda recargada). */
  async create(subject: string, category: SupportTicketCategory, message: string): Promise<string> {
    const title = subject.trim();
    if (!title) throw new Error('Escribe un asunto.');
    const text = message.trim();
    const body: OpenTicketRequest = {
      subject: title.slice(0, SUBJECT_MAX),
      category,
      priority: 'Normal',
      ...(text ? { initialMessage: text.slice(0, MESSAGE_MAX) } : {}),
    };
    const created = await firstValueFrom(
      this.http.post<{ ticketId: string; conversationId?: string | null }>(this.base, body)
    );
    await this.load(this.loaded());
    return created.ticketId;
  }

  /** `POST /communication/support/{id}/reopen`. */
  async reopen(id: string): Promise<void> {
    await firstValueFrom(this.http.post(this.base + '/' + encodeURIComponent(id) + '/reopen', {}));
    this.thread.update((t) => (t && t.ticketId === id ? { ...t, archived: false } : t));
    await this.load(true);
  }

  // ---------- Conversación ----------

  /** Abre la conversación de un ticket: carga los últimos 50 mensajes y los da por leídos. */
  async openThread(ticket: SupportTicket): Promise<void> {
    this.thread.set({
      ticketId: ticket.id,
      conversationId: ticket.conversationId,
      messages: [],
      loading: true,
      error: null,
      archived: false,
      olderCursor: null,
      loadingOlder: false,
    });
    if (unreadOf(ticket) > 0) {
      this.tickets.update((list) =>
        list.map((t) => (t.id === ticket.id ? { ...t, unreadCount: 0 } : t))
      );
    }
    await this.reloadThread();
  }

  /** Vuelve a cargar la conversación abierta (reintento o reconexión). */
  async reloadThread(): Promise<void> {
    const open = this.thread();
    if (!open) return;
    const conversationId = open.conversationId;
    this.patchThread(conversationId, { loading: true, error: null });
    try {
      const page = (await this.api.messages(conversationId)) as MessagesPage | SupportMessage[];
      const items = (Array.isArray(page) ? page : page?.items ?? []).filter((m) => !!m?.id);
      const meta = Array.isArray(page) ? null : page;
      const current = this.thread();
      if (!current || current.conversationId !== conversationId) return;
      // El API manda el más nuevo primero; lo que ya estaba (en vivo o páginas anteriores) se conserva.
      const known = new Set(items.map((m) => m.id));
      const messages = sortByDate([...items, ...current.messages.filter((m) => !known.has(m.id))]);
      this.thread.set({
        ...current,
        messages,
        archived: meta?.conversation?.isArchived ?? current.archived,
        // Si ya se habían pedido páginas anteriores, su cursor sigue valiendo.
        olderCursor:
          current.messages.length > items.length ? current.olderCursor : meta?.nextBeforeUtc ?? null,
        loading: false,
        error: null,
      });
      const newest = items[0];
      if (newest) this.markRead(conversationId, newest.id);
    } catch (error) {
      this.patchThread(conversationId, { loading: false, error: threadErrorMessage(error) });
    }
  }

  /** Pide los 50 mensajes anteriores a los que ya se ven. */
  async loadOlder(): Promise<void> {
    const open = this.thread();
    if (!open || !open.olderCursor || open.loadingOlder) return;
    const conversationId = open.conversationId;
    this.patchThread(conversationId, { loadingOlder: true });
    try {
      const page = (await this.api.messages(conversationId, open.olderCursor)) as MessagesPage;
      const items = (page?.items ?? []).filter((m) => !!m?.id);
      const current = this.thread();
      if (!current || current.conversationId !== conversationId) return;
      const known = new Set(current.messages.map((m) => m.id));
      this.thread.set({
        ...current,
        messages: sortByDate([...items.filter((m) => !known.has(m.id)), ...current.messages]),
        olderCursor: items.length ? page?.nextBeforeUtc ?? null : null,
        loadingOlder: false,
      });
    } catch (error) {
      this.patchThread(conversationId, { loadingOlder: false });
      throw error;
    }
  }

  /** La pantalla de la conversación se cerró. */
  closeThread(ticketId: string): void {
    if (this.thread()?.ticketId === ticketId) this.thread.set(null);
  }

  /** Manda un mensaje a la conversación abierta (`chat.message.send`). */
  async send(text: string): Promise<void> {
    const body = text.trim().slice(0, MESSAGE_MAX);
    const open = this.thread();
    if (!body || !open) return;
    const ticket = this.ticket(open.ticketId);
    if (open.archived || (ticket && isTicketFinished(ticket))) {
      throw Object.assign(new Error('Esta solicitud está cerrada.'), {
        code: 'Chat.Conversation.Archived',
      });
    }
    const ack = await this.api.send(open.conversationId, body, this.realtime.newClientKey());
    // El mensaje propio también vuelve por `chat.message.new`; se pinta el que llegue primero, una sola vez.
    const message = ack?.message;
    if (message?.id && message.conversationId === open.conversationId) this.onMessage(message);
  }

  private markRead(conversationId: string, messageId: string): void {
    void this.api.markRead(conversationId, messageId).catch(() => undefined);
  }

  private patchThread(conversationId: string, patch: Partial<SupportThread>): void {
    this.thread.update((t) => (t && t.conversationId === conversationId ? { ...t, ...patch } : t));
  }

  // ---------- Tiempo real ----------

  private onMessage(message: SupportMessage): void {
    if (!message?.id || !message.conversationId) return;
    if (message.conversationKind && message.conversationKind !== 'Support') return;
    const open = this.thread();
    if (open && open.conversationId === message.conversationId) {
      if (open.messages.some((m) => m.id === message.id)) return;
      this.thread.set({ ...open, messages: sortByDate([...open.messages, message]) });
      if (message.senderId !== this.myId()) this.markRead(message.conversationId, message.id);
    }
    const next = applyIncoming(this.tickets(), message, this.myId(), open?.ticketId ?? null);
    if (next) this.tickets.set(next);
    else if (message.conversationKind === 'Support') {
      // Un ticket que aún no está en la lista.
      if (this.loaded()) void this.load(true);
      else void this.refreshCounter();
    }
  }

  private onConversationUpdated(update: { conversationId: string; isArchived?: boolean }): void {
    const open = this.thread();
    if (!open || open.conversationId !== update?.conversationId) return;
    if (typeof update.isArchived !== 'boolean') return;
    this.thread.set({ ...open, archived: update.isArchived });
    void this.load(true);
  }

  private afterReconnect(): void {
    if (this.loaded()) void this.load(true);
    const open = this.thread();
    if (open && !open.loading) void this.reloadThread();
  }

  private reset(): void {
    this.tickets.set([]);
    this.loaded.set(false);
    this.loading.set(false);
    this.loadError.set(null);
    this.thread.set(null);
    this.serverUnread.set(0);
    this.access.set('available');
  }
}

function sortByDate(messages: SupportMessage[]): SupportMessage[] {
  const at = (m: SupportMessage) => Date.parse(normalize(m.createdAtUtc)) || 0;
  return [...messages].sort((a, b) => at(a) - at(b));
}

/** Las fechas del backend pueden venir sin la `Z` final; todas son UTC. */
function normalize(value: string): string {
  return /(?:Z|[+-]\d{2}:?\d{2})$/.test(value) ? value : `${value}Z`;
}
