export type CallKind = 'Audio' | 'Video';
export interface Conversation {
  id: string;
  kind: string;
  title: string | null;
  unreadCount: number;
  isClosedForWriting?: boolean;
  participants: {
    userId: string;
    displayName: string;
    isPrimaryPreparer: boolean;
    actorType?: string;
    avatarFileId?: string | null;
    /** Rol dentro de un grupo: `Owner`, `Admin`, `Member`. */
    role?: string | null;
  }[];
  lastMessageAtUtc: string | null;
  updatedAtUtc?: string | null;
  description?: string | null;
  avatarFileId?: string | null;
  /** Modo anuncio: en el grupo solo escriben los administradores. */
  adminsOnlyWrite?: boolean | null;
  isArchived?: boolean | null;
  isMuted?: boolean | null;
  myRole?: string | null;
}
/** Reacción agregada de un mensaje. */
export interface MessageReaction {
  emoji: string;
  count: number;
  userIds: string[];
}
/** Ventana de edición: minutos desde el envío (0 = no se edita) y tope de ediciones. */
export interface ChatEditPolicy {
  windowMinutes: number;
  maxEdits: number;
}
/** Reacciones permitidas: tope por persona y catálogo. */
export interface ChatReactionPolicy {
  maxPerUser: number;
  catalog: string[];
}
export interface ConversationMeta {
  id: string;
  kind: string;
  isArchived?: boolean | null;
  meetingId?: string | null;
  supportTicketId?: string | null;
}
/** GET /communication/conversations/:id/messages — más reciente primero. */
export interface MessagesPage {
  items: ChatMessage[];
  nextBeforeUtc: string | null;
  editPolicy?: ChatEditPolicy | null;
  reactionPolicy?: ChatReactionPolicy | null;
  conversation?: ConversationMeta | null;
}
/** GET /communication/conversations/:id/messages/:messageId/edits */
export interface MessageEdits {
  messageId: string;
  currentBody: string;
  editedAtUtc?: string | null;
  versions: { revision: number; body: string; replacedAtUtc: string }[];
}
/** Mensaje propio que el servidor aún no confirmó. `id` es su clientKey: reintentar no lo duplica. */
export interface PendingMessage {
  id: string;
  conversationId: string;
  text: string | null;
  fileId: string | null;
  fileName: string | null;
  createdAt: number;
  /** null = enviando; texto = motivo del fallo. */
  failed: string | null;
  audioDurationMs?: number;
  audioWaveform?: number[];
}
/** GET /auth/me/access — permisos efectivos y módulos del plan. */
export interface AccessInfo {
  actorType?: string;
  effectivePermissions?: string[];
  modules?: string[];
}
/** Relación del contacto con el cliente. */
export type OfficeContactRelation = 'preparer' | 'team' | 'office';
/** GET /communication/directory/my-office — una persona a la que el cliente puede escribir. */
export interface OfficeContact {
  userId: string;
  displayName: string;
  /** true solo cuando relation === 'preparer' (se conserva por compatibilidad). */
  isPrimaryPreparer: boolean;
  relation: OfficeContactRelation;
  /** null = mostrar iniciales. */
  avatarFileId: string | null;
}
/** Ack de `chat.conversation.start_direct`. `wasCreated: false` = el chat 1:1 ya existía. */
export interface StartDirectResult {
  conversationId: string;
  wasCreated: boolean;
}
export interface ChatMessage {
  id: string;
  conversationId: string;
  senderId: string;
  senderDisplayName: string;
  body: string | null;
  createdAtUtc: string;
  isDeleted: boolean;
  attachmentFileId?: string | null;
  isEdited?: boolean;
  /** 'System' = aviso del sistema (llamada, miembros…), no un mensaje de una persona. */
  kind?: 'Text' | 'Attachment' | 'System' | string;
  /** Solo kind=System: origen del aviso. Ausente en backends viejos. */
  systemKind?: 'Call' | 'Membership' | 'Notice' | string | null;
  conversationKind?: string | null;
  replyToMessageId?: string | null;
  editCount?: number | null;
  editedAtUtc?: string | null;
  /** Acuses sobre MI mensaje: ausente = enviado, fecha = entregado / leído. */
  deliveredAtUtc?: string | null;
  readAtUtc?: string | null;
  /** Nota de voz: duración en ms y picos 0–100. */
  audioDurationMs?: number | null;
  audioWaveform?: number[] | null;
  transcriptText?: string | null;
  /** `NotRequested`, `Processing`, `Ready`, `Failed`, `Skipped`. */
  transcriptState?: string | null;
  reactions?: MessageReaction[] | null;
}
export interface AppNotice {
  id: string;
  kind: string;
  title: string;
  body: string;
  createdAtUtc: string;
  readAtUtc: string | null;
  resourceType: string | null;
  resourceId: string | null;
  resourceContext: Record<string, string>;
  metadata: Record<string, unknown>;
  /** `Urgent`, `High`, `Normal`, `Low`. */
  priority?: string | null;
  category?: string | null;
  titleKey?: string | null;
  bodyKey?: string | null;
  params?: Record<string, unknown> | null;
  occurredAtUtc?: string | null;
}
/** GET /communication/notifications — el total llega como `total` (o `totalCount` en backends viejos). */
export interface NoticePage {
  items: AppNotice[];
  page?: number;
  size?: number;
  total?: number;
  totalCount?: number;
  unreadCount?: number;
  asOfUtc?: string;
}
/** Respuesta de las operaciones de notificaciones (contador de no leídas). */
export interface NoticeCount {
  count?: number;
  unreadCount?: number;
  cutoffUtc?: string;
  asOfUtc?: string;
}
export interface IncomingCall {
  callId: string;
  callerUserId: string;
  callerDisplayName: string;
  calleeUserId: string;
  kind: CallKind;
  conversationId: string | null;
  ringingAtUtc: string;
}
export interface CallHistory {
  id: string;
  kind: CallKind;
  status: string;
  durationSeconds: number | null;
  direction: string;
  counterpart: { userId: string; displayName: string };
  ringingAtUtc: string;
  conversationId: string | null;
  callerUserId?: string | null;
  calleeUserId?: string | null;
  endedAtUtc?: string | null;
  recordingFileId?: string | null;
  endReason?: string | null;
  /** Estado de la grabación, si la llamada se grabó. */
  recording?: { state: string; transcriptReady?: boolean | null; viewable?: boolean | null } | null;
}
export interface SignedUrl {
  url: string;
  expiresAtUtc?: string | null;
}
export interface RecordingTranscript {
  /** `Processing`, `Ready`, `Failed`… */
  state: string;
  language?: string | null;
  txt?: SignedUrl | null;
  json?: SignedUrl | null;
  failureReason?: string | null;
}
/** GET /communication/calls/:id/recording y /communication/meetings/:id/recording */
export interface RecordingDetail {
  recordingId?: string | null;
  sequence?: number | null;
  /** `Ready`, `Failed` u otro (en proceso). */
  state: string;
  durationSeconds?: number | null;
  sizeBytes?: number | null;
  failureReason?: string | null;
  playback?: SignedUrl | null;
  transcript?: RecordingTranscript | null;
  /** Una reunión puede tener varias grabaciones. */
  recordings?: RecordingDetail[] | null;
}
export interface TranscriptRow {
  startMs: number;
  speaker: string | null;
  text: string;
}
export interface MeetingListItem {
  id: string;
  title: string;
  status: string;
  scheduledForUtc: string | null;
  shortCode: string;
  strategy?: string | null;
  hostUserId?: string | null;
  startedAtUtc?: string | null;
  endedAtUtc?: string | null;
  scheduledDurationMinutes?: number | null;
  endReason?: string | null;
  durationSeconds?: number | null;
  joinedParticipantsCount?: number | null;
  recordingState?: string | null;
}
export interface MeetingParticipantSummary {
  userId: string;
  displayName: string;
  role?: string | null;
  actorType?: string | null;
  firstJoinedAtUtc?: string | null;
  lastLeftAtUtc?: string | null;
  attendedSeconds?: number | null;
  sessions?: number | null;
}
/** GET /communication/meetings/:id/summary */
export interface MeetingSummary {
  meeting: {
    id: string;
    title: string;
    status: string;
    hostName?: string | null;
    scheduledForUtc?: string | null;
    startedAtUtc?: string | null;
    endedAtUtc?: string | null;
    durationSeconds?: number | null;
    endReason?: string | null;
    recordingState?: string | null;
  };
  participants: MeetingParticipantSummary[];
  totals?: { attendees?: number | null } | null;
}
/** GET /communication/meetings/:id/chat */
export interface MeetingChatPage {
  conversationId?: string | null;
  items: ChatMessage[];
  nextBeforeUtc?: string | null;
}
/** GET /communication/meetings/by-code/:code */
export interface MeetingByCode {
  title?: string | null;
  host?: string | null;
  requiresPasscode?: boolean | null;
  requiresInvitation?: boolean | null;
}
/** GET /communication/conversations/:id/attachments/:fileId */
export interface AttachmentMetaDto {
  fileId: string;
  /** Nombre del archivo: `fileName` en el chat; `originalName` en el chat de reuniones. */
  fileName?: string | null;
  originalName?: string | null;
  contentType: string | null;
  sizeBytes: number | null;
  status: string;
  [key: string]: unknown;
}
export interface Page<T> {
  items: T[];
  page: number;
  size: number;
  totalCount: number;
}
/** GET /communication/conversations: además trae los no leídos por tipo (`Direct`, `Group`…). */
export interface ConversationsPage extends Page<Conversation> {
  unreadByKind?: Record<string, number> | null;
}
export function accountKey(
  c: { tenant_id: string; customer_id?: string; sub: string } | null
): string | null {
  return c ? `${c.tenant_id}:${c.customer_id ?? ''}:${c.sub}` : null;
}
