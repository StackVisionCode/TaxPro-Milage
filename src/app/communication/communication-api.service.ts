import { Injectable, inject } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../environments/environment';
import { CommunicationRealtimeService } from './communication-realtime.service';
import {
  AccessInfo,
  AppNotice,
  AttachmentMetaDto,
  CallHistory,
  ChatMessage,
  ConversationsPage,
  MeetingByCode,
  MeetingChatPage,
  MeetingListItem,
  MeetingSummary,
  MessageEdits,
  MessagesPage,
  NoticeCount,
  NoticePage,
  OfficeContact,
  Page,
  RecordingDetail,
  StartDirectResult,
} from './communication.model';
import { MediaPolicyDto } from './media/media-policy.model';
@Injectable({ providedIn: 'root' })
export class CommunicationApiService {
  private http = inject(HttpClient);
  private realtime = inject(CommunicationRealtimeService);
  private base = environment.apiUrl + '/communication';
  private async get<T>(path: string, params: Record<string, string | number> = {}): Promise<T> {
    const scope = this.realtime.scope();
    const data = await firstValueFrom(this.http.get<T>(this.base + path, { params }));
    if (this.realtime.scope() !== scope) throw new Error('La cuenta cambio.');
    return data;
  }
  conversations(page = 1) {
    return this.get<ConversationsPage>('/conversations', {
      page,
      size: 30,
      kinds: 'Direct,Group',
    });
  }
  messages(id: string, before?: string) {
    return this.get<MessagesPage>(
      '/conversations/' + encodeURIComponent(id) + '/messages',
      { take: 50, ...(before ? { before } : {}) }
    );
  }
  send(id: string, body: string, clientKey: string) {
    return this.realtime.command<{ message: ChatMessage }>('chat.message.send', {
      conversationId: id,
      body,
      clientKey,
    });
  }
  async uploadAttachment(id: string, file: File) {
    const url = this.base + '/conversations/' + encodeURIComponent(id) + '/attachments';
    const scope = this.realtime.scope();
    const upload = await firstValueFrom(this.http.post<{fileId: string; uploadUrl: string; formData: Record<string,string>}>(url + '/upload', {
      originalName: file.name, contentType: file.type || 'application/octet-stream', sizeBytes: file.size,
    }));
    const form = new FormData();
    Object.entries(upload.formData).forEach(([k,v]) => form.append(k,v));
    form.append('file', file);
    const response = await fetch(upload.uploadUrl, { method: 'POST', body: form });
    if (!response.ok) throw new Error('No se pudo subir el archivo.');
    await firstValueFrom(this.http.post(url + '/' + upload.fileId + '/complete', {}));
    if (this.realtime.scope() !== scope) throw new Error('La cuenta cambio.');
    return upload.fileId;
  }
  attachmentUrl(id: string, fileId: string) {
    return firstValueFrom(this.http.post<{downloadUrl: string}>(this.base + '/conversations/' + encodeURIComponent(id) + '/attachments/' + encodeURIComponent(fileId) + '/download-url', {}));
  }
  /** Nombre, tipo y tamaño de un adjunto, para mostrarlo dentro del chat. */
  attachmentMeta(id: string, fileId: string) {
    return this.get<AttachmentMetaDto>(
      '/conversations/' + encodeURIComponent(id) + '/attachments/' + encodeURIComponent(fileId)
    );
  }
  sendAttachment(conversationId: string, attachmentFileId: string, clientKey: string) {
    return this.realtime.command<{message: ChatMessage}>('chat.message.send', {conversationId, attachmentFileId, clientKey});
  }
  /**
   * Abre (o reutiliza) el chat 1:1 con un contacto de `myOffice()`. Es idempotente en el servidor:
   * cada intento del usuario lleva un `clientKey` nuevo y siempre se usa el `conversationId` del ack.
   */
  startDirect(recipientUserId: string) {
    return this.realtime.command<StartDirectResult>('chat.conversation.start_direct', {
      clientKey: crypto.randomUUID(),
      recipientUserId,
    });
  }
  markRead(conversationId: string, upToMessageId: string) {
    return this.realtime.command('chat.message.mark_read', {
      conversationId,
      lastReadMessageId: upToMessageId,
      clientKey: crypto.randomUUID(),
    });
  }
  history(page = 1) {
    return this.get<Page<CallHistory>>('/calls', { page, size: 30 });
  }
  meetings(page = 1) {
    return this.get<Page<MeetingListItem>>('/meetings', { page, size: 30, scope: 'upcoming' });
  }
  notices(page = 1) {
    return this.get<Page<AppNotice>>('/notifications', { page, size: 30 });
  }
  noticeRead(id: string) {
    return firstValueFrom(
      this.http.post(this.base + '/notifications/' + encodeURIComponent(id) + '/read', {})
    );
  }
  ice() {
    return this.get<{ iceServers: RTCIceServer[]; expiresAtUtc: string }>('/webrtc/ice');
  }
  policy() {
    return this.get<MediaPolicyDto>('/media-policy');
  }
  /**
   * Contactos a los que el cliente puede escribir (preparador, equipo y admins de la oficina),
   * ya ordenados y sin duplicados por el servidor. `[]` = chat apagado o nadie disponible.
   */
  async myOffice(): Promise<OfficeContact[]> {
    const rows = await this.get<Partial<OfficeContact>[]>('/directory/my-office');
    return (rows ?? [])
      .filter((r): r is Partial<OfficeContact> & { userId: string } => !!r?.userId)
      .map((r) => ({
        userId: r.userId,
        displayName: r.displayName ?? '',
        isPrimaryPreparer: !!r.isPrimaryPreparer,
        // Un backend anterior no envía `relation`: se deriva del flag de compatibilidad.
        relation: r.relation ?? (r.isPrimaryPreparer ? 'preparer' : 'office'),
        avatarFileId: r.avatarFileId ?? null,
      }));
  }
  meetingCode(code: string) {
    return this.get<{ meetingId: string }>('/meetings/code/' + encodeURIComponent(code));
  }
  callDetail(id: string) {
    return this.get<CallHistory>('/calls/' + encodeURIComponent(id));
  }

  // ---------- Chat: lo que cambia algo va por socket, lo demás por REST ----------
  private post<T>(path: string, body: object = {}): Promise<T> {
    return firstValueFrom(this.http.post<T>(this.base + path, body));
  }
  private conversationPath(id: string) {
    return '/conversations/' + encodeURIComponent(id);
  }
  /** Permisos efectivos y módulos del plan. Si falla no se esconde nada: decide el servidor. */
  access() {
    return firstValueFrom(this.http.get<AccessInfo>(environment.apiUrl + '/auth/me/access'));
  }
  /** No leídos por tipo de conversación, sin traer la lista. */
  async unreadByKind(): Promise<Record<string, number> | null> {
    const page = await this.get<ConversationsPage>('/conversations', { page: 1, size: 1 });
    return page.unreadByKind ?? null;
  }
  /** Publica una nota de voz ya subida: el audio viaja con su duración y su onda (0–100). */
  sendVoiceNote(
    conversationId: string,
    attachmentFileId: string,
    clientKey: string,
    audioDurationMs: number,
    audioWaveform: number[]
  ) {
    return this.realtime.command<{ message?: ChatMessage; messageId?: string }>('chat.message.send', {
      conversationId,
      attachmentFileId,
      clientKey,
      audioDurationMs,
      audioWaveform,
    });
  }
  markDelivered(conversationId: string, upToMessageId: string) {
    return this.realtime.command('chat.message.mark_delivered', {
      conversationId,
      upToMessageId,
      clientKey: crypto.randomUUID(),
    });
  }
  editMessage(messageId: string, body: string) {
    return this.realtime.command('chat.message.edit', {
      clientKey: crypto.randomUUID(),
      messageId,
      body,
    });
  }
  deleteMessage(messageId: string) {
    return this.realtime.command('chat.message.delete', {
      clientKey: crypto.randomUUID(),
      messageId,
    });
  }
  messageEdits(conversationId: string, messageId: string) {
    return this.get<MessageEdits>(
      this.conversationPath(conversationId) + '/messages/' + encodeURIComponent(messageId) + '/edits'
    );
  }
  /** Agrega o quita mi reacción; el estado nuevo llega con `chat.message.reaction.added|removed`. */
  react(messageId: string, emoji: string, add: boolean) {
    return this.realtime.command(add ? 'chat.message.reaction.add' : 'chat.message.reaction.remove', {
      clientKey: crypto.randomUUID(),
      messageId,
      emoji,
    });
  }
  async searchMessages(conversationId: string, q: string): Promise<ChatMessage[]> {
    const result = await this.get<{ items?: ChatMessage[] } | ChatMessage[]>(
      this.conversationPath(conversationId) + '/messages/search',
      { q, limit: 20 }
    );
    return Array.isArray(result) ? result : result.items ?? [];
  }
  requestTranscript(conversationId: string, messageId: string) {
    return this.post<{ messageId: string; transcriptState?: string | null; transcriptText?: string | null }>(
      this.conversationPath(conversationId) + '/messages/' + encodeURIComponent(messageId) + '/transcript'
    );
  }
  muteConversation(conversationId: string, muted: boolean) {
    return this.realtime.command('chat.conversation.mute', { conversationId, muted });
  }
  /** Salir de un grupo (sin `userId`: me quita a mí). */
  leaveConversation(conversationId: string) {
    return this.realtime.command('chat.conversation.remove_participant', {
      clientKey: crypto.randomUUID(),
      conversationId,
    });
  }
  // ---------- Notificaciones ----------
  noticesPage(page = 1, unreadOnly = false, size = 20) {
    return this.get<NoticePage>('/notifications', { page, size, unreadOnly: String(unreadOnly) });
  }
  noticeUnreadCount() {
    return this.get<NoticeCount>('/notifications/unread-count');
  }
  noticesMarkRead(ids: string[]) {
    return this.post<NoticeCount>('/notifications/mark-many-read', { ids });
  }
  noticesMarkUnread(ids: string[]) {
    return this.post<NoticeCount>('/notifications/mark-many-unread', { ids });
  }
  noticesDelete(ids: string[]) {
    return this.post<NoticeCount>('/notifications/delete-many', { ids });
  }
  noticesReadAll(upToCreatedAtUtc: string) {
    return this.post<NoticeCount>('/notifications/read-all', { upToCreatedAtUtc });
  }
  // ---------- Llamadas ----------
  callsPage(page = 1, filter: { recorded?: boolean; q?: string } = {}, size = 20) {
    const q = filter.q?.trim();
    return this.get<Page<CallHistory>>('/calls', {
      page,
      size,
      ...(filter.recorded ? { recorded: 'true' } : {}),
      ...(q ? { q } : {}),
    });
  }
  callRecording(callId: string) {
    return this.get<RecordingDetail>('/calls/' + encodeURIComponent(callId) + '/recording');
  }
  // ---------- Reuniones ----------
  async meetingsByScope(scope: 'upcoming' | 'past'): Promise<MeetingListItem[]> {
    const result = await this.get<{ items?: MeetingListItem[] } | MeetingListItem[]>('/meetings', { scope });
    return Array.isArray(result) ? result : result.items ?? [];
  }
  meetingSummary(meetingId: string) {
    return this.get<MeetingSummary>('/meetings/' + encodeURIComponent(meetingId) + '/summary');
  }
  meetingChat(meetingId: string, before?: string | null) {
    return this.get<MeetingChatPage>('/meetings/' + encodeURIComponent(meetingId) + '/chat', {
      take: 50,
      ...(before ? { before } : {}),
    });
  }
  meetingRecording(meetingId: string) {
    return this.get<RecordingDetail>('/meetings/' + encodeURIComponent(meetingId) + '/recording');
  }
  /** Datos públicos de una reunión por su código corto (título, anfitrión, si pide código de acceso). */
  meetingByCode(code: string) {
    return this.get<MeetingByCode>('/meetings/by-code/' + encodeURIComponent(code));
  }
}
