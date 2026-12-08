import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { IonContent, IonIcon, NavController } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  arrowBack,
  businessOutline,
  calendarOutline,
  chatbubbleOutline,
  checkmark,
  checkmarkCircle,
  chevronForwardOutline,
  hourglassOutline,
  informationCircleOutline,
  locationOutline,
  paperPlaneOutline,
  peopleOutline,
  personOutline,
  pricetagOutline,
  refreshOutline,
  sparkles,
  videocamOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { durationLabel, parseInstant } from './calendar-dates';
import { SLOT_TAKEN, errorCode, errorMessage, modalityLabel, newIdempotencyKey, safeHex } from './calendar.logic';
import {
  BookablePreparer,
  BookableType,
  BookingOptions,
  BookingSlot,
  PortalAppointment,
  REASON_NO_PREPARER,
  canStartBooking,
  isPending,
} from './calendar.models';
import { CalendarService } from './calendar.service';
import { CALENDAR_SHARED_STYLES } from './calendar.styles';
import { SlotPickerComponent } from './slot-picker.component';

type Step = 'type' | 'preparer' | 'time' | 'confirm' | 'done';
/** A quién se eligió: una persona o "Cualquiera disponible" (el servidor asigna a quien esté libre). */
type Choice = 'any' | BookablePreparer;

const STEP_TITLES: Record<Step, string> = {
  type: '¿Qué necesitas?',
  preparer: '¿Con quién quieres reunirte?',
  time: 'Elige día y hora',
  confirm: 'Confirma tu cita',
  done: '',
};

/**
 * Reserva desde el portal: tipo → preparador (se omite si hay uno) → día y hora → confirmar. Con aprobación de
 * la oficina la reserva es una solicitud ("Solicitud enviada · Pendiente de confirmar"); sin ella queda
 * reservada al momento.
 */
@Component({
  selector: 'app-portal-calendar-booking',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [IonContent, IonIcon, InfinityLoaderComponent, SlotPickerComponent],
  template: `<ion-content class="v2-content" [fullscreen]="true">
    <main class="v2-page bk-page">
      <div class="portal-top bk-top">
        <button
          type="button"
          class="v2-glass-btn"
          [attr.aria-label]="inWizard() && index() > 0 ? 'Paso anterior' : 'Volver'"
          [disabled]="sending()"
          (click)="back()"
        >
          <ion-icon name="arrow-back" aria-hidden="true" />
        </button>
        @if (inWizard()) {
        <div class="bk-steps" aria-hidden="true">
          @for (s of steps(); track s; let i = $index) {
          <span class="bk-steps__bar" [class.is-done]="i < index()" [class.is-current]="i === index()"></span>
          }
        </div>
        <span class="bk-steps__count" [attr.aria-label]="'Paso ' + (index() + 1) + ' de ' + steps().length"
          >{{ index() + 1 }} de {{ steps().length }}</span
        >
        }
      </div>

      @switch (state()) { @case ('loading') {
      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">Reservar una cita</h1>
          <p class="v2-subtitle">Elige lo que necesitas y una hora que te venga bien</p>
        </div>
      </header>
      <div class="cal-stack" role="status" aria-label="Cargando opciones de reserva">
        @for (i of [0, 1, 2]; track i) {
        <div class="v2-skeleton" style="min-height: 76px"></div>
        }
      </div>
      } @case ('error') {
      <header class="v2-header">
        <div class="v2-header__text"><h1 class="v2-title">Reservar una cita</h1></div>
      </header>
      <div class="v2-banner" role="alert">
        <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>No pudimos cargar las opciones de reserva.</span>
      </div>
      <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm cal-retry" (click)="loadOptions()">
        <ion-icon name="refresh-outline" aria-hidden="true" />Reintentar
      </button>
      } @case ('unavailable') {
      <div class="v2-empty">
        <ion-icon name="calendar-outline" aria-hidden="true" />
        <h3>La reserva no está disponible</h3>
        <p>{{ unavailableText() }}</p>
      </div>
      <div class="cal-stack">
        @if (noPreparer() || !calendar.canBook()) {
        <button type="button" class="v2-btn" (click)="writeToOffice()">
          <ion-icon name="chatbubble-outline" aria-hidden="true" />Escribe a tu oficina
        </button>
        }
        <button type="button" class="v2-btn v2-btn--ghost" (click)="leave()">Volver al calendario</button>
      </div>
      } @default { @if (step() === 'done' && booked(); as appointment) {
      <!-- Final -->
      <div class="bk-done">
        <span class="bk-done__icon" [class.is-request]="bookedIsRequest()">
          <ion-icon [name]="bookedIsRequest() ? 'hourglass-outline' : 'checkmark-circle'" aria-hidden="true" />
        </span>
        <h1 class="v2-title">{{ bookedIsRequest() ? 'Solicitud enviada' : '¡Tu cita está reservada!' }}</h1>
        @if (bookedIsRequest()) {
        <span class="v2-badge butter">Pendiente de confirmar</span>
        }
        <p>
          {{
            bookedIsRequest()
              ? 'Estamos apartando esta hora para ti. Tu oficina la confirmará y te avisaremos por correo.'
              : 'Enviamos los detalles a tu oficina. También la verás en tu calendario.'
          }}
        </p>
      </div>
      <div class="v2-card cal-facts">
        <div class="cal-fact">
          <ion-icon name="pricetag-outline" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Qué</span>
            <span class="cal-fact__value">{{ appointment.typeName || appointment.title }}</span>
          </div>
        </div>
        <div class="cal-fact">
          <ion-icon name="person-outline" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Con</span>
            <span class="cal-fact__value">{{ appointment.preparerDisplayName || 'Tu oficina' }}</span>
          </div>
        </div>
        <div class="cal-fact">
          <ion-icon name="calendar-outline" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Cuándo</span>
            <span class="cal-fact__value">{{ whenOf(appointment) }}</span>
            <span class="cal-fact__note">{{ calendar.format().zoneLegend }}</span>
          </div>
        </div>
        <div class="cal-fact">
          <ion-icon [name]="appointment.isVirtual ? 'videocam-outline' : 'location-outline'" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Dónde</span>
            <span class="cal-fact__value">{{ placeOf(appointment) }}</span>
          </div>
        </div>
      </div>
      } @else {
      <header class="v2-header">
        <div class="v2-header__text">
          <h1 class="v2-title">{{ title() }}</h1>
          <p class="v2-subtitle">Reservar una cita · paso {{ index() + 1 }} de {{ steps().length }}</p>
        </div>
      </header>

      @switch (step()) { @case ('type') {
      <!-- Paso 1: tipo -->
      <div class="cal-stack">
        @for (option of options()?.types ?? []; track option.id) {
        <button
          type="button"
          class="bk-option"
          [class.is-active]="type()?.id === option.id"
          [attr.aria-pressed]="type()?.id === option.id"
          (click)="chooseType(option)"
        >
          <span class="v2-tile" [style.color]="colorOf(option)" [style.background]="tintOf(option)" aria-hidden="true">
            <ion-icon [name]="option.isVirtual ? 'videocam-outline' : 'business-outline'" />
          </span>
          <span class="v2-row__body">
            <strong class="v2-row__title">{{ option.name }}</strong>
            <span class="v2-row__meta">{{ typeMeta(option) }}</span>
          </span>
          <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
        </button>
        }
      </div>
      } @case ('preparer') {
      <!-- Paso 2: preparador -->
      <div class="cal-stack">
        @if (options()?.preparerSource === 'Office') {
        <div class="v2-banner info">
          <ion-icon name="information-circle-outline" aria-hidden="true" />
          <span>Todavía no tienes un preparador asignado, así que te reunirás con alguien de tu oficina.</span>
        </div>
        } @if (needsApproval()) {
        <button
          type="button"
          class="bk-option"
          [class.is-active]="choice() === 'any'"
          [attr.aria-pressed]="choice() === 'any'"
          (click)="choosePreparer('any')"
        >
          <span class="v2-tile round" aria-hidden="true"><ion-icon name="people-outline" /></span>
          <span class="v2-row__body">
            <span class="bk-option__head">
              <strong class="v2-row__title">Cualquiera disponible</strong>
              <span class="v2-badge"><ion-icon name="sparkles" aria-hidden="true" />Recomendado</span>
            </span>
            <span class="v2-row__meta">Verás más horarios. Tu oficina asigna a quien esté libre.</span>
          </span>
          <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
        </button>
        } @for (person of options()?.preparers ?? []; track person.userId) {
        <button
          type="button"
          class="bk-option"
          [class.is-active]="isChosen(person)"
          [attr.aria-pressed]="isChosen(person)"
          (click)="choosePreparer(person)"
        >
          <span class="v2-tile round lilac" aria-hidden="true">{{ initials(person.displayName) }}</span>
          <span class="v2-row__body">
            <strong class="v2-row__title">{{ person.displayName }}</strong>
          </span>
          <ion-icon class="v2-row__chevron" name="chevron-forward-outline" aria-hidden="true" />
        </button>
        }
      </div>
      } @case ('time') {
      <!-- Paso 3: día y hora -->
      @if (type(); as chosen) {
      <div class="v2-card bk-summary">
        <span class="v2-tile lilac" aria-hidden="true">
          <ion-icon [name]="chosen.isVirtual ? 'videocam-outline' : 'business-outline'" />
        </span>
        <span class="v2-row__body">
          <strong class="v2-row__title">{{ chosen.name }} · {{ duration(chosen.durationMinutes) }}</strong>
          <span class="v2-row__meta">{{ modality(chosen.isVirtual) }} · con {{ preparerName() }}</span>
        </span>
      </div>
      @if (timeNotice(); as notice) {
      <div class="v2-banner" role="alert">
        <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ notice }}</span>
      </div>
      }
      <app-slot-picker [typeId]="chosen.id" [preparerUserId]="preparerId()" [reloadKey]="reloadKey()" [(selected)]="slot" />
      } } @case ('confirm') {
      <!-- Paso 4: confirmar -->
      @if (needsApproval()) {
      <div class="v2-banner info">
        <ion-icon name="hourglass-outline" aria-hidden="true" />
        <span>Tu oficina confirmará esta hora. Te avisaremos por correo.</span>
      </div>
      } @if (type(); as chosen) { @if (slot(); as time) {
      <div class="v2-card cal-facts">
        <div class="cal-fact">
          <ion-icon name="pricetag-outline" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Qué</span>
            <span class="cal-fact__value">{{ chosen.name }}</span>
            <span class="cal-fact__note">{{ typeMeta(chosen) }}</span>
          </div>
        </div>
        <div class="cal-fact">
          <ion-icon name="calendar-outline" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Cuándo</span>
            <span class="cal-fact__value">{{ whenOf(time) }}</span>
            <span class="cal-fact__note">{{ calendar.format().zoneLegend }}</span>
          </div>
        </div>
        <div class="cal-fact">
          <ion-icon [name]="choice() === 'any' ? 'people-outline' : 'person-outline'" aria-hidden="true" />
          <div class="cal-fact__body">
            <span class="cal-fact__label">Con</span>
            <span class="cal-fact__value">{{ choice() === 'any' ? 'Cualquier preparador disponible' : preparerName() }}</span>
          </div>
        </div>
      </div>
      } } @if (changeNote(); as note) {
      <p class="bk-note"><ion-icon name="information-circle-outline" aria-hidden="true" />{{ note }}</p>
      } @if (error(); as message) {
      <div class="v2-banner" role="alert">
        <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
      </div>
      } } } } } }

      <!-- Pie -->
      @if (state() === 'ready' && (step() === 'time' || step() === 'confirm' || step() === 'done')) {
      <div class="bk-foot">
        @switch (step()) { @case ('time') {
        <button type="button" class="v2-btn" [disabled]="!slot()" (click)="toConfirm()">{{ continueLabel() }}</button>
        } @case ('confirm') {
        <button type="button" class="v2-btn" [disabled]="sending()" (click)="submit()">
          @if (sending()) {
          <app-infinity-loader [size]="28" [light]="true" />
          } @else {
          <ion-icon [name]="needsApproval() ? 'paper-plane-outline' : 'checkmark'" aria-hidden="true" />
          {{ error() ? 'Reintentar' : needsApproval() ? 'Enviar solicitud' : 'Reservar cita' }}
          }
        </button>
        <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="sending()" (click)="back()">Cambiar hora</button>
        } @case ('done') {
        <button type="button" class="v2-btn" (click)="viewInCalendar()">
          <ion-icon name="calendar-outline" aria-hidden="true" />Ver en calendario
        </button>
        <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="restart()">Reservar otra</button>
        } }
      </div>
      }
    </main>
  </ion-content>`,
  styles: [
    CALENDAR_SHARED_STYLES,
    `
      .bk-page {
        padding-bottom: 0;
      }
      .bk-top {
        justify-content: flex-start;
        gap: 14px;
      }
      .bk-top button:disabled {
        opacity: 0.4;
      }
      .bk-steps {
        flex: 1 1 auto;
        display: flex;
        justify-content: center;
        gap: 6px;
      }
      .bk-steps__bar {
        flex: 1 1 0;
        max-width: 36px;
        height: 5px;
        border-radius: 3px;
        background: rgba(255, 255, 255, 0.7);
      }
      .bk-steps__bar.is-current {
        background: rgba(20, 102, 255, 0.45);
      }
      .bk-steps__bar.is-done {
        background: var(--v2-primary);
      }
      .bk-steps__count {
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-sub);
        font-variant-numeric: tabular-nums;
      }
      .bk-option {
        display: flex;
        align-items: center;
        gap: 12px;
        width: 100%;
        padding: 16px;
        border: 1.5px solid transparent;
        border-radius: var(--v2-radius-card);
        background: var(--v2-card);
        color: var(--v2-ink);
        text-align: left;
      }
      .bk-option.is-active {
        border-color: var(--v2-primary);
      }
      .bk-option__head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 4px 8px;
      }
      .bk-summary {
        display: flex;
        align-items: center;
        gap: 12px;
      }
      .bk-note {
        display: flex;
        align-items: flex-start;
        gap: 8px;
        margin: 0;
        padding: 0 4px;
        font-size: 14px;
        line-height: 1.4;
        color: var(--v2-sub);
      }
      .bk-note ion-icon {
        flex: 0 0 auto;
        margin-top: 2px;
        font-size: 16px;
      }
      .bk-done {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 12px;
        padding-top: 12px;
        text-align: center;
      }
      .bk-done p {
        margin: 0;
        font-size: 16px;
        line-height: 1.45;
        color: var(--v2-sub);
      }
      .bk-done__icon {
        display: flex;
        align-items: center;
        justify-content: center;
        width: 72px;
        height: 72px;
        border-radius: 36px;
        background: var(--v2-mint);
        color: var(--v2-green);
        font-size: 36px;
      }
      .bk-done__icon.is-request {
        background: var(--v2-butter);
        color: var(--v2-butter-ink);
      }
      .bk-foot {
        position: sticky;
        bottom: 0;
        z-index: 5;
        display: flex;
        flex-direction: column;
        gap: 8px;
        margin: auto calc(var(--v2-gutter) * -1) 0;
        padding: 18px var(--v2-gutter) calc(var(--ion-safe-area-bottom, 0px) + 12px);
        background: linear-gradient(180deg, rgba(244, 245, 247, 0) 0, var(--v2-bg) 30%);
      }
    `,
  ],
})
export class ReservarCitaPage {
  protected calendar = inject(CalendarService);
  private nav = inject(NavController);
  private router = inject(Router);

  protected readonly state = signal<'loading' | 'ready' | 'error' | 'unavailable'>('loading');
  protected readonly options = signal<BookingOptions | null>(null);
  protected readonly step = signal<Step>('type');
  protected readonly type = signal<BookableType | null>(null);
  protected readonly choice = signal<Choice | null>(null);
  protected readonly slot = signal<BookingSlot | null>(null);
  protected readonly reloadKey = signal(0);
  protected readonly sending = signal(false);
  protected readonly error = signal<string | null>(null);
  /** Aviso del paso 3 (por ejemplo, la hora se acaba de ocupar). */
  protected readonly timeNotice = signal<string | null>(null);
  protected readonly booked = signal<PortalAppointment | null>(null);
  /** Nace al entrar al paso de confirmar y se reutiliza en los reintentos. */
  private idempotencyKey: string | null = null;
  private loadTurn = 0;

  protected readonly duration = durationLabel;
  protected readonly modality = modalityLabel;

  protected readonly needsApproval = computed(() => this.options()?.requiresApproval === true);
  protected readonly noPreparer = computed(() => this.options()?.reason === REASON_NO_PREPARER);
  private readonly singlePreparer = computed(() => this.options()?.preparers.length === 1);
  /** Pasos visibles: sin el del preparador cuando solo hay uno. */
  protected readonly steps = computed<Step[]>(() =>
    this.singlePreparer() ? ['type', 'time', 'confirm'] : ['type', 'preparer', 'time', 'confirm']
  );
  protected readonly index = computed(() => Math.max(0, this.steps().indexOf(this.step())));
  protected readonly inWizard = computed(() => this.state() === 'ready' && this.step() !== 'done');
  protected readonly title = computed(() =>
    this.step() === 'confirm' && this.needsApproval() ? 'Revisa tu solicitud' : STEP_TITLES[this.step()]
  );
  protected readonly preparerId = computed(() => {
    const choice = this.choice();
    return choice && choice !== 'any' ? choice.userId : null;
  });
  protected readonly preparerName = computed(() => {
    const choice = this.choice();
    if (!choice) return '';
    return choice === 'any' ? 'cualquier preparador disponible' : choice.displayName;
  });
  protected readonly bookedIsRequest = computed(() => {
    const appointment = this.booked();
    return !!appointment && isPending(appointment);
  });
  protected readonly continueLabel = computed(() => {
    const slot = this.slot();
    return slot ? `Continuar · ${this.calendar.format().dayAndTime(parseInstant(slot.startUtc))}` : 'Continuar';
  });
  protected readonly unavailableText = computed(() => {
    if (!this.calendar.canBook()) {
      return 'Tu oficina no te ha dado acceso para reservar citas en línea. Escríbele para agendar una hora.';
    }
    if (this.noPreparer()) {
      return 'Tu oficina todavía no abrió horarios para reservar en línea. Envíale un mensaje para agendar una hora.';
    }
    return 'Tu oficina no toma citas en línea por ahora. Contáctala para agendar una hora.';
  });
  /** Hasta cuándo se puede cambiar en línea. */
  protected readonly changeNote = computed(() => {
    if (this.needsApproval()) return 'Puedes retirar tu solicitud en cualquier momento antes de que tu oficina la confirme.';
    const minutes = this.options()?.customerChangeCutoffMinutes ?? 0;
    if (minutes <= 0) return null;
    const hours = minutes / 60;
    const amount = minutes % 60 === 0 ? `${hours} ${hours === 1 ? 'hora' : 'horas'}` : `${minutes} minutos`;
    return `Puedes reprogramar o cancelar en línea hasta ${amount} antes de la cita.`;
  });

  constructor() {
    addIcons({
      alertCircleOutline,
      arrowBack,
      businessOutline,
      calendarOutline,
      chatbubbleOutline,
      checkmark,
      checkmarkCircle,
      chevronForwardOutline,
      hourglassOutline,
      informationCircleOutline,
      locationOutline,
      paperPlaneOutline,
      peopleOutline,
      personOutline,
      pricetagOutline,
      refreshOutline,
      sparkles,
      videocamOutline,
    });
    void this.loadOptions();
  }

  // ---- Lectura para la plantilla ----

  protected typeMeta(type: BookableType): string {
    return `${durationLabel(type.durationMinutes)} · ${modalityLabel(type.isVirtual)}`;
  }

  protected colorOf(type: BookableType): string {
    return safeHex(type.colorHex) ?? 'var(--v2-primary)';
  }

  protected tintOf(type: BookableType): string {
    const hex = safeHex(type.colorHex);
    return hex ? `${hex}26` : 'var(--v2-primary-soft)';
  }

  protected isChosen(person: BookablePreparer): boolean {
    const choice = this.choice();
    return !!choice && choice !== 'any' && choice.userId === person.userId;
  }

  protected initials(name: string): string {
    const words = name.trim().split(/\s+/).filter(Boolean);
    return ((words[0]?.[0] ?? '') + (words.length > 1 ? words[words.length - 1][0] : '')).toUpperCase() || '?';
  }

  protected whenOf(range: { startUtc: string; endUtc: string }): string {
    return this.calendar.format().when(parseInstant(range.startUtc), parseInstant(range.endUtc));
  }

  protected placeOf(appointment: PortalAppointment): string {
    if (appointment.isVirtual) {
      return isPending(appointment)
        ? 'Videollamada: el enlace llega cuando tu oficina confirme'
        : 'Videollamada: entra desde tu calendario';
    }
    return appointment.location || 'Tu oficina confirmará el lugar';
  }

  // ---- Acciones ----

  protected async loadOptions() {
    const turn = ++this.loadTurn;
    this.state.set('loading');
    await this.calendar.prepare();
    if (turn !== this.loadTurn) return;
    if (this.calendar.unavailable() || !this.calendar.canBook()) {
      this.state.set('unavailable');
      return;
    }
    try {
      const options = await this.calendar.loadBookingOptions();
      if (turn !== this.loadTurn) return;
      this.options.set(options);
      this.state.set(canStartBooking(options) ? 'ready' : 'unavailable');
    } catch (err) {
      if (turn !== this.loadTurn) return;
      // 403: la oficina no tiene la reserva en línea activada para esta cuenta.
      this.state.set(err && (err as { status?: number }).status === 403 ? 'unavailable' : 'error');
    }
  }

  private go(step: Step) {
    if (step !== 'time') this.timeNotice.set(null);
    this.step.set(step);
  }

  protected chooseType(type: BookableType) {
    this.type.set(type);
    this.slot.set(null);
    const only = this.options()?.preparers[0];
    if (this.singlePreparer() && only) {
      this.choice.set(only);
      this.go('time');
    } else {
      this.go('preparer');
    }
  }

  protected choosePreparer(choice: Choice) {
    this.choice.set(choice);
    this.slot.set(null);
    this.go('time');
  }

  /** Paso 4: aquí nace la clave; volver atrás y elegir otra hora genera una nueva. */
  protected toConfirm() {
    if (!this.slot()) return;
    this.idempotencyKey = newIdempotencyKey();
    this.error.set(null);
    this.go('confirm');
  }

  protected back() {
    if (this.state() !== 'ready' || this.step() === 'done' || this.index() === 0) {
      this.leave();
      return;
    }
    this.go(this.steps()[this.index() - 1]);
  }

  protected leave() {
    void this.nav.navigateBack('/portal/calendar');
  }

  protected writeToOffice() {
    void this.router.navigate(['/communication'], { queryParams: { section: 'chat' } });
  }

  protected async submit() {
    const type = this.type();
    const slot = this.slot();
    if (this.sending() || !type || !slot || !this.choice()) return;
    const key = this.idempotencyKey ?? newIdempotencyKey();
    this.idempotencyKey = key;
    this.sending.set(true);
    this.error.set(null);
    try {
      const appointment = await this.calendar.book(type.id, this.preparerId(), slot.startUtc, key);
      this.booked.set(appointment);
      this.go('done');
    } catch (err) {
      if (errorCode(err) === SLOT_TAKEN) {
        // Otra persona tomó la hora: se vuelve al paso 3 con los huecos al día.
        this.slot.set(null);
        this.idempotencyKey = null;
        this.go('time');
        this.timeNotice.set('Esa hora se acaba de ocupar. Elige otra.');
        this.reloadKey.update((n) => n + 1);
        return;
      }
      this.error.set(
        errorMessage(
          err,
          this.needsApproval()
            ? 'No pudimos enviar tu solicitud. Inténtalo de nuevo.'
            : 'No pudimos reservar la cita. Inténtalo de nuevo.'
        )
      );
    } finally {
      this.sending.set(false);
    }
  }

  /** "Ver en calendario": vuelve al calendario, que salta al día de la cita y abre su detalle. */
  protected viewInCalendar() {
    const appointment = this.booked();
    if (appointment) this.calendar.showAfterBooking(appointment);
    this.leave();
  }

  protected restart() {
    this.booked.set(null);
    this.type.set(null);
    this.choice.set(null);
    this.slot.set(null);
    this.idempotencyKey = null;
    this.error.set(null);
    this.go('type');
  }
}
