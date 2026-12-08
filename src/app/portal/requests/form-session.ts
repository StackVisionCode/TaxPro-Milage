import { computed, signal } from '@angular/core';

import {
  FormAnswers,
  FormAttachment,
  FormComponent,
  FormConsent,
  FormDefinition,
  FormDetail,
  FormFieldComment,
  FormIssue,
  FormPage,
  FormSection,
  JsonObject,
  JsonValue,
  RepeaterRow,
  SubmitOutcome,
} from './requests.model';
import {
  NO_ANSWER,
  VisibilityMap,
  answerText,
  answersEqual,
  asList,
  asObject,
  asText,
  computeVisibility,
  isRequired,
  jsonEqual,
  newRowId,
  nonEmpty,
  readRows,
  rowsToJson,
  translateIssue,
  validateAnswers,
} from './form-engine';
import { httpStatus, todayKey } from './requests.logic';
import { RequestsError, RequestsService } from './requests.service';

export type FormPhase = 'loading' | 'ready' | 'error' | 'denied' | 'submitted';
/** "Todos los cambios guardados", "Cambios por guardar", "Guardando…", "No se pudo guardar", "Revisa los cambios en conflicto". */
export type SaveState = 'saved' | 'pending' | 'saving' | 'error' | 'conflict';
export type StepState = 'attention' | 'done' | 'current' | 'untouched';
export type ConflictChoice = 'local' | 'remote';

/** Una respuesta cambiada aquí y en otro dispositivo: nada se guarda hasta elegir. */
export interface FormConflict {
  id: string;
  label: string;
  local: JsonValue | undefined;
  localText: string;
  remoteText: string;
}
export interface FormUpload {
  id: string;
  name: string;
  scanning: boolean;
  percent: number;
}
export interface FailedUpload {
  id: string;
  componentId: string;
  rowId: string | null;
  file: File;
}

/** Espera antes de guardar tras el último cambio (`debounceMs` del coordinador web). */
const SAVE_DELAY_MS = 5_000;
/** Sondeo del veredicto de los adjuntos: cada 3 s durante 2 min; vencer el plazo no rechaza nada. */
const POLL_PAUSE_MS = 3_000;
const POLL_WINDOW_MS = 120_000;
const REJECTION_REASONS: Record<string, string> = {
  infected: 'el escaneo de seguridad encontró un problema en este archivo',
  blocked_by_policy: 'este archivo va contra nuestra política de contenido',
  scan_failed: 'no pudimos escanear este archivo',
  upload_incomplete: 'la subida no terminó',
};

const pause = (milliseconds: number) => new Promise<void>((resolve) => setTimeout(resolve, milliseconds));
const isKind = (error: unknown, kind: RequestsError['kind']) => error instanceof RequestsError && error.kind === kind;
const EMPTY_ANSWERS: FormAnswers = { schemaVersion: 1, values: {} };

function normalizeAnswers(answers: FormAnswers | null | undefined): FormAnswers {
  return { schemaVersion: answers?.schemaVersion ?? 1, values: answers?.values ?? {} };
}

/** El detalle con las listas que la pantalla recorre siempre presentes. */
function normalizeDetail(detail: FormDetail): FormDetail {
  return {
    ...detail,
    answers: normalizeAnswers(detail.answers),
    attachments: detail.attachments ?? [],
    consents: detail.consents ?? [],
    definition: { ...detail.definition, pages: detail.definition?.pages ?? [] },
  };
}

/**
 * Una sesión de llenado de un formulario: carga, autoguardado, pasos, adjuntos, consentimientos y envío.
 * Port de `SesionFormulario.swift` (iPhone), que a su vez equivale a `customer-form-fill.component.ts` del portal
 * web más la parte de `DraftSaveCoordinator` que aplica a un teléfono: guardado con espera de 5 s, guardado al
 * salir de un campo, fusión de tres vías ante un 409 y conflictos por respuesta.
 */
export class FormSession {
  readonly phase = signal<FormPhase>('loading');
  readonly detail = signal<FormDetail | null>(null);
  readonly answers = signal<FormAnswers>(EMPTY_ANSWERS);
  readonly visibility = signal<VisibilityMap>(new VisibilityMap());
  private readonly pageIndex = signal(0);
  readonly saveState = signal<SaveState>('saved');
  readonly conflicts = signal<FormConflict[]>([]);
  readonly choices = signal<Record<string, ConflictChoice>>({});
  readonly resolvingConflicts = signal(false);
  readonly issues = signal<FormIssue[]>([]);
  readonly uploads = signal<FormUpload[]>([]);
  readonly failed = signal<FailedUpload[]>([]);
  /** El plazo del sondeo venció con archivos aún en escaneo ("Volver a comprobar"). */
  readonly scanStopped = signal(false);
  readonly activeConsent = signal<FormConsent | null>(null);
  readonly recordingConsent = signal(false);
  readonly submitting = signal(false);

  private base: FormAnswers = EMPTY_ANSWERS;
  private rowVersion = '';
  private saveTimer: ReturnType<typeof setTimeout> | null = null;
  private lastOperation: Promise<unknown> = Promise.resolve();
  private pollRun = 0;
  private polling = false;
  private pollDeadline = 0;
  private sources = new Map<string, FailedUpload>();
  private loads = 0;
  private uploadSeq = 0;
  private stopped = false;

  constructor(
    readonly requestId: string,
    private readonly service: RequestsService,
    /** Mensaje pasajero para la pantalla. */
    private readonly notify: (text: string, isError: boolean) => void,
  ) {}

  // ---------- Lectura para la pantalla ----------

  readonly definition = computed<FormDefinition | null>(() => this.detail()?.definition ?? null);
  /** El formulario no admite cambios (enviado, completado, cancelado). */
  readonly readOnly = computed(() => this.detail()?.readOnly ?? true);
  /** Con un conflicto pendiente no se edita. */
  readonly editingLocked = computed(() => this.conflicts().length > 0);
  readonly canEdit = computed(() => !this.readOnly() && !this.editingLocked());
  readonly zone = computed(() => this.detail()?.officeTimeZoneId ?? null);
  readonly isWizard = computed(() => this.definition()?.presentation !== 'singlePage');

  /** Hoy en la oficina (`YYYY-MM-DD`): el mismo día que usa el validador del servidor. */
  get today(): string {
    return todayKey(this.zone() ?? 'UTC');
  }

  readonly visiblePages = computed<FormPage[]>(() => {
    const visibility = this.visibility();
    return (this.definition()?.pages ?? []).filter((page) => visibility.isVisible(page.id));
  });
  /** Índice del paso "Revisar": después de todas las páginas (o de la única, en una sola página). */
  readonly reviewIndex = computed(() => (this.definition() && !this.isWizard() ? 1 : this.visiblePages().length));
  readonly currentIndex = computed(() => Math.min(this.pageIndex(), this.reviewIndex()));
  readonly totalSteps = computed(() => this.reviewIndex() + 1);
  readonly inReview = computed(() => this.currentIndex() >= this.reviewIndex());
  readonly currentPage = computed<FormPage | null>(() =>
    this.inReview() ? null : this.visiblePages()[this.currentIndex()] ?? null,
  );
  readonly stepTitle = computed(() =>
    this.inReview() ? 'Revisar' : nonEmpty(this.currentPage()?.title) ?? `Paso ${this.currentIndex() + 1}`,
  );

  readonly attachments = computed<FormAttachment[]>(() =>
    (this.detail()?.attachments ?? []).filter((item) => item.status !== 'Detached'),
  );
  attachmentsOf(componentId: string, rowId: string | null): FormAttachment[] {
    return this.attachments().filter((item) => item.componentId === componentId && (item.rowId ?? null) === rowId);
  }
  readonly hasPendingFiles = computed(
    () => this.uploads().length > 0 || this.attachments().some((item) => item.status === 'Pending'),
  );
  /** El servidor no acepta el envío con un archivo en revisión de contenido. */
  readonly hasFilesUnderReview = computed(() => this.attachments().some((item) => item.status === 'UnderReview'));
  readonly submitLabel = computed(() =>
    this.hasPendingFiles() ? 'Esperando el escaneo' : this.hasFilesUnderReview() ? 'Esperando la revisión' : 'Enviar a tu oficina',
  );
  readonly submitBlocked = computed(() => this.hasPendingFiles() || this.hasFilesUnderReview() || this.editingLocked());

  readonly comments = computed<FormFieldComment[]>(() => this.detail()?.review?.fieldComments ?? []);
  commentsOf(componentId: string, rowId: string | null): FormFieldComment[] {
    return this.comments().filter((item) => item.componentId === componentId && (item.rowId ?? null) === rowId);
  }
  prefilled(id: string): boolean {
    return this.detail()?.prefilledComponentIds?.includes(id) ?? false;
  }
  issuesOf(componentId: string, rowId: string | null): FormIssue[] {
    return this.issues().filter((item) => item.componentId === componentId && (item.rowId ?? null) === rowId);
  }
  /** Fecha en que ya se aceptó un consentimiento (vale para toda la solicitud). */
  acceptedOn(componentId: string): string | null {
    const consent = (this.detail()?.consents ?? []).find(
      (item) => item.componentId === componentId && item.evidence?.outcome === 'Accepted',
    );
    return consent?.evidence?.recordedAtUtc ?? null;
  }

  /** Copia en PDF lista para descargar (solo en formularios completados). */
  readonly copyFileId = computed<string | null>(() => {
    const detail = this.detail();
    if (!detail || detail.status !== 'Completed' || detail.summary?.pdfStatus !== 'Ready') return null;
    return nonEmpty(detail.summary?.pdfFileId);
  });

  readonly saveLabel = computed(() => {
    switch (this.saveState()) {
      case 'saving': return 'Guardando…';
      case 'pending': return 'Cambios por guardar';
      case 'conflict': return 'Revisa los cambios en conflicto';
      case 'error': return 'No se pudo guardar';
      default: return 'Todos los cambios guardados';
    }
  });

  stepState(page: FormPage, index: number): StepState {
    const commented = new Set(this.comments().map((item) => item.componentId));
    if (page.sections.some((section) => section.components.some((component) => commented.has(component.id)))) {
      return 'attention';
    }
    if (this.currentIndex() > index) return 'done';
    return this.currentIndex() === index ? 'current' : 'untouched';
  }

  /** Requeridos que faltan, con su etiqueta, para el paso Revisar. */
  readonly missingRequired = computed<{ issue: FormIssue; label: string }[]>(() => {
    const definition = this.definition();
    if (!definition || !this.inReview() || this.readOnly()) return [];
    return validateAnswers(definition, this.answers(), null, this.zone())
      .filter((item) => item.code === 'answer.required')
      .map((item) => ({ issue: item, label: this.issueLabel(item) }));
  });

  valueOf(componentId: string, rowId: string | null): JsonValue | undefined {
    const answers = this.answers();
    if (rowId === null) return answers.values[componentId];
    for (const key of Object.keys(answers.values)) {
      const row = readRows(answers, key).find((item) => item.rowId === rowId);
      if (row) return row.values[componentId];
    }
    return undefined;
  }

  rowsOf(sectionId: string): RepeaterRow[] {
    return readRows(this.answers(), sectionId);
  }

  requiredNow(component: FormComponent, row: RepeaterRow | null): boolean {
    const definition = this.definition();
    return definition ? isRequired(component, definition, this.answers(), this.visibility(), row) : false;
  }

  attachmentStatusText(attachment: FormAttachment): string {
    switch (attachment.status) {
      case 'Pending':
        return this.scanStopped() ? 'Sigue en escaneo. Puede tardar unos minutos.' : 'Escaneando…';
      case 'Available':
        return 'Listo';
      case 'UnderReview':
        return 'En revisión según nuestra política de contenido. Podrás enviar el formulario cuando se apruebe, o quítalo y sube otro archivo.';
      default: {
        const reason = REJECTION_REASONS[attachment.rejectionCode ?? ''] ?? 'no pudimos verificar este archivo';
        return `No se pudo aceptar: ${reason}. Quítalo e inténtalo de nuevo.`;
      }
    }
  }

  // ---------- Carga ----------

  async load(): Promise<void> {
    this.loads += 1;
    const turn = this.loads;
    this.phase.set('loading');
    try {
      const fresh = normalizeDetail(await this.service.formDetail(this.requestId));
      if (!fresh.readOnly) fresh.rowVersion = await this.service.openForm(this.requestId);
      if (turn !== this.loads || this.stopped) return;
      this.install(fresh);
      this.activeConsent.set(this.entryConsentPending());
      this.phase.set('ready');
    } catch (error) {
      if (turn !== this.loads) return;
      this.phase.set(httpStatus(error) === 403 ? 'denied' : 'error');
    }
  }

  private install(fresh: FormDetail): void {
    this.cancelTimer();
    this.pollRun += 1;
    this.polling = false;
    this.detail.set(fresh);
    this.base = fresh.answers;
    this.rowVersion = fresh.rowVersion;
    this.fix(fresh.answers);
    this.conflicts.set([]);
    this.choices.set({});
    this.issues.set([]);
    this.saveState.set('saved');
    this.pageIndex.set(Math.min(this.pageIndex(), this.reviewIndex()));
    if (fresh.readOnly) return;
    this.reconcileFiles();
    if (this.pendingIds().length) this.ensurePolling();
  }

  private fix(next: FormAnswers): void {
    this.answers.set(next);
    const definition = this.definition();
    if (definition) this.visibility.set(computeVisibility(definition, next));
  }

  private get dirty(): boolean {
    return !answersEqual(this.answers(), this.base);
  }

  private cancelTimer(): void {
    if (this.saveTimer) clearTimeout(this.saveTimer);
    this.saveTimer = null;
  }

  /** Al cerrar la pantalla: corta el sondeo e intenta el último guardado. */
  stop(): void {
    this.stopped = true;
    this.pollRun += 1;
    this.polling = false;
    this.cancelTimer();
    if (this.canEdit() && this.dirty) void this.flush().catch(() => undefined);
  }

  // ---------- Respuestas ----------

  /** Cambia una respuesta (campo suelto o de una fila de repetidor). Devuelve false si ahora no se puede editar. */
  change(componentId: string, rowId: string | null, value: JsonValue): boolean {
    if (!this.canEdit()) return false;
    const current = this.answers();
    const values: JsonObject = { ...current.values };
    if (rowId !== null) {
      const sectionId = this.sectionOfRow(rowId);
      if (sectionId === null) return false;
      const rows = readRows(current, sectionId).map((row) =>
        row.rowId === rowId ? { rowId, values: { ...row.values, [componentId]: value } } : row,
      );
      values[sectionId] = rowsToJson(rows);
    } else {
      values[componentId] = value;
    }
    this.apply({ schemaVersion: current.schemaVersion, values });
    return true;
  }

  addRow(section: FormSection): void {
    if (!this.canEdit() || !section.repeat) return;
    const rows = this.rowsOf(section.id);
    if (rows.length >= section.repeat.maxRows) return;
    const current = this.answers();
    this.apply({
      schemaVersion: current.schemaVersion,
      values: { ...current.values, [section.id]: rowsToJson([...rows, { rowId: newRowId(), values: {} }]) },
    });
  }

  removeRow(rowId: string, section: FormSection): void {
    if (!this.canEdit()) return;
    const current = this.answers();
    const rows = this.rowsOf(section.id).filter((row) => row.rowId !== rowId);
    this.apply({ schemaVersion: current.schemaVersion, values: { ...current.values, [section.id]: rowsToJson(rows) } });
  }

  private sectionOfRow(rowId: string): string | null {
    const answers = this.answers();
    return Object.keys(answers.values).find((key) => readRows(answers, key).some((row) => row.rowId === rowId)) ?? null;
  }

  private apply(next: FormAnswers): void {
    this.fix(next);
    // Como el renderer web: al cambiar una respuesta se limpian los errores de la validación local
    this.issues.set([]);
    this.pageIndex.set(Math.min(this.pageIndex(), this.reviewIndex()));
    if (this.dirty) {
      this.saveState.set('pending');
      this.scheduleSave();
    }
  }

  // ---------- Autoguardado ----------

  private scheduleSave(): void {
    this.cancelTimer();
    this.saveTimer = setTimeout(() => void this.flush().catch(() => undefined), SAVE_DELAY_MS);
  }

  /** Al salir de un campo: guarda ya, sin esperar los 5 s. */
  saveSoon(): void {
    if (this.canEdit() && this.dirty) void this.flush().catch(() => undefined);
  }

  /** Botón "Reintentar" de "No se pudo guardar". */
  retrySave(): void {
    void this.flush().catch(() => this.notify('No pudimos guardar tus últimos cambios. Inténtalo de nuevo.', true));
  }

  /** Operaciones contra el servidor de una en una: un guardado nunca se cruza con un registro de adjunto o un envío. */
  private serial<T>(operation: () => Promise<T>): Promise<T> {
    const run = this.lastOperation.then(operation);
    this.lastOperation = run.then(
      () => undefined,
      () => undefined,
    );
    return run;
  }

  /** Guarda lo pendiente y espera a que termine. Sin nada que guardar (o en solo lectura) vuelve enseguida. */
  async flush(): Promise<void> {
    this.cancelTimer();
    if (this.readOnly()) return;
    if (this.conflicts().length) throw new RequestsError('pendingConflict', 'Elige qué versión conservar.');
    await this.serial(() => this.savePending());
  }

  private async savePending(): Promise<void> {
    let rereads = 0;
    while (this.dirty) {
      if (this.conflicts().length) throw new RequestsError('pendingConflict', 'Elige qué versión conservar.');
      const snapshot = this.answers();
      this.saveState.set('saving');
      try {
        const outcome = await this.service.saveDraft(this.requestId, snapshot, this.rowVersion);
        if (!outcome.saved || !outcome.rowVersion) {
          this.issues.set((outcome.issues ?? []).map(translateIssue));
          throw new RequestsError('validation', 'Revisa tus respuestas.');
        }
        this.base = snapshot;
        this.rowVersion = outcome.rowVersion;
      } catch (error) {
        if (isKind(error, 'conflict')) {
          rereads += 1;
          let remote: FormDetail | null = null;
          if (rereads <= 3) remote = await this.service.formDetail(this.requestId).catch(() => null);
          if (!remote) {
            this.saveState.set('error');
            throw error;
          }
          this.adopt(remote);
          if (this.conflicts().length) throw new RequestsError('pendingConflict', 'Elige qué versión conservar.');
          continue;
        }
        if (isKind(error, 'notEditable')) {
          this.saveState.set('error');
          this.handleNotEditable();
          throw error;
        }
        this.saveState.set(this.conflicts().length ? 'conflict' : 'error');
        throw error;
      }
    }
    this.saveState.set('saved');
  }

  /**
   * Adopta lo que tiene el servidor. Fusión de tres vías por respuesta: lo cambiado solo aquí se conserva,
   * lo cambiado solo allá se toma, y lo cambiado en ambos lados con valores distintos queda como conflicto.
   */
  private adopt(raw: FormDetail): void {
    const remote = normalizeDetail(raw);
    this.applyDetail(remote);
    if (remote.readOnly) {
      this.base = remote.answers;
      this.rowVersion = remote.rowVersion;
      this.fix(remote.answers);
      this.conflicts.set([]);
      this.saveState.set('saved');
      return;
    }
    const local = this.answers().values;
    const previous = this.base.values;
    const theirs = remote.answers.values;
    const merged: JsonObject = { ...theirs };
    const found: FormConflict[] = [];
    const keys = Array.from(new Set([...Object.keys(local), ...Object.keys(previous), ...Object.keys(theirs)])).sort();
    for (const key of keys) {
      if (jsonEqual(local[key], previous[key])) continue;
      if (!jsonEqual(theirs[key], previous[key]) && !jsonEqual(theirs[key], local[key])) {
        found.push({
          id: key,
          label: this.keyLabel(key),
          local: local[key],
          localText: this.keyText(key, local[key]),
          remoteText: this.keyText(key, theirs[key]),
        });
        continue;
      }
      if (local[key] === undefined) delete merged[key];
      else merged[key] = local[key];
    }
    this.base = remote.answers;
    this.rowVersion = remote.rowVersion;
    this.fix({ schemaVersion: remote.answers.schemaVersion, values: merged });
    this.conflicts.set(found);
    const kept: Record<string, ConflictChoice> = {};
    for (const conflict of found) {
      const choice = this.choices()[conflict.id];
      if (choice) kept[conflict.id] = choice;
    }
    this.choices.set(kept);
    if (found.length) this.saveState.set('conflict');
    else if (this.dirty) this.saveState.set('pending');
  }

  choose(conflictId: string, choice: ConflictChoice): void {
    this.choices.set({ ...this.choices(), [conflictId]: choice });
  }
  readonly conflictsChosen = computed(() => this.conflicts().every((conflict) => !!this.choices()[conflict.id]));

  async resolveConflicts(): Promise<void> {
    if (!this.conflicts().length || !this.conflictsChosen() || this.resolvingConflicts()) return;
    this.resolvingConflicts.set(true);
    try {
      const current = this.answers();
      const values: JsonObject = { ...current.values };
      for (const conflict of this.conflicts()) {
        if (this.choices()[conflict.id] !== 'local') continue;
        if (conflict.local === undefined) delete values[conflict.id];
        else values[conflict.id] = conflict.local;
      }
      this.conflicts.set([]);
      this.choices.set({});
      this.fix({ schemaVersion: current.schemaVersion, values });
      this.saveState.set(this.dirty ? 'pending' : 'saved');
      try {
        await this.flush();
        this.notify('Tus elecciones se guardaron.', false);
      } catch (error) {
        this.notify(
          isKind(error, 'pendingConflict')
            ? 'El formulario cambió otra vez en otro dispositivo. Revisa las diferencias actualizadas.'
            : 'No pudimos guardar tus elecciones. Inténtalo de nuevo.',
          true,
        );
      }
    } finally {
      this.resolvingConflicts.set(false);
    }
  }

  /**
   * Operación de servidor en serie con el guardado (registro, quitar adjunto, identificación, consentimiento).
   * Después se relee el detalle y se adopta; si esa lectura falla, el siguiente guardado lo resuelve con su 409.
   */
  private exclusive<T>(operation: () => Promise<T>): Promise<T> {
    return this.serial(async () => {
      const value = await operation();
      const remote = await this.service.formDetail(this.requestId).catch(() => null);
      if (remote) this.adopt(remote);
      return value;
    });
  }

  private handleNotEditable(): void {
    this.notify('Este formulario ya no se puede editar. Mostramos la versión más reciente.', true);
    void this.load();
  }

  // ---------- Pasos ----------

  /** "Continuar": valida la página (o todo, en una sola página) y avanza. */
  async next(): Promise<void> {
    const definition = this.definition();
    if (!definition || this.inReview()) return;
    const found = validateAnswers(
      definition,
      this.answers(),
      this.isWizard() ? this.currentPage()?.id ?? null : null,
      this.zone(),
    );
    this.issues.set(found);
    if (found.length) return;
    await this.goTo(this.currentIndex() + 1);
  }

  async back(): Promise<void> {
    if (this.currentIndex() <= 0) return;
    this.issues.set([]);
    await this.goTo(this.currentIndex() - 1);
  }

  /** La página cambia cuando el guardado se confirma. */
  async goTo(index: number): Promise<void> {
    try {
      await this.flush();
      this.pageIndex.set(Math.max(0, Math.min(index, this.reviewIndex())));
    } catch (error) {
      this.notify(
        isKind(error, 'pendingConflict')
          ? 'Elige qué versión conservar antes de pasar a otro paso.'
          : 'Guarda tus cambios antes de pasar a otro paso.',
        true,
      );
    }
  }

  async goToPage(pageId: string): Promise<void> {
    const index = this.visiblePages().findIndex((page) => page.id === pageId);
    if (index >= 0) await this.goTo(index);
  }

  /** Lleva a la página del campo con el problema. Devuelve el ancla del campo para desplazarse a él. */
  async goToIssue(issue: FormIssue): Promise<string | null> {
    if (!issue.componentId) return null;
    const index = this.isWizard() ? this.pageIndexOf(issue.componentId) : 0;
    if (index === null) return null;
    if (index !== this.currentIndex()) await this.goTo(index);
    return FormSession.anchor(issue.componentId, issue.rowId ?? null);
  }

  static anchor(componentId: string, rowId: string | null): string {
    return `campo-${componentId}-${rowId ?? 'raiz'}`;
  }

  private pageIndexOf(id: string): number | null {
    const index = this.visiblePages().findIndex((page) =>
      page.sections.some((section) => section.id === id || section.components.some((component) => component.id === id)),
    );
    return index >= 0 ? index : null;
  }

  /** "Guardar y salir": true si se puede cerrar la pantalla sin perder nada. */
  async saveToLeave(): Promise<boolean> {
    if (this.readOnly() || this.phase() !== 'ready') return true;
    if (!this.conflicts().length && !this.dirty) return true;
    try {
      await this.flush();
      return !this.dirty;
    } catch {
      return false;
    }
  }

  // ---------- Adjuntos ----------

  private pendingIds(): string[] {
    return (this.detail()?.attachments ?? []).filter((item) => item.status === 'Pending').map((item) => item.id);
  }

  async upload(files: File[], componentId: string, rowId: string | null): Promise<void> {
    if (!this.canEdit()) {
      this.notify('Podrás agregar archivos cuando el formulario se pueda editar.', true);
      return;
    }
    // Se suben en orden; el veredicto de todos se espera con un solo sondeo
    for (const file of files) await this.sendOne(file, componentId, rowId);
  }

  async retry(failed: FailedUpload): Promise<void> {
    this.failed.set(this.failed().filter((item) => item.id !== failed.id));
    await this.sendOne(failed.file, failed.componentId, failed.rowId);
  }

  recheckScans(): void {
    this.ensurePolling();
  }

  private patchUpload(id: string, patch: Partial<FormUpload>): void {
    this.uploads.set(this.uploads().map((item) => (item.id === id ? { ...item, ...patch } : item)));
  }

  private async sendOne(file: File, componentId: string, rowId: string | null): Promise<void> {
    this.uploadSeq += 1;
    const key = `${componentId}:${rowId ?? ''}:${file.name}:${this.uploadSeq}`;
    const origin: FailedUpload = { id: key, componentId, rowId, file };
    this.uploads.set([...this.uploads(), { id: key, name: file.name, scanning: false, percent: 0 }]);
    try {
      const fileId = await this.service.prepareAttachment(file, (percent) => this.patchUpload(key, { percent }));
      // El registro va en la cola del guardado: su RowVersion se adopta sin esperar un 409
      const registered = await this.exclusive(() =>
        this.service.registerAttachment(this.requestId, componentId, rowId, fileId, file),
      );
      await this.service.completeAttachment(fileId);
      this.patchUpload(key, { scanning: true });
      this.sources.set(registered.id, origin);
      const detail = this.detail();
      if (detail && !detail.attachments.some((item) => item.id === registered.id)) {
        const attachment: FormAttachment = {
          id: registered.id,
          fileId: registered.fileId,
          componentId: registered.componentId,
          rowId: registered.rowId ?? null,
          displayName: registered.displayName,
          status: registered.status,
          rejectionCode: registered.rejectionCode ?? null,
        };
        this.detail.set({ ...detail, attachments: [...detail.attachments, attachment] });
      }
      this.reconcileFiles();
      this.ensurePolling();
    } catch (error) {
      if (isKind(error, 'fileRejected')) {
        // Un archivo que la oficina no admite no se reintenta: se explica por qué
        this.notify((error as RequestsError).message, true);
      } else {
        this.failed.set([...this.failed(), origin]);
        this.notify(`No pudimos subir ${file.name}. Inténtalo de nuevo.`, true);
      }
    } finally {
      this.uploads.set(this.uploads().filter((item) => item.id !== key));
    }
  }

  async remove(attachment: FormAttachment): Promise<void> {
    if (!this.canEdit()) {
      this.notify('Podrás quitar archivos cuando el formulario se pueda editar.', true);
      return;
    }
    try {
      await this.exclusive(() => this.service.removeAttachment(this.requestId, attachment.id));
      const detail = this.detail();
      if (detail) {
        this.detail.set({ ...detail, attachments: detail.attachments.filter((item) => item.id !== attachment.id) });
      }
      const rowId = attachment.rowId ?? null;
      const rest = (asList(this.valueOf(attachment.componentId, rowId)) ?? []).filter(
        (item) => asText(asObject(item)?.['fileId']) !== attachment.fileId,
      );
      this.change(attachment.componentId, rowId, rest);
      this.saveSoon();
    } catch {
      this.notify('No pudimos quitar ese archivo.', true);
    }
  }

  /** Actualiza el detalle y registra los veredictos nuevos (rechazado → se ofrece reintentar). */
  private applyDetail(remote: FormDetail): void {
    const before = this.detail();
    this.detail.set(remote);
    for (const attachment of remote.attachments) {
      const earlier = before?.attachments.find((item) => item.id === attachment.id);
      if (earlier?.status !== 'Pending' || attachment.status === 'Pending') continue;
      const origin = this.sources.get(attachment.id);
      if (attachment.status === 'Rejected' && origin) {
        this.failed.set([...this.failed().filter((item) => item.id !== origin.id), origin]);
      }
      this.sources.delete(attachment.id);
    }
    if (!this.pendingIds().length) this.scanStopped.set(false);
  }

  /** Todo adjunto disponible debe estar en las respuestas, también tras recargar con escaneos en curso. */
  private reconcileFiles(): void {
    const detail = this.detail();
    if (!this.canEdit() || !detail) return;
    let wrote = false;
    for (const attachment of detail.attachments) {
      if (attachment.status !== 'Available') continue;
      const rowId = attachment.rowId ?? null;
      const current = asList(this.valueOf(attachment.componentId, rowId)) ?? [];
      if (current.some((item) => asText(asObject(item)?.['fileId']) === attachment.fileId)) continue;
      if (this.change(attachment.componentId, rowId, [...current, { fileId: attachment.fileId }])) wrote = true;
    }
    // La referencia al archivo se guarda ya, sin esperar los 5 s
    if (wrote) this.saveSoon();
  }

  private ensurePolling(): void {
    if (!this.pendingIds().length || this.stopped) return;
    this.pollDeadline = Date.now() + POLL_WINDOW_MS;
    this.scanStopped.set(false);
    if (this.polling) return;
    this.polling = true;
    const run = this.pollRun;
    void (async () => {
      while (run === this.pollRun && this.pendingIds().length) {
        if (Date.now() >= this.pollDeadline) {
          this.scanStopped.set(true);
          break;
        }
        await pause(POLL_PAUSE_MS);
        if (run !== this.pollRun) return;
        await this.readVerdicts();
      }
      if (run === this.pollRun) this.polling = false;
    })();
  }

  /** Lectura del sondeo dentro de la cola del guardado: no puede leer una versión vieja mientras un PUT confirma otra. */
  private async readVerdicts(): Promise<void> {
    if (this.canEdit()) {
      await this.serial(async () => {
        this.adopt(await this.service.formDetail(this.requestId));
      }).catch(() => undefined);
    } else {
      const remote = await this.service.formDetail(this.requestId).catch(() => null);
      if (remote) this.applyDetail(normalizeDetail(remote));
    }
    this.reconcileFiles();
  }

  // ---------- Identificación fiscal ----------

  /** Guarda un SSN/ITIN/EIN (`kind`: `ssn`, `itin`, `ein`). El valor en claro nunca se queda en la app. */
  async secureTaxId(value: string, kind: string, componentId: string, rowId: string | null): Promise<boolean> {
    if (!this.canEdit()) return false;
    const apiKind = kind.charAt(0).toUpperCase() + kind.slice(1);
    try {
      const secured = await this.exclusive(() =>
        this.service.secureTaxId(this.requestId, componentId, rowId, apiKind, value),
      );
      this.change(componentId, rowId, { sensitiveRef: secured.sensitiveRef, last4: secured.last4, kind });
      this.saveSoon();
      return true;
    } catch {
      this.notify('No pudimos proteger esa identificación fiscal. Revísala e inténtalo de nuevo.', true);
      return false;
    }
  }

  // ---------- Consentimientos ----------

  /** Un consentimiento oculto por una condición no se exige (el servidor solo exige los visibles). */
  private isShown(componentId: string): boolean {
    const definition = this.definition();
    if (!definition) return true;
    const known = definition.pages.some((page) =>
      page.sections.some((section) => section.components.some((component) => component.id === componentId)),
    );
    return !known || this.visibility().isVisible(componentId);
  }

  /** El aviso o consentimiento que hay que pasar antes de ver el formulario. */
  entryConsentPending(): FormConsent | null {
    const shown = (this.detail()?.consents ?? []).filter((item) => this.isShown(item.componentId));
    const notice = shown.find((item) => item.mode === 'noticeOnly' && item.evidence?.outcome !== 'Presented');
    if (notice) return notice;
    return (
      shown.find(
        (item) =>
          item.mode === 'acceptance' &&
          item.blocking &&
          item.timing === 'beforeCollection' &&
          item.evidence?.outcome !== 'Accepted',
      ) ?? null
    );
  }

  isEntryConsent(consent: FormConsent): boolean {
    return this.entryConsentPending()?.componentId === consent.componentId;
  }

  showConsent(componentId: string): void {
    const consent = (this.detail()?.consents ?? []).find((item) => item.componentId === componentId);
    if (consent) this.activeConsent.set(consent);
  }

  /** Cierra un consentimiento abierto a mano; el de entrada no se puede saltar. */
  closeConsent(): void {
    const active = this.activeConsent();
    if (!active || this.isEntryConsent(active)) return;
    this.activeConsent.set(null);
  }

  async accept(consent: FormConsent): Promise<void> {
    if (this.recordingConsent()) return;
    this.recordingConsent.set(true);
    const acceptance = consent.mode === 'acceptance';
    try {
      await this.flush();
      const record = this.readOnly()
        ? await this.service.acceptConsent(this.requestId, consent.componentId)
        : await this.exclusive(() => this.service.acceptConsent(this.requestId, consent.componentId));
      const detail = this.detail();
      if (detail) {
        this.detail.set({
          ...detail,
          consents: detail.consents.map((item) =>
            item.componentId === consent.componentId
              ? { ...item, evidence: { outcome: acceptance ? 'Accepted' : 'Presented', recordedAtUtc: record.acceptedAtUtc } }
              : item,
          ),
        });
      }
      this.activeConsent.set(this.entryConsentPending());
      this.notify(acceptance ? 'Consentimiento registrado.' : 'Aviso registrado.', false);
    } catch {
      this.notify('No pudimos registrar tu consentimiento. Inténtalo de nuevo.', true);
    } finally {
      this.recordingConsent.set(false);
    }
  }

  // ---------- Envío ----------

  /** Antes de confirmar: si falta un consentimiento obligatorio lo abre y devuelve false. */
  requestSubmit(): boolean {
    if (this.submitBlocked()) return false;
    const pending = (this.detail()?.consents ?? []).find(
      (item) =>
        item.mode === 'acceptance' && item.blocking && item.evidence?.outcome !== 'Accepted' && this.isShown(item.componentId),
    );
    if (pending) {
      this.activeConsent.set(pending);
      return false;
    }
    return true;
  }

  async submit(): Promise<void> {
    if (!this.detail() || this.readOnly() || this.hasPendingFiles() || this.submitting()) return;
    this.submitting.set(true);
    const remoteConflict = 'Este formulario se actualizó en otro dispositivo. Revisa los cambios y envíalo de nuevo.';
    try {
      await this.flush();
      if (this.conflicts().length) return;
      const before = this.answers();
      let outcome = await this.submitOnce();
      if (!outcome) {
        // Solo se reintenta si el 409 no trajo respuestas distintas de las que la persona revisó
        if (this.conflicts().length || !answersEqual(this.answers(), before) || this.dirty) {
          this.notify(remoteConflict, true);
          return;
        }
        outcome = await this.submitOnce();
      }
      if (!outcome) {
        this.notify(remoteConflict, true);
        return;
      }
      if (!outcome.submitted) {
        this.showIssues(outcome.issues ?? []);
        return;
      }
      this.cancelTimer();
      this.pollRun += 1;
      this.polling = false;
      this.service.notifyChange();
      this.phase.set('submitted');
    } catch (error) {
      if (isKind(error, 'validation')) {
        // Las incidencias ya quedaron en pantalla al guardar el borrador
        this.showIssues(this.issues());
      } else if (isKind(error, 'notEditable')) {
        this.handleNotEditable();
      } else if (isKind(error, 'pendingConflict')) {
        this.notify('Elige qué versión conservar antes de enviar.', true);
      } else if (httpStatus(error) === 422) {
        // El detalle de un 422 no llega a la app: se valida aquí para señalar los campos
        const definition = this.definition();
        if (definition) this.showIssues(validateAnswers(definition, this.answers(), null, this.zone()));
        this.notify('Tu oficina no pudo aceptar el formulario así. Revisa tus respuestas e inténtalo de nuevo.', true);
      } else {
        this.notify('No pudimos enviar este formulario. Inténtalo de nuevo.', true);
      }
    } finally {
      this.submitting.set(false);
    }
  }

  /** Envío con el RowVersion vigente; ante un 409 adopta lo del servidor y devuelve null. */
  private submitOnce(): Promise<SubmitOutcome | null> {
    return this.serial(async () => {
      try {
        return await this.service.submitForm(this.requestId, this.rowVersion);
      } catch (error) {
        if (!isKind(error, 'conflict')) throw error;
        const remote = await this.service.formDetail(this.requestId).catch(() => null);
        if (remote) this.adopt(remote);
        return null;
      }
    });
  }

  private showIssues(found: FormIssue[]): void {
    this.issues.set(found.map(translateIssue));
    if (!this.isWizard()) return;
    const first = found.find((item) => !!item.componentId)?.componentId;
    const index = first ? this.pageIndexOf(first) : null;
    if (index !== null) this.pageIndex.set(index);
  }

  // ---------- Copia ----------

  /** Enlace temporal a la copia en PDF del formulario completado. */
  async copyLink(): Promise<string | null> {
    const fileId = this.copyFileId();
    if (!fileId) return null;
    try {
      return await this.service.downloadUrl(fileId);
    } catch {
      this.notify('No pudimos abrir tu copia.', true);
      return null;
    }
  }

  // ---------- Textos ----------

  private componentById(id: string): FormComponent | null {
    for (const page of this.definition()?.pages ?? []) {
      for (const section of page.sections) {
        const found = section.components.find((component) => component.id === id);
        if (found) return found;
      }
    }
    return null;
  }

  private sectionById(id: string): FormSection | null {
    for (const page of this.definition()?.pages ?? []) {
      const found = page.sections.find((section) => section.id === id);
      if (found) return found;
    }
    return null;
  }

  private keyLabel(key: string): string {
    return nonEmpty(this.componentById(key)?.label) ?? nonEmpty(this.sectionById(key)?.title) ?? 'Respuesta';
  }

  private keyText(key: string, value: JsonValue | undefined): string {
    const component = this.componentById(key);
    if (component) return answerText(component, value, this.attachmentsOf(key, null));
    const rows = asList(asObject(value)?.['rows']);
    if (rows) return rows.length === 1 ? '1 fila' : `${rows.length} filas`;
    return NO_ANSWER;
  }

  /** Etiqueta de una incidencia para la lista de requeridos que faltan: "Nombre (Dependiente 2)". */
  issueLabel(issue: FormIssue): string {
    if (!issue.componentId) return issue.message;
    for (const page of this.definition()?.pages ?? []) {
      for (const section of page.sections) {
        const component = section.components.find((item) => item.id === issue.componentId);
        if (!component) continue;
        const label = nonEmpty(component.label) ?? 'Campo sin título';
        if (!issue.rowId || !section.repeat) return label;
        const position = this.rowsOf(section.id).findIndex((row) => row.rowId === issue.rowId);
        return `${label} (${nonEmpty(section.repeat.rowLabel) ?? 'Fila'} ${position + 1})`;
      }
    }
    return issue.message;
  }
}
