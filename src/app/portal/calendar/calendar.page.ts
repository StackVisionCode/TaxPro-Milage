import { NgTemplateOutlet } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnDestroy, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { Browser } from '@capacitor/browser';
import { IonBackButton, IonContent, IonIcon, IonModal, IonRefresher, IonRefresherContent } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  addCircleOutline,
  alertCircleOutline,
  arrowBack,
  calendarOutline,
  chevronBackOutline,
  chevronForwardOutline,
  closeCircle,
  earthOutline,
  informationCircleOutline,
  openOutline,
  refreshOutline,
  searchOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { AppointmentChanged, AppointmentDetailComponent } from './appointment-detail.component';
import {
  civilKey,
  dayNumber,
  dayWithMonth,
  durationLabel,
  fullDay,
  monthAndYear,
  parseInstant,
  rangeLabel,
  weekdayAndNumber,
  weekdayShort,
} from './calendar-dates';
import {
  canSearch,
  entryAria,
  entryMinutes,
  entrySubtitle,
  errorMessage,
  groupByDay,
  isVideoCall,
  safeHex,
  searchErrorMessage,
  shiftAnchor,
  visibleDays,
} from './calendar.logic';
import {
  CALENDAR_VIEWS,
  CalendarEntry,
  CalendarView,
  FoundAppointment,
  LIMITS,
  PortalAppointment,
  SEARCH_STATUSES,
  SearchResult,
  SearchStatus,
  isCancelled,
  isPending,
  unavailableMessage,
} from './calendar.models';
import { CalendarService } from './calendar.service';
import { CALENDAR_SHARED_STYLES } from './calendar.styles';

/** Una entrada ya lista para pintar. */
interface EntryRow {
  entry: CalendarEntry;
  /** '' (cita, blanca) | 'lilac' (videollamada) | 'butter' (vencimiento). */
  tone: string;
  monthTone: string;
  timeMain: string;
  timeSuffix: string;
  timeNote: string;
  subtitle: string;
  aria: string;
  /** Reunión a la que se puede entrar ahora; null si no hay sala abierta. */
  joinId: string | null;
}

interface ResultRow {
  item: FoundAppointment;
  when: string;
  details: string;
  color: string;
  pending: boolean;
  cancelled: boolean;
}

/**
 * Calendario del portal: Semana (por defecto), Mes y Agenda en la zona de la oficina. Suma citas, reuniones y
 * vencimientos; desde aquí se abre el detalle de una cita y la reserva en línea.
 */
@Component({
  selector: 'app-portal-calendar',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [
    NgTemplateOutlet,
    IonContent,
    IonBackButton,
    IonIcon,
    IonModal,
    IonRefresher,
    IonRefresherContent,
    InfinityLoaderComponent,
    AppointmentDetailComponent,
  ],
  templateUrl: './calendar.page.html',
  styleUrls: ['./calendar.page.scss'],
  styles: [CALENDAR_SHARED_STYLES],
})
export class CalendarioPage implements OnDestroy {
  protected calendar = inject(CalendarService);
  private router = inject(Router);

  protected readonly views = CALENDAR_VIEWS;
  protected readonly statuses = SEARCH_STATUSES;
  protected readonly maxSearch = LIMITS.maxSearchLetters;
  protected readonly unavailableMessage = unavailableMessage;
  protected readonly weekdayShort = weekdayShort;
  protected readonly dayNumber = dayNumber;
  protected readonly weekdayAndNumber = weekdayAndNumber;
  protected readonly dayWithMonth = dayWithMonth;

  protected readonly view = signal<CalendarView>('week');
  /** Día ancla de la vista ("YYYY-MM-DD" de la oficina); vacío hasta conocer la zona. */
  protected readonly anchor = signal('');
  protected readonly selectedDay = signal<string | null>(null);
  protected readonly phase = signal<'loading' | 'ready' | 'error'>('loading');
  protected readonly loadError = signal('');
  protected readonly toast = signal<string | null>(null);

  protected readonly detail = signal<PortalAppointment | null>(null);
  protected readonly detailOpen = signal(false);
  protected readonly detailBusy = signal(false);
  /** Reunión a la que entrar en cuanto se cierre la hoja del detalle. */
  private pendingJoin: string | null = null;

  // Búsqueda (vista Agenda)
  protected readonly query = signal('');
  protected readonly status = signal<SearchStatus>('All');
  protected readonly results = signal<SearchResult | null>(null);
  protected readonly searchPhase = signal<'loading' | 'ready' | 'error'>('ready');
  protected readonly searchError = signal('');
  protected readonly openingResult = signal<string | null>(null);

  private loadTurn = 0;
  private searchTurn = 0;
  private searchTimer: ReturnType<typeof setTimeout> | null = null;
  private toastTimer: ReturnType<typeof setTimeout> | null = null;
  private openTimer: ReturnType<typeof setTimeout> | null = null;

  protected readonly format = computed(() => this.calendar.format());
  protected readonly today = computed(() => this.format().today());
  /** Solo se dice que no está disponible cuando ya se sabe (acceso cargado o 403 del backend). */
  protected readonly unavailable = computed(() => (this.calendar.accessReady() ? this.calendar.unavailable() : null));
  protected readonly days = computed(() => (this.anchor() ? visibleDays(this.view(), this.anchor()) : []));
  protected readonly searching = computed(() => this.view() === 'agenda' && canSearch(this.query(), this.status()));

  protected readonly subtitle = computed(() => {
    const reference = (this.view() === 'week' ? this.selectedDay() : null) ?? (this.anchor() || this.today());
    return `${monthAndYear(reference)} · citas, reuniones y vencimientos`;
  });

  protected readonly rangeText = computed(() => {
    const days = this.days();
    if (this.view() === 'month') return monthAndYear(this.anchor() || this.today());
    return days.length ? rangeLabel(days[0], days[days.length - 1]) : '';
  });

  protected readonly periodName = computed(() => (this.view() === 'week' ? 'Semana' : this.view() === 'month' ? 'Mes' : 'Período'));

  /** Semana siempre tiene un día elegido: el elegido si sigue a la vista, hoy, o el primero. */
  protected readonly weekDay = computed(() => {
    const days = this.days();
    const chosen = this.selectedDay();
    if (chosen && days.includes(chosen)) return chosen;
    return this.defaultDay(days);
  });

  protected readonly showToday = computed(
    () => !this.days().includes(this.today()) || (this.view() === 'week' && this.weekDay() !== this.today())
  );

  private readonly byDay = computed(() => {
    const format = this.format();
    const rows = new Map<string, EntryRow[]>();
    for (const [day, entries] of groupByDay(this.calendar.entries(), format.zone)) {
      rows.set(
        day,
        entries.map((entry) => this.toRow(entry))
      );
    }
    return rows;
  });

  protected readonly agendaDays = computed(() => this.days().filter((day) => this.countOn(day) > 0));

  protected readonly resultGroups = computed(() => {
    const items = this.results()?.items ?? [];
    // Próximas y pasadas, sin reordenar: el servidor ya las ordena.
    return [
      { title: 'Próximas', rows: items.filter((i) => i.isUpcoming).map((i) => this.toResultRow(i)) },
      { title: 'Pasadas', rows: items.filter((i) => !i.isUpcoming).map((i) => this.toResultRow(i)) },
    ].filter((group) => group.rows.length > 0);
  });

  protected readonly noResultsTitle = computed(() => {
    const text = this.query().trim();
    const title = SEARCH_STATUSES.find((s) => s.value === this.status())?.title ?? '';
    if (!text) return `No hay citas ${title.toLowerCase()}`;
    return `Ninguna cita coincide con “${text}”${this.status() === 'All' ? '' : ` en ${title}`}`;
  });

  constructor() {
    addIcons({
      addCircleOutline,
      alertCircleOutline,
      arrowBack,
      calendarOutline,
      chevronBackOutline,
      chevronForwardOutline,
      closeCircle,
      earthOutline,
      informationCircleOutline,
      openOutline,
      refreshOutline,
      searchOutline,
    });
  }

  /** Cada vez que la pantalla vuelve a verse (también al regresar de la reserva o de una reunión). */
  ionViewWillEnter() {
    const booked = this.calendar.takeBookedAppointment();
    if (booked) {
      this.openAfterBooking(booked);
      return;
    }
    void this.reload(this.phase() === 'ready');
  }

  ngOnDestroy() {
    for (const timer of [this.searchTimer, this.toastTimer, this.openTimer]) if (timer) clearTimeout(timer);
    this.loadTurn++;
    this.searchTurn++;
  }

  // ---- Lectura para la plantilla ----

  protected entriesOn(day: string): EntryRow[] {
    return this.byDay().get(day) ?? [];
  }

  protected countOn(day: string): number {
    return this.byDay().get(day)?.length ?? 0;
  }

  protected inMonth(day: string): boolean {
    return day.slice(0, 7) === this.anchor().slice(0, 7);
  }

  protected dayAria(day: string): string {
    const count = this.countOn(day);
    const things = count === 0 ? 'nada programado' : `${count} ${count === 1 ? 'evento' : 'eventos'}`;
    return `${fullDay(day)}${day === this.today() ? ', hoy' : ''}, ${things}`;
  }

  private defaultDay(days: string[]): string | null {
    return days.includes(this.today()) ? this.today() : days[0] ?? null;
  }

  private toRow(entry: CalendarEntry): EntryRow {
    const format = this.format();
    const start = parseInstant(entry.startUtc);
    const minutes = entryMinutes(entry);
    let timeMain: string;
    let timeSuffix = '';
    let timeNote = minutes !== null ? durationLabel(minutes) : '';
    if (entry.kind === 'deadline') {
      timeMain = 'Vence';
      timeNote = format.relativeDue(civilKey(entry.startUtc));
    } else if (entry.live) {
      timeMain = 'En vivo';
    } else {
      timeMain = format.shortTime(start);
      timeSuffix = format.timeSuffix(start);
    }
    const tone = entry.cancelled ? '' : entry.kind === 'deadline' ? 'butter' : isVideoCall(entry) ? 'lilac' : '';
    const monthTone = entry.cancelled
      ? 'neutral'
      : entry.kind === 'meeting'
      ? 'lilac'
      : entry.kind === 'deadline' || entry.pending
      ? 'butter'
      : 'sky';
    // "Unirse" solo cuando hay sala abierta: una reunión programada o en vivo, o una cita virtual confirmada.
    let joinId: string | null = null;
    if (entry.kind === 'meeting') joinId = entry.resourceId;
    else if (entry.appointment && this.calendar.canJoin(entry.appointment)) joinId = entry.appointment.meetingId;
    return { entry, tone, monthTone, timeMain, timeSuffix, timeNote, subtitle: entrySubtitle(entry), aria: entryAria(entry, format), joinId };
  }

  private toResultRow(item: FoundAppointment): ResultRow {
    const format = this.format();
    const start = parseInstant(item.startUtc);
    const pending = isPending(item);
    const cancelled = isCancelled(item);
    const details: string[] = [];
    if (item.typeName) details.push(item.typeName);
    if (item.isVirtual) details.push('Videollamada');
    else if (item.location) details.push(item.location);
    if (item.isRecurring) details.push('Se repite');
    return {
      item,
      when: `${item.isRecurring && item.isUpcoming ? 'Próxima: ' : ''}${format.shortDay(start)} · ${format.time(start)}`,
      details: details.join(' · '),
      color: pending ? 'var(--v2-butter-ink)' : cancelled ? '#c9cdd6' : safeHex(item.colorHex) ?? 'var(--v2-primary)',
      pending,
      cancelled,
    };
  }

  // ---- Carga ----

  private async reload(silent: boolean) {
    const turn = ++this.loadTurn;
    await this.calendar.prepare();
    if (turn !== this.loadTurn) return;
    if (this.calendar.unavailable()) {
      this.phase.set('ready');
      return;
    }
    if (!this.anchor()) {
      // Primer paso: ya se conoce la zona de la oficina.
      this.anchor.set(this.today());
      this.selectedDay.set(this.today());
    }
    const days = this.days();
    if (days.length === 0) return;
    // Sin parpadeo cuando ya hay algo a la vista y solo se refresca.
    if (!silent || this.phase() !== 'ready') this.phase.set('loading');
    try {
      await this.calendar.load(days[0], days[days.length - 1]);
      if (turn !== this.loadTurn) return;
      this.phase.set('ready');
    } catch (err) {
      if (turn !== this.loadTurn) return;
      this.loadError.set(errorMessage(err, 'No pudimos cargar tu calendario.'));
      this.phase.set('error');
    }
  }

  protected retry() {
    void this.reload(false);
  }

  protected async refresh(event: Event) {
    try {
      if (this.searching()) await this.runSearch();
      else await this.reload(true);
    } finally {
      void (event.target as HTMLIonRefresherElement | null)?.complete();
    }
  }

  // ---- Navegación entre días ----

  protected setView(view: CalendarView) {
    if (view === this.view()) return;
    this.view.set(view);
    // Semana siempre tiene un día elegido; Mes y Agenda empiezan sin ninguno.
    this.selectedDay.set(view === 'week' && this.anchor() ? this.defaultDay(visibleDays('week', this.anchor())) : null);
    if (view !== 'agenda') this.cancelSearch();
    else this.scheduleSearch();
    void this.reload(false);
  }

  protected move(direction: number) {
    if (!this.anchor()) return;
    this.anchor.set(shiftAnchor(this.view(), this.anchor(), direction));
    this.selectedDay.set(this.view() === 'week' ? this.defaultDay(this.days()) : null);
    void this.reload(false);
  }

  protected goToday() {
    const today = this.today();
    const visible = this.days().includes(today);
    this.anchor.set(today);
    this.selectedDay.set(this.view() === 'agenda' ? null : today);
    if (!visible) void this.reload(false);
  }

  protected toggleDay(day: string) {
    this.selectedDay.set(this.selectedDay() === day ? null : day);
  }

  /** Salta al día de una cita (después de reservar, mover o elegir un resultado de la búsqueda). */
  private jumpTo(appointment: PortalAppointment) {
    const start = parseInstant(appointment.startUtc);
    if (!start) return;
    const day = this.format().dayKey(start);
    if (!this.days().includes(day)) this.anchor.set(day);
    if (this.view() !== 'agenda') this.selectedDay.set(day);
  }

  // ---- Entradas ----

  protected tap(entry: CalendarEntry) {
    if (entry.kind === 'appointment') {
      if (entry.appointment) this.showDetail(entry.appointment);
    } else if (entry.kind === 'meeting') {
      this.joinMeeting(entry.resourceId);
    } else {
      // Pedidos de documentos y formularios viven en Solicitudes.
      void this.router.navigate(['/portal/requests']);
    }
  }

  protected joinMeeting(meetingId: string) {
    void this.router.navigate(['/communication'], { queryParams: { section: 'meetings', meetingId } });
  }

  protected writeToOffice() {
    void this.router.navigate(['/communication'], { queryParams: { section: 'chat' } });
  }

  protected book() {
    void this.router.navigate(['/portal/calendar/book']);
  }

  protected async openExternal(url: string) {
    try {
      await Browser.open({ url });
    } catch {
      window.open(url, '_blank', 'noopener');
    }
  }

  // ---- Detalle ----

  private showDetail(appointment: PortalAppointment) {
    this.detail.set(appointment);
    this.detailOpen.set(true);
  }

  protected onDetailDismissed() {
    this.detailOpen.set(false);
    this.detailBusy.set(false);
    this.detail.set(null);
    const meetingId = this.pendingJoin;
    this.pendingJoin = null;
    if (meetingId) this.joinMeeting(meetingId);
  }

  protected joinFromDetail(meetingId: string) {
    this.pendingJoin = meetingId;
    this.detailOpen.set(false);
  }

  protected onChanged(event: AppointmentChanged) {
    const { appointment, change } = event;
    if (change.kind === 'responded') return;
    if (change.kind === 'cancelled') {
      this.showToast(change.wasRequest ? 'Tu solicitud fue retirada.' : 'Tu cita fue cancelada.');
    } else {
      const when = this.format().when(parseInstant(appointment.startUtc), parseInstant(appointment.endUtc));
      this.showToast(`Movida al ${when.toLowerCase()}.`);
      this.jumpTo(appointment);
    }
    void this.reload(true);
  }

  /** "Ver en calendario" de la reserva: salta al día de la cita y abre su detalle. */
  private openAfterBooking(appointment: PortalAppointment) {
    this.clearSearch();
    void (async () => {
      await this.calendar.prepare();
      if (!this.anchor()) this.anchor.set(this.today());
      this.jumpTo(appointment);
      await this.reload(this.phase() === 'ready');
    })();
    // Deja terminar la animación de vuelta antes de presentar la hoja.
    this.openTimer = setTimeout(() => this.showDetail(appointment), 450);
  }

  private showToast(message: string) {
    if (this.toastTimer) clearTimeout(this.toastTimer);
    this.toast.set(message);
    this.toastTimer = setTimeout(() => this.toast.set(null), 3200);
  }

  // ---- Búsqueda ----

  protected onQuery(text: string) {
    this.query.set(text.slice(0, LIMITS.maxSearchLetters));
    this.scheduleSearch();
  }

  /** Tocar el chip activo vuelve a "Todas". */
  protected toggleStatus(status: SearchStatus) {
    this.status.set(this.status() === status ? 'All' : status);
    this.scheduleSearch();
  }

  protected clearSearch() {
    this.query.set('');
    this.status.set('All');
    this.cancelSearch();
  }

  private cancelSearch() {
    if (this.searchTimer) clearTimeout(this.searchTimer);
    this.searchTimer = null;
    this.searchTurn++;
    this.results.set(null);
    this.searchPhase.set('ready');
  }

  /** Espera mientras la persona escribe; los chips llegan aquí igual, con la misma pausa corta. */
  private scheduleSearch() {
    if (!this.searching()) {
      this.cancelSearch();
      return;
    }
    if (this.searchTimer) clearTimeout(this.searchTimer);
    this.searchTurn++;
    this.searchTimer = setTimeout(() => void this.runSearch(), 300);
  }

  protected async runSearch() {
    if (!this.searching()) return;
    const turn = ++this.searchTurn;
    this.searchPhase.set('loading');
    try {
      const found = await this.calendar.search(this.query(), this.status());
      if (turn !== this.searchTurn) return;
      this.results.set(found);
      this.searchPhase.set('ready');
    } catch (err) {
      if (turn !== this.searchTurn) return;
      this.searchError.set(searchErrorMessage(err));
      this.searchPhase.set('error');
    }
  }

  /** Abre una cita por id: si está en lo visible se usa esa; si no, se pide y se salta a su fecha. */
  protected async openById(id: string) {
    const visible = this.calendar.appointments().find((a) => a.id === id);
    if (visible) {
      this.showDetail(visible);
      return;
    }
    this.openingResult.set(id);
    try {
      const appointment = await this.calendar.appointment(id);
      this.jumpTo(appointment);
      void this.reload(true);
      this.showDetail(appointment);
    } catch {
      this.showToast('No encontramos esa cita. Puede que la hayan eliminado.');
    } finally {
      this.openingResult.set(null);
    }
  }
}
