// DTOs de `/tasks/portal/client-requests`, `/tasks/portal/forms` y de lo que Solicitudes usa de `/storage`
// y `/auth/me/access`. Mismos nombres que el JSON del backend (espejo de `ModelosSolicitudes.swift` y
// `ModelosFormulario.swift` de la app de iPhone). El backend serializa los enums como texto.

export type JsonValue = string | number | boolean | null | JsonValue[] | { [key: string]: JsonValue };
export type JsonObject = { [key: string]: JsonValue };

// ---------- Solicitudes de documentos ----------

/** `ClientRequestStatus`. Un valor desconocido se trata como pendiente sin insignia. */
export type DocumentRequestStatus = 'Pending' | 'Submitted' | 'Accepted' | 'Rejected' | 'Cancelled';

/** `AttachmentStatus` / `FormAttachmentStatus`. */
export type AttachmentStatus = 'Pending' | 'Available' | 'Rejected' | 'Detached' | 'UnderReview';

export interface RequestDocument {
  id: string;
  fileId: string;
  displayName: string;
  contentType?: string | null;
  sizeBytes: number;
  status: AttachmentStatus | string;
  uploadedAtUtc?: string | null;
}

/** `PortalClientRequestResponse` — GET /tasks/portal/client-requests?onlyOpen= */
export interface DocumentRequest {
  id: string;
  title: string;
  details?: string | null;
  status: DocumentRequestStatus | string;
  dueAtUtc?: string | null;
  dueOn?: string | null;
  createdAtUtc?: string | null;
  resolutionNote?: string | null;
  documents?: RequestDocument[] | null;
}

// ---------- Formularios ----------

/** `FormRequestStatus`. */
export type FormStatus = 'Pending' | 'Submitted' | 'Returned' | 'Completed' | 'Cancelled';

/** `PortalFormRequestSummary` — GET /tasks/portal/forms?onlyOpen= */
export interface FormSummary {
  id: string;
  title: string;
  status: FormStatus | string;
  dueAtUtc?: string | null;
  dueOn?: string | null;
  isOverdue?: boolean | null;
  progressPercent?: number | null;
  lastSubmittedAtUtc?: string | null;
  hasReviewMessage?: boolean | null;
}

/** `PortalFormAttachment`. */
export interface FormAttachment {
  id: string;
  fileId: string;
  componentId: string;
  rowId?: string | null;
  displayName: string;
  status: AttachmentStatus | string;
  rejectionCode?: string | null;
}

/** `RegisteredFormAttachment`: el adjunto recién registrado más el RowVersion nuevo. */
export interface RegisteredFormAttachment extends FormAttachment {
  rowVersion: string;
}

/** `PortalFormFieldComment`: comentario de la oficina sobre un campo al devolver el formulario. */
export interface FormFieldComment {
  componentId: string;
  rowId?: string | null;
  comment: string;
}

/** `PortalFormConsent`. */
export interface FormConsent {
  componentId: string;
  noticeKey: string;
  noticeVersionNumber: number;
  /** `noticeOnly` o `acceptance`. */
  mode: string;
  /** `beforeCollection`, `beforeSubmit` o nada. */
  timing?: string | null;
  acceptanceText?: string | null;
  blocking: boolean;
  language?: string | null;
  body: RichTextDocument;
  contentHash?: string | null;
  /** `outcome`: `Presented`, `Accepted` o `Declined`. */
  evidence?: { outcome: string; recordedAtUtc: string } | null;
}

/** `PortalFormRequestDetail` — GET /tasks/portal/forms/{id} */
export interface FormDetail {
  id: string;
  title: string;
  messageToClient?: string | null;
  status: FormStatus | string;
  readOnly: boolean;
  dueAtUtc?: string | null;
  dueOn?: string | null;
  taxYear?: number | null;
  definition: FormDefinition;
  answers: FormAnswers;
  rowVersion: string;
  attachments: FormAttachment[];
  consents: FormConsent[];
  review?: { message?: string | null; fieldComments: FormFieldComment[] } | null;
  /** `pdfStatus`: `None`, `Requested`, `Ready` o `Failed`. */
  summary?: { pdfStatus: string; pdfFileId?: string | null } | null;
  prefilledComponentIds?: string[] | null;
  /** Zona de la oficina: el "hoy" del formulario es su día. */
  officeTimeZoneId?: string | null;
}

/** `ValidationIssue`. */
export interface FormIssue {
  code: string;
  path: string;
  componentId?: string | null;
  rowId?: string | null;
  message: string;
}

/** `FormDraftSaveOutcome` — PUT /tasks/portal/forms/{id}/draft */
export interface DraftSaveOutcome {
  saved: boolean;
  rowVersion?: string | null;
  savedAtUtc?: string | null;
  progress?: number | null;
  issues?: FormIssue[] | null;
}

/** `FormSubmitOutcome` — POST /tasks/portal/forms/{id}/submit */
export interface SubmitOutcome {
  submitted: boolean;
  status?: string | null;
  revisionNumber?: number | null;
  rowVersion?: string | null;
  issues?: FormIssue[] | null;
}

/** `CapturedSensitiveAnswer` — POST /tasks/portal/forms/{id}/sensitive-answers */
export interface SecuredTaxId {
  sensitiveRef: string;
  last4: string;
  kind: string;
  rowVersion: string;
}

// ---------- Esquema v1 de los formularios ----------

export interface FormDefinition {
  schemaVersion?: number;
  title?: string | null;
  description?: RichTextDocument | null;
  purpose?: string | null;
  /** `singlePage` o `wizard`. */
  presentation?: string | null;
  settings?: { showProgress?: boolean | null } | null;
  pages: FormPage[];
}

export interface FormPage {
  id: string;
  title?: string | null;
  description?: RichTextDocument | null;
  visibleWhen?: FormCondition | null;
  sections: FormSection[];
}

/** Con `repeat` es un repetidor: sus respuestas viven en `values[section.id].rows`. */
export interface FormSection {
  id: string;
  title?: string | null;
  description?: RichTextDocument | null;
  visibleWhen?: FormCondition | null;
  repeat?: FormRepeat | null;
  components: FormComponent[];
}

export interface FormRepeat {
  minRows: number;
  maxRows: number;
  addLabel?: string | null;
  rowLabel?: string | null;
}

export interface FormComponent {
  id: string;
  type: string;
  key?: string | null;
  label?: string | null;
  help?: RichTextDocument | null;
  required?: boolean | null;
  requiredWhen?: FormCondition | null;
  visibleWhen?: FormCondition | null;
  style?: { align?: string | null } | null;
  props?: JsonObject | null;
}

/** Exactamente una de `all`, `any`, `not`, `field` o `rows`. */
export interface FormCondition {
  all?: FormCondition[] | null;
  any?: FormCondition[] | null;
  not?: FormCondition | null;
  field?: string | null;
  rows?: string | null;
  op?: string | null;
  value?: JsonValue;
}

export interface FormAnswers {
  schemaVersion: number;
  values: JsonObject;
}

export interface RepeaterRow {
  rowId: string;
  values: JsonObject;
}

export interface FormOption {
  value: string;
  label: string;
}

// ---------- Texto enriquecido ----------

export interface RichTextDocument {
  type?: string;
  blocks?: RichTextBlock[] | null;
}

/** `paragraph`, `heading` (nivel 2 o 3), `bulletList` u `orderedList`. */
export interface RichTextBlock {
  type: string;
  level?: number | null;
  align?: string | null;
  children?: RichTextInline[] | null;
  items?: RichTextInline[][] | null;
}

/** `text` o `link` (solo https). */
export interface RichTextInline {
  type: string;
  text?: string | null;
  href?: string | null;
  marks?: string[] | null;
  color?: string | null;
  children?: RichTextInline[] | null;
}

// ---------- Almacenamiento y acceso ----------

/** `UploadPolicy` — GET /storage/upload-policy?folderType= */
export interface UploadPolicy {
  folderType?: string | null;
  maxFileSizeBytes: number;
  allowedExtensions: string[];
  allowedContentTypes: string[];
  accept?: string | null;
}

/** `InitiatedUploadResponse` — POST /storage/files/uploads */
export interface InitiatedUpload {
  fileId: string;
  uploadUrl: string;
  formData?: Record<string, string> | null;
}

/** `PortalAccessBootstrap` — GET /auth/me/access. */
export interface PortalAccess {
  effectivePermissions: string[];
  modules?: string[] | null;
}

// ---------- Tipos de la pantalla ----------

export type LoadState = 'loading' | 'ready' | 'error' | 'denied';
export type RequestFilter = 'todo' | 'submitted' | 'all';
export type Tone = 'info' | 'danger' | 'warning' | 'success' | 'neutral';

/** Una tarjeta de la bandeja: formulario o solicitud de documento. */
export type RequestItem =
  | { kind: 'form'; id: string; form: FormSummary }
  | { kind: 'document'; id: string; request: DocumentRequest };

export interface DueInfo {
  days: number;
  /** "Vence hoy", "Vence mañana", "Vence en N días" o "Vencida hace N días". */
  label: string;
  /** "28 nov". */
  date: string;
  tone: Tone;
}

/** Subida en curso hacia una solicitud de documento. */
export interface RequestUpload {
  fileName: string;
  phase: 'uploading' | 'scanning';
  percent: number;
}

/** Cómo terminó una subida. `linked`: la solicitud quedó con un archivo vinculado (pasa a "en revisión"). */
export interface UploadResult {
  message: string;
  linked: boolean;
  isError: boolean;
}
