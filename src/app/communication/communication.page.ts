import { Component, OnDestroy, ViewChild, computed, effect, inject, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { NgTemplateOutlet } from '@angular/common';
import { ActivatedRoute } from '@angular/router';
import { IonBackButton, IonContent, IonIcon, Platform } from '@ionic/angular';
import { Subscription } from 'rxjs';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  attachOutline,
  call,
  callOutline,
  chatbubbleOutline,
  chatbubblesOutline,
  checkmark,
  chevronForwardOutline,
  chevronUpOutline,
  closeOutline,
  copyOutline,
  createOutline,
  documentTextOutline,
  downloadOutline,
  ellipsisHorizontal,
  exitOutline,
  eyeOutline,
  happyOutline,
  imageOutline,
  informationCircleOutline,
  lockClosedOutline,
  megaphoneOutline,
  mic,
  micOutline,
  notificationsOffOutline,
  notificationsOutline,
  pause,
  peopleOutline,
  play,
  refreshOutline,
  searchOutline,
  send,
  timeOutline,
  trashOutline,
  videocam,
  videocamOutline,
} from 'ionicons/icons';
import { DocumentViewer } from '../shared/document-viewer/document-viewer.service';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { MobileSessionService } from './mobile-session.service';
import { MobilePushService } from './mobile-push.service';
import { CustomerTokenService } from '../services/customer-token.service';
import { AvatarService } from '../services/avatar.service';
import { environment } from '../../environments/environment';
import {
  AttachmentMetaDto,
  ChatEditPolicy,
  ChatMessage,
  ChatReactionPolicy,
  Conversation,
  MessageEdits,
  MessageReaction,
  OfficeContact,
  PendingMessage,
} from './communication.model';
import { CommAccess, FULL_ACCESS, resolveAccess } from './communication-access';
import { COMM_STYLES } from './communication-styles';
import { PAGE_STYLES } from './communication.page.styles';
import {
  bytesLabel,
  callStartError,
  clock,
  initials,
  listLabel,
  threadDay,
  timeLabel,
  timeOf,
  toDate,
  voiceDuration,
} from './communication-format';
import { NoticeTarget } from './notification-catalog';
import { VoiceNoteRecorder } from './voice-note-recorder';
import { CallsSectionComponent } from './calls-section.component';
import { MeetingsSectionComponent } from './meetings-section.component';
import { MeetingDestination } from './meeting-lobby.component';
import { NotificationsSectionComponent } from './notifications-section.component';

const CHAT_KINDS = ['Direct', 'Group'];
const MESSAGE_LIMIT = 4000;
const PAGE = 50;
const VOICE_BARS = 28;

/** Texto por `code` del ack de los comandos del chat. */
const CHAT_ERRORS: Record<string, string> = {
  'Socket.NotConnected': 'Sin conexión con tu oficina. Revisa tu internet e inténtalo de nuevo.',
  'Socket.Timeout': 'El servidor no confirmó. Puedes reintentar.',
  'Chat.RateLimited': 'Vas muy rápido. Espera un momento e inténtalo de nuevo.',
  'Chat.Disabled': 'El chat no está disponible en este momento.',
  'Chat.NotAssignedPreparer': 'No puedes escribirle a esta persona.',
  'Chat.CustomerToCustomerNotAllowed': 'No puedes escribirle a esta persona.',
  'Directory.Unresolved': 'Inténtalo de nuevo en un momento.',
  'Chat.Message.TooLong': 'Los mensajes admiten hasta 4,000 caracteres.',
  'Chat.Message.EditWindowExpired': 'Este mensaje ya no se puede editar.',
  'Chat.Message.EditLimitReached': 'Llegaste al límite de ediciones de este mensaje.',
  'Chat.Message.EditDisabled': 'Los mensajes de este chat no se pueden editar.',
  'Chat.Conversation.Archived': 'Esta conversación está cerrada.',
  'Chat.Conversation.NotParticipant': 'Ya no formas parte de esta conversación.',
  'Chat.Reaction.LimitReached': 'Llegaste al límite de reacciones de este mensaje.',
  'Chat.Reaction.InvalidEmoji': 'Esa reacción no está disponible.',
};

type TextPart = { text: string; url?: string };
type ThreadItem =
  | { type: 'day'; key: string; label: string }
  | { type: 'pending'; key: string; pending: PendingMessage }
  | { type: 'message'; key: string; message: ChatMessage; showSender: boolean; voice: boolean; bars: number[]; parts: TextPart[] };
interface VoiceState {
  id: string | null;
  loading: boolean;
  playing: boolean;
  progress: number;
  elapsed: number;
  error: string | null;
}
const VOICE_IDLE: VoiceState = { id: null, loading: false, playing: false, progress: 0, elapsed: 0, error: null };

@Component({
  selector: 'app-communication',
  standalone: true,
  imports: [
    FormsModule,
    NgTemplateOutlet,
    IonContent,
    IonBackButton,
    IonIcon,
    InfinityLoaderComponent,
    CallsSectionComponent,
    MeetingsSectionComponent,
    NotificationsSectionComponent,
  ],
  templateUrl: './communication.page.html',
  styles: [COMM_STYLES, PAGE_STYLES],
})
export class CommunicationPage implements OnDestroy {
  readonly realtime = inject(CommunicationRealtimeService);
  readonly api = inject(CommunicationApiService);
  readonly calls = inject(MobileSessionService);
  readonly push = inject(MobilePushService);
  private tokens = inject(CustomerTokenService);
  private avatars = inject(AvatarService);
  private viewer = inject(DocumentViewer);
  private route = inject(ActivatedRoute);
  private platform = inject(Platform);
  readonly sections = [
    { id: 'chat', title: 'Chat' },
    { id: 'calls', title: 'Llamadas' },
    { id: 'meetings', title: 'Reuniones' },
    { id: 'notifications', title: 'Avisos' },
  ];
  readonly section = signal('chat');
  readonly error = signal<string | null>(null);
  readonly busy = signal(false);
  /** Qué permite la oficina a este cliente (`GET /auth/me/access`). */
  readonly access = signal<CommAccess>(FULL_ACCESS);
  private accessAt = 0;
  /** Una sección hija muestra una pantalla propia (detalle, grabación): se oculta el encabezado. */
  readonly childPushed = signal(false);
  readonly noticeUnread = signal(0);
  readonly linkedCallId = signal<string | null>(null);
  readonly linkedMeeting = signal<MeetingDestination | null>(null);
  @ViewChild(IonContent) private content?: IonContent;
  @ViewChild(CallsSectionComponent) private callsView?: CallsSectionComponent;
  @ViewChild(MeetingsSectionComponent) private meetingsView?: MeetingsSectionComponent;
  @ViewChild(NotificationsSectionComponent) private noticesView?: NotificationsSectionComponent;
  /** Push de Android disponible en esta entrega (requiere Firebase configurado). */
  readonly pushAvailable = environment.communication.androidPushConfigured;

  // ---------- Lista de conversaciones ----------
  readonly chats = signal<Conversation[]>([]);
  readonly chatsLoaded = signal(false);
  readonly chatsError = signal<string | null>(null);
  readonly hasMoreChats = signal(false);
  readonly chatSearch = signal('');
  readonly unreadTotal = signal(0);
  /** conversationId → último mensaje visto ("Tú: …" si es mío). */
  readonly previews = signal<Record<string, string>>({});
  /** Contactos de GET /communication/directory/my-office, en el orden del servidor. */
  readonly office = signal<OfficeContact[]>([]);
  readonly contactsState = signal<'idle' | 'loading' | 'ready' | 'error' | 'forbidden'>('idle');
  /** Panel "Nuevo mensaje" abierto. */
  readonly composing = signal(false);
  /** userId del contacto cuyo chat se está abriendo: bloquea el doble toque. */
  readonly openingContact = signal<string | null>(null);
  readonly failedContact = signal<string | null>(null);
  /** avatarFileId → URL local de la foto ya descargada. Sin entrada = iniciales. */
  readonly contactPhotos = signal<Record<string, string>>({});
  /** userId → presencia (`Online`, `Busy`, `Offline`) y motivo (`Call`, `Meeting`). */
  readonly presence = signal<Record<string, { status: string; busyReason?: string | null }>>({});
  private chatPage = 1;
  private badgeTimer?: ReturnType<typeof setTimeout>;

  // ---------- Hilo abierto ----------
  readonly selected = signal<Conversation | null>(null);
  readonly messages = signal<ChatMessage[]>([]);
  readonly pending = signal<PendingMessage[]>([]);
  readonly before = signal<string | null>(null);
  readonly hasOlder = signal(false);
  readonly loadingOlder = signal(false);
  readonly threadLoading = signal(false);
  readonly threadError = signal<string | null>(null);
  readonly archived = signal(false);
  readonly editPolicy = signal<ChatEditPolicy | null>(null);
  readonly reactionPolicy = signal<ChatReactionPolicy | null>(null);
  /** Mensajes ajenos llegados con el hilo abierto: entran animados. */
  readonly arrived = signal<ReadonlySet<string>>(new Set());
  readonly typingNames = signal<string[]>([]);
  readonly recordingNames = signal<string[]>([]);
  readonly highlighted = signal<string | null>(null);
  readonly threadMenu = signal(false);
  readonly uploading = signal(false);
  readonly editing = signal<ChatMessage | null>(null);
  private activityTimers = new Map<string, ReturnType<typeof setTimeout>>();
  private typingTimer?: ReturnType<typeof setTimeout>;
  private lastTyping = 0;
  /** Último mensaje recibido con la app en segundo plano: se marca leído al volver. */
  private hiddenUnread: string | null = null;
  body = '';

  // ---------- Compositor ----------
  readonly attachmentMenu = signal(false);
  readonly emojiMenu = signal(false);
  readonly attachmentTypes = [
    { label: 'Imágenes', icon: '🖼️', accept: 'image/*' },
    { label: 'Documentos', icon: '📄', accept: '.pdf,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.txt,.csv,.odt,.ods' },
    { label: 'Videos', icon: '🎬', accept: 'video/*' },
    { label: 'Audios', icon: '🎧', accept: 'audio/*' },
  ];
  readonly emojis = ['😀','😃','😊','🥰','😂','🤣','😉','😍','🤔','😎','😢','🙏','👍','👎','👏','🙌','👋','💪','❤️','💙','🎉','✅','🚗','📍','📄','💬','📞','🕐','💰','✨'];
  readonly recorder = new VoiceNoteRecorder();
  private recordingBeat?: ReturnType<typeof setInterval>;

  // ---------- Hojas ----------
  readonly actionsFor = signal<ChatMessage | null>(null);
  readonly editsOf = signal<ChatMessage | null>(null);
  readonly edits = signal<MessageEdits | null>(null);
  readonly editsError = signal<string | null>(null);
  readonly infoOpen = signal(false);
  readonly infoBusy = signal(false);
  readonly infoError = signal<string | null>(null);
  readonly confirm = signal<{ title: string; message: string; action: string; run: () => void } | null>(null);
  private pressTimer?: ReturnType<typeof setTimeout>;
  /** Tras mantener pulsado, el clic que llega al soltar no debe activar lo que había debajo del dedo. */
  private swallowClick = false;
  private onPointerDown = () => (this.swallowClick = false);
  private onClickCapture = (event: Event) => {
    if (!this.swallowClick) return;
    this.swallowClick = false;
    event.stopPropagation();
    event.preventDefault();
  };

  // ---------- Buscar en la conversación ----------
  readonly searching = signal(false);
  readonly searchQuery = signal('');
  readonly searchResults = signal<ChatMessage[]>([]);
  readonly searchBusy = signal(false);
  readonly searchError = signal<string | null>(null);
  private searchTimer?: ReturnType<typeof setTimeout>;
  private searchRun = 0;

  // ---------- Adjuntos y notas de voz ----------
  /** fileId → nombre, tipo, tamaño y estado del adjunto. */
  readonly attachmentMeta = signal<Record<string, AttachmentMetaDto>>({});
  /** fileId → adjunto ya descargado que se muestra dentro del chat (imagen, audio o video). */
  readonly attachmentMedia = signal<Record<string, { kind: 'image' | 'audio' | 'video'; url: string }>>({});
  readonly loadingAttachment = signal<string | null>(null);
  readonly viewerImage = signal<string | null>(null);
  private metaRequested = new Set<string>();
  readonly voice = signal<VoiceState>(VOICE_IDLE);
  private player: HTMLAudioElement | null = null;
  private voiceUrls = new Map<string, string>();

  private entered = false;
  private backButton?: Subscription;
  private subscriptions: Subscription[] = [];

  // ====================== Derivados ======================
  readonly showChrome = computed(
    () => !(this.section() === 'chat' && (!!this.selected() || this.composing())) && !this.childPushed()
  );
  readonly subtitle = computed(() => {
    const unread = (n: number) => (n > 0 ? ` · ${n} sin leer` : '');
    switch (this.section()) {
      case 'calls':
        return 'Tus llamadas con tu oficina y sus grabaciones';
      case 'meetings':
        return 'Videollamadas con tu oficina';
      case 'notifications':
        return 'Novedades de tu oficina' + unread(this.noticeUnread());
      default:
        return 'Conversaciones con tu oficina' + unread(this.unreadTotal());
    }
  });
  readonly filteredChats = computed(() => {
    const q = this.chatSearch().trim().toLowerCase();
    if (!q) return this.chats();
    const previews = this.previews();
    return this.chats().filter(
      (c) =>
        this.title(c).toLowerCase().includes(q) ||
        (previews[c.id] ?? '').toLowerCase().includes(q) ||
        c.participants.some((p) => (p.displayName ?? '').toLowerCase().includes(q))
    );
  });
  /** Por qué no se puede escribir en la conversación abierta (null = sí se puede). */
  readonly block = computed<{ kind: 'closed' | 'adminsOnly' | 'noPermission'; text: string; icon: string } | null>(() => {
    const chat = this.selected();
    if (!chat) return null;
    if (this.archived() || chat.isArchived || chat.isClosedForWriting)
      return { kind: 'closed', text: 'Esta conversación está cerrada.', icon: 'lock-closed-outline' };
    if (chat.kind === 'Group' && chat.adminsOnlyWrite && chat.myRole !== 'Owner' && chat.myRole !== 'Admin')
      return {
        kind: 'adminsOnly',
        text: 'Solo los administradores pueden enviar mensajes en este grupo.',
        icon: 'megaphone-outline',
      };
    if (!this.access().canSend)
      return {
        kind: 'noPermission',
        text: 'Puedes leer esta conversación, pero tu oficina no ha activado las respuestas para ti.',
        icon: 'lock-closed-outline',
      };
    return null;
  });
  readonly canReact = computed(() => !!this.reactionPolicy() && this.block()?.kind !== 'closed');
  readonly reactionCatalog = computed(() => (this.reactionPolicy()?.catalog ?? []).slice(0, 6));
  readonly typingText = computed(() => {
    const recording = this.recordingNames();
    if (recording.length)
      return `${recording.join(', ')} ${recording.length === 1 ? 'está' : 'están'} grabando una nota de voz…`;
    const names = this.typingNames().map((n) => n.split(' ')[0] || n);
    return names.length ? `${names.join(', ')} ${names.length === 1 ? 'está' : 'están'} escribiendo…` : '';
  });
  /** Días, mensajes y pendientes del hilo, en el orden en que se pintan. */
  readonly threadItems = computed<ThreadItem[]>(() => {
    const chat = this.selected();
    if (!chat) return [];
    const me = this.me();
    const group = chat.kind === 'Group';
    const items: ThreadItem[] = [];
    let lastDay = '';
    let lastSender: string | null = null;
    for (const message of this.messages()) {
      const day = (toDate(message.createdAtUtc) ?? new Date()).toDateString();
      if (day !== lastDay) {
        items.push({ type: 'day', key: 'day-' + day, label: threadDay(message.createdAtUtc) });
        lastDay = day;
        lastSender = null;
      }
      const system = message.kind === 'System';
      const voice = this.isVoice(message);
      items.push({
        type: 'message',
        key: message.id,
        message,
        showSender: group && !system && message.senderId !== me && lastSender !== message.senderId,
        voice,
        bars: voice ? CommunicationPage.bars(message.audioWaveform ?? []) : [],
        parts: !system && !message.attachmentFileId && !message.isDeleted ? CommunicationPage.linkify(message.body ?? '') : [],
      });
      lastSender = system ? null : message.senderId;
    }
    const waiting = this.pending().filter((p) => p.conversationId === chat.id);
    if (waiting.length && new Date(waiting[0].createdAt).toDateString() !== lastDay)
      items.push({ type: 'day', key: 'day-pending', label: 'Hoy' });
    for (const pending of waiting) items.push({ type: 'pending', key: 'pending-' + pending.id, pending });
    return items;
  });

  /** Pide los datos de los adjuntos del hilo abierto a medida que aparecen. */
  private loadAttachmentMeta = effect(() => {
    const rows = this.messages();
    untracked(() => {
      for (const message of rows) {
        const fileId = message.attachmentFileId;
        if (!fileId || message.isDeleted || this.isVoice(message) || this.metaRequested.has(fileId)) continue;
        this.requestMeta(message.conversationId, fileId);
      }
    });
  });
  /** Al cambiar de mensaje en "Ver ediciones" se carga su historial. */
  private loadEditsOnOpen = effect(() => {
    const message = this.editsOf();
    untracked(() => {
      this.edits.set(null);
      this.editsError.set(null);
      if (message) void this.loadEdits(message);
    });
  });
  private onVisibility = () => {
    if (document.visibilityState !== 'visible') return;
    const chat = this.selected();
    if (chat && this.hiddenUnread && this.section() === 'chat') {
      this.markRead(chat.id, this.hiddenUnread);
      this.hiddenUnread = null;
    }
  };

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      attachOutline,
      call,
      callOutline,
      chatbubbleOutline,
      chatbubblesOutline,
      checkmark,
      chevronForwardOutline,
      chevronUpOutline,
      closeOutline,
      copyOutline,
      createOutline,
      documentTextOutline,
      downloadOutline,
      ellipsisHorizontal,
      exitOutline,
      eyeOutline,
      happyOutline,
      imageOutline,
      informationCircleOutline,
      lockClosedOutline,
      megaphoneOutline,
      mic,
      micOutline,
      notificationsOffOutline,
      notificationsOutline,
      pause,
      peopleOutline,
      play,
      refreshOutline,
      searchOutline,
      send,
      timeOutline,
      trashOutline,
      videocam,
      videocamOutline,
    });
    this.recorder.onLimit = () => void this.sendVoice();
    this.listen();
    this.subscriptions.push(
      this.route.queryParamMap.subscribe((q) => {
        const tab = q.get('section');
        if (tab && this.sections.some((x) => x.id === tab)) this.go(tab);
        const meetingId = q.get('meetingId');
        const meetingCode = q.get('meetingCode');
        if (meetingId || meetingCode) {
          const token = q.get('invitationToken') ?? q.get('token');
          this.linkedMeeting.set({
            ...(meetingId ? { id: meetingId } : { code: meetingCode! }),
            ...(token ? { token } : {}),
          });
          this.go('meetings');
        }
        const callId = q.get('callId');
        if (callId) {
          this.linkedCallId.set(callId);
          this.go('calls');
        }
        const conversationId = q.get('conversationId');
        if (conversationId) void this.openById(conversationId);
      })
    );
    document.addEventListener('visibilitychange', this.onVisibility);
    document.addEventListener('pointerdown', this.onPointerDown, true);
    document.addEventListener('click', this.onClickCapture, true);
  }
  ngOnDestroy() {
    this.leaveThread();
    this.backButton?.unsubscribe();
    document.removeEventListener('visibilitychange', this.onVisibility);
    document.removeEventListener('pointerdown', this.onPointerDown, true);
    document.removeEventListener('click', this.onClickCapture, true);
    clearTimeout(this.badgeTimer);
    clearTimeout(this.searchTimer);
    clearTimeout(this.pressTimer);
    this.voiceUrls.forEach((url) => URL.revokeObjectURL(url));
    this.subscriptions.forEach((s) => s.unsubscribe());
  }
  ionViewWillEnter() {
    void this.loadAccess();
    if (this.section() === 'chat') void this.refresh();
    else if (this.entered) void this.child()?.reload();
    this.entered = true;
  }
  ionViewDidEnter() {
    // Botón atrás del teléfono: primero cierra lo que esté abierto dentro de la página.
    this.backButton?.unsubscribe();
    this.backButton = this.platform.backButton.subscribeWithPriority(20, (next) => {
      if (!this.back()) next();
    });
  }
  ionViewWillLeave() {
    this.backButton?.unsubscribe();
    this.backButton = undefined;
    this.stopTyping();
    this.clearActivity();
    this.cancelVoice();
    this.stopVoice();
  }
  /** Cierra la hoja, el hilo o la pantalla hija que esté abierta. false = no había nada que cerrar. */
  back(): boolean {
    if (this.viewerImage()) this.viewerImage.set(null);
    else if (this.confirm()) this.confirm.set(null);
    else if (this.actionsFor()) this.actionsFor.set(null);
    else if (this.editsOf()) this.editsOf.set(null);
    else if (this.infoOpen()) this.infoOpen.set(false);
    else if (this.section() !== 'chat') return this.child()?.back() ?? false;
    else if (this.threadMenu()) this.threadMenu.set(false);
    else if (this.searching()) this.closeSearch();
    else if (this.recorder.recording()) this.cancelVoice();
    else if (this.editing()) this.cancelEdit();
    else if (this.selected()) this.closeChat();
    else if (this.composing()) this.closeComposer();
    else return false;
    return true;
  }
  private child() {
    switch (this.section()) {
      case 'calls':
        return this.callsView;
      case 'meetings':
        return this.meetingsView;
      case 'notifications':
        return this.noticesView;
      default:
        return undefined;
    }
  }

  // ====================== Navegación entre secciones ======================
  private go(section: string) {
    const from = this.section();
    if (from === section) return;
    // El enlace ya se atendió: al volver a esa sección no se abre otra vez.
    if (from === 'meetings') this.linkedMeeting.set(null);
    if (from === 'calls') this.linkedCallId.set(null);
    this.section.set(section);
    this.childPushed.set(false);
  }
  async select(section: string) {
    this.error.set(null);
    if (this.section() === section) return;
    this.stopTyping();
    this.cancelVoice();
    this.go(section);
    if (section === 'chat') await this.refresh();
  }
  async refresh() {
    this.error.set(null);
    void this.loadAccess(true);
    if (this.section() !== 'chat') {
      await this.child()?.reload();
      return;
    }
    this.busy.set(true);
    try {
      await this.realtime.ready();
      await this.reloadChats();
      const chat = this.selected();
      if (chat) await this.loadThread(chat.id);
    } catch (e) {
      if (!this.chatsLoaded()) this.chatsError.set(this.chatError(e, 'No se pudieron cargar tus conversaciones.'));
      else this.showError(e);
    } finally {
      this.busy.set(false);
    }
  }
  /** Permisos y módulos; se consultan como mucho una vez por minuto. Si falla no se esconde nada. */
  private async loadAccess(force = false) {
    if (!force && Date.now() - this.accessAt < 60000) return;
    this.accessAt = Date.now();
    try {
      this.access.set(resolveAccess(await this.api.access()));
    } catch {
      /* decide el servidor */
    }
  }
  /** Destino de una notificación que vive en esta página. */
  openNoticeTarget(target: NoticeTarget) {
    if (target.kind === 'conversation') {
      this.go('chat');
      if (target.id) void this.openById(target.id);
      else void this.refresh();
    } else if (target.kind === 'meeting') {
      if (target.id) this.linkedMeeting.set({ id: target.id });
      this.go('meetings');
    } else if (target.kind === 'call') {
      this.linkedCallId.set(target.id);
      this.go('calls');
    }
  }

  // ====================== Identidad y textos ======================
  me() {
    return this.tokens.decodeToken()?.sub;
  }
  initials(name: string | null | undefined) {
    return initials(name);
  }
  hour(iso: string | null | undefined) {
    return timeLabel(iso);
  }
  when(iso: string | null | undefined) {
    return listLabel(iso);
  }
  title(c: Conversation) {
    return (
      c.title ||
      c.participants
        .filter((p) => p.userId !== this.me())
        .map((p) => p.displayName)
        .filter(Boolean)
        .join(', ') ||
      'Mi oficina'
    );
  }
  peer() {
    const c = this.selected();
    return c?.kind === 'Direct' ? this.other(c) : undefined;
  }
  private other(c: Conversation) {
    return c.participants.find((p) => p.userId !== this.me());
  }
  relationLabel(person: OfficeContact) {
    return person.relation === 'preparer' ? 'Tu preparador' : person.relation === 'team' ? 'Tu equipo' : 'Tu oficina';
  }
  /** Segunda línea cuando no se conoce el último mensaje: relación o tamaño del grupo. */
  roleLine(c: Conversation) {
    if (c.kind === 'Group') {
      const n = c.participants.length;
      return `Grupo · ${n} ${n === 1 ? 'miembro' : 'miembros'}`;
    }
    const other = this.other(c);
    if (other?.isPrimaryPreparer) return 'Tu preparador';
    const contact = this.office().find((p) => p.userId === other?.userId);
    return contact ? this.relationLabel(contact) : 'Tu oficina';
  }
  unreadLabel(n: number) {
    return `${n > 99 ? '99+' : n} ${n === 1 ? 'nuevo' : 'nuevos'}`;
  }
  presenceClass(userId: string | undefined): '' | 'online' | 'busy' | 'offline' {
    const status = this.presence()[userId ?? '']?.status;
    return status === 'Online' ? 'online' : status === 'Busy' ? 'busy' : status ? 'offline' : '';
  }
  chatPresence(c: Conversation) {
    return c.kind === 'Direct' ? this.presenceClass(this.other(c)?.userId) : '';
  }
  private presenceText(userId: string | undefined): string {
    const state = this.presence()[userId ?? ''];
    if (!state) return '';
    if (state.status === 'Online') return 'En línea';
    if (state.status === 'Busy')
      return state.busyReason === 'Call' ? 'En una llamada' : state.busyReason === 'Meeting' ? 'En una reunión' : 'Ocupado';
    return 'Desconectado';
  }
  peerStatus() {
    const chat = this.selected();
    if (!chat) return '';
    const role = this.roleLine(chat);
    if (chat.kind === 'Group') return role;
    if (!this.realtime.connected()) return 'Sin conexión';
    const presence = this.presenceText(this.other(chat)?.userId);
    return presence ? `${presence} · ${role}` : role;
  }
  peerDot() {
    const chat = this.selected();
    if (!chat || chat.kind === 'Group' || !this.realtime.connected()) return '';
    const state = this.presenceClass(this.other(chat)?.userId);
    return state ? 'dot ' + state : '';
  }
  /** Resumen de un mensaje para la lista, la búsqueda y los lectores de pantalla. */
  summary(m: ChatMessage) {
    if (m.isDeleted) return 'Mensaje eliminado';
    if (this.isVoice(m)) return m.transcriptText ? `Nota de voz · ${m.transcriptText}` : 'Nota de voz';
    if (m.body) return m.body;
    return m.attachmentFileId ? 'Archivo adjunto' : '';
  }
  receipt(m: ChatMessage) {
    return m.readAtUtc ? 'Visto' : m.deliveredAtUtc ? 'Entregado' : 'Enviado';
  }
  isVoice(m: ChatMessage) {
    return !m.isDeleted && !!m.attachmentFileId && m.kind !== 'System' && (m.audioDurationMs != null || !!m.audioWaveform?.length);
  }
  /** Parte el texto en tramos, marcando los enlaces http(s). */
  static linkify(text: string): TextPart[] {
    if (!text.includes('.') && !text.includes('://')) return [{ text }];
    const parts: TextPart[] = [];
    const pattern = /\b(?:https?:\/\/|www\.)[^\s<>"']+/gi;
    let last = 0;
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(text))) {
      const raw = match[0].replace(/[.,;:!?)\]]+$/, '');
      const start = match.index;
      let url: URL;
      try {
        url = new URL(/^https?:/i.test(raw) ? raw : 'https://' + raw);
      } catch {
        continue;
      }
      if (url.username || url.password) continue;
      if (start > last) parts.push({ text: text.slice(last, start) });
      parts.push({ text: raw, url: url.href });
      last = start + raw.length;
    }
    if (last < text.length) parts.push({ text: text.slice(last) });
    return parts.length ? parts : [{ text }];
  }
  /** Reduce la onda (picos 0–100) a barras de 0.08 a 1. */
  static bars(peaks: number[]): number[] {
    if (!peaks.length) return Array.from({ length: VOICE_BARS }, () => 0.25);
    return Array.from({ length: VOICE_BARS }, (_, i) => {
      const from = Math.floor((i * peaks.length) / VOICE_BARS);
      const to = Math.max(from + 1, Math.floor(((i + 1) * peaks.length) / VOICE_BARS));
      return Math.min(1, Math.max(0.08, Math.max(...peaks.slice(from, Math.min(to, peaks.length)), 0) / 100));
    });
  }
  private chatError(e: unknown, fallback: string): string {
    const error = e as { code?: string; status?: number };
    if (error?.code && CHAT_ERRORS[error.code]) return CHAT_ERRORS[error.code];
    if (error?.status === 0) return 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
    if (error?.status === 429) return 'Vas muy rápido. Espera un momento e inténtalo de nuevo.';
    if (error?.status === 403) return 'Tu oficina no ha activado esta función para tu cuenta.';
    return fallback;
  }
  private showError(e: unknown) {
    this.error.set(
      (e as { error?: { message?: string } })?.error?.message ??
        (e instanceof Error ? e.message : 'No se pudo completar la acción.')
    );
  }

  // ====================== Lista de conversaciones ======================
  private async reloadChats() {
    try {
      const p = await this.api.conversations();
      this.chats.set(p.items ?? []);
      this.chatPage = 1;
      this.hasMoreChats.set((p.totalCount ?? 0) > (p.items?.length ?? 0));
      this.chatsLoaded.set(true);
      this.chatsError.set(null);
      this.applyUnread(p.unreadByKind);
      const open = this.selected();
      if (open) {
        const fresh = this.chats().find((c) => c.id === open.id);
        if (fresh) this.selected.set(fresh);
      }
      this.queryPresence(this.chats().filter((c) => c.kind === 'Direct').map((c) => this.other(c)?.userId));
    } catch (e) {
      const error = e as { status?: number; error?: { code?: string } };
      if (error?.status === 403) {
        // La oficina no tiene el módulo o le quitó el chat a este cliente.
        const plan = /module/i.test(error.error?.code ?? '');
        this.access.update((a) => ({ ...a, chat: plan ? 'noPlan' : 'noPermission' }));
      } else this.chatsError.set(this.chatError(e, 'No se pudieron cargar tus conversaciones.'));
      this.chatsLoaded.set(true);
    }
    await this.loadContacts();
  }
  private applyUnread(byKind: Record<string, number> | null | undefined) {
    if (!byKind) return;
    this.unreadTotal.set(Math.max(0, (byKind['Direct'] ?? 0) + (byKind['Group'] ?? 0)));
  }
  /** Varios mensajes o lecturas seguidos → una sola consulta del contador. */
  private refreshBadgeSoon() {
    clearTimeout(this.badgeTimer);
    this.badgeTimer = setTimeout(() => {
      void this.api
        .unreadByKind()
        .then((byKind) => this.applyUnread(byKind))
        .catch(() => undefined);
    }, 600);
  }
  private queryPresence(ids: (string | undefined)[]) {
    const userIds = [...new Set(ids.filter((id): id is string => !!id))];
    if (userIds.length) this.realtime.emitNoAck('chat.presence.query', { userIds });
  }
  /** Cambia una conversación de la lista (y la abierta, si es la misma). */
  private patchChat(id: string, change: (c: Conversation) => Conversation) {
    this.chats.update((rows) => rows.map((c) => (c.id === id ? change(c) : c)));
    const open = this.selected();
    if (open?.id === id) this.selected.set(change(open));
  }
  private zeroUnread(id: string) {
    const chat = this.chats().find((c) => c.id === id);
    if (!chat?.unreadCount) return;
    this.unreadTotal.update((n) => Math.max(0, n - chat.unreadCount));
    this.patchChat(id, (c) => ({ ...c, unreadCount: 0 }));
  }
  private remember(m: ChatMessage) {
    if (m.kind === 'System') return;
    const text = this.summary(m);
    if (!text) return;
    this.previews.update((map) => ({ ...map, [m.conversationId]: m.senderId === this.me() ? `Tú: ${text}` : text }));
  }
  async moreChats() {
    try {
      const p = await this.api.conversations(++this.chatPage);
      const known = new Set(this.chats().map((c) => c.id));
      this.chats.update((rows) => [...rows, ...(p.items ?? []).filter((c) => !known.has(c.id))]);
      this.hasMoreChats.set(!!p.items?.length && this.chats().length < (p.totalCount ?? 0));
    } catch (e) {
      --this.chatPage;
      this.error.set(this.chatError(e, 'No se pudieron cargar más conversaciones.'));
    }
  }
  /** El 403 (cuenta sin `communication.chat.start`) oculta "Nuevo mensaje" sin mostrar error. */
  canStartChat() {
    return this.contactsState() !== 'forbidden' && this.access().canStartChat && this.access().chat === 'available';
  }
  hasChatWith(userId: string) {
    return this.chats().some((c) => c.kind === 'Direct' && c.participants.some((p) => p.userId === userId));
  }
  async loadContacts() {
    if (this.contactsState() === 'loading') return;
    this.contactsState.set('loading');
    try {
      const contacts = await this.api.myOffice();
      this.office.set(contacts);
      this.contactsState.set('ready');
      this.queryPresence(contacts.map((c) => c.userId));
      for (const person of contacts) {
        const fileId = person.avatarFileId;
        if (!fileId || this.contactPhotos()[fileId]) continue;
        void this.avatars.load(fileId).then((url) => {
          if (url) this.contactPhotos.update((map) => ({ ...map, [fileId]: url }));
        });
      }
    } catch (e) {
      const forbidden = (e as { status?: number })?.status === 403;
      if (forbidden) {
        this.office.set([]);
        this.composing.set(false);
      }
      this.contactsState.set(forbidden ? 'forbidden' : 'error');
    }
  }
  openComposer() {
    this.error.set(null);
    this.failedContact.set(null);
    this.composing.set(true);
    if (this.contactsState() !== 'ready') void this.loadContacts();
  }
  closeComposer() {
    this.composing.set(false);
    this.failedContact.set(null);
  }
  async startChat(person: OfficeContact) {
    if (this.openingContact()) return;
    this.failedContact.set(null);
    this.error.set(null);
    // Ya hay un chat 1:1 con esa persona: se abre sin pedir uno nuevo.
    const existing = this.chats().find(
      (c) => c.kind === 'Direct' && c.participants.some((p) => p.userId === person.userId)
    );
    if (existing) {
      this.composing.set(false);
      await this.open(existing);
      return;
    }
    this.openingContact.set(person.userId);
    try {
      // Siempre manda el conversationId del ack: si el chat ya existía, el servidor devuelve el mismo.
      const { conversationId } = await this.api.startDirect(person.userId);
      let chat = this.chats().find((c) => c.id === conversationId);
      if (!chat) {
        await this.reloadChats();
        chat = this.chats().find((c) => c.id === conversationId);
      }
      if (!chat) {
        // La recarga llegó sin ella: se conserva una fila local y se abre igual.
        chat = {
          id: conversationId,
          kind: 'Direct',
          title: null,
          unreadCount: 0,
          participants: [
            { userId: person.userId, displayName: person.displayName, isPrimaryPreparer: person.isPrimaryPreparer },
          ],
          lastMessageAtUtc: null,
        };
        const local = chat;
        this.chats.update((rows) => [local, ...rows.filter((c) => c.id !== local.id)]);
      }
      this.error.set(null);
      await this.open(chat);
      if (this.selected()?.id === conversationId) this.composing.set(false);
    } catch (e) {
      this.failedContact.set(person.userId);
      const code = (e as { code?: string })?.code;
      this.error.set(this.chatError(e, 'No pudimos iniciar la conversación. Inténtalo de nuevo.'));
      if (code === 'Chat.NotAssignedPreparer' || code === 'Chat.Disabled') void this.loadContacts();
    } finally {
      this.openingContact.set(null);
    }
  }

  // ====================== Abrir y cerrar el hilo ======================
  private async openById(id: string) {
    let chat = this.chats().find((c) => c.id === id);
    if (!chat) {
      await this.reloadChats();
      chat = this.chats().find((c) => c.id === id);
    }
    // No está en la primera página de la lista: se abre igual con lo mínimo.
    await this.open(chat ?? { id, kind: 'Direct', title: null, unreadCount: 0, participants: [], lastMessageAtUtc: null });
  }
  async open(c: Conversation) {
    if (this.selected()?.id !== c.id) this.leaveThread();
    this.error.set(null);
    this.selected.set(c);
    this.hiddenUnread = null;
    this.zeroUnread(c.id);
    this.queryPresence(c.participants.filter((p) => p.userId !== this.me()).map((p) => p.userId));
    await this.loadThread(c.id);
  }
  closeChat() {
    this.leaveThread();
    this.selected.set(null);
  }
  /** Limpia todo lo que pertenece al hilo abierto. */
  private leaveThread() {
    this.stopTyping();
    this.clearActivity();
    this.cancelVoice();
    this.stopVoice();
    this.attachmentMenu.set(false);
    this.emojiMenu.set(false);
    this.threadMenu.set(false);
    this.infoOpen.set(false);
    this.actionsFor.set(null);
    this.editsOf.set(null);
    this.confirm.set(null);
    this.editing.set(null);
    this.searching.set(false);
    this.searchQuery.set('');
    this.searchResults.set([]);
    this.messages.set([]);
    this.before.set(null);
    this.hasOlder.set(false);
    this.threadError.set(null);
    this.threadLoading.set(false);
    this.archived.set(false);
    this.editPolicy.set(null);
    this.reactionPolicy.set(null);
    this.highlighted.set(null);
    this.hiddenUnread = null;
    this.body = '';
  }
  private byTime = (a: ChatMessage, b: ChatMessage) => timeOf(a.createdAtUtc) - timeOf(b.createdAtUtc);
  private merge(base: ChatMessage[], incoming: ChatMessage[]): ChatMessage[] {
    const byId = new Map<string, ChatMessage>();
    for (const m of [...base, ...incoming]) byId.set(m.id, m);
    return [...byId.values()].sort(this.byTime);
  }
  private async loadThread(id: string) {
    this.threadLoading.set(!this.messages().length);
    try {
      const p = await this.api.messages(id);
      if (this.selected()?.id !== id) return;
      const items = p.items ?? [];
      const inPage = new Set(items.map((m) => m.id));
      // Lo ya recibido por socket se conserva.
      this.messages.set(this.merge(items, this.messages().filter((m) => !inPage.has(m.id))));
      this.threadError.set(null);
      this.before.set(p.nextBeforeUtc ?? null);
      this.hasOlder.set(!!p.nextBeforeUtc || items.length >= PAGE);
      this.editPolicy.set(p.editPolicy ?? null);
      this.reactionPolicy.set(p.reactionPolicy ?? null);
      this.archived.set(!!p.conversation?.isArchived);
      this.scrollToLatest();
      const last = this.messages()[this.messages().length - 1];
      if (last) {
        this.remember(last);
        if (document.visibilityState === 'visible') this.markRead(id, last.id);
        else this.hiddenUnread = last.id;
      }
    } catch (e) {
      if (this.selected()?.id === id) this.threadError.set(this.chatError(e, 'No se pudieron cargar los mensajes.'));
    } finally {
      if (this.selected()?.id === id) this.threadLoading.set(false);
    }
  }
  async older() {
    const chat = this.selected();
    const oldest = this.messages()[0];
    if (!chat || !oldest || !this.hasOlder() || this.loadingOlder()) return;
    this.loadingOlder.set(true);
    const scroller = await this.content?.getScrollElement().catch(() => undefined);
    const heightBefore = scroller?.scrollHeight ?? 0;
    try {
      const p = await this.api.messages(chat.id, this.before() ?? oldest.createdAtUtc);
      if (this.selected()?.id !== chat.id) return;
      const known = new Set(this.messages().map((m) => m.id));
      const fresh = (p.items ?? []).filter((m) => !known.has(m.id));
      this.messages.update((rows) => this.merge(fresh, rows));
      this.before.set(p.nextBeforeUtc ?? null);
      // Sin cursor del servidor y sin nada nuevo no hay más que pedir.
      this.hasOlder.set(!!p.nextBeforeUtc || ((p.items?.length ?? 0) >= PAGE && fresh.length > 0));
      // Se conserva la posición: lo recién cargado queda arriba de lo que se estaba leyendo.
      setTimeout(() => {
        if (scroller) scroller.scrollTop += scroller.scrollHeight - heightBefore;
      }, 0);
    } catch (e) {
      this.error.set(this.chatError(e, 'No se pudieron cargar los mensajes anteriores.'));
    } finally {
      this.loadingOlder.set(false);
    }
  }
  /** Baja al último mensaje del hilo (al abrirlo, al enviar y al recibir). */
  private scrollToLatest() {
    setTimeout(() => void this.content?.scrollToBottom(0), 60);
  }
  private markRead(conversationId: string, messageId: string) {
    void this.api.markRead(conversationId, messageId).catch(() => undefined);
    this.zeroUnread(conversationId);
    this.refreshBadgeSoon();
  }
  private markDelivered(conversationId: string, messageId: string) {
    if (this.realtime.connected()) void this.api.markDelivered(conversationId, messageId).catch(() => undefined);
  }

  // ====================== Tiempo real ======================
  private listen() {
    const on = <T>(event: string, handler: (payload: T) => void) =>
      this.subscriptions.push(this.realtime.on<T>(event).subscribe(handler));
    on<ChatMessage>('chat.message.new', (m) => this.receive(m));
    on<{ messageId: string; body?: string | null; editCount?: number | null }>('chat.message.edited', (e) =>
      this.patchMessage(e.messageId, (m) => ({
        ...m,
        ...(e.body != null ? { body: e.body } : {}),
        isEdited: true,
        ...(e.editCount != null ? { editCount: e.editCount } : {}),
      }))
    );
    on<{ messageId: string }>('chat.message.deleted', (e) =>
      this.patchMessage(e.messageId, (m) => ({ ...m, isDeleted: true, body: null }))
    );
    for (const event of ['chat.message.reaction.added', 'chat.message.reaction.removed'])
      on<{ messageId: string; userId: string; emoji: string }>(event, (e) =>
        this.patchMessage(e.messageId, (m) => ({
          ...m,
          reactions: CommunicationPage.applyReaction(m.reactions ?? [], e.emoji, e.userId, event.endsWith('added')),
        }))
      );
    on<{ conversationId: string; userId: string; lastReadMessageId: string; readAtUtc?: string }>('chat.message.read', (e) => {
      if (e.userId !== this.me()) this.advanceReceipts(e.conversationId, e.lastReadMessageId, true, e.readAtUtc);
    });
    on<{ conversationId: string; userId: string; upToMessageId: string; deliveredAtUtc?: string }>(
      'chat.message.delivered',
      (e) => {
        if (e.userId !== this.me()) this.advanceReceipts(e.conversationId, e.upToMessageId, false, e.deliveredAtUtc);
      }
    );
    for (const kind of ['typing', 'recording'] as const) {
      on<{ conversationId: string; userId?: string; displayName?: string }>(`chat.${kind}.started`, (e) => {
        if (e.conversationId !== this.selected()?.id || e.userId === this.me() || !e.displayName) return;
        this.markActivity(e.displayName, kind);
      });
      on<{ conversationId: string; userId?: string; displayName?: string }>(`chat.${kind}.stopped`, (e) => {
        if (e.userId === this.me()) return;
        if (e.displayName) this.clearActivityOf(e.displayName, kind);
        else if (e.conversationId === this.selected()?.id) (kind === 'typing' ? this.typingNames : this.recordingNames).set([]);
      });
    }
    on<{ userId: string; status: string; busyReason?: string | null }>('chat.presence.changed', (p) =>
      this.presence.update((rows) => ({ ...rows, [p.userId]: { status: p.status, busyReason: p.busyReason } }))
    );
    on<{ fileId: string; status: string }>('chat.message.attachment_flagged', (e) => {
      const message = this.messages().find((m) => m.attachmentFileId === e.fileId);
      if (e.status === 'Available' && message) this.requestMeta(message.conversationId, e.fileId);
      else
        this.attachmentMeta.update((map) => ({
          ...map,
          [e.fileId]: { ...(map[e.fileId] ?? { fileId: e.fileId, contentType: null, sizeBytes: null }), status: e.status },
        }));
    });
    on<{ messageId: string; transcriptState?: string | null; transcriptText?: string | null }>(
      'chat.message.transcript_updated',
      (e) =>
        this.patchMessage(e.messageId, (m) => ({ ...m, transcriptState: e.transcriptState, transcriptText: e.transcriptText }))
    );
    on<Conversation>('chat.conversation.created', (c) => {
      if (!c?.id || !CHAT_KINDS.includes(c.kind)) return;
      const chat = { ...c, participants: c.participants ?? [], unreadCount: c.unreadCount ?? 0 };
      this.chats.update((rows) => [chat, ...rows.filter((x) => x.id !== chat.id)]);
    });
    on<Partial<Conversation> & { conversationId: string }>('chat.conversation.updated', (e) => {
      if (e.isArchived != null && e.conversationId === this.selected()?.id) this.archived.set(e.isArchived);
      this.patchChat(e.conversationId, (c) => ({
        ...c,
        ...(e.title ? { title: e.title } : {}),
        ...(e.description != null ? { description: e.description } : {}),
        ...(e.avatarFileId != null ? { avatarFileId: e.avatarFileId } : {}),
        ...(e.adminsOnlyWrite != null ? { adminsOnlyWrite: e.adminsOnlyWrite } : {}),
        ...(e.isMuted != null ? { isMuted: e.isMuted } : {}),
        ...(e.isArchived != null ? { isArchived: e.isArchived } : {}),
      }));
    });
    on<{ conversationId: string; newParticipantUserId: string; newParticipantDisplayName?: string }>(
      'chat.conversation.participant_added',
      (e) =>
        this.patchChat(e.conversationId, (c) =>
          c.participants.some((p) => p.userId === e.newParticipantUserId)
            ? c
            : {
                ...c,
                participants: [
                  ...c.participants,
                  {
                    userId: e.newParticipantUserId,
                    displayName: e.newParticipantDisplayName ?? '',
                    isPrimaryPreparer: false,
                    role: 'Member',
                  },
                ],
              }
        )
    );
    on<{ conversationId: string; removedParticipantUserId: string }>('chat.conversation.participant_removed', (e) => {
      if (e.removedParticipantUserId === this.me()) this.dropChat(e.conversationId);
      else
        this.patchChat(e.conversationId, (c) => ({
          ...c,
          participants: c.participants.filter((p) => p.userId !== e.removedParticipantUserId),
        }));
    });
    on<{ conversationId: string; userId: string; role: string }>('chat.conversation.participant_role_changed', (e) =>
      this.patchChat(e.conversationId, (c) => ({
        ...c,
        participants: c.participants.map((p) => (p.userId === e.userId ? { ...p, role: e.role } : p)),
        ...(e.userId === this.me() ? { myRole: e.role } : {}),
      }))
    );
    this.subscriptions.push(
      // El servidor no reenvía lo perdido durante la caída: lista, no leídos e hilo abierto por REST.
      this.realtime.reconnected$.subscribe(() => {
        if (this.entered && this.section() === 'chat') void this.refresh();
      }),
      this.realtime.accountChanged$.subscribe(() => {
        this.leaveThread();
        this.selected.set(null);
        this.composing.set(false);
        this.chats.set([]);
        this.chatsLoaded.set(false);
        this.chatsError.set(null);
        this.unreadTotal.set(0);
        this.previews.set({});
        this.presence.set({});
        this.pending.set([]);
        this.office.set([]);
        this.contactsState.set('idle');
        this.attachmentMeta.set({});
        this.attachmentMedia.set({});
        this.metaRequested.clear();
        this.viewerImage.set(null);
        this.access.set(FULL_ACCESS);
        this.accessAt = 0;
        this.linkedCallId.set(null);
        this.linkedMeeting.set(null);
        this.noticeUnread.set(0);
      })
    );
  }
  private patchMessage(id: string, change: (m: ChatMessage) => ChatMessage) {
    if (!this.messages().some((m) => m.id === id)) return;
    this.messages.update((rows) => rows.map((m) => (m.id === id ? change(m) : m)));
  }
  static applyReaction(reactions: MessageReaction[], emoji: string, userId: string, add: boolean): MessageReaction[] {
    const current = reactions.find((r) => r.emoji === emoji);
    if (!current) return add ? [...reactions, { emoji, count: 1, userIds: [userId] }] : reactions;
    const has = current.userIds.includes(userId);
    if (add === has) return reactions;
    const next = add
      ? { ...current, count: current.count + 1, userIds: [...current.userIds, userId] }
      : { ...current, count: current.count - 1, userIds: current.userIds.filter((id) => id !== userId) };
    return next.count <= 0 ? reactions.filter((r) => r !== current) : reactions.map((r) => (r === current ? next : r));
  }
  private receive(m: ChatMessage) {
    // Soporte y la sala de una reunión tienen su propio lugar; aquí solo 1:1 y grupos.
    if (!m?.id || (m.conversationKind && !CHAT_KINDS.includes(m.conversationKind))) return;
    const mine = m.senderId === this.me();
    const open = this.selected()?.id === m.conversationId && this.section() === 'chat';
    const visible = document.visibilityState === 'visible';
    const known = this.messages().some((x) => x.id === m.id);
    if (this.selected()?.id === m.conversationId) {
      if (!mine && !known) this.arrived.set(new Set([m.id]));
      this.messages.update((rows) => this.merge(rows, [m]));
      if (!mine) this.clearActivityOf(m.senderDisplayName, 'typing');
    }
    if (open) {
      if (visible || mine) this.markRead(m.conversationId, m.id);
      else {
        this.markDelivered(m.conversationId, m.id);
        this.hiddenUnread = m.id;
      }
      this.scrollToLatest();
    } else if (!mine) {
      // Conectado no es lo mismo que haberlo visto: solo "entregado".
      this.markDelivered(m.conversationId, m.id);
      if (this.selected()?.id === m.conversationId) this.hiddenUnread = m.id;
    }
    if (known) return;
    this.remember(m);
    const chat = this.chats().find((c) => c.id === m.conversationId);
    if (chat) {
      const moved: Conversation = {
        ...chat,
        lastMessageAtUtc: m.createdAtUtc,
        updatedAtUtc: m.createdAtUtc,
        unreadCount: chat.unreadCount + (!mine && (!open || !visible) ? 1 : 0),
      };
      this.chats.update((rows) => [moved, ...rows.filter((c) => c.id !== moved.id)]);
      if (this.selected()?.id === moved.id) this.selected.set(moved);
    } else void this.reloadChats(); // Conversación nueva (la oficina la creó y escribió).
    this.refreshBadgeSoon();
  }
  /** Avanza los acuses de MIS mensajes hasta ese mensaje. "Leído" implica "entregado"; nunca retrocede. */
  private advanceReceipts(conversationId: string, messageId: string, read: boolean, at?: string) {
    if (conversationId !== this.selected()?.id) return;
    const limit = this.messages().find((m) => m.id === messageId);
    if (!limit) return;
    const top = timeOf(limit.createdAtUtc);
    const me = this.me();
    const stamp = at ?? new Date().toISOString();
    this.messages.update((rows) =>
      rows.map((m) =>
        m.senderId !== me || timeOf(m.createdAtUtc) > top
          ? m
          : { ...m, deliveredAtUtc: m.deliveredAtUtc ?? stamp, ...(read ? { readAtUtc: m.readAtUtc ?? stamp } : {}) }
      )
    );
  }
  /** Si se pierde el `…stopped`, el indicador se limpia solo (5 s escribiendo, 22 s grabando). */
  private markActivity(name: string, kind: 'typing' | 'recording') {
    const list = kind === 'typing' ? this.typingNames : this.recordingNames;
    if (!list().includes(name)) list.update((names) => [...names, name]);
    const key = kind + ':' + name;
    clearTimeout(this.activityTimers.get(key));
    this.activityTimers.set(key, setTimeout(() => this.clearActivityOf(name, kind), kind === 'typing' ? 5000 : 22000));
  }
  private clearActivityOf(name: string, kind: 'typing' | 'recording') {
    const key = kind + ':' + name;
    clearTimeout(this.activityTimers.get(key));
    this.activityTimers.delete(key);
    (kind === 'typing' ? this.typingNames : this.recordingNames).update((names) => names.filter((n) => n !== name));
  }
  private clearActivity() {
    this.activityTimers.forEach((timer) => clearTimeout(timer));
    this.activityTimers.clear();
    this.typingNames.set([]);
    this.recordingNames.set([]);
  }
  private dropChat(id: string) {
    this.chats.update((rows) => rows.filter((c) => c.id !== id));
    if (this.selected()?.id === id) this.closeChat();
  }

  // ====================== Escribir y enviar ======================
  insertEmoji(emoji: string, input: HTMLTextAreaElement) {
    const start = input.selectionStart ?? this.body.length;
    const end = input.selectionEnd ?? start;
    if (this.body.length - (end - start) + emoji.length > MESSAGE_LIMIT) return;
    this.body = this.body.slice(0, start) + emoji + this.body.slice(end);
    input.value = this.body;
    input.focus();
    input.setSelectionRange(start + emoji.length, start + emoji.length);
    this.typing();
  }
  bodyLength() {
    return this.body.trim().length;
  }
  textValid() {
    const length = this.bodyLength();
    return length > 0 && length <= MESSAGE_LIMIT;
  }
  typing() {
    const id = this.selected()?.id;
    if (!id || this.editing() || this.block()) return;
    if (!this.body.trim()) {
      this.stopTyping();
      return;
    }
    if (Date.now() - this.lastTyping > 2500) {
      this.realtime.emitNoAck('chat.typing.start', { conversationId: id });
      this.lastTyping = Date.now();
    }
    clearTimeout(this.typingTimer);
    this.typingTimer = setTimeout(() => this.stopTyping(), 3000);
  }
  stopTyping() {
    clearTimeout(this.typingTimer);
    if (!this.lastTyping) return;
    this.lastTyping = 0;
    const chat = this.selected();
    if (chat) this.realtime.emitNoAck('chat.typing.stop', { conversationId: chat.id });
  }
  send() {
    const chat = this.selected();
    if (!chat || !this.textValid() || this.block()) return;
    const text = this.body.trim();
    const target = this.editing();
    if (target) {
      this.editing.set(null);
      this.body = '';
      void this.saveEdit(target, text);
      return;
    }
    const pending: PendingMessage = {
      id: crypto.randomUUID(),
      conversationId: chat.id,
      text,
      fileId: null,
      fileName: null,
      createdAt: Date.now(),
      failed: null,
    };
    this.pending.update((rows) => [...rows, pending]);
    this.stopTyping();
    this.body = '';
    this.emojiMenu.set(false);
    this.scrollToLatest();
    void this.publish(pending.id);
  }
  /** Publica un pendiente con SU clave: si el primer intento sí llegó, el servidor no lo duplica. */
  private async publish(key: string) {
    const item = this.pending().find((p) => p.id === key);
    if (!item) return;
    try {
      const result: { message?: ChatMessage } = item.fileId
        ? item.audioDurationMs != null
          ? await this.api.sendVoiceNote(item.conversationId, item.fileId, item.id, item.audioDurationMs, item.audioWaveform ?? [])
          : await this.api.sendAttachment(item.conversationId, item.fileId, item.id)
        : await this.api.send(item.conversationId, item.text ?? '', item.id);
      this.pending.update((rows) => rows.filter((p) => p.id !== key));
      // El ack trae el mensaje completo o solo su id; en ese caso llega por `chat.message.new`.
      if (result?.message) this.receive(result.message);
    } catch (e) {
      const reason = this.chatError(e, 'No se pudo enviar. Toca para reintentar.');
      this.pending.update((rows) => rows.map((p) => (p.id === key ? { ...p, failed: reason } : p)));
    }
  }
  retry(item: PendingMessage) {
    if (!item.failed) return;
    this.pending.update((rows) => rows.map((p) => (p.id === item.id ? { ...p, failed: null } : p)));
    void this.publish(item.id);
  }
  discard(item: PendingMessage) {
    this.pending.update((rows) => rows.filter((p) => p.id !== item.id));
  }
  async attach(event: Event) {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (file) await this.upload(file, 'No se pudo enviar el archivo.');
  }
  /** Sube el archivo y lo publica; ya subido, un fallo se reintenta sin volver a subir. */
  private async upload(file: File, fallback: string, audio?: { durationMs: number; waveform: number[] }) {
    const chat = this.selected();
    if (!chat || this.uploading() || this.block()) return;
    this.uploading.set(true);
    let fileId: string;
    try {
      fileId = await this.api.uploadAttachment(chat.id, file);
    } catch (e) {
      this.error.set(this.chatError(e, fallback));
      return;
    } finally {
      this.uploading.set(false);
    }
    const pending: PendingMessage = {
      id: crypto.randomUUID(),
      conversationId: chat.id,
      text: null,
      fileId,
      fileName: file.name,
      createdAt: Date.now(),
      failed: null,
      ...(audio ? { audioDurationMs: audio.durationMs, audioWaveform: audio.waveform } : {}),
    };
    this.pending.update((rows) => [...rows, pending]);
    this.scrollToLatest();
    await this.publish(pending.id);
  }

  // ====================== Notas de voz ======================
  recordClock() {
    return clock(this.recorder.elapsedMs() / 1000);
  }
  async startVoice() {
    const chat = this.selected();
    if (!chat || this.block() || this.recorder.recording()) return;
    if (this.calls.session()) {
      this.error.set('No se puede grabar una nota de voz durante una llamada o una reunión.');
      return;
    }
    this.error.set(null);
    this.attachmentMenu.set(false);
    this.emojiMenu.set(false);
    this.stopVoice();
    try {
      await this.recorder.start();
    } catch (e) {
      this.error.set(e instanceof Error ? e.message : 'No se pudo empezar a grabar.');
      return;
    }
    // Aviso de "está grabando…", que se repite mientras dura la grabación.
    const beat = () => this.realtime.emitNoAck('chat.recording.start', { conversationId: chat.id });
    beat();
    clearInterval(this.recordingBeat);
    this.recordingBeat = setInterval(beat, 12000);
  }
  private stopRecordingBeat() {
    if (this.recordingBeat == null) return;
    clearInterval(this.recordingBeat);
    this.recordingBeat = undefined;
    const chat = this.selected();
    if (chat) this.realtime.emitNoAck('chat.recording.stop', { conversationId: chat.id });
  }
  cancelVoice() {
    this.stopRecordingBeat();
    if (this.recorder.recording()) this.recorder.cancel();
  }
  async sendVoice() {
    this.stopRecordingBeat();
    if (!this.recorder.recording()) return;
    const note = await this.recorder.stop();
    if (!note) {
      this.error.set('La nota de voz es demasiado corta. Mantén la grabación al menos un segundo.');
      return;
    }
    const extension = /mp4|aac|m4a/i.test(note.mimeType) ? 'mp4' : /ogg/i.test(note.mimeType) ? 'ogg' : 'webm';
    const file = new File([note.blob], `voice-note-${Date.now()}.${extension}`, { type: note.mimeType });
    await this.upload(file, 'No se pudo enviar la nota de voz.', { durationMs: note.durationMs, waveform: note.waveform });
  }
  voiceTime(m: ChatMessage) {
    const state = this.voice();
    const total = (m.audioDurationMs ?? 0) / 1000;
    return voiceDuration(state.id === m.id && state.elapsed > 0 ? state.elapsed : total);
  }
  /** Reproduce o pausa una nota de voz; la descarga la primera vez. */
  async toggleVoice(m: ChatMessage) {
    const fileId = m.attachmentFileId;
    if (!fileId) return;
    if (this.voice().id === m.id && this.player && !this.voice().loading) {
      if (this.player.paused) void this.player.play().catch(() => this.voiceFailed(m.id));
      else this.player.pause();
      return;
    }
    this.stopVoice();
    this.voice.set({ ...VOICE_IDLE, id: m.id, loading: true });
    try {
      let url = this.voiceUrls.get(m.id);
      if (!url) {
        const { downloadUrl } = await this.api.attachmentUrl(m.conversationId, fileId);
        if (!/^https?:/i.test(downloadUrl)) throw new Error('enlace');
        url = downloadUrl;
        try {
          const response = await fetch(downloadUrl);
          if (response.ok) {
            const blob = await response.blob();
            url = URL.createObjectURL(/^audio\//.test(blob.type) ? blob : new Blob([blob], { type: 'audio/webm' }));
            this.voiceUrls.set(m.id, url);
          }
        } catch {
          /* se reproduce desde el enlace directo */
        }
      }
      if (this.voice().id !== m.id) return;
      const player = new Audio(url);
      this.player = player;
      player.ontimeupdate = () => {
        if (this.player !== player) return;
        const total = Number.isFinite(player.duration) && player.duration > 0 ? player.duration : (m.audioDurationMs ?? 0) / 1000;
        this.voice.update((s) => ({ ...s, elapsed: player.currentTime, progress: total ? Math.min(1, player.currentTime / total) : 0 }));
      };
      player.onplay = () => this.player === player && this.voice.update((s) => ({ ...s, loading: false, playing: true }));
      player.onpause = () => this.player === player && this.voice.update((s) => ({ ...s, playing: false }));
      player.onended = () => this.player === player && this.voice.update((s) => ({ ...s, playing: false, progress: 0, elapsed: 0 }));
      player.onerror = () => this.player === player && this.voiceFailed(m.id);
      await player.play();
    } catch (e) {
      if (this.voice().id !== m.id) return;
      this.voiceFailed(
        m.id,
        (e as { status?: number })?.status === 0
          ? 'Sin conexión. Revisa tu internet e inténtalo de nuevo.'
          : (e as { status?: number })?.status
          ? 'Este archivo ya no está disponible.'
          : undefined
      );
    }
  }
  private voiceFailed(id: string, message = 'Esta nota de voz no se puede reproducir en este dispositivo.') {
    this.player = null;
    this.voice.set({ ...VOICE_IDLE, id, error: message });
  }
  private stopVoice() {
    const player = this.player;
    this.player = null;
    if (player) {
      player.pause();
      player.removeAttribute('src');
    }
    if (this.voice().id) this.voice.set(VOICE_IDLE);
  }
  async transcribe(m: ChatMessage) {
    const before = { transcriptState: m.transcriptState, transcriptText: m.transcriptText };
    this.patchMessage(m.id, (x) => ({ ...x, transcriptState: 'Processing', transcriptText: null }));
    try {
      const result = await this.api.requestTranscript(m.conversationId, m.id);
      this.patchMessage(m.id, (x) => ({ ...x, transcriptState: result.transcriptState, transcriptText: result.transcriptText }));
    } catch (e) {
      this.patchMessage(m.id, (x) => ({ ...x, ...before }));
      this.error.set(this.chatError(e, 'No se pudo iniciar la transcripción. Inténtalo de nuevo.'));
    }
  }

  // ====================== Acciones sobre un mensaje ======================
  /** Mantener pulsado (o clic derecho / Enter) abre las opciones del mensaje. */
  pressStart(m: ChatMessage) {
    clearTimeout(this.pressTimer);
    this.pressTimer = setTimeout(() => {
      this.swallowClick = true;
      this.actionsFor.set(m);
    }, 480);
  }
  pressEnd() {
    clearTimeout(this.pressTimer);
  }
  openActions(m: ChatMessage, event: Event) {
    event.preventDefault();
    clearTimeout(this.pressTimer);
    this.actionsFor.set(m);
  }
  actionsByKey(m: ChatMessage, event: Event) {
    // Enter sobre un botón interno (reproducir, abrir) hace lo suyo, no abre las opciones.
    if (event.target !== event.currentTarget) return;
    this.actionsFor.set(m);
  }
  hasMyReaction(m: ChatMessage, emoji: string) {
    const me = this.me() ?? '';
    return !!m.reactions?.some((r) => r.emoji === emoji && r.userIds.includes(me));
  }
  async react(m: ChatMessage, emoji: string) {
    if (!this.canReact()) return;
    // El estado llega con el evento `chat.message.reaction.*` (también el mío).
    const current = this.messages().find((x) => x.id === m.id) ?? m;
    try {
      await this.api.react(m.id, emoji, !this.hasMyReaction(current, emoji));
    } catch (e) {
      this.error.set(this.chatError(e, 'No se pudo actualizar la reacción.'));
    }
  }
  async copy(m: ChatMessage) {
    this.actionsFor.set(null);
    try {
      await navigator.clipboard.writeText(m.body ?? '');
    } catch {
      this.error.set('No se pudo copiar el texto.');
    }
  }
  canEdit(m: ChatMessage) {
    if (m.senderId !== this.me() || m.isDeleted || m.attachmentFileId || this.block()) return false;
    if (m.kind && m.kind !== 'Text') return false;
    const policy = this.editPolicy();
    if (!policy) return true;
    if (policy.windowMinutes <= 0 || (m.editCount ?? 0) >= policy.maxEdits) return false;
    return Date.now() <= timeOf(m.createdAtUtc) + policy.windowMinutes * 60000;
  }
  canDelete(m: ChatMessage) {
    return m.senderId === this.me() && !m.isDeleted && this.block()?.kind !== 'closed';
  }
  startEdit(m: ChatMessage) {
    this.actionsFor.set(null);
    this.cancelVoice();
    this.editing.set(m);
    this.body = m.body ?? '';
    this.attachmentMenu.set(false);
    setTimeout(() => document.getElementById('chat-body')?.focus(), 50);
  }
  cancelEdit() {
    this.editing.set(null);
    this.body = '';
  }
  private async saveEdit(m: ChatMessage, text: string) {
    if (!text || text === m.body) return;
    try {
      await this.api.editMessage(m.id, text);
      this.patchMessage(m.id, (x) => ({ ...x, body: text, isEdited: true, editCount: (m.editCount ?? 0) + 1 }));
    } catch (e) {
      this.error.set(this.chatError(e, 'No se pudo editar el mensaje.'));
    }
  }
  askDelete(m: ChatMessage) {
    this.actionsFor.set(null);
    this.confirm.set({
      title: '¿Eliminar este mensaje?',
      message: 'Se eliminará para todos en la conversación.',
      action: 'Eliminar',
      run: () => void this.deleteMessage(m),
    });
  }
  private async deleteMessage(m: ChatMessage) {
    try {
      await this.api.deleteMessage(m.id);
      this.patchMessage(m.id, (x) => ({ ...x, isDeleted: true, body: null }));
      if (this.voice().id === m.id) this.stopVoice();
    } catch (e) {
      this.error.set(this.chatError(e, 'No se pudo eliminar el mensaje.'));
    }
  }
  async loadEdits(m: ChatMessage) {
    this.editsError.set(null);
    try {
      const history = await this.api.messageEdits(m.conversationId, m.id);
      if (this.editsOf()?.id !== m.id) return;
      this.edits.set({ ...history, versions: [...(history.versions ?? [])].sort((a, b) => b.revision - a.revision) });
    } catch (e) {
      if (this.editsOf()?.id === m.id)
        this.editsError.set(this.chatError(e, 'No se pudo cargar el historial de ediciones.'));
    }
  }
  async openLink(event: Event, url: string) {
    event.preventDefault();
    event.stopPropagation();
    try {
      const { Browser } = await import('@capacitor/browser');
      await Browser.open({ url });
    } catch {
      window.open(url, '_blank', 'noopener');
    }
  }

  // ====================== Buscar en la conversación ======================
  openSearch() {
    this.threadMenu.set(false);
    this.stopTyping();
    this.cancelVoice();
    this.searchQuery.set('');
    this.searchResults.set([]);
    this.searchError.set(null);
    this.searching.set(true);
  }
  closeSearch() {
    clearTimeout(this.searchTimer);
    this.searchRun++;
    this.searching.set(false);
    this.searchBusy.set(false);
  }
  searchMessages(text: string) {
    this.searchQuery.set(text);
    clearTimeout(this.searchTimer);
    const run = ++this.searchRun;
    const chat = this.selected();
    const q = text.trim();
    if (!chat || q.length < 2) {
      this.searchResults.set([]);
      this.searchError.set(null);
      this.searchBusy.set(false);
      return;
    }
    this.searchBusy.set(true);
    this.searchTimer = setTimeout(async () => {
      try {
        const results = await this.api.searchMessages(chat.id, q);
        if (run !== this.searchRun) return;
        this.searchResults.set(results);
        this.searchError.set(null);
      } catch (e) {
        if (run !== this.searchRun) return;
        this.searchError.set(this.chatError(e, 'No se pudo buscar. Inténtalo de nuevo.'));
      } finally {
        if (run === this.searchRun) this.searchBusy.set(false);
      }
    }, 300);
  }
  jumpTo(m: ChatMessage) {
    if (!this.messages().some((x) => x.id === m.id)) {
      this.error.set('Ese mensaje está más atrás en la conversación. Toca «Ver mensajes anteriores» para cargarlo.');
      this.closeSearch();
      return;
    }
    this.closeSearch();
    setTimeout(() => {
      document.getElementById('msg-' + m.id)?.scrollIntoView({ block: 'center' });
      this.highlighted.set(m.id);
      setTimeout(() => {
        if (this.highlighted() === m.id) this.highlighted.set(null);
      }, 2000);
    }, 150);
  }

  // ====================== Información de la conversación ======================
  async mute(chat: Conversation, muted: boolean) {
    if (this.infoBusy()) return;
    this.infoBusy.set(true);
    // Se refleja de inmediato; si el servidor lo rechaza vuelve a como estaba.
    this.patchChat(chat.id, (c) => ({ ...c, isMuted: muted }));
    try {
      await this.api.muteConversation(chat.id, muted);
      this.infoError.set(null);
    } catch (e) {
      this.patchChat(chat.id, (c) => ({ ...c, isMuted: !muted }));
      this.infoError.set(this.chatError(e, 'No se pudieron cambiar las notificaciones. Inténtalo de nuevo.'));
    } finally {
      this.infoBusy.set(false);
    }
  }
  askLeave(chat: Conversation) {
    this.confirm.set({
      title: '¿Salir del grupo?',
      message: 'Dejarás de recibir sus mensajes. Solo tu oficina puede volver a agregarte.',
      action: 'Salir del grupo',
      run: () => void this.leave(chat),
    });
  }
  private async leave(chat: Conversation) {
    if (this.infoBusy()) return;
    this.infoBusy.set(true);
    try {
      await this.api.leaveConversation(chat.id);
      this.infoError.set(null);
      this.dropChat(chat.id);
    } catch (e) {
      this.infoError.set(this.chatError(e, 'No se pudo salir del grupo. Inténtalo de nuevo.'));
    } finally {
      this.infoBusy.set(false);
    }
  }

  // ====================== Llamadas desde el chat ======================
  async dial(userId: string, title: string, kind: 'Audio' | 'Video') {
    const active = this.calls.session();
    if (active) {
      this.error.set(active.type === 'meeting' ? 'Estás en una reunión. Sal de ella para llamar.' : 'Ya estás en una llamada.');
      return;
    }
    if (this.presence()[userId]?.status === 'Busy') {
      this.error.set(`${title || 'Esta persona'} está en una llamada.`);
      return;
    }
    this.error.set(null);
    try {
      const chat = this.selected();
      const inThread = chat?.kind === 'Direct' && this.other(chat)?.userId === userId;
      await this.calls.dial(userId, title, kind, inThread ? chat!.id : undefined);
    } catch (e) {
      this.error.set(callStartError(e));
    }
  }
  /** "Devolver llamada" de un aviso del sistema: video si se puede, si no audio. */
  callBack(kind: 'Audio' | 'Video') {
    const p = this.peer();
    if (p) void this.dial(p.userId, p.displayName, kind === 'Video' && !this.access().canVideoCall ? 'Audio' : kind);
  }
  /**
   * Texto e ícono de un aviso del sistema. El servidor manda el texto en inglés ("Video call · 0:39",
   * "Missed call"); aquí se pasa a español y, si es de una llamada, se indica con qué tipo devolverla.
   */
  systemNote(message: ChatMessage): { text: string; icon: string; missed: boolean; call: 'Audio' | 'Video' | null } {
    const body = (message.body ?? '').trim();
    const isCall = message.systemKind === 'Call' || (!message.systemKind && /\bcall\b/i.test(body));
    if (!isCall) {
      return {
        text: body || 'Aviso',
        icon: message.systemKind === 'Membership' ? 'people-outline' : 'information-circle-outline',
        missed: false,
        call: null,
      };
    }
    const video = /video/i.test(body);
    const missed = /missed|declined|no answer|unanswered|cancell?ed|failed/i.test(body);
    const duration = body.match(/\d+:\d{2}(?::\d{2})?/)?.[0];
    const label = missed
      ? video ? 'Videollamada perdida' : 'Llamada perdida'
      : (video ? 'Videollamada' : 'Llamada') + (duration ? ' · ' + duration : '');
    return { text: label, icon: video ? 'videocam-outline' : 'call-outline', missed, call: video ? 'Video' : 'Audio' };
  }

  // ====================== Adjuntos ======================
  private requestMeta(conversationId: string, fileId: string) {
    this.metaRequested.add(fileId);
    void this.api
      .attachmentMeta(conversationId, fileId)
      .then((meta) => this.attachmentMeta.update((map) => ({ ...map, [fileId]: meta })))
      .catch(() => this.metaRequested.delete(fileId));
  }
  attachmentName(fileId: string) {
    const meta = this.attachmentMeta()[fileId];
    const name = meta?.fileName || meta?.originalName || '';
    return /^voice-note-/i.test(name) ? 'Nota de voz' : name || 'Archivo adjunto';
  }
  /** Imagen, audio y video se abren dentro del chat; el resto son documentos. */
  private attachmentKind(fileId: string): 'image' | 'audio' | 'video' | 'file' {
    const meta = this.attachmentMeta()[fileId];
    const type = (meta?.contentType ?? '').toLowerCase();
    const name = (meta?.fileName || meta?.originalName || '').toLowerCase();
    if (/^voice-note-/.test(name) || type.startsWith('audio/') || /\.(mp3|m4a|aac|ogg|oga|wav|opus)$/.test(name)) return 'audio';
    if (type.startsWith('image/') || /\.(png|jpe?g|gif|webp|heic)$/.test(name)) return 'image';
    if (type.startsWith('video/') || /\.(mp4|mov|webm|m4v)$/.test(name)) return 'video';
    return 'file';
  }
  /** Estado del análisis del archivo; sin estado (backend anterior) se trata como disponible. */
  private attachmentStatus(fileId: string): string {
    const meta = this.attachmentMeta()[fileId];
    return !meta ? 'Loading' : meta.status || 'Available';
  }
  attachmentReady(fileId: string) {
    const status = this.attachmentStatus(fileId);
    return status === 'Available' || status === 'Loading';
  }
  attachmentBlocked(fileId: string) {
    return ['Infected', 'BlockedByPolicy', 'Deleted'].includes(this.attachmentStatus(fileId));
  }
  attachmentIcon(fileId: string) {
    const kind = this.attachmentKind(fileId);
    return kind === 'audio' ? 'mic-outline' : kind === 'image' ? 'image-outline' : kind === 'video' ? 'videocam-outline' : 'document-text-outline';
  }
  attachmentAction(fileId: string) {
    const kind = this.attachmentKind(fileId);
    return kind === 'audio' || kind === 'video' ? 'play' : kind === 'image' ? 'eye-outline' : 'download-outline';
  }
  attachmentHint(fileId: string) {
    switch (this.attachmentStatus(fileId)) {
      case 'Pending':
        return 'Analizando…';
      case 'PendingReview':
        return 'En revisión';
      case 'BlockedByPolicy':
        return 'Bloqueado: va contra nuestra política de contenido';
      case 'Deleted':
        return 'Ya no está disponible';
      case 'Infected':
        return 'Retirado por seguridad';
    }
    const kind = this.attachmentKind(fileId);
    const action = kind === 'audio' ? 'Toca para escuchar' : kind === 'video' ? 'Toca para reproducir' : kind === 'image' ? 'Toca para ver' : 'Toca para abrir';
    const size = bytesLabel(this.attachmentMeta()[fileId]?.sizeBytes);
    return size ? size + ' · ' + action : action;
  }
  /**
   * Imagen, audio y video se descargan y se quedan en el chat. Los demás documentos (PDF, Word…) se
   * abren en el visor de la app. Nunca sale al navegador.
   */
  async openAttachment(message: ChatMessage) {
    const fileId = message.attachmentFileId;
    if (!fileId || this.loadingAttachment()) return;
    this.loadingAttachment.set(fileId);
    try {
      let downloadUrl: string;
      try {
        ({ downloadUrl } = await this.api.attachmentUrl(message.conversationId, fileId));
      } catch (e) {
        if ((e as { status?: number })?.status) {
          this.attachmentMeta.update((map) => ({
            ...map,
            [fileId]: { ...(map[fileId] ?? { fileId, contentType: null, sizeBytes: null }), status: 'Deleted' },
          }));
          throw new Error('Este archivo ya no está disponible.');
        }
        throw e;
      }
      const url = new URL(downloadUrl);
      if (!['https:', 'http:'].includes(url.protocol)) throw new Error('Este archivo ya no está disponible.');
      const kind = message.kind === 'System' ? 'file' : this.attachmentKind(fileId);
      if (kind === 'file') {
        await this.viewer.open({
          name: this.attachmentName(fileId),
          contentType: this.attachmentMeta()[fileId]?.contentType,
          viewUrl: async () => url.href,
          downloadUrl: async () => (await this.api.attachmentUrl(message.conversationId, fileId)).downloadUrl,
        });
        return;
      }
      // Se guarda una copia local para que siga disponible aunque el enlace temporal caduque; si el
      // servidor no permite leerla así, el reproductor usa el enlace directamente.
      let local = url.href;
      try {
        const response = await fetch(url.href);
        if (response.ok) {
          const blob = await response.blob();
          const type = this.attachmentMeta()[fileId]?.contentType || blob.type;
          local = URL.createObjectURL(kind === 'audio' && !/^audio\//.test(type) ? new Blob([blob], { type: 'audio/webm' }) : blob);
        }
      } catch { /* enlace directo */ }
      this.attachmentMedia.update((map) => ({ ...map, [fileId]: { kind, url: local } }));
    } catch (e) {
      this.error.set(e instanceof Error && e.message ? e.message : 'No se pudo abrir el archivo.');
    } finally {
      this.loadingAttachment.set(null);
    }
  }

  // ====================== Avisos push ======================
  async allowCallScreen() {
    try {
      await this.push.allowCallScreen();
    } catch (e) {
      this.showError(e);
    }
  }
  async enablePush() {
    try {
      await this.push.enable();
    } catch (e) {
      this.showError(e);
    }
  }
}
