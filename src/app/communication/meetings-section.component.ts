import { Component, OnDestroy, OnInit, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  chevronDownOutline,
  chevronUpOutline,
  keypadOutline,
  playCircleOutline,
  videocamOutline,
} from 'ionicons/icons';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { ChatMessage, MeetingListItem, MeetingParticipantSummary, MeetingSummary } from './communication.model';
import { CommAccess, FULL_ACCESS, unavailableCopy } from './communication-access';
import { COMM_HOST, COMM_STYLES } from './communication-styles';
import {
  dateTile,
  dateWithYear,
  dayAndTime,
  daysFromToday,
  durationLabel,
  generalError,
  initials,
  stayLabel,
  timeLabel,
  timeOf,
  toDate,
} from './communication-format';
import { MeetingCheck, MeetingDestination, MeetingLobbyComponent, MeetingLobbyState } from './meeting-lobby.component';
import { RecordingSource, RecordingViewComponent } from './recording-view.component';

type Scope = 'upcoming' | 'past';
const CODE_NOT_FOUND = 'No encontramos una reunión con ese código. Revísalo o abre la reunión desde tu invitación.';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Reuniones: próximas, pasadas, detalle, grabación y antesala (`PantallaReuniones` del iPhone). */
@Component({
  selector: 'app-meetings-section',
  standalone: true,
  imports: [FormsModule, IonIcon, InfinityLoaderComponent, MeetingLobbyComponent, RecordingViewComponent],
  template: `
    @if(recording(); as source){
    <app-recording-view [source]="source" (closed)="recording.set(null)" />
    }@else if(detail(); as meeting){
    <div class="top">
      <button type="button" class="v2-glass-btn" aria-label="Volver" (click)="detail.set(null)">
        <ion-icon name="arrow-back" aria-hidden="true" />
      </button>
    </div>
    <header class="v2-header">
      <div class="v2-header__text">
        <h1 class="v2-title">{{ meeting.title }}</h1>
        <p class="v2-subtitle">Detalles de la reunión</p>
      </div>
    </header>
    @if(summaryLoading()){
    <div class="skeleton-list" role="status" aria-label="Cargando la reunión">
      <div class="v2-skeleton tall"></div>
      <div class="v2-skeleton"></div>
      <div class="v2-skeleton tall"></div>
    </div>
    }@else if(summaryError(); as message){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="alert-circle-outline" aria-hidden="true" />
        <h3>No se pudo cargar</h3>
        <p>{{ message }}</p>
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="loadSummary(meeting)">Reintentar</button>
      </div>
    </div>
    }@else if(summary(); as data){
    <dl class="v2-card facts">
      @for(fact of facts(); track fact.label){
      <div>
        <dt>{{ fact.label }}</dt>
        <dd>{{ fact.value }}</dd>
      </div>
      }
    </dl>
    @if(data.meeting.recordingState === 'Ready'){
    <button
      type="button"
      class="v2-btn v2-btn--ghost v2-btn--sm"
      (click)="recording.set({ type: 'meeting', id: meeting.id, title: meeting.title })"
    >
      <ion-icon name="play-circle-outline" aria-hidden="true" />Ver la grabación
    </button>
    }
    <section class="v2-section">
      <h2 class="v2-section-title">Participantes · {{ data.totals?.attendees ?? data.participants.length }}</h2>
      @if(!data.participants.length){
      <div class="v2-card"><p class="muted">No hay registro de participantes.</p></div>
      }@else{
      <div class="v2-list-card">
        @for(person of data.participants; track person.userId){
        <div class="v2-row">
          <span class="v2-tile round" [class.neutral]="person.role !== 'Host'" aria-hidden="true">{{
            initialsOf(person.displayName)
          }}</span>
          <div class="v2-row__body">
            <span class="person">
              <strong class="v2-row__title">{{ person.displayName || 'Participante' }}</strong>
              @if(badge(person); as text){<span class="v2-badge">{{ text }}</span>}
            </span>
            @if(presence(person); as text){<span class="v2-row__meta">{{ text }}</span>}
          </div>
          <span class="time" [attr.aria-label]="'Tiempo en la reunión: ' + stay(person)">{{ stay(person) }}</span>
        </div>
        }
      </div>
      }
    </section>
    <section class="v2-section">
      <div class="v2-section__head">
        <h2 class="v2-section-title">Chat</h2>
        <button type="button" class="v2-link" [attr.aria-expanded]="chatOpen()" (click)="toggleChat(meeting)">
          {{ chatOpen() ? 'Ocultar' : 'Mostrar' }}
          <ion-icon [name]="chatOpen() ? 'chevron-up-outline' : 'chevron-down-outline'" aria-hidden="true" />
        </button>
      </div>
      @if(chatOpen()){
      <div class="v2-card chat">
        @if(chatBefore() && !chatLoading()){
        <button type="button" class="v2-link" (click)="loadChat(meeting)">Ver anteriores</button>
        } @if(chatError()){
        <p role="alert" class="v2-banner">No pudimos cargar el chat.</p>
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="loadChat(meeting)">Reintentar</button>
        } @if(!chatLoading() && !chatError() && !chat().length){
        <p class="muted">No se escribió nada en el chat de esta reunión.</p>
        } @for(message of chat(); track message.id){
        <div class="chat__row">
          <span class="chat__who"
            ><strong>{{ message.senderDisplayName || 'Participante' }}</strong
            ><span class="time">{{ hour(message.createdAtUtc) }}</span></span
          >
          <span [class.deleted]="message.isDeleted">{{ chatText(message) }}</span>
        </div>
        } @if(chatLoading()){
        <div class="chat__loading" role="status">
          <app-infinity-loader [size]="28" aria-hidden="true" /><span>Cargando el chat…</span>
        </div>
        }
      </div>
      }
    </section>
    } }@else{ @if(access().meetings !== 'available'){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="videocam-outline" aria-hidden="true" />
        <h3>{{ unavailable().title }}</h3>
        <p>{{ unavailable().message }}</p>
      </div>
    </div>
    }@else{
    <div class="scope">
      <div class="v2-chips" role="group" aria-label="Qué reuniones ver">
        <button type="button" class="v2-chip" [class.is-active]="scope() === 'upcoming'" [attr.aria-pressed]="scope() === 'upcoming'" (click)="setScope('upcoming')">
          Próximas y en vivo
        </button>
        <button type="button" class="v2-chip" [class.is-active]="scope() === 'past'" [attr.aria-pressed]="scope() === 'past'" (click)="setScope('past')">
          Pasadas
        </button>
      </div>
    </div>
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="openCode()">
      <ion-icon name="keypad-outline" aria-hidden="true" />Unirse con código
    </button>
    @if(notice(); as text){
    <p class="v2-banner info" role="status">{{ text }}</p>
    } @if(!loadedScope()[scope()] && !errors()[scope()]){
    <div class="skeleton-list" role="status" aria-label="Cargando reuniones">
      <div class="v2-skeleton tall"></div>
      <div class="v2-skeleton tall"></div>
    </div>
    }@else if(errors()[scope()]; as message){
    <p role="alert" class="v2-banner">
      <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
    </p>
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="load(scope(), false)">Reintentar</button>
    }@else if(!list().length){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="videocam-outline" aria-hidden="true" />
        <h3>{{ scope() === 'upcoming' ? 'No hay reuniones programadas' : 'Aún no hay reuniones pasadas' }}</h3>
        <p>Tu oficina te enviará una invitación cuando programe una reunión.</p>
      </div>
    </div>
    }@else{ @for(meeting of live(); track meeting.id){
    <div class="live">
      <span class="live__tag"><i aria-hidden="true"></i>En vivo ahora</span>
      <strong class="live__title">{{ meeting.title }}</strong>
      <p class="live__meta">{{ liveLine(meeting) }}</p>
      <button type="button" class="live__join" (click)="open(meeting)">Unirse ahora</button>
    </div>
    } @if(others().length){
    <section class="v2-section">
      <h2 class="v2-section-title">{{ scope() === 'upcoming' ? 'Programadas' : 'Reuniones pasadas' }}</h2>
      <div class="v2-list-card">
        @for(meeting of others(); track meeting.id){ @let action = actionOf(meeting);
        <div class="v2-row meeting">
          <button
            type="button"
            class="meeting__main"
            [disabled]="!tappable(meeting)"
            [attr.aria-label]="meeting.title + '. ' + rowDetail(meeting) + '. ' + statusText(meeting.status)"
            (click)="open(meeting)"
          >
            @if(tile(meeting); as parts){
            <span class="v2-tile neutral date" aria-hidden="true"
              ><small>{{ parts.month }}</small
              ><span>{{ parts.day }}</span></span
            >
            }@else{
            <span class="v2-tile neutral" aria-hidden="true"><ion-icon name="videocam-outline" /></span>
            }
            <span class="v2-row__body">
              <strong class="v2-row__title">{{ meeting.title }}</strong>
              <span class="v2-row__meta">{{ rowDetail(meeting) }}</span>
            </span>
            @if(!(scope() === 'past' && meeting.recordingState === 'Ready')){
            <span class="v2-row__note" [class]="action.tone">{{ action.text }}</span>
            }
          </button>
          @if(scope() === 'past' && meeting.recordingState === 'Ready'){
          <button
            type="button"
            class="meeting__rec"
            [attr.aria-label]="'Grabación de ' + meeting.title"
            (click)="recording.set({ type: 'meeting', id: meeting.id, title: meeting.title })"
          >
            <ion-icon name="play-circle-outline" aria-hidden="true" />Grabación
          </button>
          }
        </div>
        }
      </div>
    </section>
    } } } } @if(codeOpen()){
    <div class="backdrop" (click)="codeOpen.set(false)">
      <form class="sheet" role="dialog" aria-modal="true" aria-labelledby="code-title" (click)="$event.stopPropagation()" (ngSubmit)="findCode()">
        <div>
          <h2 class="sheet__title" id="code-title">Unirse con código</h2>
          <p class="sheet__sub">Escribe el código o pega el enlace que te compartió tu oficina.</p>
        </div>
        <label class="v2-field">
          <ion-icon name="keypad-outline" aria-hidden="true" />
          <input
            name="meetingCode"
            aria-label="Código o enlace de la reunión"
            placeholder="ABC123XYZ"
            autocapitalize="characters"
            autocomplete="off"
            autocorrect="off"
            spellcheck="false"
            [(ngModel)]="code"
            (ngModelChange)="codeError.set(null)"
          />
        </label>
        @if(codeError(); as message){
        <p role="alert" class="v2-banner">{{ message }}</p>
        }@else{
        <p class="hint">Ejemplo: ABC123XYZ</p>
        }
        <div class="v2-btn-row">
          <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="codeOpen.set(false)">Cancelar</button>
          <button type="submit" class="v2-btn v2-btn--sm" [disabled]="!code.trim() || codeBusy()">
            @if(codeBusy()){<app-infinity-loader [size]="28" [light]="true" aria-hidden="true" />}Unirse
          </button>
        </div>
      </form>
    </div>
    } @if(lobby(); as destination){
    <app-meeting-lobby [destination]="destination" [check]="lobbyCheck()" (closed)="closeLobby()" />
    }
  `,
  styles: [
    COMM_HOST,
    COMM_STYLES,
    `
      .v2-skeleton.tall {
        min-height: 150px;
      }
      .muted {
        font-size: 14px;
        color: var(--v2-muted);
      }
      .live {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 20px;
        border-radius: 24px;
        background: linear-gradient(135deg, #1466ff, #12b8ff);
        color: #fff;
      }
      .live__tag {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.6px;
        text-transform: uppercase;
        opacity: 0.9;
      }
      .live__tag i {
        width: 8px;
        height: 8px;
        border-radius: 50%;
        background: #fff;
      }
      .live__title {
        font-size: 22px;
        line-height: 1.2;
        font-weight: 600;
        letter-spacing: -0.4px;
        overflow-wrap: anywhere;
      }
      .live__meta {
        font-size: 13px;
        opacity: 0.85;
      }
      .live__join {
        height: 50px;
        margin-top: 10px;
        border: 0;
        border-radius: 25px;
        background: #fff;
        color: var(--v2-ink);
        font-size: 15px;
        font-weight: 600;
      }
      .meeting {
        gap: 8px;
      }
      .meeting__main {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        align-items: center;
        gap: 12px;
        min-height: 44px;
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        text-align: left;
      }
      .meeting__main:disabled {
        opacity: 1;
        cursor: default;
      }
      .meeting__main .v2-row__note {
        flex: 0 0 auto;
      }
      .meeting__rec {
        flex: 0 0 auto;
        display: inline-flex;
        align-items: center;
        gap: 4px;
        min-height: 44px;
        padding: 0 4px;
        border: 0;
        background: none;
        color: var(--v2-primary);
        font-size: 13px;
        font-weight: 600;
      }
      .meeting__rec ion-icon {
        font-size: 18px;
      }
      .v2-tile.date {
        flex-direction: column;
        font-size: 17px;
        font-weight: 600;
        line-height: 1.05;
      }
      .v2-tile.date small {
        font-size: 9px;
        font-weight: 700;
        letter-spacing: 0.4px;
        color: var(--v2-muted);
      }
      .facts {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: 14px;
        margin: 0;
      }
      .facts dt {
        font-size: 11px;
        font-weight: 600;
        letter-spacing: 0.5px;
        text-transform: uppercase;
        color: var(--v2-muted);
      }
      .facts dd {
        margin: 2px 0 0;
        font-size: 15px;
        font-weight: 600;
        overflow-wrap: anywhere;
      }
      .person {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px;
      }
      .v2-link {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        min-height: 44px;
        color: var(--v2-primary);
      }
      .chat {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 14px;
      }
      .chat__row {
        display: flex;
        flex-direction: column;
        gap: 3px;
        font-size: 14px;
        line-height: 1.4;
        overflow-wrap: anywhere;
      }
      .chat__who {
        display: flex;
        align-items: baseline;
        gap: 8px;
        font-size: 13px;
      }
      .chat__row .deleted {
        font-style: italic;
        color: var(--v2-muted);
      }
      .chat__loading {
        display: flex;
        align-items: center;
        gap: 10px;
        font-size: 13px;
        color: var(--v2-muted);
      }
    `,
  ],
})
export class MeetingsSectionComponent implements OnInit, OnDestroy {
  private api = inject(CommunicationApiService);
  private realtime = inject(CommunicationRealtimeService);
  readonly access = input<CommAccess>(FULL_ACCESS);
  /** Reunión a la que apunta un enlace o una notificación. */
  readonly linked = input<MeetingDestination | null>(null);
  readonly pushed = output<boolean>();
  readonly scope = signal<Scope>('upcoming');
  readonly upcoming = signal<MeetingListItem[]>([]);
  readonly past = signal<MeetingListItem[]>([]);
  readonly loadedScope = signal<Record<Scope, boolean>>({ upcoming: false, past: false });
  readonly errors = signal<Record<Scope, string | null>>({ upcoming: null, past: null });
  readonly notice = signal<string | null>(null);
  readonly detail = signal<MeetingListItem | null>(null);
  readonly summary = signal<MeetingSummary | null>(null);
  readonly summaryLoading = signal(false);
  readonly summaryError = signal<string | null>(null);
  readonly chatOpen = signal(false);
  readonly chat = signal<ChatMessage[]>([]);
  readonly chatLoading = signal(false);
  readonly chatError = signal(false);
  readonly chatBefore = signal<string | null>(null);
  private chatLoaded = false;
  readonly recording = signal<RecordingSource | null>(null);
  readonly lobby = signal<MeetingDestination | null>(null);
  readonly lobbyCheck = signal<MeetingCheck | null>(null);
  readonly codeOpen = signal(false);
  readonly codeBusy = signal(false);
  readonly codeError = signal<string | null>(null);
  code = '';
  private hosts: Record<string, string> = {};
  private resolvedLink: MeetingDestination | null = null;
  readonly unavailable = computed(() => unavailableCopy('Reuniones', this.access().meetings));
  readonly list = computed(() => (this.scope() === 'upcoming' ? this.upcoming() : this.past()));
  readonly live = computed(() => this.list().filter((m) => m.status === 'Live'));
  readonly others = computed(() => this.list().filter((m) => m.status !== 'Live'));
  readonly facts = computed(() => {
    const meeting = this.summary()?.meeting;
    if (!meeting) return [];
    const rows: { label: string; value: string }[] = [];
    if (meeting.startedAtUtc) {
      rows.push({ label: 'Fecha', value: dateWithYear(meeting.startedAtUtc) });
      const start = timeLabel(meeting.startedAtUtc);
      rows.push({ label: 'Hora', value: meeting.endedAtUtc ? `${start} – ${timeLabel(meeting.endedAtUtc)}` : start });
    }
    const duration = durationLabel(meeting.durationSeconds);
    if (duration) rows.push({ label: 'Duración', value: duration });
    const reason = (
      {
        Host: 'La terminó el anfitrión',
        MaxDurationReached: 'Se alcanzó el límite de tiempo',
        NoParticipants: 'Todos salieron',
        Offboarding: 'La cerró tu oficina',
        Backfill: 'Se cerró automáticamente',
      } as Record<string, string>
    )[meeting.endReason ?? ''];
    if (reason) rows.push({ label: 'Terminó', value: reason });
    if (meeting.hostName) rows.push({ label: 'Anfitrión', value: meeting.hostName });
    return rows;
  });
  private subscriptions = [
    ...['meeting.invited', 'meeting.started', 'meeting.ended', 'meeting.cancelled', 'meeting.rescheduled'].map((event) =>
      this.realtime.on(event).subscribe(() => void this.refreshSilently())
    ),
    this.realtime.reconnected$.subscribe(() => void this.refreshSilently()),
    this.realtime.accountChanged$.subscribe(() => {
      this.upcoming.set([]);
      this.past.set([]);
      this.loadedScope.set({ upcoming: false, past: false });
      this.errors.set({ upcoming: null, past: null });
      this.hosts = {};
      this.detail.set(null);
      this.recording.set(null);
      this.lobby.set(null);
      this.codeOpen.set(false);
    }),
  ];
  constructor() {
    addIcons({ alertCircleOutline, arrowBack, chevronDownOutline, chevronUpOutline, keypadOutline, playCircleOutline, videocamOutline });
    effect(() => {
      const target = this.linked();
      if (target && this.loadedScope().upcoming) untracked(() => void this.openLinked(target));
    });
    effect(() => this.pushed.emit(!!this.recording() || !!this.detail()));
  }
  ngOnInit() {
    void this.load('upcoming', false);
  }
  ngOnDestroy() {
    this.subscriptions.forEach((s) => s.unsubscribe());
  }
  back(): boolean {
    if (this.lobby()) this.closeLobby();
    else if (this.codeOpen()) this.codeOpen.set(false);
    else if (this.recording()) this.recording.set(null);
    else if (this.detail()) this.detail.set(null);
    else return false;
    return true;
  }
  reload() {
    return this.load(this.scope(), false);
  }
  setScope(scope: Scope) {
    if (this.scope() === scope) return;
    this.scope.set(scope);
    this.notice.set(null);
    void this.load(scope, this.loadedScope()[scope]);
  }
  async load(scope: Scope, silent: boolean) {
    if (this.access().meetings !== 'available') return;
    if (!silent) this.errors.update((e) => ({ ...e, [scope]: null }));
    try {
      const items = await this.api.meetingsByScope(scope);
      (scope === 'upcoming' ? this.upcoming : this.past).set(items);
      this.loadedScope.update((l) => ({ ...l, [scope]: true }));
      this.errors.update((e) => ({ ...e, [scope]: null }));
      if (!Object.keys(this.hosts).length) void this.loadHosts();
    } catch (e) {
      if (!silent) this.errors.update((x) => ({ ...x, [scope]: generalError(e, 'No pudimos cargar tus reuniones.') }));
    }
  }
  private async refreshSilently() {
    await this.load('upcoming', true);
    if (this.loadedScope().past) await this.load('past', true);
  }
  /** Nombres de la oficina, para mostrar quién es el anfitrión. */
  private async loadHosts() {
    try {
      const contacts = await this.api.myOffice();
      const hosts: Record<string, string> = {};
      for (const contact of contacts) hosts[contact.userId] = contact.displayName;
      this.hosts = hosts;
    } catch {
      /* sin nombres de anfitrión */
    }
  }
  private hostOf(meeting: MeetingListItem): string | null {
    return (meeting.hostUserId && this.hosts[meeting.hostUserId]) || null;
  }
  // ---------- Filas ----------
  private hasSheet(meeting: MeetingListItem) {
    return meeting.status === 'Ended' && !!meeting.startedAtUtc;
  }
  private openable(meeting: MeetingListItem) {
    return meeting.status === 'Live' || meeting.status === 'Scheduled';
  }
  tappable(meeting: MeetingListItem) {
    return this.hasSheet(meeting) || this.openable(meeting);
  }
  private dateOf(meeting: MeetingListItem) {
    return meeting.status === 'Ended' ? meeting.startedAtUtc ?? meeting.scheduledForUtc : meeting.scheduledForUtc;
  }
  tile(meeting: MeetingListItem) {
    return dateTile(this.dateOf(meeting));
  }
  statusText(status: string) {
    return (
      (
        {
          Live: 'En vivo',
          Scheduled: 'Programada',
          Ended: 'Terminada',
          Cancelled: 'Cancelada',
          Expired: 'No se realizó',
        } as Record<string, string>
      )[status] ?? status
    );
  }
  private people(n: number) {
    return n === 1 ? '1 participante' : `${n} participantes`;
  }
  liveLine(meeting: MeetingListItem) {
    const parts: string[] = [];
    const date = toDate(meeting.startedAtUtc ?? meeting.scheduledForUtc);
    if (date) parts.push(dayAndTime(meeting.startedAtUtc ?? meeting.scheduledForUtc).split(' · ')[0]);
    parts.push(this.people(meeting.joinedParticipantsCount ?? 0));
    const host = this.hostOf(meeting);
    if (host) parts.push(host);
    return parts.join(' · ');
  }
  rowDetail(meeting: MeetingListItem) {
    const parts = [dayAndTime(this.dateOf(meeting))];
    if (this.scope() === 'past') {
      const n = meeting.joinedParticipantsCount ?? 0;
      if (n > 0) parts.push(this.people(n));
      if (meeting.status === 'Ended') {
        const duration = durationLabel(meeting.durationSeconds);
        if (duration) parts.push(duration);
        if (meeting.endReason === 'MaxDurationReached') parts.push('Límite de tiempo');
      }
    } else if (meeting.scheduledDurationMinutes) {
      parts.push(durationLabel(meeting.scheduledDurationMinutes * 60) ?? '');
    }
    return parts.filter(Boolean).join(' · ');
  }
  actionOf(meeting: MeetingListItem): { text: string; tone: string } {
    if (this.hasSheet(meeting)) return { text: 'Detalles', tone: 'primary' };
    if (meeting.status === 'Scheduled') {
      const date = toDate(meeting.scheduledForUtc);
      const today = date ? daysFromToday(date) <= 0 : true;
      return today ? { text: 'Abrir', tone: 'primary' } : { text: 'Programada', tone: 'muted' };
    }
    return { text: this.statusText(meeting.status), tone: 'muted' };
  }
  open(meeting: MeetingListItem) {
    if (this.hasSheet(meeting)) this.openDetail(meeting);
    else if (this.openable(meeting)) this.openLobby({ id: meeting.id });
  }
  // ---------- Detalle ----------
  private openDetail(meeting: MeetingListItem) {
    this.detail.set(meeting);
    this.summary.set(null);
    this.chatOpen.set(false);
    this.chat.set([]);
    this.chatBefore.set(null);
    this.chatError.set(false);
    this.chatLoaded = false;
    void this.loadSummary(meeting);
  }
  async loadSummary(meeting: MeetingListItem) {
    this.summaryLoading.set(true);
    this.summaryError.set(null);
    try {
      const summary = await this.api.meetingSummary(meeting.id);
      if (this.detail()?.id === meeting.id) this.summary.set(summary);
    } catch (e) {
      const status = (e as { status?: number })?.status;
      this.summaryError.set(
        status === 403
          ? 'No participaste en esta reunión.'
          : generalError(e, 'No pudimos cargar esta reunión. Inténtalo de nuevo.')
      );
    } finally {
      this.summaryLoading.set(false);
    }
  }
  initialsOf(name: string) {
    return initials(name);
  }
  badge(person: MeetingParticipantSummary) {
    return person.role === 'Host'
      ? 'Anfitrión'
      : person.role === 'Cohost'
      ? 'Coanfitrión'
      : person.actorType === 'Guest'
      ? 'Invitado'
      : null;
  }
  stay(person: MeetingParticipantSummary) {
    return stayLabel(person.attendedSeconds);
  }
  presence(person: MeetingParticipantSummary) {
    const from = timeLabel(person.firstJoinedAtUtc);
    const to = timeLabel(person.lastLeftAtUtc);
    const range = from && to ? `${from} – ${to}` : from;
    return [range, (person.sessions ?? 0) > 1 ? `entró ${person.sessions} veces` : ''].filter(Boolean).join(' · ');
  }
  toggleChat(meeting: MeetingListItem) {
    this.chatOpen.update((v) => !v);
    if (this.chatOpen() && !this.chatLoaded && !this.chatLoading()) void this.loadChat(meeting);
  }
  async loadChat(meeting: MeetingListItem) {
    this.chatLoading.set(true);
    this.chatError.set(false);
    try {
      const page = await this.api.meetingChat(meeting.id, this.chatBefore());
      if (this.detail()?.id !== meeting.id) return;
      const known = new Set(this.chat().map((m) => m.id));
      const older = [...(page.items ?? [])]
        .filter((m) => !known.has(m.id))
        .sort((a, b) => timeOf(a.createdAtUtc) - timeOf(b.createdAtUtc));
      this.chat.update((rows) => [...older, ...rows]);
      this.chatBefore.set(page.nextBeforeUtc ?? null);
      this.chatLoaded = true;
    } catch {
      this.chatError.set(true);
    } finally {
      this.chatLoading.set(false);
    }
  }
  hour(iso: string) {
    return timeLabel(iso);
  }
  chatText(message: ChatMessage) {
    if (message.isDeleted) return 'Este mensaje fue eliminado';
    if (message.kind === 'Attachment' || (!message.body && message.attachmentFileId)) return 'Compartió un archivo';
    return message.body ?? '';
  }
  // ---------- Unirse con código o enlace ----------
  openCode() {
    this.code = '';
    this.codeError.set(null);
    this.codeOpen.set(true);
  }
  async findCode() {
    const input = this.code.trim();
    if (!input || this.codeBusy()) return;
    let id = input;
    let token: string | undefined;
    if (input.includes('://')) {
      try {
        const url = new URL(input);
        id = url.searchParams.get('meetingId') ?? url.pathname.split('/').filter(Boolean).pop() ?? '';
        token = url.searchParams.get('invitationToken') ?? url.searchParams.get('token') ?? undefined;
      } catch {
        id = '';
      }
    }
    if (UUID.test(id)) {
      this.codeOpen.set(false);
      this.openLobby({ id, ...(token ? { token } : {}) });
      return;
    }
    if (!/^[A-Za-z0-9-]{4,32}$/.test(id)) {
      this.codeError.set(CODE_NOT_FOUND);
      return;
    }
    this.codeBusy.set(true);
    this.codeError.set(null);
    try {
      const found = await this.api.meetingByCode(id);
      this.codeOpen.set(false);
      this.openLobby({ code: id }, found);
    } catch (e) {
      this.codeError.set((e as { status?: number })?.status === 0 ? generalError(e, CODE_NOT_FOUND) : CODE_NOT_FOUND);
    } finally {
      this.codeBusy.set(false);
    }
  }
  // ---------- Antesala ----------
  private checkOf(meeting: MeetingListItem): MeetingCheck {
    const states: Record<string, MeetingLobbyState> = {
      Live: 'live',
      Scheduled: 'waiting',
      Ended: 'ended',
      Cancelled: 'cancelled',
      Expired: 'expired',
    };
    return {
      title: meeting.title,
      host: this.hostOf(meeting),
      state: states[meeting.status] ?? 'unconfirmed',
      requiresPasscode: false,
      participants: meeting.joinedParticipantsCount ?? null,
      date: meeting.startedAtUtc ?? meeting.scheduledForUtc,
    };
  }
  private async openLobby(
    destination: MeetingDestination,
    byCode?: { title?: string | null; host?: string | null; requiresPasscode?: boolean | null }
  ) {
    this.lobbyCheck.set(null);
    this.lobby.set(destination);
    const current = () => this.lobby() === destination;
    const unknown: MeetingCheck = {
      title: 'Reunión',
      host: null,
      state: 'unconfirmed',
      requiresPasscode: false,
      participants: null,
      date: null,
    };
    if (destination.code) {
      const code = destination.code;
      let info = byCode;
      if (!info) {
        try {
          info = await this.api.meetingByCode(code);
        } catch (e) {
          if (current())
            this.lobbyCheck.set({ ...unknown, state: (e as { status?: number })?.status === 0 ? 'unconfirmed' : 'notFound' });
          return;
        }
      }
      const known = this.upcoming().find((m) => m.shortCode?.toLowerCase() === code.toLowerCase());
      const base = known ? this.checkOf(known) : unknown;
      if (current())
        this.lobbyCheck.set({
          ...base,
          title: info.title || base.title,
          host: info.host ?? base.host,
          requiresPasscode: !!info.requiresPasscode,
        });
      return;
    }
    const id = destination.id;
    const find = () => [...this.upcoming(), ...this.past()].find((m) => m.id === id);
    let known = find();
    if (known?.status !== 'Live') {
      await this.load('upcoming', true);
      known = this.upcoming().find((m) => m.id === id);
      if (!known) {
        if (!this.loadedScope().past) await this.load('past', true);
        known = find();
      }
    }
    if (current()) this.lobbyCheck.set(known ? this.checkOf(known) : unknown);
  }
  closeLobby() {
    this.lobby.set(null);
    this.lobbyCheck.set(null);
    void this.refreshSilently();
  }
  /** Abre la reunión del enlace: su detalle si ya terminó, o la antesala. */
  private async openLinked(target: MeetingDestination) {
    if (this.resolvedLink === target) return;
    this.resolvedLink = target;
    if (target.code || target.token || !target.id) {
      void this.openLobby(target);
      return;
    }
    let meeting = this.upcoming().find((m) => m.id === target.id);
    if (!meeting) {
      if (!this.loadedScope().past) await this.load('past', true);
      meeting = this.past().find((m) => m.id === target.id);
      if (meeting) this.scope.set('past');
    }
    if (meeting && this.hasSheet(meeting)) this.openDetail(meeting);
    else if (meeting && !this.openable(meeting)) {
      this.scope.set('past');
      this.notice.set(
        meeting.status === 'Cancelled' ? 'Tu oficina canceló esta reunión.' : 'Esta reunión ya no está disponible.'
      );
    } else void this.openLobby({ id: target.id });
  }
}
