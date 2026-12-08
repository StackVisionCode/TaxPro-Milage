import { ChangeDetectionStrategy, Component, computed, effect, inject, input, model, signal, untracked } from '@angular/core';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import { alertCircleOutline, calendarOutline, chevronBackOutline, chevronForwardOutline, earthOutline, refreshOutline } from 'ionicons/icons';

import { addDays, dayAndMonth, dayNumber, daysFrom, fullDay, parseInstant, weekdayShort } from './calendar-dates';
import { DaySlots, errorMessage, slotBands, slotsByDay } from './calendar.logic';
import { BookingSlot, LIMITS } from './calendar.models';
import { CalendarService } from './calendar.service';
import { CALENDAR_SHARED_STYLES } from './calendar.styles';

/**
 * Selector de día y hora: ventana de 7 días con anterior/siguiente, tira de días con "N horarios" y las horas
 * del día elegido agrupadas en Mañana / Tarde / Noche. Lo usan la reserva y "Reprogramar" del detalle.
 */
@Component({
  selector: 'app-slot-picker',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [IonIcon],
  template: `
    <div class="cal-nav">
      <button
        type="button"
        class="v2-glass-btn"
        aria-label="Semana anterior"
        [disabled]="start() <= today() || phase() === 'loading'"
        (click)="move(-1)"
      >
        <ion-icon name="chevron-back-outline" aria-hidden="true" />
      </button>
      <span class="cal-nav__label center">{{ windowLabel() }}</span>
      <button type="button" class="v2-glass-btn" aria-label="Semana siguiente" [disabled]="phase() === 'loading'" (click)="move(1)">
        <ion-icon name="chevron-forward-outline" aria-hidden="true" />
      </button>
    </div>

    @switch (phase()) { @case ('loading') {
    <div class="cal-stack" role="status" aria-label="Cargando horarios disponibles">
      <div class="cal-skeleton-row">
        @for (i of [0, 1, 2, 3, 4]; track i) {
        <div class="v2-skeleton" style="min-height: 82px"></div>
        }
      </div>
      <div class="sp-grid">
        @for (i of [0, 1, 2, 3, 4, 5]; track i) {
        <div class="v2-skeleton" style="min-height: 44px; border-radius: 22px"></div>
        }
      </div>
    </div>
    } @case ('error') {
    <div class="cal-stack">
      <div class="v2-banner" role="alert">
        <ion-icon name="alert-circle-outline" aria-hidden="true" />
        <span>No pudimos cargar los horarios disponibles. {{ error() }}</span>
      </div>
      <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm cal-retry" (click)="retry()">
        <ion-icon name="refresh-outline" aria-hidden="true" />Reintentar
      </button>
    </div>
    } @default { @if (activeDay(); as active) {
    <div class="sp-days">
      @for (day of days(); track day.key) {
      <button
        type="button"
        class="sp-day"
        [class.is-active]="day.key === active.key"
        [disabled]="day.slots.length === 0"
        [attr.aria-pressed]="day.key === active.key"
        [attr.aria-label]="dayAria(day)"
        (click)="pickedDay.set(day.key)"
      >
        <span class="sp-day__dow">{{ weekdayShort(day.key) }}</span>
        <span class="sp-day__num">{{ dayNumber(day.key) }}</span>
        <span class="sp-day__count">{{ countLabel(day.slots.length) }}</span>
      </button>
      }
    </div>
    @for (band of bands(); track band.title) {
    <section class="cal-stack">
      <h3 class="sp-band">{{ band.title }}</h3>
      <div class="sp-grid">
        @for (slot of band.slots; track slot.startUtc) {
        <button
          type="button"
          class="sp-slot"
          [class.is-active]="selected()?.startUtc === slot.startUtc"
          [attr.aria-pressed]="selected()?.startUtc === slot.startUtc"
          [attr.aria-label]="slotAria(slot)"
          (click)="selected.set(slot)"
        >
          {{ slotTime(slot) }}
        </button>
        }
      </div>
    </section>
    } } @else {
    <div class="v2-empty">
      <ion-icon name="calendar-outline" aria-hidden="true" />
      <h3>No hay horarios en este rango</h3>
      <p>Prueba la semana siguiente o contacta a tu oficina si necesitas una hora concreta.</p>
      <button type="button" class="v2-btn v2-btn--sm cal-empty-action" (click)="move(1)">Semana siguiente</button>
    </div>
    } } }

    <p class="cal-zone"><ion-icon name="earth-outline" aria-hidden="true" />{{ calendar.format().zoneLegend }}</p>
  `,
  styles: [
    CALENDAR_SHARED_STYLES,
    `
      :host {
        display: flex;
        flex-direction: column;
        gap: 16px;
      }
      .sp-days {
        display: flex;
        gap: 8px;
        margin: 0 calc(var(--v2-gutter) * -1);
        padding: 0 var(--v2-gutter);
        overflow-x: auto;
        scrollbar-width: none;
      }
      .sp-days::-webkit-scrollbar {
        display: none;
      }
      .sp-day {
        flex: 0 0 auto;
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 4px;
        min-width: 68px;
        padding: 10px 8px;
        border: 0;
        border-radius: 16px;
        background: var(--v2-card);
        color: var(--v2-ink);
      }
      .sp-day:disabled {
        opacity: 0.5;
      }
      .sp-day__dow,
      .sp-day__count {
        font-size: 11px;
        font-weight: 500;
        color: var(--v2-muted);
        white-space: nowrap;
      }
      .sp-day__num {
        font-size: 20px;
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .sp-day.is-active {
        background: var(--v2-primary);
        color: #fff;
      }
      .sp-day.is-active .sp-day__dow,
      .sp-day.is-active .sp-day__count {
        color: rgba(255, 255, 255, 0.85);
      }
      .sp-band {
        margin: 0;
        padding: 0 4px;
        font-size: 17px;
        font-weight: 600;
        color: var(--v2-ink);
      }
      .sp-grid {
        display: grid;
        grid-template-columns: repeat(3, minmax(0, 1fr));
        gap: 10px;
      }
      .sp-slot {
        min-height: 44px;
        border: 0;
        border-radius: 22px;
        background: var(--v2-card);
        color: var(--v2-ink);
        font-size: 14px;
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .sp-slot.is-active {
        background: var(--v2-primary);
        color: #fff;
      }
    `,
  ],
})
export class SlotPickerComponent {
  protected calendar = inject(CalendarService);

  readonly typeId = input.required<string>();
  /** null = "Cualquiera disponible" (solo con aprobación de la oficina). */
  readonly preparerUserId = input<string | null>(null);
  /** Al mover una cita, su propio hueco no cuenta como ocupado. */
  readonly rescheduleId = input<string | null>(null);
  /** Cambiarlo recarga los huecos (por ejemplo, cuando la hora elegida se acaba de ocupar). */
  readonly reloadKey = input(0);
  readonly selected = model<BookingSlot | null>(null);

  protected readonly phase = signal<'loading' | 'ready' | 'error'>('loading');
  protected readonly error = signal('');
  protected readonly pickedDay = signal<string | null>(null);
  private readonly windowStart = signal('');
  private readonly slots = signal<BookingSlot[]>([]);
  private readonly attempt = signal(0);
  private turn = 0;

  protected readonly today = computed(() => this.calendar.format().today());
  protected readonly start = computed(() => this.windowStart() || this.today());
  protected readonly windowLabel = computed(
    () => `${dayAndMonth(this.start())} – ${dayAndMonth(addDays(this.start(), LIMITS.slotDays - 1))}`
  );
  protected readonly days = computed(() =>
    slotsByDay(this.slots(), daysFrom(this.start(), LIMITS.slotDays), this.calendar.timeZone())
  );
  /** El día elegido o, si no hay, el primero con huecos. */
  protected readonly activeDay = computed<DaySlots | null>(() => {
    const days = this.days();
    return days.find((d) => d.key === this.pickedDay() && d.slots.length > 0) ?? days.find((d) => d.slots.length > 0) ?? null;
  });
  protected readonly bands = computed(() => slotBands(this.activeDay()?.slots ?? [], this.calendar.timeZone()));

  protected readonly weekdayShort = weekdayShort;
  protected readonly dayNumber = dayNumber;

  constructor() {
    addIcons({ alertCircleOutline, calendarOutline, chevronBackOutline, chevronForwardOutline, earthOutline, refreshOutline });
    effect(() => {
      const query = {
        typeId: this.typeId(),
        preparerUserId: this.preparerUserId(),
        rescheduleId: this.rescheduleId(),
        windowStart: this.windowStart(),
      };
      this.reloadKey();
      this.attempt();
      untracked(() => void this.load(query));
    });
  }

  protected countLabel(count: number): string {
    return count === 0 ? '—' : `${count} ${count === 1 ? 'horario' : 'horarios'}`;
  }

  protected dayAria(day: DaySlots): string {
    const count = day.slots.length;
    if (count === 0) return `${fullDay(day.key)}, sin horarios`;
    return `${fullDay(day.key)}, ${count} ${count === 1 ? 'horario disponible' : 'horarios disponibles'}`;
  }

  protected slotTime(slot: BookingSlot): string {
    return this.calendar.format().shortTime(parseInstant(slot.startUtc));
  }

  protected slotAria(slot: BookingSlot): string {
    const start = parseInstant(slot.startUtc);
    const format = this.calendar.format();
    return `${format.longDay(start)} a las ${format.time(start)}`;
  }

  protected move(direction: number) {
    const next = addDays(this.start(), LIMITS.slotDays * direction);
    this.windowStart.set(next < this.today() ? this.today() : next);
    this.pickedDay.set(null);
  }

  protected retry() {
    this.attempt.update((n) => n + 1);
  }

  private async load(query: { typeId: string; preparerUserId: string | null; rescheduleId: string | null; windowStart: string }) {
    const turn = ++this.turn;
    this.phase.set('loading');
    await this.calendar.prepare();
    if (turn !== this.turn) return;
    if (!query.windowStart) {
      // La primera ventana empieza hoy, ya con la zona de la oficina conocida (al fijarla se vuelve a cargar).
      this.windowStart.set(this.today());
      return;
    }
    try {
      const slots = await this.calendar.slots(query.typeId, query.preparerUserId, query.windowStart, query.rescheduleId);
      if (turn !== this.turn) return;
      this.slots.set(slots);
      this.phase.set('ready');
      // Un hueco elegido que ya no está deja de estar elegido.
      const chosen = this.selected();
      if (chosen && !slots.some((s) => s.startUtc === chosen.startUtc)) this.selected.set(null);
    } catch (err) {
      if (turn !== this.turn) return;
      this.error.set(errorMessage(err, ''));
      this.phase.set('error');
    }
  }
}
