import { HttpClient, HttpEventType } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { filter, firstValueFrom, map, tap } from 'rxjs';

import { environment } from '../../../environments/environment';
import { CustomerTokenService } from '../../services/customer-token.service';
import {
  DocumentRequest,
  DraftSaveOutcome,
  FormAnswers,
  FormDetail,
  FormSummary,
  InitiatedUpload,
  LoadState,
  PortalAccess,
  RegisteredFormAttachment,
  RequestUpload,
  SecuredTaxId,
  SubmitOutcome,
  UploadPolicy,
  UploadResult,
} from './requests.model';
import {
  UPLOAD_NOT_AVAILABLE,
  apiCode,
  definitiveRejection,
  failureMessage,
  fileContentType,
  httpStatus,
  progressOf,
  uploadRejection,
} from './requests.logic';

/** Errores de formularios que la pantalla trata distinto de un fallo genérico. */
export class RequestsError extends Error {
  constructor(
    readonly kind: 'conflict' | 'notEditable' | 'pendingConflict' | 'fileRejected' | 'validation' | 'noSession',
    message = '',
  ) {
    super(message);
  }
}

const ROUTES = {
  access: '/auth/me/access',
  requests: '/tasks/portal/client-requests',
  forms: '/tasks/portal/forms',
  policy: '/storage/upload-policy',
  files: '/storage/files',
};
const PERMISSIONS = {
  documents: 'tasks.portal.client_requests',
  forms: 'tasks.portal.forms',
  upload: 'cloudstorage.file.upload',
  requestsModule: 'planner',
  documentsModule: 'documents',
};
/** Espera del antivirus antes de vincular a una solicitud: 1.5 s × 20, igual que el portal web. */
const SCAN_ATTEMPTS = 20;
const SCAN_PAUSE_MS = 1500;

const pause = (milliseconds: number) => new Promise<void>((resolve) => setTimeout(resolve, milliseconds));

/**
 * Solicitudes contra la API de TaxOffix: documentos que pide la oficina (`/tasks/portal/client-requests`)
 * y formularios (`/tasks/portal/forms`). Equivale a `ServicioSolicitudesAPI` de la app de iPhone.
 */
@Injectable({ providedIn: 'root' })
export class RequestsService {
  private http = inject(HttpClient);
  private tokens = inject(CustomerTokenService);

  private identity: string | null = null;
  private policies = new Map<string, UploadPolicy>();
  private reloadTimer: ReturnType<typeof setTimeout> | null = null;

  /** null mientras `/auth/me/access` no conteste: sin saberlo no se esconde nada (decide el servidor con su 403). */
  private access = signal<PortalAccess | null>(null);
  readonly state = signal<LoadState>('loading');
  readonly requests = signal<DocumentRequest[]>([]);
  readonly forms = signal<FormSummary[]>([]);
  readonly documentsFailed = signal(false);
  readonly formsFailed = signal(false);
  /** Subidas en curso por id de solicitud. */
  readonly uploads = signal<Record<string, RequestUpload | undefined>>({});
  /** Solicitudes a las que se acaba de subir un archivo: "en revisión" hasta la próxima carga. */
  readonly recentlySent = signal<ReadonlySet<string>>(new Set<string>());
  readonly uploadPolicy = signal<UploadPolicy | null>(null);

  readonly progress = computed(() => progressOf(this.requests(), this.forms()));
  /** La oficina no contrató el módulo (`plan`) o le quitó el acceso a esta cuenta (`permission`). */
  readonly unavailableReason = computed<'plan' | 'permission'>(() =>
    this.moduleActive(PERMISSIONS.requestsModule) ? 'permission' : 'plan',
  );
  /** Módulo `documents` y `cloudstorage.file.upload`: sin él las solicitudes se ven, pero no se sube. */
  readonly canUpload = computed(() => this.moduleActive(PERMISSIONS.documentsModule) && this.allows(PERMISSIONS.upload));

  /** Zona horaria de la oficina para los vencimientos (claim `zoneinfo`), o la del teléfono. */
  get timeZone(): string {
    return this.tokens.decodeToken()?.zoneinfo || Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  }

  private url(path: string): string {
    return `${environment.apiUrl}${path}`;
  }

  private moduleActive(module: string): boolean {
    const modules = this.access()?.modules;
    return modules ? modules.includes(module) : true;
  }

  private allows(permission: string): boolean {
    const access = this.access();
    return access ? (access.effectivePermissions ?? []).includes(permission) : true;
  }

  private currentIdentity(): string | null {
    const claims = this.tokens.decodeToken();
    return claims ? `${claims.tenant_id}:${claims.customer_id ?? ''}:${claims.sub}` : null;
  }

  /** Otra cuenta inició sesión: no se muestra nada de la anterior. */
  private resetIfAccountChanged(): void {
    const identity = this.currentIdentity();
    if (identity === this.identity) return;
    this.identity = identity;
    if (this.reloadTimer) clearTimeout(this.reloadTimer);
    this.policies.clear();
    this.access.set(null);
    this.uploadPolicy.set(null);
    this.requests.set([]);
    this.forms.set([]);
    this.uploads.set({});
    this.recentlySent.set(new Set<string>());
    this.documentsFailed.set(false);
    this.formsFailed.set(false);
    this.state.set('loading');
  }

  // ---------- Bandeja ----------

  /** Carga documentos y formularios. `silent`: recarga en segundo plano, sin esqueleto y conservando lo visible si falla. */
  async load(silent = false): Promise<void> {
    this.resetIfAccountChanged();
    const owner = this.identity;
    const quiet = silent && this.state() === 'ready';
    if (!quiet) this.state.set('loading');
    if (this.access() === null || !quiet) {
      // Un fallo conserva lo último conocido: no se deja al cliente sin nada por un bootstrap caído
      try {
        const access = await firstValueFrom(this.http.get<PortalAccess>(this.url(ROUTES.access)));
        if (this.currentIdentity() === owner) this.access.set(access);
      } catch {
        // decide el servidor con su 403
      }
    }
    if (this.currentIdentity() !== owner) return;

    const enabled = this.moduleActive(PERMISSIONS.requestsModule);
    const withDocuments = enabled && this.allows(PERMISSIONS.documents);
    const withForms = enabled && this.allows(PERMISSIONS.forms);
    if (!withDocuments) this.requests.set([]);
    if (!withForms) this.forms.set([]);
    if (!withDocuments && !withForms) {
      this.documentsFailed.set(false);
      this.formsFailed.set(false);
      this.state.set('denied');
      return;
    }

    const params = { onlyOpen: 'false' };
    const [formsResult, documentsResult] = await Promise.all([
      withForms
        ? firstValueFrom(this.http.get<FormSummary[]>(this.url(ROUTES.forms), { params })).then(
            (list) => ({ list, error: null as unknown }),
            (error: unknown) => ({ list: null, error }),
          )
        : null,
      withDocuments
        ? firstValueFrom(this.http.get<DocumentRequest[]>(this.url(ROUTES.requests), { params })).then(
            (list) => ({ list, error: null as unknown }),
            (error: unknown) => ({ list: null, error }),
          )
        : null,
    ]);
    if (this.currentIdentity() !== owner) return;

    let failure: LoadState | null = null;
    let formsFailed = false;
    let documentsFailed = false;
    if (formsResult) {
      if (formsResult.list) {
        this.forms.set(formsResult.list ?? []);
      } else if (!quiet) {
        formsFailed = true;
        if (!withDocuments) failure = httpStatus(formsResult.error) === 403 ? 'denied' : 'error';
      }
    }
    if (documentsResult) {
      if (documentsResult.list) {
        this.requests.set(documentsResult.list ?? []);
        this.recentlySent.set(new Set<string>());
      } else if (!quiet) {
        documentsFailed = true;
        if (!withForms) failure = httpStatus(documentsResult.error) === 403 ? 'denied' : 'error';
      }
    }
    if (!quiet || (formsResult?.list && documentsResult?.list)) {
      // En segundo plano se conserva el aviso anterior salvo que ambas fuentes hayan vuelto
      this.formsFailed.set(formsFailed);
      this.documentsFailed.set(documentsFailed);
    }
    if (failure) {
      this.state.set(failure);
    } else if (formsFailed && documentsFailed) {
      // Las dos fuentes fallaron: si ambas contestan 403, la oficina no habilitó la sección
      const denied = httpStatus(formsResult?.error) === 403 && httpStatus(documentsResult?.error) === 403;
      this.state.set(denied ? 'denied' : 'error');
    } else {
      this.state.set('ready');
    }
    if (this.canUpload() && !this.uploadPolicy()) {
      const policy = await this.policy('Documents');
      if (this.currentIdentity() === owner) this.uploadPolicy.set(policy);
    }
  }

  /** Algo cambió fuera de la bandeja (se envió un formulario): recalcula en segundo plano. */
  notifyChange(): void {
    if (this.reloadTimer) clearTimeout(this.reloadTimer);
    this.reloadTimer = setTimeout(() => void this.load(true), 600);
  }

  // ---------- Almacenamiento ----------

  private async policy(folder: string): Promise<UploadPolicy | null> {
    const known = this.policies.get(folder);
    if (known) return known;
    try {
      const policy = await firstValueFrom(
        this.http.get<UploadPolicy>(this.url(ROUTES.policy), { params: { folderType: folder } }),
      );
      this.policies.set(folder, policy);
      return policy;
    } catch {
      return null;
    }
  }

  /** Pasos 1 y 2: `POST /storage/files/uploads` + POST firmado. Devuelve el `fileId` (aún sin completar). */
  private async uploadToStorage(
    file: File,
    folder: string,
    taxYear: number | null,
    onProgress: (percent: number) => void,
  ): Promise<string> {
    const customerId = this.tokens.getCustomerIdFromToken();
    if (!customerId) throw new RequestsError('noSession', 'Tu sesión de cliente no está disponible.');
    const initiated = await firstValueFrom(
      this.http.post<InitiatedUpload>(this.url(`${ROUTES.files}/uploads`), {
        originalName: file.name,
        contentType: fileContentType(file),
        sizeBytes: file.size,
        ownerType: 'Customer',
        ownerId: customerId,
        folderType: folder,
        taxYear,
      }),
    );
    // POST firmado al almacenamiento: los campos que devolvió el servidor y el archivo al final. No lleva el token.
    const body = new FormData();
    for (const [key, value] of Object.entries(initiated.formData ?? {})) body.append(key, value);
    body.append('file', file, file.name);
    await firstValueFrom(
      this.http.post(initiated.uploadUrl, body, { observe: 'events', reportProgress: true, responseType: 'text' }).pipe(
        tap((event) => {
          if (event.type === HttpEventType.UploadProgress && event.total) {
            // 99 como máximo hasta que el servidor responde
            onProgress(Math.min(99, Math.round((event.loaded / event.total) * 100)));
          }
        }),
        filter((event) => event.type === HttpEventType.Response),
        map(() => undefined),
      ),
    );
    return initiated.fileId;
  }

  private complete(fileId: string): Promise<unknown> {
    return firstValueFrom(this.http.post(this.url(`${ROUTES.files}/${fileId}/complete`), {}));
  }

  private async waitForScan(fileId: string): Promise<string> {
    const read = () => firstValueFrom(this.http.get<{ id: string; status: string }>(this.url(`${ROUTES.files}/${fileId}`)));
    const pending = (status: string) => ['PendingUpload', 'PendingScan', 'Scanning'].includes(status);
    let file = await read();
    for (let attempt = 0; pending(file.status) && attempt < SCAN_ATTEMPTS; attempt += 1) {
      await pause(SCAN_PAUSE_MS);
      file = await read();
    }
    return file.status;
  }

  private setUpload(id: string, upload: RequestUpload | null): void {
    const next = { ...this.uploads() };
    if (upload) next[id] = upload;
    else delete next[id];
    this.uploads.set(next);
  }

  /** Sube un archivo y lo vincula a la solicitud: política → subida firmada (con avance real) → antivirus → vínculo. */
  async upload(file: File, requestId: string): Promise<UploadResult> {
    const name = file.name;
    const fail = (message: string): UploadResult => ({ message, linked: false, isError: true });
    if (this.uploads()[requestId]) return fail('Ya hay una subida en curso para esta solicitud.');
    if (!this.canUpload()) return fail(UPLOAD_NOT_AVAILABLE);
    // Lo que la oficina deja subir (tipo y tamaño); el servidor vuelve a validar
    const policy = await this.policy('Documents');
    if (!this.uploadPolicy()) this.uploadPolicy.set(policy);
    const rejection = uploadRejection(file, policy);
    if (rejection) return fail(rejection);

    this.setUpload(requestId, { fileName: name, phase: 'uploading', percent: 0 });
    try {
      // El bucket Documents exige año fiscal: el año en curso, igual que el portal web
      const fileId = await this.uploadToStorage(file, 'Documents', new Date().getFullYear(), (percent) => {
        if (this.uploads()[requestId]?.phase === 'uploading') {
          this.setUpload(requestId, { fileName: name, phase: 'uploading', percent });
        }
      });
      await this.complete(fileId);
      this.setUpload(requestId, { fileName: name, phase: 'scanning', percent: 100 });
      const status = await this.waitForScan(fileId);
      await firstValueFrom(
        this.http.post(this.url(`${ROUTES.requests}/${requestId}/documents`), {
          fileId,
          displayName: name,
          contentType: fileContentType(file),
          sizeBytes: file.size,
        }),
      );
      this.recentlySent.set(new Set<string>([...Array.from(this.recentlySent()), requestId]));
      void this.load(true);

      if (status === 'BlockedByPolicy') {
        return {
          linked: true,
          isError: true,
          message: `${name} se bloqueó porque va contra nuestra política de contenido. Envía otro archivo.`,
        };
      }
      if (status === 'Infected' || status === 'ScanFailed') {
        return {
          linked: true,
          isError: true,
          message: `${name} fue bloqueado por nuestro escaneo de seguridad. Envía otro archivo.`,
        };
      }
      if (status === 'PendingReview') {
        return {
          linked: true,
          isError: false,
          message: `${name} está en revisión según nuestra política de contenido. Tu oficina lo recibirá cuando se apruebe.`,
        };
      }
      return { linked: true, isError: false, message: `${name} enviado. Tu oficina lo revisará.` };
    } catch (error) {
      if (error instanceof RequestsError) return fail(error.message);
      return fail(
        definitiveRejection(error, name) ?? failureMessage(error, `No pudimos enviar ${name}. Inténtalo de nuevo.`),
      );
    } finally {
      this.setUpload(requestId, null);
    }
  }

  /** Enlace temporal de descarga de un archivo (`POST /storage/files/{id}/download-url`). */
  async downloadUrl(fileId: string): Promise<string> {
    const link = await firstValueFrom(
      this.http.post<{ downloadUrl: string }>(this.url(`${ROUTES.files}/${fileId}/download-url`), {}),
    );
    if (!link?.downloadUrl) throw new Error('El enlace de descarga no es válido.');
    return link.downloadUrl;
  }

  // ---------- Formularios ----------

  /** Solo el 409 de concurrencia es un conflicto de versión; `NotEditable` no se fusiona. */
  private translate(error: unknown): unknown {
    if (httpStatus(error) !== 409) return error;
    const code = apiCode(error);
    if (code === 'FormRequest.NotEditable') return new RequestsError('notEditable', 'Este formulario ya no se puede editar.');
    if (code === null || code === 'FormRequest.ConcurrencyConflict') {
      return new RequestsError('conflict', 'Este formulario se actualizó en otro dispositivo.');
    }
    return error;
  }

  formDetail(id: string): Promise<FormDetail> {
    return firstValueFrom(this.http.get<FormDetail>(this.url(`${ROUTES.forms}/${id}`)));
  }

  /** Marca el formulario como abierto por el cliente; devuelve el RowVersion vigente. */
  async openForm(id: string): Promise<string> {
    const version = await firstValueFrom(this.http.post<{ rowVersion: string }>(this.url(`${ROUTES.forms}/${id}/open`), {}));
    return version.rowVersion;
  }

  async saveDraft(id: string, answers: FormAnswers, rowVersion: string): Promise<DraftSaveOutcome> {
    try {
      return await firstValueFrom(
        this.http.put<DraftSaveOutcome>(this.url(`${ROUTES.forms}/${id}/draft`), { answers, rowVersion }),
      );
    } catch (error) {
      throw this.translate(error);
    }
  }

  acceptConsent(id: string, componentId: string): Promise<{ recordId?: string | null; acceptedAtUtc: string }> {
    return firstValueFrom(
      this.http.post<{ recordId?: string | null; acceptedAtUtc: string }>(this.url(`${ROUTES.forms}/${id}/consents`), {
        componentId,
      }),
    );
  }

  /** Paso 1 de un adjunto: política de la carpeta de formularios + subida firmada. Devuelve el `fileId`. */
  async prepareAttachment(file: File, onProgress: (percent: number) => void): Promise<string> {
    const rejection = uploadRejection(file, await this.policy('ClientForms'));
    if (rejection) throw new RequestsError('fileRejected', rejection);
    try {
      return await this.uploadToStorage(file, 'ClientForms', null, onProgress);
    } catch (error) {
      const definitive = definitiveRejection(error, file.name);
      if (definitive) throw new RequestsError('fileRejected', definitive);
      throw error;
    }
  }

  /** Paso 2: Tasks conoce el archivo antes de que el almacenamiento publique el veredicto. */
  async registerAttachment(
    id: string,
    componentId: string,
    rowId: string | null,
    fileId: string,
    file: File,
  ): Promise<RegisteredFormAttachment> {
    try {
      return await firstValueFrom(
        this.http.post<RegisteredFormAttachment>(this.url(`${ROUTES.forms}/${id}/attachments`), {
          componentId,
          rowId,
          fileId,
          displayName: file.name,
          contentType: fileContentType(file),
          sizeBytes: file.size,
        }),
      );
    } catch (error) {
      const definitive = definitiveRejection(error, file.name);
      if (definitive) throw new RequestsError('fileRejected', definitive);
      throw this.translate(error);
    }
  }

  /** Paso 3: dispara el antivirus. */
  completeAttachment(fileId: string): Promise<unknown> {
    return this.complete(fileId);
  }

  /** Quita un adjunto; devuelve el RowVersion nuevo. */
  async removeAttachment(id: string, attachmentId: string): Promise<string> {
    const version = await firstValueFrom(
      this.http.delete<{ rowVersion: string }>(this.url(`${ROUTES.forms}/${id}/attachments/${attachmentId}`)),
    );
    return version.rowVersion;
  }

  /** Guarda un SSN/ITIN/EIN en la bóveda; el formulario solo conserva la referencia y los últimos 4. */
  secureTaxId(id: string, componentId: string, rowId: string | null, kind: string, value: string): Promise<SecuredTaxId> {
    return firstValueFrom(
      this.http.post<SecuredTaxId>(this.url(`${ROUTES.forms}/${id}/sensitive-answers`), { componentId, rowId, kind, value }),
    );
  }

  async submitForm(id: string, rowVersion: string): Promise<SubmitOutcome> {
    try {
      return await firstValueFrom(this.http.post<SubmitOutcome>(this.url(`${ROUTES.forms}/${id}/submit`), { rowVersion }));
    } catch (error) {
      throw this.translate(error);
    }
  }
}
