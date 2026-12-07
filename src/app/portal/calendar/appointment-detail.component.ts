import { ChangeDetectionStrategy, Component, computed, inject, input, linkedSignal, output, signal } from '@angular/core';
import { IonContent, IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  checkmark,
  close,
  closeOutline,
  help,
  hourglassOutline,
  locationOutline,
  personOutline,
  pricetagOutline,
  swapHorizontalOutline,
  timeOutline,
  videocamOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import { parseInstant } from './calendar-dates';
import { errorMessage, hasPassed, responseLabel } from './calendar.logic';
import { BookingSlot, LIMITS, PortalAppointment, RSVP_CHOICES, RsvpChoice, isCancelled, isPending } from './calendar.models';
import { CalendarService } from './calendar.service';
import { CALENDAR_SHARED_STYLES } from './calendar.styles';
import { SlotPickerComponent } from './slot-picker.component';

/** Lo que el detalle le cuenta al calendario cuando la cita cambió. */
export type AppointmentChange = { kind: 'responded' } | { kind: 'cancelled'; wasRequest: boolean } | { kind: 'moved' };

export interface AppointmentChanged {
  appointment: PortalAppointment;
  change: AppointmentChange;
}

/**
 * Detalle de una cita: cuándo, con quién, tipo y dónde; RSVP, entrar a la videollamada, y cancelar / retirar la
 * solicitud o reprogramar cuando el servidor lo permite. Vive dentro de un `ion-modal`.
 */
@Component({
  selector: 'app-appointment-detail',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [IonContent, IonIcon, InfinityLoaderComponent, SlotPickerComponent],
  host: { class: 'ion-page' },
  template: `
    <header class="ad-head">
      <div class="ad-head__text">
        <h2 class="v2-section-title ad-title">{{ appt().title }}</h2>
        @if (appt().typeName && appt().typeName !== appt().title) {
        <p class="ad-type">{{ appt().typeName }}</p>
        }
      </div>
      <button type="button" class="ad-close" aria-label="Cerrar" [disabled]="busy()" (click)="closed.emit()">
        <ion-icon name="close-outline" aria-hidden="true" />
      </button>
    </header>

    <ion-content class="ad-content">
      <div class="ad-body">
        @if (pending()) {
        <div class="ad-pending">
          <ion-icon name="hourglass-outline" aria-hidden="true" />
          <div>
            <strong>Pendiente de confirmar</strong>
            <span>Estamos apartando esta hora. Tu oficina la confirmará y te avisaremos por correo.</span>
          </div>
        </div>
        } @if (cancelled()) {
        <span class="v2-badge rose ad-badge"><ion-icon name="close" aria-hidden="true" />Cancelada</span>
        } @else if (passed()) {
        <span class="v2-badge ad-badge ad-badge--neutral"><ion-icon name="time-outline" aria-hidden="true" />Pasada</span>
        }

        <div class="v2-card cal-facts">
          <div class="cal-fact">
            <ion-icon name="time-outline" aria-hidden="true" />
            <div class="cal-fact__body">
              <span class="cal-fact__label">Cuándo</span>
              <span class="cal-fact__value" [class.struck]="cancelled()">{{ when() }}</span>
              <span class="cal-fact__note">{{ calendar.format().zoneLegend }}</span>
            </div>
          </div>
          <div class="cal-fact">
            <ion-icon name="person-outline" aria-hidden="true" />
            <div class="cal-fact__body">
              <span class="cal-fact__label">Con</span>
              <span class="cal-fact__value">{{ appt().preparerDisplayName || 'Tu oficina' }}</span>
            </div>
          </div>
          @if (appt().typeName) {
          <div class="cal-fact">
            <ion-icon name="pricetag-outline" aria-hidden="true" />
            <div class="cal-fact__body">
              <span class="cal-fact__label">Tipo</span>
              <span class="cal-fact__value">{{ appt().typeName }}</span>
            </div>
          </div>
          }
          <div class="cal-fact">
            <ion-icon [name]="appt().isVirtual ? 'videocam-outline' : 'location-outline'" aria-hidden="true" />
            <div class="cal-fact__body">
              <span class="cal-fact__label">Dónde</span>
              @if (appt().isVirtual) {
              <span class="cal-fact__value">Videollamada</span>
              @if (roomNote(); as note) {
              <span class="cal-fact__note">{{ note }}</span>
              } } @else {
              <span class="cal-fact__value">{{ appt().location || 'Tu oficina confirmará el lugar.' }}</span>
              }
            </div>
          </div>
          @if (canJoin()) {
          <button type="button" class="v2-btn v2-btn--sm" (click)="join.emit(appt().meetingId!)">
            <ion-icon name="videocam-outline" aria-hidden="true" />Unirse
          </button>
          }
        </div>

        @if (!cancelled() && !pending() && !passed() && mode() === 'view') {
        <section class="cal-stack" aria-label="Tu respuesta">
          <p class="ad-rsvp-label">{{ responseLabel(appt().myResponse) }}</p>
          <div class="ad-rsvp">
            @for (choice of choices; track choice.value) {
            <button
              type="button"
              class="ad-rsvp__btn"
              [class]="'ad-rsvp__btn ' + (appt().myResponse === choice.value ? 'is-active ' + choice.tone : '')"
              [attr.aria-pressed]="appt().myResponse === choice.value"
              [disabled]="responding() !== null"
              (click)="respond(choice.value)"
            >
              @if (responding() === choice.value) {
              <app-infinity-loader [size]="20" />
              } @else {
              <ion-icon [name]="choice.icon" aria-hidden="true" />
              }
              <span>{{ choice.title }}</span>
            </button>
            }
          </div>
        </section>
        } @if (error(); as message) {
        <div class="v2-banner" role="alert">
          <ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ message }}</span>
        </div>
        } @if (mode() === 'cancel') {
        <section class="ad-cancel">
          <div>
            <strong class="ad-cancel__title">{{ pending() ? '¿Retirar esta solicitud?' : '¿Cancelar esta cita?' }}</strong>
            <p class="ad-cancel__text">
              {{ pending() ? 'La hora quedará libre y avisaremos a tu oficina.' : 'Avisaremos a tu oficina.' }}
            </p>
          </div>
          <label class="ad-cancel__field">
            <span>Motivo (opcional)</span>
            <textarea
              rows="3"
              placeholder="Cuéntale a tu oficina por qué"
              [maxLength]="maxReason"
              [value]="reason()"
              [disabled]="busy()"
              (input)="reason.set($any($event.target).value)"
            ></textarea>
          </label>
          <div class="v2-btn-row">
            <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" [disabled]="busy()" (click)="mode.set('view')">
              Conservarla
            </button>
            <button type="button" class="v2-btn v2-btn--sm ad-danger" [disabled]="busy()" (click)="confirmCancel()">
              @if (busy()) {
              <app-infinity-loader [size]="24" [light]="true" />
              } @else {
              {{ pending() ? 'Retirar' : 'Cancelar cita' }}
              }
            </button>
          </div>
        </section>
        } @if (mode() === 'move') {
        <section class="cal-stack">
          <h3 class="ad-move-title">Elige una nueva hora</h3>
          @if (calendar.bookingOptions()?.enabled) {
          <app-slot-picker
            [typeId]="appt().typeId"
            [preparerUserId]="appt().preparerUserId || null"
            [rescheduleId]="appt().id"
            [(selected)]="newSlot"
          />
          } @else {
          <p class="ad-cancel__text">Esta cita no se puede mover en línea. Contacta a la oficina para cambiarla.</p>
          }
        </section>
        }
      </div>
    </ion-content>

    @if (hasActions() && mode() !== 'cancel') {
    <footer class="ad-foot v2-btn-row">
      @if (mode() === 'move') {
      <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="busy()" (click)="mode.set('view')">Atrás</button>
      <button type="button" class="v2-btn v2-btn--sm" [disabled]="busy() || !newSlot()" (click)="confirmMove()">
        @if (busy()) {
        <app-infinity-loader [size]="24" [light]="true" />
        } @else { Mover cita }
      </button>
      } @else { @if (appt().canCancel) {
      <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" (click)="startCancel()">
        {{ pending() ? 'Retirar solicitud' : 'Cancelar cita' }}
      </button>
      } @if (appt().canReschedule && !pending()) {
      <button type="button" class="v2-btn v2-btn--sm" (click)="startMove()">
        <ion-icon name="swap-horizontal-outline" aria-hidden="true" />Reprogramar
      </button>
      } }
    </footer>
    }
  `,
  styles: [
    CALENDAR_SHARED_STYLES,
    `
      :host {
        background: var(--v2-bg);
        color: var(--v2-ink);
      }
      .ad-head {
        display: flex;
        align-items: flex-start;
        gap: 12px;
        padding: 28px var(--v2-gutter) 4px;
      }
      .ad-head__text {
        flex: 1 1 auto;
        min-width: 0;
      }
      .ad-title {
        padding: 0;
        overflow-wrap: anywhere;
      }
      .ad-type {
        margin: 4px 0 0;
        font-size: 14px;
        color: var(--v2-muted);
      }
      .ad-close {
        flex: 0 0 auto;
        display: flex;
        align-items: center;
        justify-content: center;
        width: 44px;
        height: 44px;
        border: 0;
        border-radius: 22px;
        background: var(--v2-card);
        color: var(--v2-ink);
        font-size: 20px;
      }
      .ad-content {
        --background: var(--v2-bg);
        --color: var(--v2-ink);
      }
      .ad-body {
        display: flex;
        flex-direction: column;
        gap: 18px;
        padding: 16px var(--v2-gutter) 24px;
      }
      .ad-pending {
        display: flex;
        align-items: flex-start;
        gap: 10px;
        padding: 14px;
        border-radius: 16px;
        background: var(--v2-butter);
        color: var(--v2-sub);
        font-size: 13px;
        line-height: 1.4;
      }
      .ad-pending ion-icon {
        flex: 0 0 auto;
        font-size: 18px;
        color: var(--v2-butter-ink);
      }
      .ad-pending strong {
        display: block;
        margin-bottom: 3px;
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-ink);
      }
      .ad-badge {
        align-self: flex-start;
      }
      .ad-badge--neutral {
        background: #e4e7ec;
        color: var(--v2-sub);
      }
      .ad-rsvp-label {
        margin: 0;
        padding: 0 4px;
        font-size: 14px;
        font-weight: 600;
        color: var(--v2-sub);
      }
      .ad-rsvp {
        display: flex;
        gap: 8px;
      }
      .ad-rsvp__btn {
        flex: 1 1 0;
        min-width: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 6px;
        min-height: 44px;
        padding: 0 8px;
        border: 1px solid var(--v2-line);
        border-radius: 22px;
        background: var(--v2-card);
        color: var(--v2-sub);
        font-size: 14px;
        font-weight: 600;
      }
      .ad-rsvp__btn ion-icon {
        font-size: 15px;
      }
      .ad-rsvp__btn.mint {
        background: var(--v2-mint);
        border-color: var(--v2-mint-ink);
        color: var(--v2-mint-ink);
      }
      .ad-rsvp__btn.butter {
        background: var(--v2-butter);
        border-color: var(--v2-butter-ink);
        color: var(--v2-butter-ink);
      }
      .ad-rsvp__btn.rose {
        background: var(--v2-rose);
        border-color: var(--v2-rose-ink);
        color: var(--v2-rose-ink);
      }
      .ad-cancel {
        display: flex;
        flex-direction: column;
        gap: 12px;
        padding: 16px;
        border: 1px solid rgba(220, 38, 38, 0.35);
        border-radius: var(--v2-radius-card);
        background: var(--v2-card);
      }
      .ad-cancel__title,
      .ad-move-title {
        margin: 0;
        font-size: 16px;
        font-weight: 600;
        color: var(--v2-ink);
      }
      .ad-move-title {
        padding: 0 4px;
      }
      .ad-cancel__text {
        margin: 4px 0 0;
        font-size: 14px;
        line-height: 1.4;
        color: var(--v2-muted);
      }
      .ad-cancel__field {
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 12px;
        font-weight: 500;
        color: var(--v2-muted);
      }
      .ad-cancel__field textarea {
        width: 100%;
        padding: 14px;
        border: 0;
        outline: 0;
        border-radius: 16px;
        background: var(--v2-bg);
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        line-height: 1.4;
        resize: none;
      }
      .ad-danger {
        background: var(--v2-red);
        color: #fff;
      }
      .ad-foot {
        padding: 12px var(--v2-gutter) calc(var(--ion-safe-area-bottom, 0px) + 12px);
        background: var(--v2-bg);
      }
    `,
  ],
})
export class AppointmentDetailComponent {
  protected calendar = inject(CalendarService);

  readonly appointment = input.required<PortalAppointment>();
  /** La cita se respondió, canceló o movió (ya viene actualizada). */
  readonly changed = output<AppointmentChanged>();
  /** Id de la reunión a la que entrar; quien presenta la hoja la cierra y abre la sala. */
  readonly join = output<string>();
  readonly closed = output<void>();
  /** Hay una operación en curso: la hoja no debe cerrarse. */
  readonly busyChange = output<boolean>();

  protected readonly appt = linkedSignal(() => this.appointment());
  protected readonly mode = signal<'view' | 'cancel' | 'move'>('view');
  protected readonly error = signal<string | null>(null);
  protected readonly responding = signal<RsvpChoice | null>(null);
  protected readonly busy = signal(false);
  protected readonly reason = signal('');
  protected readonly newSlot = signal<BookingSlot | null>(null);

  protected readonly choices = RSVP_CHOICES;
  protected readonly maxReason = LIMITS.maxReasonLength;
  protected readonly responseLabel = responseLabel;

  protected readonly cancelled = computed(() => isCancelled(this.appt()));
  protected readonly pending = computed(() => isPending(this.appt()));
  protected readonly passed = computed(() => hasPassed(this.appt()));
  protected readonly canJoin = computed(() => this.calendar.canJoin(this.appt()));
  protected readonly hasActions = computed(
    () => !this.cancelled() && this.calendar.canBook() && (this.appt().canReschedule || this.appt().canCancel)
  );
  protected readonly when = computed(() =>
    this.calendar.format().when(parseInstant(this.appt().startUtc), parseInstant(this.appt().endUtc))
  );
  /** Texto bajo "Videollamada" cuando no hay botón para entrar. */
  protected readonly roomNote = computed(() => {
    if (this.pending()) return 'El enlace llega cuando tu oficina confirme.';
    if (!this.appt().meetingId && !this.cancelled()) return 'Tu oficina compartirá el enlace de la reunión.';
    return null;
  });

  constructor() {
    addIcons({
      alertCircleOutline,
      checkmark,
      close,
      closeOutline,
      help,
      hourglassOutline,
      locationOutline,
      personOutline,
      pricetagOutline,
      swapHorizontalOutline,
      timeOutline,
      videocamOutline,
    });
  }

  private setBusy(value: boolean) {
    this.busy.set(value);
    this.busyChange.emit(value);
  }

  protected startCancel() {
    this.error.set(null);
    this.reason.set('');
    this.mode.set('cancel');
  }

  protected startMove() {
    this.error.set(null);
    this.newSlot.set(null);
    this.mode.set('move');
  }

  protected async respond(choice: RsvpChoice) {
    if (this.responding() !== null || this.appt().myResponse === choice) return;
    this.responding.set(choice);
    this.error.set(null);
    try {
      const updated = await this.calendar.respond(this.appt(), choice);
      this.appt.set(updated);
      this.changed.emit({ appointment: updated, change: { kind: 'responded' } });
    } catch (err) {
      this.error.set(errorMessage(err, 'No pudimos guardar tu respuesta. Inténtalo de nuevo.'));
    } finally {
      this.responding.set(null);
    }
  }

  protected async confirmCancel() {
    if (this.busy()) return;
    this.setBusy(true);
    this.error.set(null);
    const wasRequest = this.pending();
    try {
      const updated = await this.calendar.cancel(this.appt(), this.reason());
      this.appt.set(updated);
      this.mode.set('view');
      this.changed.emit({ appointment: updated, change: { kind: 'cancelled', wasRequest } });
    } catch (err) {
      this.error.set(
        errorMessage(
          err,
          wasRequest ? 'No pudimos retirar la solicitud. Inténtalo de nuevo.' : 'No pudimos cancelar la cita. Inténtalo de nuevo.'
        )
      );
    } finally {
      this.setBusy(false);
    }
  }

  protected async confirmMove() {
    const slot = this.newSlot();
    if (this.busy() || !slot) return;
    this.setBusy(true);
    this.error.set(null);
    try {
      const moved = await this.calendar.reschedule(this.appt(), slot.startUtc);
      this.appt.set(moved);
      this.mode.set('view');
      this.newSlot.set(null);
      this.changed.emit({ appointment: moved, change: { kind: 'moved' } });
    } catch (err) {
      this.error.set(errorMessage(err, 'No pudimos mover la cita. Inténtalo de nuevo.'));
    } finally {
      this.setBusy(false);
    }
  }
}
