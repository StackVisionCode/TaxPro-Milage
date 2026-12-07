import { Component, OnDestroy, OnInit, computed, effect, inject, output, signal } from '@angular/core';
import { Router } from '@angular/router';
import { IonIcon, IonItem, IonItemOption, IonItemOptions, IonItemSliding } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  arrowForward,
  barChartOutline,
  calendarOutline,
  callOutline,
  cashOutline,
  chatbubbleOutline,
  checkmarkCircle,
  checkmarkCircleOutline,
  checkmarkDoneOutline,
  closeCircleOutline,
  createOutline,
  documentTextOutline,
  ellipseOutline,
  flagOutline,
  folderOutline,
  helpBuoyOutline,
  listOutline,
  mailOpenOutline,
  mailUnreadOutline,
  notificationsOutline,
  pricetagOutline,
  timeOutline,
  trashOutline,
  videocamOutline,
} from 'ionicons/icons';
import { InfinityLoaderComponent } from '../shared/infinity-loader.component';
import { CommunicationApiService } from './communication-api.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { AppNotice, NoticeCount } from './communication.model';
import { COMM_HOST, COMM_STYLES } from './communication-styles';
import { absoluteLabel, generalError, noticeGroup, relativeLabel, timeOf } from './communication-format';
import {
  NoticeTarget,
  noticeCategory,
  noticeHint,
  noticeLook,
  noticePriority,
  noticeTarget,
  noticeText,
} from './notification-catalog';

const PAGE_SIZE = 20;
const ACTION_FAILED = 'No se pudo completar la acción. Inténtalo de nuevo.';

/** Bandeja de notificaciones con detalle, selección múltiple y destinos (`PantallaNotificaciones` del iPhone). */
@Component({
  selector: 'app-notifications-section',
  standalone: true,
  imports: [IonIcon, IonItem, IonItemOption, IonItemOptions, IonItemSliding, InfinityLoaderComponent],
  template: `
    @if(detail(); as n){ @let text = textOf(n); @let look = lookOf(n);
    <div class="top">
      <button type="button" class="v2-glass-btn" aria-label="Volver" (click)="closeDetail()">
        <ion-icon name="arrow-back" aria-hidden="true" />
      </button>
      <div class="top__actions">
        @if(n.readAtUtc){
        <button
          type="button"
          class="v2-glass-btn"
          aria-label="Marcar como no leída"
          [disabled]="busy()"
          (click)="detailUnread(n)"
        >
          <ion-icon name="mail-unread-outline" aria-hidden="true" />
        </button>
        }
        <button type="button" class="v2-glass-btn danger" aria-label="Eliminar" [disabled]="busy()" (click)="askDelete([n.id])">
          <ion-icon name="trash-outline" aria-hidden="true" />
        </button>
      </div>
    </div>
    <div class="detail">
      <span class="v2-tile big" [class]="look.tone" aria-hidden="true"><ion-icon [name]="look.icon" /></span>
      <h1 class="detail__title">{{ text.title }}</h1>
      <div class="badge-row">
        @if(n.priority === 'Urgent'){<span class="v2-badge rose">Urgente</span>}@else if(n.priority === 'High'){
        <span class="v2-badge butter">Importante</span>
        }
        <span class="v2-badge neutral">{{ categoryOf(n) }}</span>
      </div>
      @if(text.body){
      <p class="detail__body">{{ text.body }}</p>
      }
    </div>
    @if(error(); as message){
    <p role="alert" class="v2-banner">
      <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
    </p>
    } @if(targetOf(n); as target){
    <button type="button" class="v2-btn" (click)="open(target)">
      Abrir<ion-icon name="arrow-forward" aria-hidden="true" />
    </button>
    }@else{
    <p class="v2-banner info">{{ hintOf(n) }}</p>
    }
    <div class="v2-list-card">
      <div class="v2-row">
        <span class="v2-tile neutral small" aria-hidden="true"><ion-icon name="pricetag-outline" /></span>
        <span class="v2-row__body"><span class="v2-row__meta">Categoría</span></span>
        <span class="v2-row__value">{{ categoryOf(n) }}</span>
      </div>
      <div class="v2-row">
        <span class="v2-tile small" [class]="n.priority === 'Urgent' ? 'rose' : 'neutral'" aria-hidden="true"
          ><ion-icon name="flag-outline"
        /></span>
        <span class="v2-row__body"><span class="v2-row__meta">Prioridad</span></span>
        <span class="v2-row__value">{{ priorityOf(n) }}</span>
      </div>
      <div class="v2-row">
        <span class="v2-tile neutral small" aria-hidden="true"><ion-icon name="time-outline" /></span>
        <span class="v2-row__body"><span class="v2-row__meta">Ocurrió</span></span>
        <span class="v2-row__value">{{ absolute(n) }}</span>
      </div>
    </div>
    }@else{
    <div class="tools">
      @if(selecting()){
      <button type="button" class="v2-glass-btn v2-glass-btn--text" (click)="endSelection()">Cancelar</button>
      <button type="button" class="v2-glass-btn v2-glass-btn--text" (click)="toggleAll()">
        {{ allSelected() ? 'Ninguna' : 'Todas' }}
      </button>
      }@else{
      <div class="v2-chips" role="group" aria-label="Filtrar notificaciones">
        <button type="button" class="v2-chip" [class.is-active]="!unreadOnly()" [attr.aria-pressed]="!unreadOnly()" (click)="setFilter(false)">
          Todas
        </button>
        <button type="button" class="v2-chip" [class.is-active]="unreadOnly()" [attr.aria-pressed]="unreadOnly()" (click)="setFilter(true)">
          {{ unread() > 0 ? 'Sin leer · ' + unread() : 'Sin leer' }}
        </button>
      </div>
      <div class="top__actions">
        @if(notices().length){
        <button type="button" class="v2-glass-btn" aria-label="Seleccionar varias" (click)="selecting.set(true)">
          <ion-icon name="list-outline" aria-hidden="true" />
        </button>
        }
        <button
          type="button"
          class="v2-glass-btn"
          aria-label="Marcar todo leído"
          [disabled]="unread() === 0 || busy()"
          (click)="markAllRead()"
        >
          <ion-icon name="checkmark-done-outline" aria-hidden="true" />
        </button>
      </div>
      }
    </div>
    @if(error(); as message){
    <p role="alert" class="v2-banner">
      <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
    </p>
    @if(!notices().length){
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="load()">Reintentar</button>
    } } @if(!notices().length && (!loaded() || loading())){
    <div class="skeleton-list" role="status" aria-label="Cargando notificaciones">
      <div class="v2-skeleton"></div>
      <div class="v2-skeleton"></div>
      <div class="v2-skeleton"></div>
      <div class="v2-skeleton"></div>
    </div>
    }@else if(!notices().length){ @if(!error()){
    <div class="v2-card">
      <div class="v2-empty">
        <ion-icon name="notifications-outline" aria-hidden="true" />
        <h3>Sin notificaciones</h3>
        <p>{{ unreadOnly() ? 'No tienes notificaciones sin leer.' : 'Estás al día.' }}</p>
      </div>
    </div>
    } }@else{ @for(group of groups(); track group.title){
    <section class="v2-section">
      <h2 class="v2-section-title">{{ group.title }}</h2>
      <div class="v2-list-card notice-card">
        @for(n of group.items; track n.id){ @let text = textOf(n); @let look = lookOf(n); @let chosen = selection().has(n.id);
        <ion-item-sliding [disabled]="selecting()" #sliding>
          <ion-item-options side="start">
            <ion-item-option color="primary" (click)="sliding.close(); toggleRead(n)">
              <ion-icon slot="top" [name]="n.readAtUtc ? 'mail-unread-outline' : 'mail-open-outline'" aria-hidden="true" />
              {{ n.readAtUtc ? 'No leída' : 'Leída' }}
            </ion-item-option>
          </ion-item-options>
          <ion-item
            class="notice"
            [class.unread]="!n.readAtUtc"
            lines="none"
            button
            [detail]="false"
            (click)="tap(n)"
          >
            <div class="notice__row">
              @if(selecting()){
              <ion-icon
                class="notice__check"
                [class.on]="chosen"
                [name]="chosen ? 'checkmark-circle' : 'ellipse-outline'"
                aria-hidden="true"
              />
              }
              <span class="v2-tile" [class]="look.tone" aria-hidden="true"><ion-icon [name]="look.icon" /></span>
              <span class="v2-row__body">
                <strong class="v2-row__title">{{ text.title }}</strong>
                @if(text.body){<span class="v2-row__meta clamp">{{ text.body }}</span>}
              </span>
              <span class="v2-row__right">
                <span class="time">{{ relative(n) }}</span>
                <span class="sr-only">{{ n.readAtUtc ? 'Leída' : 'Sin leer' }}{{ selecting() && chosen ? ', seleccionada' : '' }}</span>
                @if(n.priority === 'Urgent'){<span class="v2-badge rose">Urgente</span>}@else if(!n.readAtUtc){
                <span class="dot" aria-hidden="true"></span>
                }
              </span>
            </div>
          </ion-item>
          <ion-item-options side="end">
            <ion-item-option color="danger" (click)="sliding.close(); remove([n.id])">
              <ion-icon slot="top" name="trash-outline" aria-hidden="true" />
              Eliminar
            </ion-item-option>
          </ion-item-options>
        </ion-item-sliding>
        }
      </div>
    </section>
    } @if(hasMore()){
    <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="loadingMore()" (click)="more()">
      @if(loadingMore()){<app-infinity-loader [size]="28" aria-hidden="true" />}Más notificaciones
    </button>
    } } @if(selecting()){
    <div class="select-bar">
      <p role="status">
        {{
          selection().size === 0
            ? 'Toca las notificaciones que quieras elegir'
            : selection().size + (selection().size === 1 ? ' seleccionada' : ' seleccionadas')
        }}
      </p>
      <div class="v2-btn-row">
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" [disabled]="!selectedUnread() || busy()" (click)="bulkRead(true)">
          Leídas
        </button>
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" [disabled]="!selectedRead() || busy()" (click)="bulkRead(false)">
          No leídas
        </button>
        <button
          type="button"
          class="v2-btn v2-btn--soft v2-btn--sm danger-text"
          [disabled]="selection().size === 0 || busy()"
          (click)="askDelete(selectedIds())"
        >
          Eliminar
        </button>
      </div>
    </div>
    } } @if(confirmDelete(); as ids){
    <div class="backdrop center" (click)="confirmDelete.set(null)">
      <div class="dialog" role="alertdialog" aria-modal="true" aria-labelledby="notice-delete-title" (click)="$event.stopPropagation()">
        <h2 id="notice-delete-title">
          {{ ids.length === 1 ? '¿Eliminar esta notificación?' : '¿Eliminar ' + ids.length + ' notificaciones?' }}
        </h2>
        <div class="v2-btn-row">
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="confirmDelete.set(null)">Cancelar</button>
          <button type="button" class="v2-btn v2-btn--soft v2-btn--sm danger-text" (click)="confirmDelete.set(null); remove(ids, true)">
            Eliminar
          </button>
        </div>
      </div>
    </div>
    }
  `,
  styles: [
    COMM_HOST,
    COMM_STYLES,
    `
      .tools {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
      }
      .tools .v2-chips {
        flex: 1 1 auto;
        min-width: 0;
      }
      .v2-glass-btn.danger,
      .danger-text {
        color: var(--v2-red);
      }
      .notice-card {
        padding: 6px 0;
        overflow: hidden;
      }
      ion-item.notice {
        --background: transparent;
        --background-hover: transparent;
        --padding-start: 16px;
        --inner-padding-end: 16px;
        --min-height: 68px;
        --color: var(--v2-ink);
        font-family: inherit;
      }
      ion-item-sliding + ion-item-sliding {
        border-top: 1px solid var(--v2-line);
      }
      .notice__row {
        display: flex;
        align-items: center;
        gap: 12px;
        width: 100%;
        padding: 12px 0;
      }
      .notice .v2-row__title {
        font-weight: 500;
      }
      .notice.unread .v2-row__title {
        font-weight: 700;
      }
      .notice__check {
        flex: 0 0 auto;
        font-size: 24px;
        color: #c9cdd6;
      }
      .notice__check.on {
        color: var(--v2-primary);
      }
      .clamp {
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .dot {
        width: 9px;
        height: 9px;
        border-radius: 50%;
        background: var(--v2-primary);
      }
      ion-item-option {
        font-size: 12px;
        font-weight: 600;
        text-transform: none;
        letter-spacing: 0;
      }
      .select-bar {
        position: sticky;
        bottom: 0;
        z-index: 3;
        display: flex;
        flex-direction: column;
        gap: 10px;
        margin: auto calc(-1 * var(--v2-gutter)) -28px;
        padding: 14px 16px max(14px, var(--ion-safe-area-bottom, env(safe-area-inset-bottom, 0px)));
        border-radius: 28px 28px 0 0;
        background: var(--v2-card);
        box-shadow: 0 -8px 24px rgba(30, 58, 95, 0.08);
      }
      .select-bar p {
        font-size: 13px;
        text-align: center;
        color: var(--v2-sub);
      }
      .detail {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 12px;
        padding: 0 4px;
      }
      .v2-tile.big {
        width: 56px;
        height: 56px;
        border-radius: 18px;
      }
      .v2-tile.big ion-icon {
        font-size: 26px;
      }
      .v2-tile.small {
        width: 36px;
        height: 36px;
        border-radius: 12px;
      }
      .detail__title {
        font-size: 24px;
        line-height: 1.2;
        font-weight: 600;
        letter-spacing: -0.5px;
        overflow-wrap: anywhere;
      }
      .detail__body {
        font-size: 16px;
        line-height: 1.45;
        color: var(--v2-sub);
        white-space: pre-wrap;
        overflow-wrap: anywhere;
      }
      .v2-row__value {
        font-size: 14px;
        text-align: right;
      }
    `,
  ],
})
export class NotificationsSectionComponent implements OnInit, OnDestroy {
  private api = inject(CommunicationApiService);
  private realtime = inject(CommunicationRealtimeService);
  private router = inject(Router);
  /** Conversación, reunión o llamada a abrir: lo resuelve la página, que es quien cambia de sección. */
  readonly openTarget = output<NoticeTarget>();
  readonly pushed = output<boolean>();
  readonly unreadChange = output<number>();
  readonly notices = signal<AppNotice[]>([]);
  readonly unread = signal(0);
  readonly total = signal(0);
  readonly unreadOnly = signal(false);
  readonly loading = signal(false);
  readonly loadingMore = signal(false);
  readonly loaded = signal(false);
  readonly hasMore = signal(false);
  readonly error = signal<string | null>(null);
  readonly busy = signal(false);
  readonly selecting = signal(false);
  readonly selection = signal<Set<string>>(new Set());
  readonly detailId = signal<string | null>(null);
  private detailCopy: AppNotice | null = null;
  readonly confirmDelete = signal<string[] | null>(null);
  readonly now = signal(new Date());
  private page = 1;
  private lastCutoff = 0;
  private clock = setInterval(() => this.now.set(new Date()), 60000);
  readonly detail = computed(() => {
    const id = this.detailId();
    if (!id) return null;
    return this.notices().find((n) => n.id === id) ?? this.detailCopy;
  });
  readonly groups = computed(() => {
    const now = this.now();
    const groups: { title: string; items: AppNotice[] }[] = [];
    for (const notice of this.notices()) {
      const title = noticeGroup(notice.createdAtUtc, now);
      const group = groups.find((g) => g.title === title);
      if (group) group.items.push(notice);
      else groups.push({ title, items: [notice] });
    }
    return groups;
  });
  readonly allSelected = computed(() => this.notices().length > 0 && this.selection().size === this.notices().length);
  readonly selectedIds = computed(() => [...this.selection()].sort());
  readonly selectedUnread = computed(() => this.notices().some((n) => this.selection().has(n.id) && !n.readAtUtc));
  readonly selectedRead = computed(() => this.notices().some((n) => this.selection().has(n.id) && !!n.readAtUtc));
  private onVisible = () => {
    if (document.visibilityState === 'visible' && this.loaded()) void this.load(true);
  };
  private subscriptions = [
    this.realtime.on<AppNotice>('notification.received').subscribe((n) => this.receive(n, true)),
    this.realtime.on<AppNotice>('notification.updated').subscribe((n) => this.receive(n, false)),
    this.realtime
      .on<{ count: number; asOfUtc?: string }>('notification.unread_count.changed')
      .subscribe((e) => this.applyUnread(e.count, e.asOfUtc)),
    this.realtime
      .on<{ notificationId: string }>('notification.read.confirmed')
      .subscribe((e) => this.patch((n) => n.id === e.notificationId && !n.readAtUtc, new Date().toISOString())),
    this.realtime
      .on<{ cutoffUtc: string }>('notification.read_all.confirmed')
      .subscribe((e) => this.markReadUntil(timeOf(e.cutoffUtc))),
    this.realtime.reconnected$.subscribe(() => {
      void this.refreshUnread();
      if (this.loaded()) void this.load(true);
    }),
    this.realtime.accountChanged$.subscribe(() => {
      this.notices.set([]);
      this.unread.set(0);
      this.total.set(0);
      this.unreadOnly.set(false);
      this.hasMore.set(false);
      this.loaded.set(false);
      this.error.set(null);
      this.detailId.set(null);
      this.endSelection();
      this.page = 1;
      this.lastCutoff = 0;
    }),
  ];
  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      arrowForward,
      barChartOutline,
      calendarOutline,
      callOutline,
      cashOutline,
      chatbubbleOutline,
      checkmarkCircle,
      checkmarkCircleOutline,
      checkmarkDoneOutline,
      closeCircleOutline,
      createOutline,
      documentTextOutline,
      ellipseOutline,
      flagOutline,
      folderOutline,
      helpBuoyOutline,
      listOutline,
      mailOpenOutline,
      mailUnreadOutline,
      notificationsOutline,
      pricetagOutline,
      timeOutline,
      trashOutline,
      videocamOutline,
    });
    effect(() => this.pushed.emit(!!this.detailId()));
    effect(() => this.unreadChange.emit(this.unread()));
    document.addEventListener('visibilitychange', this.onVisible);
  }
  ngOnInit() {
    void this.load();
  }
  ngOnDestroy() {
    clearInterval(this.clock);
    document.removeEventListener('visibilitychange', this.onVisible);
    this.subscriptions.forEach((s) => s.unsubscribe());
  }
  back(): boolean {
    if (this.confirmDelete()) this.confirmDelete.set(null);
    else if (this.detailId()) this.closeDetail();
    else if (this.selecting()) this.endSelection();
    else return false;
    return true;
  }
  reload() {
    return this.load();
  }
  // ---------- Vista ----------
  textOf(n: AppNotice) {
    return noticeText(n);
  }
  lookOf(n: AppNotice) {
    return noticeLook(n);
  }
  categoryOf(n: AppNotice) {
    return noticeCategory(n);
  }
  priorityOf(n: AppNotice) {
    return noticePriority(n);
  }
  targetOf(n: AppNotice) {
    return noticeTarget(n);
  }
  hintOf(n: AppNotice) {
    return noticeHint(n);
  }
  relative(n: AppNotice) {
    return relativeLabel(n.occurredAtUtc ?? n.createdAtUtc, this.now());
  }
  absolute(n: AppNotice) {
    return absoluteLabel(n.occurredAtUtc ?? n.createdAtUtc);
  }
  // ---------- Carga ----------
  private applyUnread(value: number | undefined, asOfUtc?: string) {
    if (typeof value !== 'number') return;
    const cutoff = timeOf(asOfUtc);
    if (cutoff) {
      if (cutoff <= this.lastCutoff) return;
      this.lastCutoff = cutoff;
    }
    this.unread.set(Math.max(0, value));
  }
  private applyCount(result: NoticeCount | null | undefined) {
    this.applyUnread(result?.unreadCount ?? result?.count, result?.asOfUtc);
  }
  private async refreshUnread() {
    try {
      this.applyCount(await this.api.noticeUnreadCount());
    } catch {
      /* se conserva el último valor */
    }
  }
  async load(silent = false) {
    const filter = this.unreadOnly();
    if (!silent) this.loading.set(true);
    try {
      const result = await this.api.noticesPage(1, filter, PAGE_SIZE);
      if (this.unreadOnly() !== filter) return;
      const items = result.items ?? [];
      const total = result.total ?? result.totalCount ?? 0;
      this.notices.set(items);
      this.page = 1;
      this.loaded.set(true);
      this.total.set(total || items.length);
      this.hasMore.set(total > 0 ? items.length < total : items.length >= PAGE_SIZE);
      this.error.set(null);
      if (typeof result.unreadCount === 'number') this.applyUnread(result.unreadCount, result.asOfUtc);
      else void this.refreshUnread();
      this.trimSelection();
    } catch (e) {
      if (!silent) this.error.set(generalError(e, 'No se pudieron cargar tus notificaciones.'));
    } finally {
      this.loading.set(false);
    }
  }
  async more() {
    if (!this.hasMore() || this.loadingMore() || this.loading()) return;
    const filter = this.unreadOnly();
    this.loadingMore.set(true);
    try {
      const result = await this.api.noticesPage(this.page + 1, filter, PAGE_SIZE);
      if (this.unreadOnly() !== filter) return;
      this.page++;
      const items = result.items ?? [];
      const known = new Set(this.notices().map((n) => n.id));
      this.notices.update((rows) => [...rows, ...items.filter((n) => !known.has(n.id))]);
      const total = result.total ?? result.totalCount ?? 0;
      if (total) this.total.set(total);
      this.hasMore.set(items.length > 0 && (total > 0 ? this.page * PAGE_SIZE < total : items.length >= PAGE_SIZE));
      if (typeof result.unreadCount === 'number') this.applyUnread(result.unreadCount, result.asOfUtc);
    } catch (e) {
      this.error.set(generalError(e, 'No se pudieron cargar más notificaciones.'));
    } finally {
      this.loadingMore.set(false);
    }
  }
  setFilter(unreadOnly: boolean) {
    if (this.unreadOnly() === unreadOnly) return;
    this.unreadOnly.set(unreadOnly);
    this.selection.set(new Set());
    this.notices.set([]);
    this.hasMore.set(false);
    void this.load();
  }
  // ---------- Tiempo real ----------
  private receive(n: AppNotice, isNew: boolean) {
    if (!n?.id) return;
    const known = this.notices().some((x) => x.id === n.id);
    if (this.loaded() && (!this.unreadOnly() || !n.readAtUtc)) {
      this.notices.update((rows) => [n, ...rows.filter((x) => x.id !== n.id)]);
      if (!known) this.total.update((t) => t + 1);
    }
    if (isNew && !known && !n.readAtUtc) void this.refreshUnread();
  }
  private patch(match: (n: AppNotice) => boolean, readAtUtc: string | null) {
    this.notices.update((rows) => rows.map((n) => (match(n) ? { ...n, readAtUtc } : n)));
  }
  private markReadUntil(cutoff: number) {
    if (!cutoff) return;
    this.patch((n) => !n.readAtUtc && timeOf(n.createdAtUtc) <= cutoff, new Date().toISOString());
  }
  // ---------- Acciones ----------
  tap(n: AppNotice) {
    if (this.selecting()) {
      this.selection.update((set) => {
        const next = new Set(set);
        if (!next.delete(n.id)) next.add(n.id);
        return next;
      });
      return;
    }
    this.error.set(null);
    this.detailCopy = n;
    this.detailId.set(n.id);
    void this.markRead(n);
  }
  closeDetail() {
    this.detailId.set(null);
    this.detailCopy = null;
    this.error.set(null);
  }
  /** Abrir una notificación la marca como leída (sin avisar si falla: se reintenta al volver a abrirla). */
  private async markRead(n: AppNotice) {
    if (n.readAtUtc) return;
    try {
      const result = (await this.api.noticeRead(n.id)) as NoticeCount | null;
      const readAtUtc = new Date().toISOString();
      this.patch((x) => x.id === n.id && !x.readAtUtc, readAtUtc);
      if (this.detailCopy?.id === n.id) this.detailCopy = { ...this.detailCopy, readAtUtc };
      if (result && (typeof result.unreadCount === 'number' || typeof result.count === 'number')) this.applyCount(result);
      else void this.refreshUnread();
    } catch {
      /* queda sin leer */
    }
  }
  /** Cambio optimista con vuelta atrás si el servidor lo rechaza. */
  private async batch(
    change: (rows: AppNotice[]) => AppNotice[],
    request: () => Promise<NoticeCount>,
    done?: () => void
  ) {
    if (this.busy()) return;
    this.busy.set(true);
    const before = this.notices();
    const totalBefore = this.total();
    this.notices.set(change(before));
    try {
      this.applyCount(await request());
      this.error.set(null);
      done?.();
    } catch (e) {
      this.notices.set(before);
      this.total.set(totalBefore);
      void this.refreshUnread();
      this.error.set(generalError(e, ACTION_FAILED));
    } finally {
      this.busy.set(false);
    }
  }
  private setRead(ids: string[], read: boolean, done?: () => void) {
    if (!ids.length) return Promise.resolve();
    const chosen = new Set(ids);
    const stamp = new Date().toISOString();
    return this.batch(
      (rows) => {
        const next = rows.map((n) =>
          !chosen.has(n.id) ? n : read ? (n.readAtUtc ? n : { ...n, readAtUtc: stamp }) : { ...n, readAtUtc: null }
        );
        return read && this.unreadOnly() ? next.filter((n) => !chosen.has(n.id)) : next;
      },
      () => (read ? this.api.noticesMarkRead(ids) : this.api.noticesMarkUnread(ids)),
      done
    );
  }
  toggleRead(n: AppNotice) {
    void this.setRead([n.id], !n.readAtUtc);
  }
  detailUnread(n: AppNotice) {
    void this.setRead([n.id], false, () => this.closeDetail());
  }
  bulkRead(read: boolean) {
    void this.setRead(this.selectedIds(), read, () => this.endSelection());
  }
  askDelete(ids: string[]) {
    if (ids.length) this.confirmDelete.set(ids);
  }
  /** `finish`: viene del detalle o de la selección, que se cierran al terminar. */
  remove(ids: string[], finish = false) {
    if (!ids.length) return;
    const chosen = new Set(ids);
    this.total.update((t) => Math.max(0, t - this.notices().filter((n) => chosen.has(n.id)).length));
    void this.batch(
      (rows) => rows.filter((n) => !chosen.has(n.id)),
      () => this.api.noticesDelete([...ids].sort()),
      () => {
        if (!finish) return;
        if (this.detailId()) this.closeDetail();
        this.endSelection();
      }
    );
  }
  async markAllRead() {
    if (this.busy() || this.unread() === 0) return;
    this.busy.set(true);
    const before = this.notices();
    const cutoff = new Date();
    this.markReadUntil(cutoff.getTime());
    try {
      const result = await this.api.noticesReadAll(cutoff.toISOString());
      if (result?.cutoffUtc) this.markReadUntil(timeOf(result.cutoffUtc));
      this.applyCount(result);
      if (this.unreadOnly()) this.notices.update((rows) => rows.filter((n) => !n.readAtUtc));
      this.error.set(null);
    } catch (e) {
      this.notices.set(before);
      void this.refreshUnread();
      this.error.set(generalError(e, ACTION_FAILED));
    } finally {
      this.busy.set(false);
    }
  }
  // ---------- Selección ----------
  toggleAll() {
    this.selection.set(this.allSelected() ? new Set() : new Set(this.notices().map((n) => n.id)));
  }
  endSelection() {
    this.selecting.set(false);
    this.selection.set(new Set());
  }
  private trimSelection() {
    const ids = new Set(this.notices().map((n) => n.id));
    this.selection.update((set) => new Set([...set].filter((id) => ids.has(id))));
  }
  // ---------- Destino ----------
  open(target: NoticeTarget) {
    if (target.kind === 'route') {
      void this.router.navigate([target.path], target.query ? { queryParams: target.query } : undefined);
      return;
    }
    this.closeDetail();
    this.openTarget.emit(target);
  }
}
