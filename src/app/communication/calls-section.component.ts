import { Component, OnDestroy, OnInit, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { alertCircleOutline, call, callOutline, closeOutline, searchOutline, videocam, videocamOutline } from 'ionicons/icons';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { MobileSessionService } from './mobile-session.service';
import { CallHistory, CallKind } from './communication.model';
import { CommAccess, FULL_ACCESS, unavailableCopy } from './communication-access';
import { COMM_HOST, COMM_STYLES } from './communication-styles';
import { callStartError, dayTitle, durationLabel, generalError, timeLabel, toDate } from './communication-format';
import { RecordingSource, RecordingViewComponent } from './recording-view.component';

type RecordingView = 'watch' | 'processing' | 'kept' | 'none';
interface CallRow {
  call: CallHistory;
  name: string;
  missed: boolean;
  icon: string;
  tone: string;
  detail: string;
  time: string;
  view: RecordingView;
  canCall: boolean;
  note: string;
  noteClass: string;
  hint: string;
}
const NOT_SHARED = 'Tu oficina no ha compartido esta grabación.';
const PROCESSING = 'Esta grabación todavía se está procesando. Estará lista en unos minutos.';

/** Historial de llamadas con sus grabaciones (`PantallaLlamadas` del iPhone). */
@Component({
  selector: 'app-calls-section',
  standalone: true,
  imports: [FormsModule, IonIcon, InfinityLoaderComponent, RecordingViewComponent],
  template: `
    @if(recording(); as source){
    <app-recording-view [source]="source" (closed)="closeRecording()" />
    }@else{ @if(access().calls !== 'available'){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="call-outline" aria-hidden="true" />
        <h3>{{ unavailable().title }}</h3>
        <p>{{ unavailable().message }}</p>
      </div>
    </div>
    }@else{
    <label class="v2-search">
      <ion-icon name="search-outline" aria-hidden="true" />
      <input
        type="search"
        name="callSearch"
        aria-label="Buscar por nombre"
        placeholder="Buscar por nombre"
        autocomplete="off"
        [ngModel]="query()"
        (ngModelChange)="search($event)"
      />
      @if(query()){
      <button type="button" class="search-clear" aria-label="Borrar la búsqueda" (click)="search('')">
        <ion-icon name="close-outline" aria-hidden="true" />
      </button>
      }
    </label>
    <div class="v2-chips" role="group" aria-label="Filtrar llamadas">
      <button type="button" class="v2-chip" [class.is-active]="!recorded()" [attr.aria-pressed]="!recorded()" (click)="setRecorded(false)">
        Todas
      </button>
      <button type="button" class="v2-chip" [class.is-active]="recorded()" [attr.aria-pressed]="recorded()" (click)="setRecorded(true)">
        Con grabación
      </button>
    </div>
    @if(notice(); as text){
    <p class="v2-banner info" role="status">{{ text }}</p>
    } @if(!canCall()){
    <p class="v2-banner info">
      Tu oficina desactivó las llamadas nuevas para tu cuenta. Puedes ver tu historial.
    </p>
    } @if(!loaded() || (loading() && !rows().length)){
    <div class="skeleton-list" role="status" aria-label="Cargando llamadas">
      <div class="v2-skeleton tall"></div>
      <div class="v2-skeleton tall"></div>
    </div>
    }@else if(error(); as message){
    <p role="alert" class="v2-banner">
      <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
    </p>
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="reload()">Reintentar</button>
    }@else if(!rows().length){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="call-outline" aria-hidden="true" />
        <h3>{{ emptyTitle() }}</h3>
        <p>
          {{
            appliedQuery()
              ? 'Prueba con otro nombre o borra la búsqueda.'
              : 'Tus llamadas con tu oficina aparecerán aquí.'
          }}
        </p>
      </div>
    </div>
    }@else{ @for(group of groups(); track group.key){
    <section class="v2-section">
      <h2 class="v2-section-title">{{ group.title }}</h2>
      <div class="v2-list-card">
        @for(row of group.rows; track row.call.id){
        <button
          type="button"
          class="v2-row row-btn"
          [disabled]="row.view === 'none' && !row.canCall"
          [attr.aria-label]="row.name + '. ' + row.detail + '. ' + row.time + (row.hint ? '. ' + row.hint : '')"
          (click)="tap(row)"
        >
          <span class="v2-tile" [class]="row.tone" aria-hidden="true"><ion-icon [name]="row.icon" /></span>
          <span class="v2-row__body">
            <strong class="v2-row__title" [class.missed]="row.missed">{{ row.name }}</strong>
            <span class="v2-row__meta">{{ row.detail }}</span>
          </span>
          <span class="v2-row__right">
            <span class="time">{{ row.time }}</span>
            @if(row.note){<span class="v2-row__note" [class]="row.noteClass">{{ row.note }}</span>}
          </span>
        </button>
        }
      </div>
    </section>
    } @if(hasMore()){
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="loadingMore()" (click)="more()">
      @if(loadingMore()){<app-infinity-loader [size]="28" aria-hidden="true" />}Cargar más
    </button>
    } } @if(canCall()){
    <div class="call-office">
      <button type="button" class="v2-btn" (click)="callOffice()">
        <ion-icon name="call" aria-hidden="true" />Llamar a mi oficina
      </button>
    </div>
    } } } @if(target(); as person){
    <div class="backdrop" (click)="target.set(null)">
      <div class="sheet" role="dialog" aria-modal="true" aria-labelledby="call-kind-title" (click)="$event.stopPropagation()">
        <div>
          <h2 class="sheet__title" id="call-kind-title">Llamar a {{ person.name }}</h2>
          <p class="sheet__sub">Elige cómo quieres llamar.</p>
        </div>
        @if(access().canAudioCall){
        <button type="button" class="v2-btn" (click)="dial(person, 'Audio')">
          <ion-icon name="call" aria-hidden="true" />Llamada de audio
        </button>
        } @if(access().canVideoCall){
        <button type="button" class="v2-btn v2-btn--ghost" (click)="dial(person, 'Video')">
          <ion-icon name="videocam" aria-hidden="true" />Videollamada
        </button>
        }
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="target.set(null)">Cancelar</button>
      </div>
    </div>
    }
  `,
  styles: [
    COMM_HOST,
    COMM_STYLES,
    `
      .v2-skeleton.tall {
        min-height: 136px;
      }
      .call-office {
        position: sticky;
        bottom: 0;
        z-index: 2;
        margin: auto calc(-1 * var(--v2-gutter)) -28px;
        padding: 20px var(--v2-gutter) max(16px, var(--ion-safe-area-bottom, env(safe-area-inset-bottom, 0px)));
        background: linear-gradient(to bottom, rgba(244, 245, 247, 0), var(--v2-bg) 36%);
      }
    `,
  ],
})
export class CallsSectionComponent implements OnInit, OnDestroy {
  private api = inject(CommunicationApiService);
  private realtime = inject(CommunicationRealtimeService);
  private session = inject(MobileSessionService);
  readonly access = input<CommAccess>(FULL_ACCESS);
  /** Llamada a la que apunta una notificación: se abre su grabación al cargar. */
  readonly linkedCallId = input<string | null>(null);
  /** true mientras se muestra una pantalla propia (grabación): la página oculta su encabezado. */
  readonly pushed = output<boolean>();
  readonly query = signal('');
  readonly appliedQuery = signal('');
  readonly recorded = signal(false);
  readonly calls = signal<CallHistory[]>([]);
  readonly total = signal(0);
  readonly loading = signal(false);
  readonly loadingMore = signal(false);
  readonly loaded = signal(false);
  readonly error = signal<string | null>(null);
  readonly notice = signal<string | null>(null);
  readonly recording = signal<RecordingSource | null>(null);
  readonly target = signal<{ userId: string; name: string } | null>(null);
  private preparer: { userId: string; name: string } | null = null;
  private page = 1;
  private request = 0;
  private searchTimer?: ReturnType<typeof setTimeout>;
  private resolvedLink: string | null = null;
  readonly canCall = computed(() => this.access().canAudioCall || this.access().canVideoCall);
  readonly unavailable = computed(() => unavailableCopy('Llamadas', this.access().calls));
  readonly hasMore = computed(() => this.calls().length < this.total());
  readonly rows = computed(() => this.calls().map((c) => this.row(c)));
  readonly groups = computed(() => {
    const groups: { key: string; title: string; rows: CallRow[] }[] = [];
    for (const row of this.rows()) {
      const date = toDate(row.call.ringingAtUtc) ?? new Date();
      const key = date.toDateString();
      const last = groups[groups.length - 1];
      if (last?.key === key) last.rows.push(row);
      else groups.push({ key, title: dayTitle(date), rows: [row] });
    }
    return groups;
  });
  readonly emptyTitle = computed(() =>
    this.appliedQuery()
      ? `Sin llamadas con «${this.appliedQuery()}»`
      : this.recorded()
      ? 'Aún no hay llamadas grabadas'
      : 'Aún no hay llamadas'
  );
  private subscriptions = [
    this.realtime.on<{ callId: string; status: string }>('call.state_changed').subscribe((state) => {
      if (['Rejected', 'Cancelled', 'MissedCall', 'Ended', 'Failed'].includes(state.status)) void this.load(true);
    }),
    this.realtime.reconnected$.subscribe(() => {
      if (this.loaded()) void this.load(true);
    }),
    this.realtime.accountChanged$.subscribe(() => {
      this.request++;
      this.calls.set([]);
      this.total.set(0);
      this.recording.set(null);
      this.target.set(null);
      this.preparer = null;
    }),
  ];
  constructor() {
    addIcons({ alertCircleOutline, call, callOutline, closeOutline, searchOutline, videocam, videocamOutline });
    effect(() => {
      const id = this.linkedCallId();
      if (id && this.loaded()) untracked(() => void this.openLinked(id));
    });
    effect(() => this.pushed.emit(!!this.recording()));
  }
  ngOnInit() {
    void this.load();
    void this.loadPreparer();
  }
  ngOnDestroy() {
    clearTimeout(this.searchTimer);
    this.subscriptions.forEach((s) => s.unsubscribe());
  }
  /** Botón atrás del teléfono: cierra lo que esté abierto. */
  back(): boolean {
    if (this.target()) this.target.set(null);
    else if (this.recording()) this.closeRecording();
    else return false;
    return true;
  }
  reload() {
    return this.load();
  }
  search(text: string) {
    this.query.set(text);
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => {
      if (text.trim() !== this.appliedQuery()) void this.load();
    }, 300);
  }
  setRecorded(value: boolean) {
    if (this.recorded() === value) return;
    this.recorded.set(value);
    void this.load();
  }
  closeRecording() {
    this.recording.set(null);
  }
  private async load(silent = false) {
    if (this.access().calls !== 'available') {
      this.loaded.set(true);
      return;
    }
    const mine = ++this.request;
    const q = this.query().trim();
    if (!silent) {
      this.loading.set(true);
      this.error.set(null);
    }
    try {
      const result = await this.api.callsPage(1, { recorded: this.recorded(), q });
      if (mine !== this.request) return;
      this.page = 1;
      this.appliedQuery.set(q);
      this.calls.set(result.items ?? []);
      this.total.set(result.totalCount ?? result.items?.length ?? 0);
    } catch (e) {
      if (mine !== this.request || silent) return;
      this.error.set(generalError(e, 'No pudimos cargar tus llamadas.'));
    } finally {
      if (mine === this.request) {
        this.loading.set(false);
        this.loaded.set(true);
      }
    }
  }
  async more() {
    if (this.loadingMore() || this.loading() || !this.hasMore()) return;
    const mine = this.request;
    this.loadingMore.set(true);
    try {
      const result = await this.api.callsPage(this.page + 1, { recorded: this.recorded(), q: this.appliedQuery() });
      if (mine !== this.request) return;
      this.page++;
      const seen = new Set(this.calls().map((c) => c.id));
      const fresh = (result.items ?? []).filter((c) => !seen.has(c.id));
      this.calls.update((rows) => [...rows, ...fresh]);
      this.total.set(fresh.length ? result.totalCount ?? this.calls().length : this.calls().length);
    } catch (e) {
      this.notice.set(generalError(e, 'No pudimos cargar más llamadas.'));
    } finally {
      this.loadingMore.set(false);
    }
  }
  private async loadPreparer() {
    try {
      const contacts = await this.api.myOffice();
      const person = contacts.find((c) => c.isPrimaryPreparer) ?? contacts[0];
      this.preparer = person ? { userId: person.userId, name: person.displayName || 'Tu oficina' } : null;
    } catch {
      this.preparer = null;
    }
  }
  private recordingView(call: CallHistory): RecordingView {
    const recording = call.recording;
    if (!recording || recording.state === 'Idle' || recording.state === 'Failed') return 'none';
    if (recording.state !== 'Ready') return 'processing';
    return recording.viewable === true ? 'watch' : 'kept';
  }
  private row(call: CallHistory): CallRow {
    const video = call.kind === 'Video';
    const incoming = /^in/i.test(call.direction ?? '');
    const missed = call.status === 'MissedCall' && incoming;
    const name = call.counterpart?.displayName?.trim() || 'Tu oficina';
    const summary =
      call.status === 'MissedCall'
        ? incoming
          ? video
            ? 'Videollamada perdida'
            : 'Llamada perdida'
          : 'Sin respuesta'
        : call.status === 'Rejected'
        ? 'Rechazada'
        : call.status === 'Cancelled'
        ? 'Cancelada'
        : call.status === 'Failed'
        ? 'Llamada fallida'
        : video
        ? incoming
          ? 'Video entrante'
          : 'Video saliente'
        : incoming
        ? 'Entrante'
        : 'Saliente';
    const view = this.recordingView(call);
    const canCall = view === 'none' && !!call.counterpart?.userId && this.canCall();
    const notes: Record<RecordingView, [string, string, string]> = {
      watch: ['Ver', 'primary', 'Ver la grabación'],
      processing: ['Procesando…', 'muted', 'La grabación se está procesando'],
      kept: ['Grabada', '', 'Grabada; tu oficina conserva la grabación'],
      none: canCall ? ['Llamar', 'primary', 'Llamar'] : ['', '', ''],
    };
    return {
      call,
      name,
      missed,
      icon: video ? 'videocam-outline' : 'call-outline',
      tone: missed ? 'rose' : video ? 'lilac' : incoming ? '' : 'mint',
      detail: [summary, durationLabel(call.durationSeconds)].filter(Boolean).join(' · '),
      time: timeLabel(call.ringingAtUtc),
      view,
      canCall,
      note: notes[view][0],
      noteClass: notes[view][1],
      hint: notes[view][2],
    };
  }
  private recordingOf(call: CallHistory, name: string): RecordingSource {
    return { type: 'call', id: call.id, title: `${call.kind === 'Video' ? 'Videollamada' : 'Llamada'} con ${name}` };
  }
  tap(row: CallRow) {
    this.notice.set(null);
    if (row.view === 'watch') this.recording.set(this.recordingOf(row.call, row.name));
    else if (row.view === 'processing') this.notice.set(PROCESSING);
    else if (row.view === 'kept') this.notice.set(NOT_SHARED);
    else if (row.canCall) this.target.set({ userId: row.call.counterpart.userId, name: row.name });
  }
  async callOffice() {
    this.notice.set(null);
    if (!this.preparer) await this.loadPreparer();
    if (!this.preparer) {
      this.notice.set('Tu oficina aún no te ha asignado un preparador a quien llamar.');
      return;
    }
    this.target.set(this.preparer);
  }
  async dial(person: { userId: string; name: string }, kind: CallKind) {
    this.target.set(null);
    const active = this.session.session();
    if (active) {
      this.notice.set(active.type === 'meeting' ? 'Estás en una reunión. Sal de ella para llamar.' : 'Ya estás en una llamada.');
      return;
    }
    try {
      await this.session.dial(person.userId, person.name, kind);
    } catch (e) {
      this.notice.set(callStartError(e));
    }
  }
  private async openLinked(id: string) {
    if (this.resolvedLink === id) return;
    this.resolvedLink = id;
    let call = this.calls().find((c) => c.id === id);
    if (!call) {
      try {
        call = await this.api.callDetail(id);
      } catch {
        call = undefined;
      }
    }
    if (!call) {
      this.notice.set('Esta llamada ya no está disponible.');
      return;
    }
    const row = this.row(call);
    if (row.view === 'watch') this.recording.set(this.recordingOf(call, row.name));
    else if (row.view === 'processing') this.notice.set(PROCESSING);
    else if (row.view === 'kept') this.notice.set(NOT_SHARED);
  }
}
