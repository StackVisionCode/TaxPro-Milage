import { Component, EventEmitter, Input, Output, signal } from '@angular/core';
import { IonIcon } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  alertCircleOutline,
  calendarOutline,
  chatboxEllipsesOutline,
  checkbox,
  checkmarkCircle,
  checkmarkCircleOutline,
  chevronExpandOutline,
  cloudUploadOutline,
  createOutline,
  documentTextOutline,
  ellipseOutline,
  informationCircleOutline,
  lockClosed,
  lockClosedOutline,
  radioButtonOn,
  squareOutline,
  warningOutline,
} from 'ionicons/icons';

import { InfinityLoaderComponent } from '../../shared/infinity-loader.component';
import {
  asBool,
  asList,
  asObject,
  asText,
  dateLimit,
  maskTaxId,
  nonEmpty,
  normalizePhone,
  optionsOf,
  propBool,
  propInt,
  propNumber,
  propRich,
  propText,
  taxIdKinds,
} from './form-engine';
import { FormSession } from './form-session';
import { FormAttachment, FormComponent, FormOption, JsonObject, JsonValue, RepeaterRow, RichTextDocument } from './requests.model';
import { mediumDate } from './requests.logic';
import { REQUESTS_STYLES } from './requests.styles';
import { RichTextComponent } from './rich-text.component';

const FRAMED = [
  'text', 'textarea', 'number', 'currency', 'date', 'email', 'phone', 'select', 'radio',
  'checkboxGroup', 'yesNo', 'file', 'address', 'taxId',
];
const DEFAULT_LABELS: Record<string, string> = {
  radio: 'Elige una opción',
  checkboxGroup: 'Elige todas las que apliquen',
  yesNo: 'Elige sí o no',
  address: 'Dirección',
};
const ADDRESS_LINES: { name: string; label: string; autocomplete: string }[] = [
  { name: 'line1', label: 'Calle y número', autocomplete: 'address-line1' },
  { name: 'line2', label: 'Apartamento, suite, etc.', autocomplete: 'address-line2' },
  { name: 'city', label: 'Ciudad', autocomplete: 'address-level2' },
];

/**
 * Un componente del formulario, suelto o dentro de una fila de repetidor (`CampoFormulario` del iPhone).
 * Los 22 tipos del esquema v1: diseño — heading, paragraph, callout, divider, spacer; cumplimiento — consent,
 * signatureStep; entrada — text, textarea, number, currency, date, email, phone, select, radio, checkboxGroup,
 * yesNo, checkbox, file, address, taxId. Un tipo desconocido muestra "Este campo no es compatible".
 */
@Component({
  selector: 'app-form-field',
  standalone: true,
  imports: [IonIcon, RichTextComponent, InfinityLoaderComponent],
  template: `<div class="ff" [id]="anchor">
    @switch (kind) { @case ('heading') { @if (rich('text'); as doc) {
    <app-rich-text class="rt-strong" [document]="doc" />
    } @else {
    <p class="ff-heading" role="heading" aria-level="3" [class.ff-heading--small]="int('level', 2) === 3" [style.text-align]="align">
      {{ text('text') ?? component.label ?? '' }}
    </p>
    } } @case ('paragraph') { @if (rich('text'); as doc) {
    <app-rich-text [document]="doc" />
    } @else {
    <p class="rq-text" [style.text-align]="align">{{ text('text') ?? '' }}</p>
    } } @case ('callout') {
    <div [class]="'ff-callout ' + callout.box">
      <ion-icon [name]="callout.icon" aria-hidden="true" />
      <div class="rq-grow rq-stack rq-stack--tight">
        <strong class="rq-text rq-text--strong">{{ text('title') ?? component.label ?? 'Información' }}</strong>
        @if (rich('text'); as doc) {
        <app-rich-text [document]="doc" />
        } @else if (text('text')) {
        <p class="rq-text">{{ text('text') }}</p>
        }
      </div>
    </div>
    } @case ('divider') {
    <hr class="ff-divider" aria-hidden="true" />
    } @case ('spacer') {
    <div aria-hidden="true" [style.height.px]="int('size', 2) * 8"></div>
    } @case ('consent') {
    <div class="ff-consent rq-stack rq-stack--tight">
      <strong class="rq-text rq-text--strong">{{ label('Aviso de consentimiento') }}</strong>
      <p class="rq-text">{{ text('acceptanceText') ?? 'Revisa este aviso antes de continuar.' }}</p>
      <p class="rq-caption">Aviso {{ text('noticeKey') ?? 'aviso' }} · versión {{ int('noticeVersionNumber', 1) }}</p>
      @if (text('mode') === 'acceptance') { @if (session.acceptedOn(component.id); as accepted) {
      <p class="ff-ok"><ion-icon name="checkmark-circle" aria-hidden="true" />Aceptado el {{ medium(accepted) }}</p>
      } @else {
      <button type="button" class="v2-btn v2-btn--ghost v2-btn--sm" [disabled]="session.readOnly()" (click)="session.showConsent(component.id)">
        {{ bool('blocking', false) ? 'Revisar y aceptar' : 'Revisar consentimiento' }}
      </button>
      } }
    </div>
    } @case ('signatureStep') {
    <div class="ff-callout rq-box">
      <span class="v2-tile mint ff-tile" aria-hidden="true"><ion-icon name="create-outline" /></span>
      <div class="rq-grow rq-stack rq-stack--tight">
        <strong class="rq-text rq-text--strong">{{ label('Firma electrónica') }}</strong>
        <p class="rq-text">Firmarás este documento desde un enlace seguro que te enviaremos por correo.</p>
        @if (rich('instructions'); as doc) {
        <app-rich-text [document]="doc" />
        } @else if (text('instructions')) {
        <p class="rq-text">{{ text('instructions') }}</p>
        }
      </div>
    </div>
    } @case ('checkbox') {
    <button type="button" class="ff-choice" role="checkbox" [attr.aria-checked]="value === true" [disabled]="locked" (click)="toggleCheckbox()">
      <ion-icon [name]="value === true ? 'checkbox' : 'square-outline'" [class.is-on]="value === true" aria-hidden="true" />
      <span>{{ text('text') ?? component.label ?? 'Confirmar' }}@if (required) {<span class="ff-required" aria-hidden="true"> *</span>}</span>
    </button>
    @if (component.help; as help) {
    <app-rich-text class="rt-small" [document]="help" />
    } } @case ('framed') {
    <div class="ff-label" [id]="anchor + '-label'">
      {{ label(defaultLabel) }}@if (required) {<span class="ff-required" aria-hidden="true"> *</span><span class="ff-sr">, obligatorio</span>}
    </div>
    @if (session.prefilled(component.id)) {
    <p class="rq-caption tone-info">Prellenado desde tu formulario anterior — revísalo</p>
    } @if (component.help; as help) {
    <app-rich-text class="rt-small" [document]="help" />
    } @switch (component.type) { @case ('textarea') {
    <textarea
      class="ff-input ff-input--area"
      rows="4"
      [class.has-error]="!!error"
      [attr.aria-labelledby]="anchor + '-label'"
      [attr.aria-invalid]="!!error"
      [disabled]="locked"
      [value]="textValue"
      (input)="setText($any($event.target).value)"
      (blur)="blur()"
    ></textarea>
    } @case ('date') {
    <div class="ff-input ff-row" [class.has-error]="!!error">
      <ion-icon name="calendar-outline" aria-hidden="true" />
      <input
        type="date"
        [attr.aria-labelledby]="anchor + '-label'"
        [attr.aria-invalid]="!!error"
        [attr.min]="dateMin"
        [attr.max]="dateMax"
        [disabled]="locked"
        [value]="textValue"
        (change)="setChoice($any($event.target).value)"
      />
      @if (!locked && textValue) {
      <button type="button" class="rq-link rq-link--muted" aria-label="Quitar la fecha" (click)="setChoice('')">Quitar</button>
      }
    </div>
    } @case ('select') {
    <div class="ff-input ff-row" [class.has-error]="!!error">
      <select [attr.aria-labelledby]="anchor + '-label'" [attr.aria-invalid]="!!error" [disabled]="locked" [class.is-empty]="!textValue" (change)="setChoice($any($event.target).value)">
        <option value="" [selected]="!textValue" [disabled]="required">{{ text('placeholder') ?? 'Elige una opción' }}</option>
        @for (option of options; track option.value) {
        <option [value]="option.value" [selected]="textValue === option.value">{{ option.label }}</option>
        }
      </select>
      <ion-icon name="chevron-expand-outline" aria-hidden="true" />
    </div>
    } @case ('radio') {
    <div class="ff-choices" role="radiogroup" [attr.aria-labelledby]="anchor + '-label'">
      @for (option of options; track option.value) {
      <button type="button" class="ff-choice" role="radio" [attr.aria-checked]="textValue === option.value" [disabled]="locked" (click)="setChoice(option.value)">
        <ion-icon [name]="textValue === option.value ? 'radio-button-on' : 'ellipse-outline'" [class.is-on]="textValue === option.value" aria-hidden="true" />
        <span>{{ option.label }}</span>
      </button>
      }
    </div>
    } @case ('checkboxGroup') {
    <div class="ff-choices" role="group" [attr.aria-labelledby]="anchor + '-label'">
      @for (option of options; track option.value) {
      <button type="button" class="ff-choice" role="checkbox" [attr.aria-checked]="isChosen(option)" [disabled]="locked" (click)="toggleOption(option)">
        <ion-icon [name]="isChosen(option) ? 'checkbox' : 'square-outline'" [class.is-on]="isChosen(option)" aria-hidden="true" />
        <span>{{ option.label }}</span>
      </button>
      }
    </div>
    } @case ('yesNo') {
    <div class="ff-yesno" role="radiogroup" [attr.aria-labelledby]="anchor + '-label'">
      <button type="button" class="ff-pill" role="radio" [class.is-on]="value === true" [attr.aria-checked]="value === true" [disabled]="locked" (click)="setBool(true)">
        {{ text('yesLabel') ?? 'Sí' }}
      </button>
      <button type="button" class="ff-pill" role="radio" [class.is-on]="value === false" [attr.aria-checked]="value === false" [disabled]="locked" (click)="setBool(false)">
        {{ text('noLabel') ?? 'No' }}
      </button>
    </div>
    } @case ('file') {
    <div class="rq-stack rq-stack--tight">
      @if (!locked) {
      <button type="button" class="ff-drop" [class.has-error]="!!error" [attr.aria-label]="'Agregar archivos para ' + (component.label || 'esta pregunta')" (click)="filesRequested.emit()">
        <ion-icon name="cloud-upload-outline" aria-hidden="true" />
        <strong>Agregar archivos</strong>
        <span>{{ fileHint }}</span>
      </button>
      } @for (attachment of attachments; track attachment.id) {
      <div class="rq-file ff-attachment">
        <ion-icon name="document-text-outline" aria-hidden="true" />
        <span class="rq-file__body">
          <span class="ff-attachment__name">{{ attachment.displayName }}</span>
          <span class="rq-file__meta" [class.tone-danger]="attachment.status === 'Rejected'">{{ session.attachmentStatusText(attachment) }}</span>
        </span>
        @if (!locked) {
        <button type="button" class="rq-link rq-link--danger" [attr.aria-label]="'Quitar ' + attachment.displayName" (click)="session.remove(attachment)">Quitar</button>
        }
      </div>
      }
    </div>
    } @case ('address') {
    <div class="rq-stack rq-stack--tight" role="group" [attr.aria-labelledby]="anchor + '-label'">
      @for (line of addressLines; track line.name) {
      <label class="ff-sub">
        <span>{{ line.label }}</span>
        <input class="ff-input" type="text" [attr.autocomplete]="line.autocomplete" autocapitalize="words" autocorrect="off" [disabled]="locked" [value]="part(line.name)" (input)="setPart(line.name, $any($event.target).value)" (blur)="session.saveSoon()" />
      </label>
      }
      <div class="ff-pair">
        <label class="ff-sub">
          <span>Estado</span>
          <input class="ff-input" type="text" autocomplete="address-level1" autocapitalize="characters" autocorrect="off" maxlength="2" [disabled]="locked" [value]="part('state')" (input)="setPart('state', $any($event.target).value)" (blur)="session.saveSoon()" />
        </label>
        <label class="ff-sub">
          <span>Código postal</span>
          <input class="ff-input" type="text" inputmode="numeric" autocomplete="postal-code" [disabled]="locked" [value]="part('postalCode')" (input)="setPart('postalCode', $any($event.target).value)" (blur)="session.saveSoon()" />
        </label>
      </div>
      <div class="ff-sub">
        <span>País</span>
        <div class="ff-input ff-row ff-static">Estados Unidos</div>
      </div>
    </div>
    } @case ('taxId') { @if (masked && !replacing()) {
    <div class="ff-input ff-row">
      <ion-icon class="ff-lock" name="lock-closed" aria-hidden="true" />
      <span class="rq-grow ff-mono" [attr.aria-label]="'Termina en ' + last4">{{ masked }}</span>
      @if (!locked) {
      <button type="button" class="rq-link" (click)="replacing.set(true)">Reemplazar</button>
      }
    </div>
    } @else {
    <div class="rq-stack rq-stack--tight">
      @if (kinds.length > 1) {
      <div class="ff-segments" role="radiogroup" aria-label="Tipo de identificación fiscal">
        @for (item of kinds; track item) {
        <button type="button" role="radio" [class.is-on]="taxKind === item" [attr.aria-checked]="taxKind === item" [disabled]="locked" (click)="chosenKind.set(item)">
          {{ item.toUpperCase() }}
        </button>
        }
      </div>
      }
      <div class="ff-input ff-row">
        <input
          [type]="showing() ? 'text' : 'password'"
          inputmode="numeric"
          autocomplete="off"
          autocorrect="off"
          autocapitalize="off"
          spellcheck="false"
          placeholder="9 dígitos"
          [attr.aria-label]="(component.label || 'Identificación fiscal') + ', ' + taxKind.toUpperCase()"
          [disabled]="locked || protecting()"
          [value]="entry()"
          (input)="entry.set($any($event.target).value)"
        />
        @if (!locked) {
        <button type="button" class="rq-link" (click)="showing.set(!showing())">{{ showing() ? 'Ocultar' : 'Mostrar' }}</button>
        }
      </div>
      <!-- El formato no puede vivir solo en el marcador: desaparece al escribir -->
      <p class="rq-caption">{{ taxKind.toUpperCase() }}: 9 dígitos. Los guiones son opcionales.</p>
      @if (!locked) {
      <div class="v2-btn-row">
        <button type="button" class="v2-btn v2-btn--sm" [disabled]="!entry() || protecting()" (click)="protect()">
          @if (protecting()) {
          <app-infinity-loader [size]="28" [light]="true" />
          } @else {
          <ion-icon name="lock-closed-outline" aria-hidden="true" />Proteger identificación }
        </button>
        @if (masked) {
        <button type="button" class="v2-btn v2-btn--soft v2-btn--sm" (click)="keepSaved()">Conservar {{ masked }}</button>
        }
      </div>
      }
    </div>
    } } @default {
    <div class="ff-input ff-row" [class.has-error]="!!error">
      @if (component.type === 'currency') {
      <span class="ff-affix">{{ text('currency') ?? 'USD' }}</span>
      }
      <input
        [type]="inputType"
        [attr.inputmode]="inputMode"
        [attr.autocomplete]="autocomplete"
        [attr.autocapitalize]="component.type === 'text' ? 'sentences' : 'off'"
        [attr.autocorrect]="component.type === 'text' ? null : 'off'"
        [attr.aria-labelledby]="anchor + '-label'"
        [attr.aria-invalid]="!!error"
        [disabled]="locked"
        [value]="textValue"
        (input)="onTextInput($any($event.target))"
        (blur)="blur()"
        (keydown.enter)="$any($event.target).blur()"
      />
      @if (text('unitLabel'); as unit) {
      <span class="ff-affix">{{ unit }}</span>
      }
    </div>
    } } } @default {
    <div class="rq-box">Este campo no es compatible con esta versión de la app ({{ component.type }}).</div>
    } }
    @if (kind === 'framed' || kind === 'checkbox') { @for (comment of comments; track $index) {
    <div class="ff-comment" [attr.aria-label]="'Comentario de tu oficina: ' + comment.comment">
      <ion-icon name="chatbox-ellipses-outline" aria-hidden="true" /><span>{{ comment.comment }}</span>
    </div>
    } @if (error) {
    <p class="ff-error" role="alert"><ion-icon name="alert-circle-outline" aria-hidden="true" /><span>{{ error }}</span></p>
    } }
  </div>`,
  styles: [
    REQUESTS_STYLES,
    `
      :host { display: block; }
      .ff { display: flex; flex-direction: column; gap: 8px; scroll-margin-top: 90px; }
      .ff-label { font-size: 13px; line-height: 1.4; font-weight: 600; color: var(--v2-ink); overflow-wrap: anywhere; }
      .ff-required { color: var(--v2-red); }
      .ff-sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
      .ff-heading { margin: 0; font-size: 20px; line-height: 1.25; font-weight: 600; letter-spacing: -0.4px; color: var(--v2-ink); }
      .ff-heading--small { font-size: 16px; letter-spacing: 0; }
      .ff-divider { width: 100%; height: 1px; margin: 0; border: 0; background: var(--v2-line); }

      .ff-input {
        width: 100%;
        min-height: 52px;
        padding: 0 14px;
        border: 1.5px solid transparent;
        border-radius: 16px;
        background: var(--v2-bg);
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        outline: 0;
        box-sizing: border-box;
      }
      .ff-input:focus, .ff-input:focus-within { border-color: var(--v2-primary); }
      .ff-input.has-error { border-color: var(--v2-red); }
      .ff-input--area { min-height: 110px; padding: 12px 14px; line-height: 1.4; resize: vertical; }
      .ff-row { display: flex; align-items: center; gap: 8px; }
      .ff-row > ion-icon { flex: 0 0 auto; font-size: 18px; color: var(--v2-muted); }
      .ff-row input, .ff-row select {
        flex: 1 1 auto;
        min-width: 0;
        min-height: 48px;
        padding: 0;
        border: 0;
        outline: 0;
        background: transparent;
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        -webkit-appearance: none;
        appearance: none;
      }
      .ff-row select.is-empty { color: var(--v2-muted); }
      .ff-static { min-height: 48px; color: var(--v2-muted); }
      .ff-affix { flex: 0 0 auto; font-size: 13px; font-weight: 600; color: var(--v2-muted); }
      .ff-mono { font-variant-numeric: tabular-nums; }
      .ff-lock { color: var(--v2-green) !important; }

      .ff-choices { display: flex; flex-direction: column; gap: 2px; }
      .ff-choice {
        display: flex;
        align-items: flex-start;
        gap: 10px;
        width: 100%;
        min-height: 44px;
        padding: 10px 0;
        border: 0;
        background: none;
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 16px;
        line-height: 1.35;
        text-align: left;
      }
      .ff-choice ion-icon { flex: 0 0 auto; font-size: 22px; color: #c9cdd6; }
      .ff-choice ion-icon.is-on { color: var(--v2-primary); }
      .ff-choice:disabled, .ff-pill:disabled { opacity: 0.6; }

      .ff-yesno { display: flex; gap: 8px; }
      .ff-pill {
        flex: 1 1 0;
        min-height: 46px;
        border: 0;
        border-radius: 23px;
        background: var(--v2-bg);
        color: var(--v2-ink);
        font-family: inherit;
        font-size: 14px;
        font-weight: 600;
      }
      .ff-pill.is-on { background: var(--v2-primary); color: #fff; }

      .ff-segments { display: flex; gap: 4px; padding: 4px; border-radius: 14px; background: var(--v2-bg); }
      .ff-segments button {
        flex: 1 1 0;
        min-height: 36px;
        border: 0;
        border-radius: 10px;
        background: transparent;
        color: var(--v2-muted);
        font-family: inherit;
        font-size: 13px;
        font-weight: 600;
      }
      .ff-segments button.is-on { background: var(--v2-card); color: var(--v2-ink); box-shadow: 0 1px 3px rgba(17, 19, 24, 0.12); }

      .ff-drop {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 4px;
        width: 100%;
        padding: 14px;
        border: 1.5px dashed #c9cdd6;
        border-radius: 16px;
        background: var(--v2-bg);
        color: var(--v2-muted);
        font-family: inherit;
        font-size: 12px;
        text-align: center;
      }
      .ff-drop.has-error { border-color: var(--v2-red); }
      .ff-drop ion-icon { font-size: 22px; color: var(--v2-primary); }
      .ff-drop strong { font-size: 14px; font-weight: 600; color: var(--v2-ink); }
      .ff-attachment { align-items: flex-start; padding: 6px 12px; }
      .ff-attachment > ion-icon { margin-top: 4px; }
      .ff-attachment__name { font-size: 13px; font-weight: 600; color: var(--v2-ink); overflow-wrap: anywhere; }

      .ff-sub { display: flex; flex-direction: column; gap: 4px; flex: 1 1 0; min-width: 0; font-size: 12px; color: var(--v2-muted); }
      .ff-sub .ff-input { min-height: 48px; }
      .ff-pair { display: flex; gap: 10px; }

      .ff-callout { display: flex; align-items: flex-start; gap: 10px; }
      .ff-callout > ion-icon { flex: 0 0 auto; font-size: 18px; }
      .ff-tile { width: 40px; height: 40px; border-radius: 12px; }
      .ff-consent { padding: 14px; border-radius: 16px; background: rgba(220, 235, 255, 0.5); }
      .ff-ok { display: flex; align-items: center; gap: 6px; margin: 0; font-size: 13px; font-weight: 600; color: var(--v2-green); }
      .ff-ok ion-icon { font-size: 16px; }

      .ff-comment {
        display: flex;
        align-items: flex-start;
        gap: 8px;
        padding: 8px 10px;
        border-radius: 12px;
        background: var(--v2-butter);
        color: var(--v2-butter-ink);
        font-size: 12px;
        line-height: 1.4;
        overflow-wrap: anywhere;
      }
      .ff-comment ion-icon { flex: 0 0 auto; font-size: 14px; margin-top: 1px; }
      .ff-error { display: flex; align-items: flex-start; gap: 6px; margin: 0; font-size: 12px; line-height: 1.4; color: var(--v2-red); }
      .ff-error ion-icon { flex: 0 0 auto; font-size: 14px; margin-top: 1px; }
    `,
  ],
})
export class FormFieldComponent {
  @Input({ required: true }) session!: FormSession;
  @Input({ required: true }) component!: FormComponent;
  @Input() row: RepeaterRow | null = null;
  /** La pantalla abre la hoja para tomar una foto o elegir archivos para este campo. */
  @Output() filesRequested = new EventEmitter<void>();

  readonly addressLines = ADDRESS_LINES;
  readonly medium = mediumDate;

  // Identificación fiscal: el valor en claro solo vive aquí mientras se escribe
  readonly replacing = signal(false);
  readonly showing = signal(false);
  readonly entry = signal('');
  readonly chosenKind = signal<string | null>(null);
  readonly protecting = signal(false);

  constructor() {
    addIcons({
      alertCircleOutline,
      calendarOutline,
      chatboxEllipsesOutline,
      checkbox,
      checkmarkCircle,
      checkmarkCircleOutline,
      chevronExpandOutline,
      cloudUploadOutline,
      createOutline,
      documentTextOutline,
      ellipseOutline,
      informationCircleOutline,
      lockClosed,
      lockClosedOutline,
      radioButtonOn,
      squareOutline,
      warningOutline,
    });
  }

  // ---------- Lectura ----------

  get rowId(): string | null {
    return this.row?.rowId ?? null;
  }
  get anchor(): string {
    return FormSession.anchor(this.component.id, this.rowId);
  }
  /** Cómo se pinta: su tipo de diseño o cumplimiento, `checkbox`, `framed` (con etiqueta) o desconocido. */
  get kind(): string {
    return FRAMED.includes(this.component.type) ? 'framed' : this.component.type;
  }
  get value(): JsonValue | undefined {
    return this.row ? this.row.values[this.component.id] : this.session.answers().values[this.component.id];
  }
  get textValue(): string {
    return asText(this.value) ?? '';
  }
  get locked(): boolean {
    return !this.session.canEdit();
  }
  get required(): boolean {
    return this.session.requiredNow(this.component, this.row);
  }
  get error(): string | null {
    return this.session.issuesOf(this.component.id, this.rowId)[0]?.message ?? null;
  }
  get comments() {
    return this.session.commentsOf(this.component.id, this.rowId);
  }
  get defaultLabel(): string {
    return DEFAULT_LABELS[this.component.type] ?? 'Campo sin título';
  }
  get align(): string | null {
    const align = this.component.style?.align;
    return align === 'center' || align === 'right' ? align : null;
  }
  get options(): FormOption[] {
    return optionsOf(this.component);
  }
  get attachments(): FormAttachment[] {
    return this.session.attachmentsOf(this.component.id, this.rowId);
  }
  get fileHint(): string {
    const maximum = propInt(this.component, 'maxFiles', 5);
    return propText(this.component, 'instructions') ?? `Hasta ${maximum} ${maximum === 1 ? 'archivo' : 'archivos'}`;
  }
  get dateMin(): string | null {
    return dateLimit(this.component, 'min', this.session.today);
  }
  get dateMax(): string | null {
    return dateLimit(this.component, 'max', this.session.today);
  }
  get callout(): { box: string; icon: string } {
    switch (propText(this.component, 'tone') ?? 'info') {
      case 'warning': return { box: 'rq-box rq-box--butter', icon: 'warning-outline' };
      case 'danger': return { box: 'rq-box rq-box--rose', icon: 'alert-circle-outline' };
      case 'success': return { box: 'rq-box rq-box--mint', icon: 'checkmark-circle-outline' };
      default: return { box: 'rq-box rq-box--sky', icon: 'information-circle-outline' };
    }
  }

  label(fallback: string): string {
    return nonEmpty(this.component.label) ?? fallback;
  }
  text(name: string): string | null {
    return propText(this.component, name);
  }
  int(name: string, fallback: number): number {
    return propInt(this.component, name, fallback);
  }
  bool(name: string, fallback: boolean): boolean {
    return propBool(this.component, name, fallback);
  }
  rich(name: string): RichTextDocument | null {
    return propRich(this.component, name);
  }

  // ---------- Texto y números ----------

  private get numeric(): boolean {
    return this.component.type === 'number' || this.component.type === 'currency';
  }
  private get allowsNegative(): boolean {
    return this.component.type === 'currency'
      ? propBool(this.component, 'allowNegative', false)
      : (propNumber(this.component, 'min') ?? -1) < 0;
  }
  get inputType(): string {
    if (this.component.type === 'email') return 'email';
    return this.component.type === 'phone' ? 'tel' : 'text';
  }
  get inputMode(): string | null {
    switch (this.component.type) {
      case 'email': return 'email';
      case 'phone': return 'tel';
      case 'number':
        if (this.allowsNegative) return 'text';
        return propInt(this.component, 'decimals', 0) > 0 ? 'decimal' : 'numeric';
      case 'currency': return this.allowsNegative ? 'text' : 'decimal';
      default: return null;
    }
  }
  get autocomplete(): string | null {
    if (this.component.type === 'email') return 'email';
    return this.component.type === 'phone' ? 'tel' : 'off';
  }

  private change(value: JsonValue): void {
    this.session.change(this.component.id, this.rowId, value);
  }

  setText(value: string): void {
    if (value !== this.textValue) this.change(value);
  }

  onTextInput(input: HTMLInputElement): void {
    if (!this.numeric) return this.setText(input.value);
    // Los números viajan como texto con punto decimal ("1250.50")
    const clean = input.value.replace(/,/g, '.').replace(/[^0-9.\-]/g, '');
    if (clean !== input.value) input.value = clean;
    this.setText(clean);
  }

  blur(): void {
    const current = this.textValue;
    if (this.component.type === 'phone' && current) {
      const normalized = normalizePhone(current, propText(this.component, 'defaultCountry') ?? 'US');
      if (normalized && normalized !== current) this.change(normalized);
    }
    this.session.saveSoon();
  }

  // ---------- Opciones ----------

  /** Selección que se guarda enseguida (fecha, select, radio). */
  setChoice(value: string): void {
    if (value !== this.textValue) this.change(value);
    this.session.saveSoon();
  }

  private get chosen(): string[] {
    return (asList(this.value) ?? []).filter((item): item is string => typeof item === 'string');
  }
  isChosen(option: FormOption): boolean {
    return this.chosen.includes(option.value);
  }
  toggleOption(option: FormOption): void {
    const chosen = this.chosen;
    this.change(chosen.includes(option.value) ? chosen.filter((item) => item !== option.value) : [...chosen, option.value]);
    this.session.saveSoon();
  }

  setBool(value: boolean): void {
    this.change(value);
    this.session.saveSoon();
  }

  toggleCheckbox(): void {
    this.setBool(asBool(this.value) !== true);
  }

  // ---------- Dirección ----------

  part(name: string): string {
    return asText(asObject(this.value)?.[name]) ?? '';
  }

  setPart(name: string, raw: string): void {
    if (raw === this.part(name)) return;
    const next: JsonObject = { ...(asObject(this.value) ?? {}), country: 'US' };
    next[name] = name === 'state' ? raw.toUpperCase().slice(0, 2) : raw;
    this.change(next);
  }

  // ---------- Identificación fiscal ----------

  get kinds(): string[] {
    return taxIdKinds(this.component);
  }
  get taxKind(): string {
    const chosen = this.chosenKind();
    return chosen && this.kinds.includes(chosen) ? chosen : this.kinds[0] ?? 'ssn';
  }
  get last4(): string {
    return asText(asObject(this.value)?.['last4']) ?? '';
  }
  get masked(): string | null {
    const saved = asObject(this.value);
    const last4 = asText(saved?.['last4']);
    const kind = asText(saved?.['kind']);
    return last4 !== null && kind !== null ? maskTaxId(last4, kind) : null;
  }

  keepSaved(): void {
    this.entry.set('');
    this.showing.set(false);
    this.replacing.set(false);
  }

  async protect(): Promise<void> {
    const typed = this.entry();
    if (!typed || this.protecting()) return;
    // El valor en claro sale del campo antes de viajar
    this.entry.set('');
    this.showing.set(false);
    this.protecting.set(true);
    const done = await this.session.secureTaxId(typed, this.taxKind, this.component.id, this.rowId);
    this.protecting.set(false);
    if (done) this.replacing.set(false);
  }
}
