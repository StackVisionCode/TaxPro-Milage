import {
  FormAnswers,
  FormAttachment,
  FormComponent,
  FormCondition,
  FormDefinition,
  FormIssue,
  FormOption,
  FormSection,
  JsonObject,
  JsonValue,
  RepeaterRow,
  RichTextDocument,
  RichTextInline,
} from './requests.model';
import { keyToUtc, mediumDate, todayKey } from './requests.logic';

// Motor de formularios: visibilidad, condiciones, validación de respuestas y formatos.
// Espejo de `MotorFormulario.swift` (iPhone) y de `shared/data-collection/engine` (portal web).
// El servidor vuelve a validar siempre; esto solo adelanta los errores a la pantalla.

/** `DEFAULT_DATA_COLLECTION_LIMITS`. */
export const MAX_REPEATER_ROWS = 50;
export const MAX_FILES_PER_FIELD = 20;

// ---------- Lectura de JSON ----------

type Maybe = JsonValue | undefined;

export const asText = (value: Maybe): string | null => (typeof value === 'string' ? value : null);
export const asBool = (value: Maybe): boolean | null => (typeof value === 'boolean' ? value : null);
export const asNumber = (value: Maybe): number | null => (typeof value === 'number' ? value : null);
export const asList = (value: Maybe): JsonValue[] | null => (Array.isArray(value) ? value : null);
export const asObject = (value: Maybe): JsonObject | null =>
  value !== null && typeof value === 'object' && !Array.isArray(value) ? value : null;
const isNull = (value: Maybe): boolean => value === null || value === undefined;

/** Igualdad estructural de dos valores JSON (el orden de las claves no cuenta). */
export function jsonEqual(a: Maybe, b: Maybe): boolean {
  if (a === b) return true;
  if (a === undefined || b === undefined || a === null || b === null) return false;
  if (typeof a !== 'object' || typeof b !== 'object') return false;
  if (Array.isArray(a) || Array.isArray(b)) {
    if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
    return a.every((item, index) => jsonEqual(item, b[index]));
  }
  const keysA = Object.keys(a);
  const keysB = Object.keys(b);
  if (keysA.length !== keysB.length) return false;
  return keysA.every((key) => Object.prototype.hasOwnProperty.call(b, key) && jsonEqual(a[key], b[key]));
}

export function answersEqual(a: FormAnswers, b: FormAnswers): boolean {
  return a.schemaVersion === b.schemaVersion && jsonEqual(a.values, b.values);
}

/** nil si el texto está vacío o solo tiene espacios. */
export function nonEmpty(value: string | null | undefined): string | null {
  return value && value.trim() ? value : null;
}

// ---------- Componentes ----------

const INPUT_TYPES = [
  'text', 'textarea', 'number', 'currency', 'date', 'email', 'phone', 'select', 'radio',
  'checkboxGroup', 'yesNo', 'checkbox', 'file', 'address', 'taxId',
];
const TEXT_SHAPED = ['text', 'textarea', 'number', 'currency', 'date', 'email', 'phone', 'select', 'radio'];

/** Los 15 tipos que guardan una respuesta; el resto son de diseño o de cumplimiento. */
export const isInput = (component: FormComponent): boolean => INPUT_TYPES.includes(component.type);

export const propText = (component: FormComponent, name: string): string | null => asText(component.props?.[name]);
export const propNumber = (component: FormComponent, name: string): number | null => asNumber(component.props?.[name]);
export function propInt(component: FormComponent, name: string, fallback: number): number {
  const value = asNumber(component.props?.[name]);
  return value !== null && Number.isInteger(value) && Math.abs(value) <= 2_147_483_647 ? value : fallback;
}
export const propBool = (component: FormComponent, name: string, fallback: boolean): boolean =>
  asBool(component.props?.[name]) ?? fallback;
export function propRich(component: FormComponent, name: string): RichTextDocument | null {
  const value = asObject(component.props?.[name]);
  return value ? (value as unknown as RichTextDocument) : null;
}

/** `options` de select, radio y checkboxGroup. */
export function optionsOf(component: FormComponent): FormOption[] {
  const options: FormOption[] = [];
  for (const raw of asList(component.props?.['options']) ?? []) {
    const option = asObject(raw);
    const value = asText(option?.['value']);
    const label = asText(option?.['label']);
    if (value !== null && label !== null) options.push({ value, label });
  }
  return options;
}

function optionValues(component: FormComponent): string[] {
  const values: string[] = [];
  for (const raw of asList(component.props?.['options']) ?? []) {
    const value = asText(asObject(raw)?.['value']);
    if (value !== null) values.push(value);
  }
  return values;
}

/** Tipos de identificación fiscal que admite un campo `taxId` (por defecto SSN e ITIN). */
export function taxIdKinds(component: FormComponent): string[] {
  const configured = (asList(component.props?.['kinds']) ?? [])
    .map((kind) => asText(kind))
    .filter((kind): kind is string => kind !== null && ['ssn', 'itin', 'ein'].includes(kind));
  return configured.length ? configured : ['ssn', 'itin'];
}

/** Límite `min` / `max` de un campo de fecha; `today` es el día de la oficina. */
export function dateLimit(component: FormComponent, name: string, today: string): string | null {
  const value = propText(component, name);
  if (value === null) return null;
  if (value === 'today') return today;
  return isIsoDate(value) ? value : null;
}

// ---------- Índice y visibilidad ----------

interface ComponentContext {
  component: FormComponent;
  section: FormSection;
  /** Sección repetidora a la que pertenece, o null. */
  repeaterId: string | null;
}

export class FormIndex {
  readonly components = new Map<string, ComponentContext>();
  readonly sections = new Map<string, FormSection>();

  constructor(definition: FormDefinition) {
    for (const page of definition.pages ?? []) {
      for (const section of page.sections ?? []) {
        if (!this.sections.has(section.id)) this.sections.set(section.id, section);
        for (const component of section.components ?? []) {
          if (!this.components.has(component.id)) {
            this.components.set(component.id, { component, section, repeaterId: section.repeat ? section.id : null });
          }
        }
      }
    }
  }
}

/** Qué páginas, secciones y componentes se ven con las respuestas actuales. */
export class VisibilityMap {
  private visible = new Set<string>();
  private rows = new Map<string, boolean>();
  private counts = new Map<string, number>();

  isVisible(id: string): boolean {
    return this.visible.has(id);
  }
  isVisibleInRow(componentId: string, rowId: string): boolean {
    return this.rows.get(`${componentId}\u0000${rowId}`) === true;
  }
  rowCount(sectionId: string, answers: FormAnswers): number {
    if (!this.isVisible(sectionId)) return 0;
    return this.counts.get(sectionId) ?? readRows(answers, sectionId).length;
  }
  mark(id: string): void {
    this.visible.add(id);
  }
  setRow(componentId: string, rowId: string, visible: boolean): void {
    this.rows.set(`${componentId}\u0000${rowId}`, visible);
  }
  setCount(sectionId: string, count: number): void {
    this.counts.set(sectionId, count);
  }
}

export function computeVisibility(definition: FormDefinition, answers: FormAnswers): VisibilityMap {
  const index = new FormIndex(definition);
  const map = new VisibilityMap();
  for (const page of definition.pages ?? []) {
    if (!meets(page.visibleWhen, answers, index, map, null)) continue;
    map.mark(page.id);
    for (const section of page.sections ?? []) {
      if (!meets(section.visibleWhen, answers, index, map, null)) continue;
      map.mark(section.id);
      if (!section.repeat) {
        for (const component of section.components ?? []) {
          if (meets(component.visibleWhen, answers, index, map, null)) map.mark(component.id);
        }
        continue;
      }
      const all = readRows(answers, section.id);
      map.setCount(section.id, all.length);
      for (const row of all.slice(0, Math.min(section.repeat.maxRows, MAX_REPEATER_ROWS))) {
        for (const component of section.components ?? []) {
          const visible = meets(component.visibleWhen, answers, index, map, row);
          map.setRow(component.id, row.rowId, visible);
          if (visible) map.mark(component.id);
        }
      }
    }
  }
  return map;
}

/** `readRows`. */
export function readRows(answers: FormAnswers, sectionId: string): RepeaterRow[] {
  const list = asList(asObject(answers.values[sectionId])?.['rows']);
  if (!list) return [];
  const rows: RepeaterRow[] = [];
  for (const raw of list) {
    const row = asObject(raw);
    if (row) rows.push({ rowId: asText(row['rowId']) ?? '', values: asObject(row['values']) ?? {} });
  }
  return rows;
}

export function rowsToJson(rows: RepeaterRow[]): JsonValue {
  return { rows: rows.map((row) => ({ rowId: row.rowId, values: row.values })) };
}

/** `createRowId`: `rw_` + 10 caracteres [a-z0-9]. */
export function newRowId(): string {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  let id = 'rw_';
  for (let index = 0; index < 10; index += 1) id += alphabet[Math.floor(Math.random() * alphabet.length)];
  return id;
}

export function isRequired(
  component: FormComponent,
  definition: FormDefinition,
  answers: FormAnswers,
  visibility: VisibilityMap,
  row: RepeaterRow | null,
): boolean {
  if (component.required === true) return true;
  if (!component.requiredWhen) return false;
  return meets(component.requiredWhen, answers, new FormIndex(definition), visibility, row);
}

// ---------- Condiciones ----------

/** `evaluateCondition`. */
export function meets(
  condition: FormCondition | null | undefined,
  answers: FormAnswers,
  index: FormIndex,
  visibility: VisibilityMap,
  row: RepeaterRow | null,
): boolean {
  if (!condition) return true;
  if (condition.all) return condition.all.every((item) => meets(item, answers, index, visibility, row));
  if (condition.any) return condition.any.some((item) => meets(item, answers, index, visibility, row));
  if (condition.not) return !meets(condition.not, answers, index, visibility, row);
  if (condition.rows) {
    const count = visibility.rowCount(condition.rows, answers);
    const expected = asNumber(condition.value);
    if (expected === null || !Number.isInteger(expected)) return false;
    switch (condition.op) {
      case 'countGte': return count >= expected;
      case 'countLte': return count <= expected;
      case 'countEquals': return count === expected;
      default: return false;
    }
  }
  const target = condition.field ? index.components.get(condition.field) : undefined;
  if (!condition.field || !target) return false;
  const type = target.component.type;
  const visible = target.repeaterId === null
    ? visibility.isVisible(condition.field)
    : row !== null && visibility.isVisibleInRow(condition.field, row.rowId);
  const value: Maybe = visible
    ? target.repeaterId === null ? answers.values[condition.field] : row?.values[condition.field]
    : undefined;
  const answered = isAnswered(value, type);
  switch (condition.op) {
    case 'isAnswered': return answered;
    case 'isNotAnswered': return !answered;
    case 'isTrue': return answered && asBool(value) === true;
    case 'isFalse': return answered && asBool(value) === false;
    default: break;
  }
  if (!answered) return false;
  const compared = compare(value, condition.value, type);
  switch (condition.op) {
    case 'equals': return compared === 0;
    case 'notEquals': return compared !== null && compared !== 0;
    case 'gt': return (compared ?? 0) > 0;
    case 'gte': return compared !== null && compared >= 0;
    case 'lt': return (compared ?? 0) < 0;
    case 'lte': return compared !== null && compared <= 0;
    case 'in': return (asList(condition.value) ?? []).some((candidate) => compare(value, candidate, type) === 0);
    case 'notIn': {
      const candidates = asList(condition.value);
      if (!candidates) return false;
      return candidates.every((candidate) => {
        const result = compare(value, candidate, type);
        return result !== null && result !== 0;
      });
    }
    case 'contains': return contains(value, condition.value) === true;
    case 'notContains': return contains(value, condition.value) === false;
    default: return false;
  }
}

/** `isAnswered`. */
export function isAnswered(value: Maybe, type: string): boolean {
  if (isNull(value)) return false;
  if (TEXT_SHAPED.includes(type)) return (asText(value) ?? '').trim() !== '';
  if (type === 'checkboxGroup' || type === 'file') return (asList(value) ?? []).length > 0;
  if (type === 'yesNo' || type === 'checkbox') return asBool(value) !== null;
  if (type === 'address' || type === 'taxId') return asObject(value) !== null;
  return false;
}

/** Comparación por unidades UTF-16, como `StringComparison.Ordinal` de .NET. */
function ordinal(a: string, b: string): number {
  return a === b ? 0 : a < b ? -1 : 1;
}

function compare(left: Maybe, right: Maybe, type: string): number | null {
  if (type === 'number' || type === 'currency') {
    const number = plainNumber(asText(left));
    const other = asNumber(right);
    if (number === null || other === null || !Number.isFinite(other)) return null;
    return number === other ? 0 : number > other ? 1 : -1;
  }
  const a = asText(left);
  const b = asText(right);
  if (type === 'date') return a !== null && b !== null && isIsoDate(a) && isIsoDate(b) ? ordinal(a, b) : null;
  if (a !== null && b !== null) return type === 'email' ? ordinal(a.toUpperCase(), b.toUpperCase()) : ordinal(a, b);
  const boolA = asBool(left);
  const boolB = asBool(right);
  if (boolA !== null && boolB !== null) return boolA === boolB ? 0 : 1;
  return null;
}

function contains(value: Maybe, expected: Maybe): boolean | null {
  const list = asList(value);
  const text = asText(expected);
  if (!list || text === null) return null;
  if (list.some((item) => typeof item !== 'string')) return null;
  return list.includes(text);
}

// ---------- Validación ----------

function issue(code: string, path: string, componentId: string | null = null, rowId: string | null = null): FormIssue {
  return { code, path, componentId, rowId, message: issueMessage(code) };
}

/** La misma incidencia con el texto en español (el servidor lo manda en inglés). */
export function translateIssue(raw: FormIssue): FormIssue {
  return issue(raw.code ?? '', raw.path ?? '', raw.componentId ?? null, raw.rowId ?? null);
}

/**
 * `validateAnswers` en modo `submit`. Con `pageId` solo revisa esa página (botón Continuar del asistente).
 * `zone`: zona de la oficina, para el "hoy" de los límites de fecha; sin ella, el día UTC.
 */
export function validateAnswers(
  definition: FormDefinition,
  answers: FormAnswers,
  pageId: string | null = null,
  zone: string | null = null,
): FormIssue[] {
  const visibility = computeVisibility(definition, answers);
  const index = new FormIndex(definition);
  const today = todayKey(zone ?? 'UTC');
  const issues: FormIssue[] = [];
  for (const page of definition.pages ?? []) {
    if (pageId !== null && page.id !== pageId) continue;
    if (!visibility.isVisible(page.id)) continue;
    for (const section of page.sections ?? []) {
      if (!visibility.isVisible(section.id)) continue;
      if (!section.repeat) {
        for (const component of section.components ?? []) {
          if (!isInput(component) || !visibility.isVisible(component.id)) continue;
          validateOne(component, answers.values[component.id], `/values/${component.id}`, answers, index, visibility, null, today, issues);
        }
        continue;
      }
      const raw = answers.values[section.id];
      if (isNull(raw)) {
        if (section.repeat.minRows > 0) issues.push(issue('answer.rows_below_min', `/values/${section.id}`));
        continue;
      }
      if (!asList(asObject(raw)?.['rows'])) {
        issues.push(issue('answer.type_mismatch', `/values/${section.id}`));
        continue;
      }
      const all = readRows(answers, section.id);
      const maximum = Math.min(section.repeat.maxRows, MAX_REPEATER_ROWS);
      if (all.length > maximum) issues.push(issue('answer.rows_above_max', `/values/${section.id}/rows`));
      if (all.length < section.repeat.minRows) issues.push(issue('answer.rows_below_min', `/values/${section.id}/rows`));
      all.slice(0, maximum).forEach((row, position) => {
        for (const component of section.components ?? []) {
          if (!isInput(component) || !visibility.isVisibleInRow(component.id, row.rowId)) continue;
          validateOne(
            component, row.values[component.id], `/values/${section.id}/rows/${position}/values/${component.id}`,
            answers, index, visibility, row, today, issues,
          );
        }
      });
    }
  }
  return issues;
}

function shapeMatches(type: string, value: JsonValue): boolean {
  if (TEXT_SHAPED.includes(type)) return typeof value === 'string';
  if (type === 'checkboxGroup' || type === 'file') return Array.isArray(value);
  if (type === 'yesNo' || type === 'checkbox') return typeof value === 'boolean';
  if (type === 'address' || type === 'taxId') return asObject(value) !== null;
  return false;
}

function validateOne(
  component: FormComponent,
  value: Maybe,
  path: string,
  answers: FormAnswers,
  index: FormIndex,
  visibility: VisibilityMap,
  row: RepeaterRow | null,
  today: string,
  issues: FormIssue[],
): void {
  const add = (code: string, suffix = '') => {
    issues.push(issue(code, path + suffix, component.id, row?.rowId ?? null));
  };
  if (value !== undefined && value !== null && !shapeMatches(component.type, value)) return add('answer.type_mismatch');
  const answered = isAnswered(value, component.type);
  const required = component.required === true
    || (!!component.requiredWhen && meets(component.requiredWhen, answers, index, visibility, row));
  if (required && !answered) return add('answer.required');
  if (!answered || value === undefined) return;

  switch (component.type) {
    case 'text':
    case 'textarea': {
      const multiline = component.type === 'textarea';
      const text = (asText(value) ?? '').trim();
      const maximum = propInt(component, 'maxLength', multiline ? 2_000 : 200);
      const minimum = multiline ? 0 : propInt(component, 'minLength', 0);
      if (text.length < minimum) add('answer.too_short');
      if (text.length > maximum) add('answer.too_long');
      for (let position = 0; position < text.length; position += 1) {
        const code = text.charCodeAt(position);
        if (code < 32 && (!multiline || (code !== 13 && code !== 10 && code !== 9))) {
          add('answer.type_mismatch');
          break;
        }
      }
      if (looksLikeTaxIdentifier(text)) add('answer.looks_like_tax_identifier');
      if (looksLikeCardNumber(text)) add('answer.looks_like_card_number');
      return;
    }
    case 'number':
    case 'currency': {
      const currency = component.type === 'currency';
      const text = asText(value) ?? '';
      const pattern = currency ? /^-?[0-9]{1,13}(\.[0-9]{1,2})?$/ : /^-?[0-9]{1,15}(\.[0-9]{1,6})?$/;
      const number = plainNumber(text);
      if (!pattern.test(text) || number === null) return add('answer.type_mismatch');
      const dot = text.indexOf('.');
      const decimals = dot >= 0 ? text.length - dot - 1 : 0;
      if (decimals > (currency ? 2 : propInt(component, 'decimals', 0))) add('answer.too_many_decimals');
      const minimum = propNumber(component, 'min') ?? (currency ? 0 : null);
      const maximum = propNumber(component, 'max');
      if (currency && number < 0 && !propBool(component, 'allowNegative', false)) add('answer.out_of_range');
      if ((minimum !== null && number < minimum) || (maximum !== null && number > maximum)) add('answer.out_of_range');
      return;
    }
    case 'date': {
      const text = asText(value);
      if (text === null || !isIsoDate(text)) return add('answer.invalid_date');
      const minimum = dateLimit(component, 'min', today);
      const maximum = dateLimit(component, 'max', today);
      if ((minimum !== null && text < minimum) || (maximum !== null && text > maximum)) add('answer.out_of_range');
      return;
    }
    case 'email':
      if (!isValidEmail((asText(value) ?? '').trim().toLowerCase())) add('answer.invalid_email');
      return;
    case 'phone':
      if (!isValidPhone(asText(value) ?? '')) add('answer.invalid_phone');
      return;
    case 'select':
    case 'radio':
      if (!optionValues(component).includes(asText(value) ?? '')) add('answer.invalid_option');
      return;
    case 'checkboxGroup': {
      const list = asList(value) ?? [];
      if (list.some((item) => typeof item !== 'string')) return add('answer.type_mismatch');
      const chosen = list as string[];
      const allowed = optionValues(component);
      if (new Set(chosen).size !== chosen.length || chosen.some((item) => !allowed.includes(item))) {
        add('answer.invalid_option');
      }
      const minimum = propInt(component, 'minSelected', 0);
      const maximum = propInt(component, 'maxSelected', new Set(allowed).size);
      if (chosen.length < minimum || chosen.length > maximum) add('answer.selection_count');
      return;
    }
    case 'yesNo':
      return;
    case 'checkbox':
      if (required && asBool(value) !== true) add('answer.must_be_checked');
      return;
    case 'file':
      if ((asList(value) ?? []).length > Math.min(propInt(component, 'maxFiles', 5), MAX_FILES_PER_FIELD)) {
        add('answer.too_many_files');
      }
      return;
    case 'address': {
      const object = asObject(value) ?? {};
      const part = (name: string): string | null => {
        const text = asText(object[name]);
        return text === null ? null : text.trim();
      };
      const line1 = part('line1');
      const line2 = part('line2');
      const city = part('city');
      const state = part('state');
      const postal = part('postalCode');
      const country = part('country');
      if (!line1 || !city || !state || !postal) add('answer.required');
      if ((line1?.length ?? 0) > 100 || (line2?.length ?? 0) > 100 || (city?.length ?? 0) > 60) add('answer.too_long');
      if (state && !US_STATES.includes(state)) add('answer.invalid_state', '/state');
      if (postal && !isValidPostalCode(postal)) add('answer.invalid_postal_code', '/postalCode');
      if (country !== null && country !== 'US') add('answer.type_mismatch', '/country');
      return;
    }
    case 'taxId': {
      const object = asObject(value) ?? {};
      const valid = asText(object['sensitiveRef']) !== null
        && /^[0-9]{4}$/.test(asText(object['last4']) ?? '')
        && taxIdKinds(component).includes(asText(object['kind']) ?? '');
      if (!valid) add('answer.sensitive_invalid');
      return;
    }
    default:
      add('answer.type_mismatch');
  }
}

/** Texto en español de cada código de incidencia. */
export function issueMessage(code: string): string {
  switch (code) {
    case 'answer.required': return 'Falta una respuesta obligatoria.';
    case 'answer.type_mismatch': return 'La respuesta no coincide con el tipo de campo.';
    case 'answer.looks_like_tax_identifier': return 'Por tu seguridad, escribe identificaciones fiscales solo en el campo dedicado.';
    case 'answer.looks_like_card_number': return 'No se pueden escribir números de tarjeta en los formularios.';
    case 'answer.too_short': return 'La respuesta es demasiado corta.';
    case 'answer.too_long': return 'La respuesta es demasiado larga.';
    case 'answer.too_many_decimals': return 'El número tiene demasiados decimales.';
    case 'answer.out_of_range': return 'El valor está fuera del rango permitido.';
    case 'answer.invalid_date': return 'La fecha no es válida.';
    case 'answer.invalid_email': return 'El correo electrónico no es válido.';
    case 'answer.invalid_phone': return 'El teléfono no es válido. Incluye el código de área.';
    case 'answer.invalid_option': return 'Elige una de las opciones disponibles.';
    case 'answer.selection_count': return 'La cantidad de opciones elegidas no es la permitida.';
    case 'answer.must_be_checked': return 'Debes marcar esta casilla para continuar.';
    case 'answer.too_many_files': return 'Hay demasiados archivos en este campo.';
    case 'answer.invalid_state': return 'El estado no es válido. Usa la abreviatura de dos letras.';
    case 'answer.invalid_postal_code': return 'El código postal no es válido.';
    case 'answer.sensitive_invalid': return 'La identificación fiscal no es válida.';
    case 'answer.rows_below_min': return 'Faltan filas por agregar.';
    case 'answer.rows_above_max': return 'Hay más filas de las permitidas.';
    default: return 'El formulario contiene un valor no válido.';
  }
}

// ---------- Formatos (`formats.ts`) ----------

export const US_STATES = [
  'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'FL', 'GA', 'HI', 'ID', 'IL', 'IN', 'IA', 'KS', 'KY', 'LA', 'ME', 'MD',
  'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', 'NJ', 'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC',
  'SD', 'TN', 'TX', 'UT', 'VT', 'VA', 'WA', 'WV', 'WI', 'WY', 'DC', 'PR', 'GU', 'VI', 'AS', 'MP',
];

export function plainNumber(text: string | null): number | null {
  if (text === null || !/^-?[0-9]+(\.[0-9]+)?$/.test(text)) return null;
  const number = Number(text);
  return Number.isFinite(number) ? number : null;
}

export function isValidEmail(value: string): boolean {
  if (!value.trim() || value.length > 254 || /\s/.test(value)) return false;
  const parts = value.split('@');
  if (parts.length !== 2 || !parts[0]) return false;
  const domain = parts[1];
  return domain.length >= 3 && domain.includes('.') && !value.endsWith('.');
}

export const isValidPhone = (value: string): boolean => /^\+[1-9][0-9]{7,14}$/.test(value);

/** 10 dígitos de EE. UU. pasan a `+1…`; null si no queda en formato E.164. */
export function normalizePhone(value: string, country = 'US'): string | null {
  if (isValidPhone(value)) return value;
  const digits = value.replace(/[^0-9]/g, '');
  const candidate = country === 'US' && digits.length === 10 ? `+1${digits}` : value.startsWith('+') ? `+${digits}` : value;
  return isValidPhone(candidate) ? candidate : null;
}

export const isValidPostalCode = (value: string): boolean => /^[0-9]{5}(-[0-9]{4})?$/.test(value);

export function isIsoDate(value: string | null | undefined): boolean {
  return !!value && /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value) && keyToUtc(value) !== null;
}

function isValidTaxId(value: string, kind: string): boolean {
  if (!/^[0-9]{9}$/.test(value)) return false;
  if (kind === 'ein') return value.slice(0, 2) !== '00';
  if (kind === 'ssn') {
    const area = value.slice(0, 3);
    return area !== '000' && area !== '666' && value[0] !== '9' && value.slice(3, 5) !== '00' && value.slice(5) !== '0000';
  }
  const middle = Number(value.slice(3, 5));
  return value[0] === '9'
    && ((middle >= 50 && middle <= 65) || (middle >= 70 && middle <= 88) || (middle >= 90 && middle <= 92) || (middle >= 94 && middle <= 99));
}

/** 9 dígitos válidos para ese tipo (`ssn`, `itin`, `ein`), sin guiones ni espacios. */
export function normalizeTaxId(value: string, kind: string): string | null {
  const clean = value.replace(/[ -]/g, '');
  return isValidTaxId(clean, kind) ? clean : null;
}

export function maskTaxId(last4: string, kind: string): string {
  return kind === 'ein' ? `••-•••${last4}` : `•••-••-${last4}`;
}

export function looksLikeTaxIdentifier(text: string): boolean {
  if (/(^|[^0-9])([0-9]{3}-[0-9]{2}-[0-9]{4}|[0-9]{2}-[0-9]{7})(?![0-9])/.test(text)) return true;
  const pattern = /(?:^|[^0-9])([0-9]{9})(?![0-9])/g;
  let match = pattern.exec(text);
  while (match) {
    const candidate = match[1];
    if (['ssn', 'itin', 'ein'].some((kind) => isValidTaxId(candidate, kind))) return true;
    match = pattern.exec(text);
  }
  return false;
}

function luhn(digits: string): boolean {
  let sum = 0;
  let alternate = false;
  for (let position = digits.length - 1; position >= 0; position -= 1) {
    let number = digits.charCodeAt(position) - 48;
    if (number < 0 || number > 9) return false;
    if (alternate) {
      number *= 2;
      if (number > 9) number -= 9;
    }
    sum += number;
    alternate = !alternate;
  }
  return sum % 10 === 0;
}

export function looksLikeCardNumber(text: string): boolean {
  for (const found of text.match(/[0-9]+(?:[ -][0-9]+)*/g) ?? []) {
    const blocks = found.split(/[ -]/);
    for (let start = 0; start < blocks.length; start += 1) {
      let digits = '';
      for (let end = start; end < blocks.length && digits.length + blocks[end].length <= 19; end += 1) {
        digits += blocks[end];
        if (digits.length >= 13 && luhn(digits)) return true;
      }
    }
  }
  return false;
}

// ---------- Texto ----------

function inlinePlain(inlines: RichTextInline[] | null | undefined): string {
  return (inlines ?? []).map((inline) => (inline.text ?? '') + inlinePlain(inline.children)).join('');
}

/** `richTextPlainText`. */
export function richTextPlain(document: RichTextDocument | null | undefined): string {
  const parts: string[] = [];
  for (const block of document?.blocks ?? []) {
    parts.push(inlinePlain(block.children));
    for (const item of block.items ?? []) parts.push(inlinePlain(item));
  }
  return parts.filter((part) => part !== '').join(' ');
}

export const NO_ANSWER = 'Sin respuesta';

/** Cómo se lee una respuesta en el paso Revisar y en solo lectura (`dc-answers-view`). */
export function answerText(component: FormComponent, value: Maybe, attachments: FormAttachment[]): string {
  if (isNull(value) || value === '') return NO_ANSWER;
  const options = optionsOf(component);
  const label = (option: string) => options.find((item) => item.value === option)?.label ?? option;
  switch (component.type) {
    case 'yesNo':
    case 'checkbox':
      return asBool(value) === true ? 'Sí' : 'No';
    case 'select':
    case 'radio': {
      const text = asText(value);
      return text === null ? NO_ANSWER : label(text);
    }
    case 'checkboxGroup':
      return nonEmpty((asList(value) ?? []).filter((item): item is string => typeof item === 'string').map(label).join(', ')) ?? NO_ANSWER;
    case 'address': {
      const object = asObject(value) ?? {};
      const parts = ['line1', 'line2', 'city', 'state', 'postalCode']
        .map((name) => nonEmpty(asText(object[name])))
        .filter((part): part is string => part !== null);
      return nonEmpty(parts.join(', ')) ?? NO_ANSWER;
    }
    case 'taxId': {
      const object = asObject(value) ?? {};
      const last4 = asText(object['last4']);
      const kind = asText(object['kind']);
      return last4 !== null && kind !== null ? maskTaxId(last4, kind) : NO_ANSWER;
    }
    case 'file': {
      const count = asList(value)?.length ?? 0;
      return nonEmpty(attachments.map((item) => item.displayName).join(', ')) ?? (count === 1 ? '1 archivo' : `${count} archivos`);
    }
    case 'date':
      return mediumDate(asText(value)) ?? asText(value) ?? NO_ANSWER;
    default:
      if (typeof value === 'string') return value;
      if (typeof value === 'number' || typeof value === 'boolean') return String(value);
      return NO_ANSWER;
  }
}
