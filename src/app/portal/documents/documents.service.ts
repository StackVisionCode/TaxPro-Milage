import { HttpClient, HttpEventType } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { firstValueFrom } from 'rxjs';

import { environment } from '../../../environments/environment';
import { CustomerTokenService } from '../../services/customer-token.service';
import {
  Anio,
  Archivo,
  Carpeta,
  Coleccion,
  ContenidoCarpeta,
  DestinoEnvio,
  ErrorDocumentos,
  EstadoCarga,
  INTERVALO_SONDEO_MS,
  MAXIMO_SONDEOS,
  MENSAJES,
  Miga,
  PAGINA_GLOBAL,
  PoliticaSubida,
  ProgresoSubida,
  Solicitud,
  aArchivo,
  aArchivos,
  aContenidoCarpeta,
  aPolitica,
  aSolicitudes,
  coincideAnio,
  descargaDenegada,
  enColeccion,
  estaBloqueado,
  estaDisponible,
  estaPendiente,
  estadoHttp,
  fusionar,
  mensajeError,
  notaDeLaOficina,
  solicitudAbierta,
  tipoMIME,
  vinculos,
  vistaPreviaDenegada,
} from './documents.models';

/** Por qué el módulo no está disponible: la oficina no lo contrató (plan) o le quitó el acceso a este cliente (permiso). */
export type Disponibilidad = 'disponible' | 'plan' | 'permiso';

/** Espera del antivirus tras subir: 1.5 s × 20, igual que el portal. */
const INTENTOS_ESCANEO = 20;
const ESPERA_ESCANEO_MS = 1500;

const esperar = (ms: number) => new Promise<void>((resolver) => setTimeout(resolver, ms));

/**
 * Documentos del cliente con su oficina. Mismo contrato que `ServicioDocumentosAPI` del iPhone y que
 * `cloud-storage.service.ts` + `document-upload.service.ts` del portal web. Las pantallas observan las
 * señales; los filtros (año, colección, búsqueda, orden) son de cada pantalla.
 */
@Injectable({ providedIn: 'root' })
export class DocumentosService {
  private readonly http = inject(HttpClient);
  private readonly tokens = inject(CustomerTokenService);
  private readonly base = environment.apiUrl;

  /** El módulo está disponible para esta oficina y este cliente (`documents` + `cloudstorage.file.view`). */
  readonly disponibilidad = signal<Disponibilidad>('disponible');
  /** Permiso del portal para subir (`cloudstorage.file.upload`). */
  readonly puedeSubir = signal(true);
  /** Permiso del portal para descargar y ver (`cloudstorage.file.download`). */
  readonly puedeDescargar = signal(true);
  /** La regla general de la oficina para este cliente niega la subida. */
  readonly subidaDenegadaPorOficina = signal(false);
  readonly nombreOficina = signal('tu oficina');

  /** Lista global cargada hasta ahora (páginas de 100). */
  readonly archivos = signal<Archivo[]>([]);
  readonly estadoArchivos = signal<EstadoCarga>({ fase: 'cargando' });
  /** El servidor tiene más archivos de los cargados: los totales llevan "+". */
  readonly hayMasEnServidor = signal(false);
  readonly carpetasRaiz = signal<Carpeta[]>([]);
  readonly estadoCarpetas = signal<EstadoCarga>({ fase: 'cargando' });
  readonly solicitudes = signal<Solicitud[]>([]);
  /** false si el cliente no tiene acceso a las solicitudes: sin vínculos y solo subida general. */
  readonly solicitudesDisponibles = signal(true);

  /** Se puede ofrecer "Enviar documentos". */
  readonly puedeEnviar = computed(() => this.puedeSubir() && !this.subidaDenegadaPorOficina());
  readonly vinculos = computed(() => (this.solicitudesDisponibles() ? vinculos(this.solicitudes()) : new Map<string, Solicitud>()));
  /** Solicitudes que aceptan archivos (pendientes o enviadas). */
  readonly solicitudesAbiertas = computed(() => (this.solicitudesDisponibles() ? this.solicitudes().filter(solicitudAbierta) : []));

  private permisos: Set<string> | null = null;
  private modulos: Set<string> | null = null;
  private oficinaLeida = false;
  private politica: PoliticaSubida | null = null;
  private cuenta: string | null = null;
  private cargaEnCurso: Promise<void> | null = null;
  private cargandoMas = false;
  private turnoSondeo = 0;
  /** Carpetas por las que se pasó (nombre, reglas y camino) y archivos vistos dentro de carpetas. */
  private readonly carpetasVistas = new Map<string, { carpeta: Carpeta; migas: Miga[] }>();
  private readonly archivosVistos = new Map<string, Archivo>();

  // ---------- Carga ----------

  /** Carga acceso, archivos, carpetas raíz y solicitudes. No lanza: los fallos quedan en los estados. */
  cargar(): Promise<void> {
    this.cargaEnCurso ??= this.cargarTodo().finally(() => (this.cargaEnCurso = null));
    return this.cargaEnCurso;
  }

  private async cargarTodo(): Promise<void> {
    // Otra cuenta en el mismo teléfono no hereda la lista de la anterior.
    const identidad = this.identidad();
    if (identidad !== this.cuenta) {
      this.cuenta = identidad;
      this.turnoSondeo++;
      this.permisos = null;
      this.modulos = null;
      this.oficinaLeida = false;
      this.politica = null;
      this.carpetasVistas.clear();
      this.archivosVistos.clear();
      this.archivos.set([]);
      this.carpetasRaiz.set([]);
      this.solicitudes.set([]);
      this.hayMasEnServidor.set(false);
      this.subidaDenegadaPorOficina.set(false);
      this.nombreOficina.set('tu oficina');
      this.estadoArchivos.set({ fase: 'cargando' });
      this.estadoCarpetas.set({ fase: 'cargando' });
    }
    await this.cargarAcceso();
    if (this.disponibilidad() !== 'disponible') return;
    await Promise.all([this.recargarArchivos(), this.recargarCarpetas(), this.cargarSolicitudes()]);
  }

  private identidad(): string | null {
    const c = this.tokens.decodeToken();
    return c ? `${c.tenant_id}:${c.customer_id ?? ''}:${c.sub}` : null;
  }

  private idCliente(): string {
    const id = this.tokens.getCustomerIdFromToken();
    if (!id) throw new ErrorDocumentos(MENSAJES.sinSesion);
    return id;
  }

  private get<T = unknown>(ruta: string, params?: Record<string, string>): Promise<T> {
    return firstValueFrom(this.http.get<T>(this.base + ruta, { params }));
  }

  private post<T = unknown>(ruta: string, cuerpo: unknown, params?: Record<string, string>): Promise<T> {
    return firstValueFrom(this.http.post<T>(this.base + ruta, cuerpo, { params }));
  }

  /**
   * `GET /auth/me/access` (permisos con las denegaciones ya aplicadas y módulos del plan). Si falla, cae a
   * los permisos y el plan de `GET /auth/me`. Sin datos no se esconde nada: quien autoriza es el servidor.
   */
  private async cargarAcceso(): Promise<void> {
    type Perfil = { permissions?: string[]; plan?: { enabledModules?: string[] }; tenant?: { name?: string } };
    let perfil: Perfil | null = null;
    if (!this.oficinaLeida) {
      perfil = await this.get<Perfil>(environment.endpoints.userProfile).catch(() => null);
      const nombre = perfil?.tenant?.name?.trim();
      if (nombre) this.nombreOficina.set(nombre);
      this.oficinaLeida = perfil !== null;
    }
    const arranque = await this.get<{ effectivePermissions?: string[]; modules?: string[] }>('/auth/me/access').catch(() => null);
    if (Array.isArray(arranque?.effectivePermissions)) {
      this.permisos = new Set(arranque.effectivePermissions);
      this.modulos = Array.isArray(arranque.modules) ? new Set(arranque.modules) : null;
    } else if (this.permisos === null) {
      perfil ??= await this.get<Perfil>(environment.endpoints.userProfile).catch(() => null);
      if (perfil) {
        this.permisos = Array.isArray(perfil.permissions) ? new Set(perfil.permissions) : null;
        this.modulos = Array.isArray(perfil.plan?.enabledModules) ? new Set(perfil.plan.enabledModules) : null;
      }
    }
    // El plan se mira primero porque es la explicación más honesta.
    const moduloActivo = this.modulos ? this.modulos.has('documents') : true;
    const puede = (permiso: string) => this.permisos?.has(permiso) ?? true;
    this.disponibilidad.set(!moduloActivo ? 'plan' : puede('cloudstorage.file.view') ? 'disponible' : 'permiso');
    this.puedeSubir.set(moduloActivo && puede('cloudstorage.file.upload'));
    this.puedeDescargar.set(moduloActivo && puede('cloudstorage.file.download'));
  }

  private async pagina(saltar: number): Promise<Archivo[]> {
    return aArchivos(await this.get('/storage/files', { skip: String(saltar), take: String(PAGINA_GLOBAL) }));
  }

  async recargarArchivos(): Promise<void> {
    if (!this.archivos().length) this.estadoArchivos.set({ fase: 'cargando' });
    try {
      const pagina = await this.pagina(0);
      // Refrescar no borra lo traído con "Cargar más".
      const actuales = this.archivos();
      this.archivos.set(actuales.length > PAGINA_GLOBAL ? fusionar(actuales, pagina) : pagina);
      if (this.archivos().length <= PAGINA_GLOBAL) this.hayMasEnServidor.set(pagina.length >= PAGINA_GLOBAL);
      this.estadoArchivos.set({ fase: 'listo' });
      this.programarSondeo();
    } catch (error) {
      // 403: la oficina no habilitó Documentos para esta cuenta.
      if (estadoHttp(error) === 403) {
        this.disponibilidad.set('permiso');
        return;
      }
      if (!this.archivos().length) this.estadoArchivos.set({ fase: 'error', mensaje: mensajeError(error, MENSAJES.cargaArchivos) });
    }
  }

  async recargarCarpetas(): Promise<void> {
    if (!this.carpetasRaiz().length) this.estadoCarpetas.set({ fase: 'cargando' });
    try {
      const contenido = await this.contenidoCarpeta(null, 0, PAGINA_GLOBAL);
      this.carpetasRaiz.set(contenido.subfolders);
      this.estadoCarpetas.set({ fase: 'listo' });
    } catch (error) {
      if (!this.carpetasRaiz().length) this.estadoCarpetas.set({ fase: 'error', mensaje: mensajeError(error, MENSAJES.cargaCarpetas) });
    }
  }

  /** Siguiente página de la lista global. */
  async cargarMasArchivos(): Promise<void> {
    if (!this.hayMasEnServidor() || this.cargandoMas) return;
    this.cargandoMas = true;
    try {
      const pagina = await this.pagina(this.archivos().length);
      const conocidos = new Set(this.archivos().map((a) => a.id));
      this.archivos.update((lista) => [...lista, ...pagina.filter((a) => !conocidos.has(a.id))]);
      this.hayMasEnServidor.set(pagina.length >= PAGINA_GLOBAL);
    } finally {
      this.cargandoMas = false;
    }
  }

  /** Contenido de una carpeta (null = raíz), paginado. */
  async contenidoCarpeta(id: string | null, saltar: number, tomar: number): Promise<ContenidoCarpeta> {
    const params: Record<string, string> = { ownerType: 'Customer', ownerId: this.idCliente(), skip: String(saltar), take: String(tomar) };
    if (id) params['parentFolderId'] = id;
    const contenido = aContenidoCarpeta(await this.get('/storage/folders', params));
    // La regla general llega en cualquier carga de carpetas; sin ella no hay restricción.
    this.subidaDenegadaPorOficina.set(contenido.customerBaselineCapabilities ? !contenido.customerBaselineCapabilities.upload : false);
    for (const archivo of contenido.files) this.archivosVistos.set(archivo.id, archivo);
    return contenido;
  }

  private async cargarSolicitudes(): Promise<void> {
    // Como el portal: sin `tasks.portal.client_requests` no se pide la lista.
    if (this.permisos && !this.permisos.has('tasks.portal.client_requests')) {
      this.solicitudes.set([]);
      this.solicitudesDisponibles.set(false);
      return;
    }
    try {
      this.solicitudes.set(await this.pedirSolicitudes());
      this.solicitudesDisponibles.set(true);
    } catch (error) {
      // Un 403 deja la bóveda sin vínculos; otro fallo conserva lo último conocido.
      if (estadoHttp(error) === 403) this.solicitudesDisponibles.set(false);
    }
  }

  private async pedirSolicitudes(): Promise<Solicitud[]> {
    return aSolicitudes(await this.get('/tasks/portal/client-requests', { onlyOpen: 'false' }));
  }

  /** Mientras haya archivos en revisión se vuelve a consultar en segundo plano (4 s × 8), fusionando. */
  private programarSondeo(): void {
    const turno = ++this.turnoSondeo;
    if (!this.archivos().some(estaPendiente)) return;
    void (async () => {
      for (let i = 0; i < MAXIMO_SONDEOS; i++) {
        await esperar(INTERVALO_SONDEO_MS);
        if (turno !== this.turnoSondeo) return;
        const pagina = await this.pagina(0).catch(() => null);
        if (turno !== this.turnoSondeo) return;
        if (!pagina) continue;
        this.archivos.update((lista) => fusionar(lista, pagina));
        if (!this.archivos().some(estaPendiente)) return;
      }
    })();
  }

  // ---------- Consultas ----------

  /** Archivos de un año y una colección, sin ordenar. */
  archivosDe(anio: Anio, coleccion: Coleccion): Archivo[] {
    const enlaces = this.vinculos();
    const ahora = Date.now();
    return this.archivos().filter((a) => coincideAnio(a, anio) && enColeccion(a, coleccion, enlaces, ahora));
  }

  /** El archivo más reciente que se conoce con ese id (lista global o una carpeta abierta). */
  archivoConocido(id: string): Archivo | null {
    return this.archivos().find((a) => a.id === id) ?? this.archivosVistos.get(id) ?? null;
  }

  async archivo(id: string): Promise<Archivo> {
    const archivo = aArchivo(await this.get(`/storage/files/${encodeURIComponent(id)}`));
    if (!archivo) throw new ErrorDocumentos('No encontramos ese archivo.');
    this.archivosVistos.set(archivo.id, archivo);
    return archivo;
  }

  recordarCarpeta(carpeta: Carpeta, migas: Miga[]): void {
    this.carpetasVistas.set(carpeta.id, { carpeta, migas });
  }

  carpetaConocida(id: string): { carpeta: Carpeta; migas: Miga[] } | null {
    const vista = this.carpetasVistas.get(id);
    if (vista) return vista;
    const raiz = this.carpetasRaiz().find((c) => c.id === id);
    return raiz ? { carpeta: raiz, migas: [] } : null;
  }

  // ---------- Permisos por archivo ----------

  /** Se puede abrir la vista previa. Como en el portal, exige el permiso de descarga del portal. */
  puedeVer(a: Archivo): boolean {
    return estaDisponible(a) && this.puedeDescargar() && !vistaPreviaDenegada(a);
  }

  puedeBajar(a: Archivo): boolean {
    return estaDisponible(a) && this.puedeDescargar() && !descargaDenegada(a);
  }

  /** Por qué la descarga está bloqueada (nota de la oficina o texto fijo); null si no lo está. */
  motivoSinDescarga(a: Archivo): string | null {
    if (!estaDisponible(a)) return MENSAJES.noListo;
    if (!this.puedeDescargar()) return MENSAJES.descargaDesactivada;
    if (descargaDenegada(a)) return notaDeLaOficina(a) ?? MENSAJES.descargaDesactivada;
    return null;
  }

  motivoSinVistaPrevia(a: Archivo): string | null {
    if (!estaDisponible(a)) return estaBloqueado(a) ? MENSAJES.bloqueadoPorSeguridad : MENSAJES.noListo;
    if (!this.puedeDescargar()) return MENSAJES.vistaPreviaDesactivada;
    if (vistaPreviaDenegada(a)) return notaDeLaOficina(a) ?? MENSAJES.vistaPreviaDesactivada;
    return null;
  }

  // ---------- Descarga ----------

  /** Enlace firmado y temporal al archivo. Con `preview` el servidor lo juzga con el permiso de vista previa. */
  async urlDescarga(id: string, proposito: 'download' | 'preview'): Promise<string> {
    const respuesta = await this.post<{ downloadUrl?: string }>(
      `/storage/files/${encodeURIComponent(id)}/download-url`,
      {},
      proposito === 'preview' ? { purpose: 'preview' } : undefined,
    );
    if (!respuesta?.downloadUrl) throw new ErrorDocumentos(MENSAJES.descargaFallida);
    return respuesta.downloadUrl;
  }

  // ---------- Subida ----------

  /** Lo que la oficina deja subir a Documentos; null si no se pudo consultar (entonces valida el servidor). */
  async politicaSubida(): Promise<PoliticaSubida | null> {
    this.politica ??= await this.get('/storage/upload-policy', { folderType: 'Documents' })
      .then(aPolitica)
      .catch(() => null);
    return this.politica;
  }

  /**
   * Sube un archivo y espera el antivirus; con una solicitud como destino además lo adjunta a ella.
   *  1. `POST /storage/files/uploads` (carpeta Documents + año actual)
   *  2. POST firmado al almacenamiento (campos del formulario y, al final, el archivo; sin token)
   *  3. `POST /storage/files/{id}/complete` (dispara el antivirus)
   *  4. (solicitud) `POST /tasks/portal/client-requests/{id}/documents`
   */
  async enviar(archivo: File, destino: DestinoEnvio, progreso: (p: ProgresoSubida) => void): Promise<Archivo> {
    const idCliente = this.idCliente();
    const tipo = tipoMIME(archivo);
    progreso({ fase: 'subiendo', porcentaje: 0 });
    const iniciada = await this.post<{ fileId?: string; uploadUrl?: string; formData?: Record<string, string> }>('/storage/files/uploads', {
      originalName: archivo.name,
      contentType: tipo,
      sizeBytes: archivo.size,
      ownerType: 'Customer',
      ownerId: idCliente,
      folderType: 'Documents',
      // La carpeta Documents exige año fiscal: el actual, como el portal.
      taxYear: new Date().getFullYear(),
    });
    if (!iniciada?.fileId || !iniciada.uploadUrl) throw new ErrorDocumentos(MENSAJES.envioFallido);
    const idArchivo = iniciada.fileId;

    const cuerpo = new FormData();
    for (const [clave, valor] of Object.entries(iniciada.formData ?? {})) cuerpo.append(clave, valor);
    // El tipo de la parte debe coincidir con el declarado; Android a veces entrega el archivo sin tipo.
    cuerpo.append('file', archivo.type === tipo ? archivo : new File([archivo], archivo.name, { type: tipo }));
    await new Promise<void>((resolver, rechazar) => {
      this.http.post(iniciada.uploadUrl!, cuerpo, { reportProgress: true, observe: 'events', responseType: 'text' }).subscribe({
        next: (evento) => {
          if (evento.type === HttpEventType.UploadProgress && evento.total) {
            progreso({ fase: 'subiendo', porcentaje: Math.min(99, Math.round((evento.loaded / evento.total) * 100)) });
          }
        },
        error: rechazar,
        complete: resolver,
      });
    });

    await this.post(`/storage/files/${encodeURIComponent(idArchivo)}/complete`, {});
    progreso({ fase: 'escaneando', porcentaje: 100 });

    let escaneado = await this.archivo(idArchivo);
    for (let intento = 0; estaPendiente(escaneado) && intento < INTENTOS_ESCANEO; intento++) {
      await esperar(ESPERA_ESCANEO_MS);
      escaneado = await this.archivo(idArchivo);
    }

    if (destino.tipo === 'solicitud') {
      // Se vincula igual que en el portal, aunque el antivirus lo haya bloqueado.
      await this.post(`/tasks/portal/client-requests/${encodeURIComponent(destino.id)}/documents`, {
        fileId: idArchivo,
        displayName: archivo.name,
        contentType: tipo,
        sizeBytes: archivo.size,
      });
      const nuevas = await this.pedirSolicitudes().catch(() => null);
      if (nuevas) this.solicitudes.set(nuevas);
    }
    progreso({ fase: estaBloqueado(escaneado) ? 'bloqueado' : 'enviado', porcentaje: 100 });
    this.archivos.update((lista) => fusionar(lista, [escaneado]));
    if (estaPendiente(escaneado)) this.programarSondeo();
    return escaneado;
  }
}
