import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { firstValueFrom } from 'rxjs';

import { environment } from '../../../environments/environment';
import { CustomerTokenService } from '../../services/customer-token.service';
import {
  FINANCE_MESSAGES,
  FINANCE_RULES,
  FinanceAvailability,
  FinanceError,
  ImportBatch,
  ImportBatchPage,
  ImportBatchSummary,
  SelectedState,
  SelectedStatement,
  SignedUploadError,
  deniedAvailability,
  financeErrorMessage,
  hasPendingDocuments,
  normalizeBatch,
  normalizeSummary,
  selectionRejection,
  statementContentType,
} from './finances.model';

interface AccessBootstrap {
  effectivePermissions?: string[] | null;
  modules?: string[] | null;
}

interface SessionProfile {
  permissions?: string[] | null;
  plan?: { enabledModules?: string[] | null } | null;
}

interface InitiatedUpload {
  fileId: string;
  uploadUrl: string;
  formData?: Record<string, string> | null;
}

/**
 * Finanzas del cliente (lo mismo que `ServicioFinanzasAPI` en la app de iPhone): sus envíos de estados de
 * cuenta, el detalle de uno y el envío de uno nuevo. Guarda el estado entre pantallas.
 *
 *   GET  /auth/me/access                           permisos efectivos y módulos del plan (si falla, GET /auth/me)
 *   GET  /financial/portal/import-batches          lista paginada (?page=&pageSize=)
 *   GET  /financial/portal/import-batches/{id}     detalle
 *   POST /financial/portal/import-batches          crea el envío ({ fileIds })
 *   POST /storage/files/uploads → POST firmado → POST /storage/files/{id}/complete   subida de cada archivo
 */
@Injectable({ providedIn: 'root' })
export class FinancesService {
  private readonly http = inject(HttpClient);
  private readonly tokens = inject(CustomerTokenService);
  private readonly base = environment.apiUrl + '/financial/portal/import-batches';
  private readonly files = environment.apiUrl + '/storage/files';

  /** Permisos y módulos; null = todavía no se sabe, y entonces no se esconde nada (autoriza el servidor). */
  private permissions: Set<string> | null = null;
  private modules: Set<string> | null = null;
  /** El servidor respondió 403 a la lista: manda sobre lo que digan los permisos leídos. */
  private serverDenied: FinanceAvailability | null = null;
  private account: string | null = null;
  private nextKey = 1;

  private readonly _availability = signal<FinanceAvailability>('available');
  private readonly _canSend = signal(true);
  private readonly _items = signal<ImportBatchSummary[]>([]);
  private readonly _page = signal(1);
  private readonly _totalPages = signal(1);
  private readonly _loadingList = signal(false);
  private readonly _loaded = signal(false);
  private readonly _listError = signal<string | null>(null);
  private readonly _selected = signal<SelectedStatement[]>([]);
  private readonly _sending = signal(false);
  private readonly _sendError = signal<string | null>(null);

  readonly availability = this._availability.asReadonly();
  /** Puede enviar estados de cuenta. */
  readonly canSend = this._canSend.asReadonly();
  /** Página actual de envíos. */
  readonly items = this._items.asReadonly();
  readonly page = this._page.asReadonly();
  readonly totalPages = this._totalPages.asReadonly();
  readonly loadingList = this._loadingList.asReadonly();
  /** Ya terminó la primera carga de esta cuenta. */
  readonly loaded = this._loaded.asReadonly();
  readonly listError = this._listError.asReadonly();
  /** Estados de cuenta elegidos para el próximo envío. */
  readonly selected = this._selected.asReadonly();
  readonly sending = this._sending.asReadonly();
  /** Error de validación o del envío. */
  readonly sendError = this._sendError.asReadonly();
  readonly hasPendingBatches = computed(() => this._items().some((item) => hasPendingDocuments(item.documentCounts)));

  // ---------- Carga ----------

  /** Carga el acceso y la página actual. `silent` no muestra el estado de carga. */
  async load(silent = false): Promise<void> {
    const account = this.identity();
    this.resetIfAccountChanged();
    await this.loadAccess();
    if (this.identity() !== account) return;

    const fromRules = this.availabilityFromRules();
    this._canSend.set(this.can('financial.portal.import') && this.can('cloudstorage.file.upload'));
    if (fromRules !== 'available') {
      this._availability.set(fromRules);
      this._loaded.set(true);
      return;
    }
    if (!this.serverDenied) this._availability.set('available');
    await this.loadPage(silent);
    if (this.identity() !== account) return;
    this._availability.set(this.serverDenied ?? 'available');
    this._loaded.set(true);
  }

  async goToPage(page: number): Promise<void> {
    if (page < 1 || page > this._totalPages() || page === this._page()) return;
    this._page.set(page);
    await this.loadPage(false);
  }

  /** Detalle de un envío. */
  async batch(id: string): Promise<ImportBatch> {
    const raw = await firstValueFrom(this.http.get<ImportBatch>(`${this.base}/${encodeURIComponent(id)}`));
    return normalizeBatch(raw);
  }

  // ---------- Nuevo envío ----------

  /** Añade archivos validando tipo, tamaño y cantidad (deja el mensaje en `sendError` si no entran). */
  add(files: File[]): void {
    if (this._sending() || !files.length) return;
    const rejection = selectionRejection(files, this._selected().length);
    if (rejection) {
      this._sendError.set(rejection);
      return;
    }
    this._sendError.set(null);
    this._selected.update((items) => [
      ...items,
      ...files.map((file) => ({ key: this.nextKey++, file, fileId: null, state: 'ready' as SelectedState })),
    ]);
  }

  remove(key: number): void {
    if (this._sending()) return;
    this._selected.update((items) => items.filter((item) => item.key !== key));
  }

  /** Deja un aviso en la tarjeta de envío (p. ej. un archivo que no se pudo leer). */
  reportSendError(message: string | null): void {
    this._sendError.set(message);
  }

  /** Sube lo que falte y crea el envío. Devuelve el envío creado, o null si falló (ver `sendError`). */
  async send(): Promise<ImportBatch | null> {
    if (!this._canSend() || this._sending() || !this._selected().length) return null;
    const account = this.identity();
    this._sending.set(true);
    this._sendError.set(null);
    try {
      for (const item of this._selected()) {
        if (item.fileId) continue;
        this.mark(item.key, 'uploading');
        try {
          const fileId = await this.upload(item.file);
          if (this.identity() !== account) return null;
          this.mark(item.key, 'uploaded', fileId);
        } catch (error) {
          this.mark(item.key, 'ready');
          throw error;
        }
      }
      const fileIds = this._selected()
        .map((item) => item.fileId)
        .filter((id): id is string => !!id);
      const created = normalizeBatch(await firstValueFrom(this.http.post<ImportBatch>(this.base, { fileIds })));
      if (this.identity() !== account) return null;
      this._selected.set([]);
      this._page.set(1);
      await this.loadPage(true);
      return created;
    } catch (error) {
      if (this.identity() === account) this._sendError.set(financeErrorMessage(error));
      return null;
    } finally {
      this._sending.set(false);
    }
  }

  // ---------- Interior ----------

  private identity(): string | null {
    const claims = this.tokens.decodeToken();
    return claims ? `${claims.tenant_id}:${claims.customer_id ?? ''}:${claims.sub}` : null;
  }

  /** Otra cuenta en el mismo teléfono no hereda lo de la anterior. */
  private resetIfAccountChanged(): void {
    const account = this.identity();
    if (account === this.account) return;
    this.account = account;
    this.permissions = null;
    this.modules = null;
    this.serverDenied = null;
    this._availability.set('available');
    this._canSend.set(true);
    this._items.set([]);
    this._selected.set([]);
    this._page.set(1);
    this._totalPages.set(1);
    this._loaded.set(false);
    this._listError.set(null);
    this._sendError.set(null);
  }

  private can(permission: string): boolean {
    return this.permissions?.has(permission) ?? true;
  }

  private moduleActive(module: string): boolean {
    return this.modules?.has(module) ?? true;
  }

  /** El plan se mira primero porque es la explicación más honesta. */
  private availabilityFromRules(): FinanceAvailability {
    if (!this.moduleActive('financial_insights') || !this.moduleActive('documents')) return 'plan';
    if (!this.permissions) return 'available';
    return this.permissions.has('financial.portal.import') && this.permissions.has('cloudstorage.file.upload')
      ? 'available'
      : 'permission';
  }

  private async loadAccess(): Promise<void> {
    try {
      const access = await firstValueFrom(this.http.get<AccessBootstrap>(environment.apiUrl + '/auth/me/access'));
      if (Array.isArray(access?.effectivePermissions)) {
        this.permissions = new Set(access.effectivePermissions);
        this.modules = Array.isArray(access.modules) ? new Set(access.modules) : null;
        return;
      }
    } catch {
      // Sin este dato se cae al perfil de sesión.
    }
    if (this.permissions) return;
    try {
      const profile = await firstValueFrom(
        this.http.get<SessionProfile>(environment.apiUrl + environment.endpoints.userProfile),
      );
      this.permissions = Array.isArray(profile?.permissions) ? new Set(profile.permissions) : null;
      this.modules = Array.isArray(profile?.plan?.enabledModules) ? new Set(profile.plan.enabledModules) : null;
    } catch {
      // Sin permisos conocidos no se esconde nada: quien autoriza de verdad es el servidor.
    }
  }

  private async loadPage(silent: boolean): Promise<void> {
    const account = this.identity();
    const requested = this._page();
    if (!silent) this._loadingList.set(true);
    try {
      const params = new HttpParams().set('page', String(requested)).set('pageSize', String(FINANCE_RULES.pageSize));
      const result = await firstValueFrom(this.http.get<ImportBatchPage>(this.base, { params }));
      if (this.identity() !== account || requested !== this._page()) return;
      this._items.set((result?.items ?? []).map(normalizeSummary));
      this._totalPages.set(Math.max(1, result?.totalPages || 1));
      this._listError.set(null);
      this.serverDenied = null;
    } catch (error) {
      if (this.identity() !== account) return;
      const denied = deniedAvailability(error);
      if (denied) {
        this.serverDenied = denied;
        this._availability.set(denied);
        return;
      }
      // Un refresco silencioso que falla no tapa la lista que ya se ve.
      if (!silent || !this._items().length) this._listError.set(financeErrorMessage(error));
    } finally {
      this._loadingList.set(false);
    }
  }

  private mark(key: number, state: SelectedState, fileId?: string): void {
    this._selected.update((items) =>
      items.map((item) => (item.key === key ? { ...item, state, fileId: fileId ?? item.fileId } : item)),
    );
  }

  /**
   * Cadena de subida del portal: iniciar (carpeta Documents + año actual), POST firmado al almacenamiento
   * (sin token) y completar, que dispara el antivirus. Devuelve el `fileId`.
   */
  private async upload(file: File): Promise<string> {
    const customerId = this.tokens.getCustomerIdFromToken();
    if (!customerId) throw new FinanceError(FINANCE_MESSAGES.noCustomer);
    const initiated = await firstValueFrom(
      this.http.post<InitiatedUpload>(`${this.files}/uploads`, {
        originalName: file.name,
        contentType: statementContentType(file.name) || file.type || 'application/octet-stream',
        sizeBytes: file.size,
        ownerType: 'Customer',
        ownerId: customerId,
        // La carpeta Documents exige año fiscal: el actual, como el portal.
        folderType: 'Documents',
        taxYear: new Date().getFullYear(),
      }),
    );

    // Los campos firmados van antes que el archivo (convención del POST firmado).
    const body = new FormData();
    for (const [key, value] of Object.entries(initiated.formData ?? {})) body.append(key, value);
    body.append('file', file, file.name);
    let response: Response;
    try {
      response = await fetch(initiated.uploadUrl, { method: 'POST', body });
    } catch {
      throw new SignedUploadError(0);
    }
    if (!response.ok) throw new SignedUploadError(response.status);

    await firstValueFrom(this.http.post(`${this.files}/${encodeURIComponent(initiated.fileId)}/complete`, {}));
    return initiated.fileId;
  }
}
