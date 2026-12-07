import { HttpErrorResponse } from '@angular/common/http';

// Modelos y lógica pura de "Documentos" (la bóveda del cliente). Misma lógica que la app de iPhone
// (`LogicaDocumentos.swift`) y que el portal web (`vault.logic.ts`): todo se calcula en el teléfono
// con `GET /storage/files`, `GET /storage/folders` y los `documents[].fileId` de las solicitudes.

// ---------- DTOs normalizados ----------

/** Lo que la oficina permite sobre un archivo o carpeta. Si no viene en la respuesta, todo está permitido. */
export interface Capacidades {
  preview: boolean;
  download: boolean;
  upload: boolean;
  delete: boolean;
  shareExternal: boolean;
}

/** Fila de `GET /storage/files`, `GET /storage/files/{id}` y `GET /storage/folders` (`FileResponse`). */
export interface Archivo {
  id: string;
  /** `Documents`, `Signatures`, `ClientForms`, `EmailIncoming`… */
  folderType: string;
  taxYear: number | null;
  originalName: string;
  declaredContentType: string;
  detectedContentType: string | null;
  sizeBytes: number;
  /** `PendingUpload`, `PendingScan`, `Scanning`, `Available`, `Infected`, `ScanFailed`, `SoftDeleted`, `BlockedByPolicy`, `PendingReview`. */
  status: string;
  /** `createdAtUtc` en milisegundos (0 si no vino). */
  creado: number;
  /** `scannedAtUtc` en milisegundos. */
  escaneado: number | null;
  capacidades: Capacidades | null;
  denyReason: string | null;
}

/** Subcarpeta de `GET /storage/folders` (`FolderResponse`). */
export interface Carpeta {
  id: string;
  parentFolderId: string | null;
  name: string;
  capacidades: Capacidades | null;
  denyReason: string | null;
}

/** `GET /storage/folders` (`FolderContentsResponse`). */
export interface ContenidoCarpeta {
  subfolders: Carpeta[];
  files: Archivo[];
  /** Total de archivos de la carpeta en el servidor (no solo los de esta página). */
  fileCount: number | null;
  /** Regla general de la oficina para este cliente; null = sin restricciones. */
  customerBaselineCapabilities: Capacidades | null;
}

/** `GET /storage/upload-policy?folderType=`: lo que la oficina deja subir al cliente. */
export interface PoliticaSubida {
  maxFileSizeBytes: number;
  allowedExtensions: string[];
  allowedContentTypes: string[];
}

/** Documento adjunto a una solicitud. */
export interface DocumentoSolicitud {
  id: string;
  fileId: string | null;
  /** `Pending`, `Available`, `Rejected`, `Detached`, `UnderReview`. */
  status: string | null;
}

/** Solicitud de documentación de la oficina, reducida a lo que usa Documentos. */
export interface Solicitud {
  id: string;
  title: string;
  /** `Pending`, `Submitted`, `Accepted`, `Rejected`, `Cancelled`. */
  status: string;
  dueAtUtc: string | null;
  /** Fecha civil `YYYY-MM-DD`, si el servidor la manda. */
  dueOn: string | null;
  documents: DocumentoSolicitud[];
}

export interface Miga {
  id: string | null;
  nombre: string;
}

export interface EstadoCarga {
  fase: 'cargando' | 'listo' | 'error';
  mensaje?: string;
}

/** A dónde van los archivos de "Enviar documentos": general (Documentos › año actual) o una solicitud abierta. */
export type DestinoEnvio = { tipo: 'general' } | { tipo: 'solicitud'; id: string };

export interface ProgresoSubida {
  fase: 'subiendo' | 'escaneando' | 'enviado' | 'bloqueado';
  /** 0–100. */
  porcentaje: number;
}

// ---------- Normalización (tolerante, como los decodificadores del iPhone) ----------

type Crudo = Record<string, unknown>;

function objeto(valor: unknown): Crudo | null {
  return valor && typeof valor === 'object' ? (valor as Crudo) : null;
}
function texto(valor: unknown): string | null {
  return typeof valor === 'string' ? valor : null;
}
function numero(valor: unknown): number | null {
  return typeof valor === 'number' && Number.isFinite(valor) ? valor : null;
}
function lista(valor: unknown): unknown[] {
  return Array.isArray(valor) ? valor : [];
}

/** Instante ISO → milisegundos. Sin zona se toma como UTC (los campos son `…AtUtc`). */
export function instante(valor: unknown): number | null {
  const s = texto(valor);
  if (!s) return null;
  const conZona = /[zZ]|[+-]\d{2}:?\d{2}$/.test(s) ? s : `${s}Z`;
  const ms = Date.parse(conZona);
  return Number.isNaN(ms) ? null : ms;
}

export function aCapacidades(valor: unknown): Capacidades | null {
  const c = objeto(valor);
  if (!c) return null;
  const si = (clave: string) => (typeof c[clave] === 'boolean' ? (c[clave] as boolean) : true);
  return {
    preview: si('preview'),
    download: si('download'),
    upload: si('upload'),
    delete: si('delete'),
    shareExternal: si('shareExternal'),
  };
}

export function aArchivo(valor: unknown): Archivo | null {
  const c = objeto(valor);
  const id = c ? texto(c['id']) : null;
  if (!c || !id) return null;
  return {
    id,
    folderType: texto(c['folderType']) ?? 'Documents',
    taxYear: numero(c['taxYear']),
    originalName: texto(c['originalName']) ?? 'Archivo',
    declaredContentType: texto(c['declaredContentType']) ?? '',
    detectedContentType: texto(c['detectedContentType']),
    sizeBytes: numero(c['sizeBytes']) ?? 0,
    status: texto(c['status']) ?? 'Available',
    creado: instante(c['createdAtUtc']) ?? 0,
    escaneado: instante(c['scannedAtUtc']),
    capacidades: aCapacidades(c['effectiveCapabilities']),
    denyReason: texto(c['denyReason']),
  };
}

export function aArchivos(valor: unknown): Archivo[] {
  return lista(valor)
    .map(aArchivo)
    .filter((a): a is Archivo => a !== null);
}

export function aCarpeta(valor: unknown): Carpeta | null {
  const c = objeto(valor);
  const id = c ? texto(c['id']) : null;
  if (!c || !id) return null;
  return {
    id,
    parentFolderId: texto(c['parentFolderId']),
    name: texto(c['name']) ?? 'Carpeta',
    capacidades: aCapacidades(c['effectiveCapabilities']),
    denyReason: texto(c['denyReason']),
  };
}

export function aContenidoCarpeta(valor: unknown): ContenidoCarpeta {
  const c = objeto(valor) ?? {};
  return {
    subfolders: lista(c['subfolders'])
      .map(aCarpeta)
      .filter((f): f is Carpeta => f !== null),
    files: aArchivos(c['files']),
    fileCount: numero(c['fileCount']),
    customerBaselineCapabilities: aCapacidades(c['customerBaselineCapabilities']),
  };
}

export function aSolicitudes(valor: unknown): Solicitud[] {
  const resultado: Solicitud[] = [];
  for (const fila of lista(valor)) {
    const c = objeto(fila);
    const id = c ? texto(c['id']) : null;
    if (!c || !id) continue;
    const documentos: DocumentoSolicitud[] = [];
    for (const d of lista(c['documents'])) {
      const doc = objeto(d);
      if (doc) documentos.push({ id: texto(doc['id']) ?? '', fileId: texto(doc['fileId']), status: texto(doc['status']) });
    }
    resultado.push({
      id,
      title: texto(c['title']) ?? 'Solicitud',
      status: texto(c['status']) ?? '',
      dueAtUtc: texto(c['dueAtUtc']),
      dueOn: texto(c['dueOn']),
      documents: documentos,
    });
  }
  return resultado;
}

export function aPolitica(valor: unknown): PoliticaSubida | null {
  const c = objeto(valor);
  const maximo = c ? numero(c['maxFileSizeBytes']) : null;
  if (!c || maximo === null) return null;
  const textos = (v: unknown) => lista(v).filter((x): x is string => typeof x === 'string');
  return {
    maxFileSizeBytes: maximo,
    allowedExtensions: textos(c['allowedExtensions']),
    allowedContentTypes: textos(c['allowedContentTypes']),
  };
}

// ---------- Estado de un archivo ----------

/** Todavía lo revisa el antivirus. */
export const estaPendiente = (a: Archivo) => ['PendingUpload', 'PendingScan', 'Scanning'].includes(a.status);
export const estaBloqueado = (a: Archivo) => ['Infected', 'ScanFailed', 'BlockedByPolicy'].includes(a.status);
export const estaDisponible = (a: Archivo) => a.status === 'Available';
/** La oficina desactivó la vista previa de este archivo. */
export const vistaPreviaDenegada = (a: Archivo) => (a.capacidades ? !a.capacidades.preview : false);
/** La oficina desactivó la descarga de este archivo. */
export const descargaDenegada = (a: Archivo) => (a.capacidades ? !a.capacidades.download : false);
export const algunaDenegada = (c: Capacidades | null) =>
  !!c && (!c.preview || !c.download || !c.upload || !c.delete || !c.shareExternal);
/** Nota de la oficina, si escribió una. */
export const notaDeLaOficina = (a: { denyReason: string | null }) => a.denyReason?.trim() || null;
/** Acepta archivos: pendiente o enviada. */
export const solicitudAbierta = (s: Solicitud) => s.status === 'Pending' || s.status === 'Submitted';

export type Tono = 'info' | 'aviso' | 'peligro' | 'exito';

/** Estado en palabras del cliente; nunca el estado técnico. */
export interface EstadoVisible {
  tono: Tono;
  texto: string;
  /** Versión corta para la fila de la lista. */
  corto: string;
}

export function estadoVisible(a: Archivo): EstadoVisible | null {
  if (estaPendiente(a)) return { tono: 'info', texto: 'Buscando virus', corto: 'Analizando…' };
  if (a.status === 'PendingReview') return { tono: 'aviso', texto: 'En revisión', corto: 'En revisión' };
  if (a.status === 'BlockedByPolicy') {
    return { tono: 'peligro', texto: 'Bloqueado: va contra nuestra política de contenido', corto: 'Bloqueado' };
  }
  if (estaBloqueado(a)) return { tono: 'peligro', texto: 'Bloqueado por el análisis de seguridad', corto: 'Bloqueado' };
  if (a.folderType === 'Signatures') return { tono: 'exito', texto: 'Firmado', corto: 'Firmado' };
  return null;
}

/** Nombre de la ubicación a partir del `folderType` (la lista global no trae la carpeta). */
export function ubicacion(a: Archivo): string {
  switch (a.folderType) {
    case 'Receipts':
      return 'Recibos';
    case 'Invoices':
      return 'Facturas';
    case 'EmailIncoming':
    case 'EmailOutgoing':
      return 'Correo';
    case 'Tasks':
      return 'Solicitudes';
    case 'Signatures':
      return 'Documentos firmados';
    case 'Recordings':
      return 'Grabaciones';
    case 'Transcripts':
      return 'Transcripciones';
    case 'ClientForms':
      return 'Adjuntos de formularios';
    default:
      return 'Documentos';
  }
}

// ---------- Años fiscales ----------

/** Año fiscal elegido: todos, sin año, o un año. */
export type Anio = 'todos' | 'sin' | number;

export const anioId = (a: Anio) => String(a);
export function anioDesdeId(id: string | null): Anio {
  if (id === 'sin') return 'sin';
  const n = id ? Number(id) : NaN;
  return Number.isInteger(n) ? n : 'todos';
}
/** Texto corto de la píldora. */
export const anioCorto = (a: Anio) => (a === 'todos' ? 'Todos' : a === 'sin' ? 'Sin año' : String(a));
export const anioLargo = (a: Anio) => (a === 'todos' ? 'Todos los años' : a === 'sin' ? 'Sin año fiscal' : `Año fiscal ${a}`);

export function coincideAnio(a: Archivo, anio: Anio): boolean {
  if (anio === 'todos') return true;
  if (anio === 'sin') return a.taxYear === null;
  return a.taxYear === anio;
}

export interface PestanaAnio {
  anio: Anio;
  cuenta: number;
}

/** Años de mayor a menor, luego "Todos" y "Sin año" (este último solo si hay alguno), como en el iPhone. */
export function pestanasAnio(archivos: Archivo[]): PestanaAnio[] {
  const anios = [...new Set(archivos.map((a) => a.taxYear).filter((y): y is number => y !== null))].sort((a, b) => b - a);
  const pestanas: PestanaAnio[] = anios.map((anio) => ({ anio, cuenta: archivos.filter((a) => a.taxYear === anio).length }));
  pestanas.push({ anio: 'todos', cuenta: archivos.length });
  const sin = archivos.filter((a) => a.taxYear === null).length;
  if (sin > 0) pestanas.push({ anio: 'sin', cuenta: sin });
  return pestanas;
}

/** Resumen de un año fiscal para la tarjeta de vidrio. */
export interface ResumenAnio {
  anio: Anio;
  cuenta: number;
  total: number;
  ultimoAgregado: number | null;
  necesitanAtencion: number;
}

export function resumenAnio(archivos: Archivo[], anio: Anio): ResumenAnio {
  const delAnio = archivos.filter((a) => coincideAnio(a, anio));
  return {
    anio,
    cuenta: delAnio.length,
    total: archivos.length,
    ultimoAgregado: delAnio.length ? Math.max(...delAnio.map((a) => a.creado)) : null,
    necesitanAtencion: delAnio.filter((a) => !estaDisponible(a)).length,
  };
}

// ---------- Colecciones ----------

export type Coleccion = 'todos' | 'recientes' | 'firmados' | 'solicitudes' | 'formularios' | 'correo' | 'atencion';

export const COLECCIONES: Coleccion[] = ['todos', 'recientes', 'firmados', 'solicitudes', 'formularios', 'correo', 'atencion'];

export const TITULO_COLECCION: Record<Coleccion, string> = {
  todos: 'Todos los documentos',
  recientes: 'Agregados recientemente',
  firmados: 'Firmados',
  solicitudes: 'Enviados para solicitudes',
  formularios: 'Adjuntos de formularios',
  correo: 'Del correo',
  atencion: 'Necesitan atención',
};

export const TITULO_CORTO_COLECCION: Record<Coleccion, string> = {
  todos: 'Todos',
  recientes: 'Recientes',
  firmados: 'Firmados',
  solicitudes: 'Solicitudes',
  formularios: 'Formularios',
  correo: 'Del correo',
  atencion: 'Atención',
};

export const ICONO_COLECCION: Record<Coleccion, string> = {
  todos: 'documents-outline',
  recientes: 'time-outline',
  firmados: 'create-outline',
  solicitudes: 'clipboard-outline',
  formularios: 'attach-outline',
  correo: 'mail-outline',
  atencion: 'warning-outline',
};

export function coleccionDesdeId(id: string | null): Coleccion {
  return COLECCIONES.includes(id as Coleccion) ? (id as Coleccion) : 'todos';
}

/** "Agregados recientemente" = últimos 30 días. */
export const DIAS_RECIENTES = 30;
/** Tamaño de página de la lista global: coincide con el tope real del servidor (100). */
export const PAGINA_GLOBAL = 100;
/** Filas visibles por tanda ("Cargar más"). */
export const PAGINA_VISIBLE = 25;
/** Auto-refresco mientras hay archivos en revisión: cada 4 s, hasta 8 veces. */
export const INTERVALO_SONDEO_MS = 4000;
export const MAXIMO_SONDEOS = 8;

/** `fileId` enviado a una solicitud → la solicitud (para "Para: …"). Los adjuntos desvinculados no cuentan. */
export function vinculos(solicitudes: Solicitud[]): Map<string, Solicitud> {
  const mapa = new Map<string, Solicitud>();
  for (const solicitud of solicitudes) {
    for (const documento of solicitud.documents) {
      if (documento.fileId && documento.status !== 'Detached') mapa.set(documento.fileId, solicitud);
    }
  }
  return mapa;
}

export function enColeccion(a: Archivo, coleccion: Coleccion, enlaces: Map<string, Solicitud>, ahora = Date.now()): boolean {
  switch (coleccion) {
    case 'todos':
      return true;
    case 'recientes':
      return ahora - a.creado <= DIAS_RECIENTES * 86_400_000;
    case 'firmados':
      return a.folderType === 'Signatures';
    case 'solicitudes':
      return enlaces.has(a.id);
    case 'formularios':
      return a.folderType === 'ClientForms';
    case 'correo':
      return a.folderType === 'EmailIncoming' || a.folderType === 'EmailOutgoing';
    case 'atencion':
      return a.status !== 'Available';
  }
}

export function conteos(archivos: Archivo[], anio: Anio, enlaces: Map<string, Solicitud>): Record<Coleccion, number> {
  const delAnio = archivos.filter((a) => coincideAnio(a, anio));
  const ahora = Date.now();
  const resultado = {} as Record<Coleccion, number>;
  for (const coleccion of COLECCIONES) {
    resultado[coleccion] = delAnio.filter((a) => enColeccion(a, coleccion, enlaces, ahora)).length;
  }
  return resultado;
}

// ---------- Tipo, orden y grupos ----------

export type TipoArchivo = 'documento' | 'hojaCalculo' | 'imagen' | 'presentacion' | 'comprimido' | 'otro';

export const TIPOS_ARCHIVO: TipoArchivo[] = ['documento', 'hojaCalculo', 'imagen', 'presentacion', 'comprimido', 'otro'];

export const TITULO_TIPO: Record<TipoArchivo, string> = {
  documento: 'Documento',
  hojaCalculo: 'Hoja de cálculo',
  imagen: 'Imagen',
  presentacion: 'Presentación',
  comprimido: 'Comprimido',
  otro: 'Archivo',
};

export const PLURAL_TIPO: Record<TipoArchivo, string> = {
  documento: 'Documentos',
  hojaCalculo: 'Hojas de cálculo',
  imagen: 'Imágenes',
  presentacion: 'Presentaciones',
  comprimido: 'Comprimidos',
  otro: 'Otros archivos',
};

export const ICONO_TIPO: Record<TipoArchivo, string> = {
  documento: 'document-text-outline',
  hojaCalculo: 'grid-outline',
  imagen: 'image-outline',
  presentacion: 'easel-outline',
  comprimido: 'archive-outline',
  otro: 'document-outline',
};

export type Orden = 'recientes' | 'nombre' | 'tamano';
export const ORDENES: Orden[] = ['recientes', 'nombre', 'tamano'];
export const TITULO_ORDEN: Record<Orden, string> = { recientes: 'Más recientes', nombre: 'Nombre', tamano: 'Tamaño' };

/** Extensión en minúsculas, sin punto. */
export function extensionDe(nombre: string): string {
  const punto = nombre.lastIndexOf('.');
  return punto > 0 ? nombre.slice(punto + 1).toLowerCase() : '';
}

const EXTENSIONES_IMAGEN = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'svg', 'webp', 'heic'];

export function categoria(nombre: string): TipoArchivo {
  const ext = extensionDe(nombre);
  if (['pdf', 'doc', 'docx', 'txt', 'rtf', 'odt'].includes(ext)) return 'documento';
  if (['xls', 'xlsx', 'csv'].includes(ext)) return 'hojaCalculo';
  if (['ppt', 'pptx'].includes(ext)) return 'presentacion';
  if (EXTENSIONES_IMAGEN.includes(ext)) return 'imagen';
  if (['zip', 'rar', '7z'].includes(ext)) return 'comprimido';
  return 'otro';
}

/** Imágenes que el WebView de Android pinta sin ayuda (HEIC y BMP raros quedan fuera). */
export function esImagenVisible(nombre: string): boolean {
  return ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'svg'].includes(extensionDe(nombre));
}

export function ordenar(archivos: Archivo[], orden: Orden): Archivo[] {
  const copia = [...archivos];
  switch (orden) {
    case 'nombre':
      return copia.sort((a, b) => a.originalName.localeCompare(b.originalName, 'es', { sensitivity: 'base' }));
    case 'tamano':
      return copia.sort((a, b) => b.sizeBytes - a.sizeBytes);
    case 'recientes':
      return copia.sort((a, b) => b.creado - a.creado);
  }
}

/** Filtro de la lista: texto en el nombre y categoría (null = todas). */
export function filtrar(archivos: Archivo[], busqueda: string, tipo: TipoArchivo | null): Archivo[] {
  const termino = busqueda.trim().toLowerCase();
  return archivos.filter(
    (a) => (!termino || a.originalName.toLowerCase().includes(termino)) && (tipo === null || categoria(a.originalName) === tipo),
  );
}

export interface GrupoMes {
  titulo: string;
  archivos: Archivo[];
}

/** Grupos por mes conservando el orden (solo tiene sentido con "Más recientes"). */
export function gruposPorMes(archivos: Archivo[]): GrupoMes[] {
  const grupos: GrupoMes[] = [];
  for (const archivo of archivos) {
    const titulo = fechaMes(archivo.creado);
    const ultimo = grupos[grupos.length - 1];
    if (ultimo && ultimo.titulo === titulo) ultimo.archivos.push(archivo);
    else grupos.push({ titulo, archivos: [archivo] });
  }
  return grupos;
}

/** Mezcla una página recién traída sobre lo que ya se tiene: actualiza los conocidos y pone delante los nuevos. */
export function fusionar(actuales: Archivo[], pagina: Archivo[]): Archivo[] {
  const frescos = new Map<string, Archivo>();
  for (const a of pagina) if (!frescos.has(a.id)) frescos.set(a.id, a);
  const conocidos = new Set(actuales.map((a) => a.id));
  return [...pagina.filter((a) => !conocidos.has(a.id)), ...actuales.map((a) => frescos.get(a.id) ?? a)];
}

// ---------- Formato ----------

/** B, KB (redondeado) o MB con un decimal, como el portal. */
export function formatoBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

const LOCAL = 'es-US';
const F_DIA_MES = new Intl.DateTimeFormat(LOCAL, { day: 'numeric', month: 'short' });
const F_DIA_MES_ANIO = new Intl.DateTimeFormat(LOCAL, { day: 'numeric', month: 'short', year: 'numeric' });
const F_MES_ANIO = new Intl.DateTimeFormat(LOCAL, { month: 'long', year: 'numeric' });
const F_LARGA = new Intl.DateTimeFormat(LOCAL, { day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' });

function mismoDia(a: Date, b: Date): boolean {
  return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

/** "14 nov", o "14 nov 2025" si es de otro año. */
export function fechaCorta(ms: number): string {
  if (!ms) return '—';
  const fecha = new Date(ms);
  const formato = fecha.getFullYear() === new Date().getFullYear() ? F_DIA_MES : F_DIA_MES_ANIO;
  return formato.format(fecha).replace(/\./g, '');
}

/** "hoy", "ayer" o la fecha corta. */
export function fechaRelativa(ms: number): string {
  const fecha = new Date(ms);
  const hoy = new Date();
  if (mismoDia(fecha, hoy)) return 'hoy';
  const ayer = new Date(hoy);
  ayer.setDate(hoy.getDate() - 1);
  if (mismoDia(fecha, ayer)) return 'ayer';
  return fechaCorta(ms);
}

/** "NOVIEMBRE DE 2026". */
export function fechaMes(ms: number): string {
  return ms ? F_MES_ANIO.format(new Date(ms)).toUpperCase() : 'SIN FECHA';
}

/** "14 nov 2026, 3:20 p. m.". */
export function fechaLarga(ms: number): string {
  return ms ? F_LARGA.format(new Date(ms)).replace(/(\w)\.(?=\s|,)/g, '$1') : '—';
}

/** "1 archivo" / "3 archivos". */
export const cuentaArchivos = (n: number) => `${n} ${n === 1 ? 'archivo' : 'archivos'}`;

/** "PDF" para la fila: la extensión en mayúsculas o el nombre de la categoría. */
export function tipoVisible(nombre: string): string {
  const ext = extensionDe(nombre);
  return !ext || ext.length > 5 ? TITULO_TIPO[categoria(nombre)] : ext.toUpperCase();
}

/** Vencimiento de una solicitud: la fecha civil (`dueOn`) gana al instante, como en el portal. */
export function vencimiento(s: Solicitud): number | null {
  const civil = s.dueOn ? /^(\d{4})-(\d{2})-(\d{2})/.exec(s.dueOn) : null;
  if (civil) return new Date(Number(civil[1]), Number(civil[2]) - 1, Number(civil[3])).getTime();
  return instante(s.dueAtUtc);
}

const MIME_POR_EXTENSION: Record<string, string> = {
  pdf: 'application/pdf',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  gif: 'image/gif',
  bmp: 'image/bmp',
  webp: 'image/webp',
  heic: 'image/heic',
  svg: 'image/svg+xml',
  txt: 'text/plain',
  csv: 'text/csv',
  rtf: 'application/rtf',
  doc: 'application/msword',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  xls: 'application/vnd.ms-excel',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ppt: 'application/vnd.ms-powerpoint',
  pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  odt: 'application/vnd.oasis.opendocument.text',
  zip: 'application/zip',
  rar: 'application/vnd.rar',
  '7z': 'application/x-7z-compressed',
};

/** Tipo MIME de un archivo local: el que da el sistema o, si viene vacío (pasa en Android), por extensión. */
export function tipoMIME(archivo: { name: string; type?: string }): string {
  return archivo.type || MIME_POR_EXTENSION[extensionDe(archivo.name)] || 'application/octet-stream';
}

/** "PDF, DOCX, XLSX y 9 más · hasta 25.0 MB". */
export function pistaSubida(politica: PoliticaSubida): string {
  const nombres = politica.allowedExtensions.map((e) => e.replace('.', '').toUpperCase());
  const mas = nombres.length > 6 ? ` y ${nombres.length - 6} más` : '';
  return `${nombres.slice(0, 6).join(', ')}${mas} · hasta ${formatoBytes(politica.maxFileSizeBytes)}`;
}

/** Por qué este archivo no se puede subir, o null si se puede. */
export function rechazoPolitica(politica: PoliticaSubida, archivo: File): string | null {
  const punto = archivo.name.lastIndexOf('.');
  const ext = punto >= 0 ? archivo.name.slice(punto).toLowerCase() : '';
  const tipo = tipoMIME(archivo).toLowerCase();
  if (
    !politica.allowedExtensions.some((e) => e.toLowerCase() === ext) ||
    !politica.allowedContentTypes.some((t) => t.toLowerCase() === tipo)
  ) {
    return MENSAJES.tipoNoAdmitido(archivo.name);
  }
  if (archivo.size > politica.maxFileSizeBytes) return `${archivo.name} pesa más de ${formatoBytes(politica.maxFileSizeBytes)}.`;
  return null;
}

// ---------- Mensajes ----------

export const MENSAJES = {
  cargaArchivos: 'No pudimos cargar tus documentos.',
  cargaCarpetas: 'No pudimos cargar tus carpetas.',
  cargaCarpeta: 'No pudimos cargar esta carpeta.',
  cargarMas: 'No pudimos cargar más archivos. Inténtalo de nuevo.',
  envioFallido: 'No pudimos enviar este archivo. Inténtalo de nuevo.',
  descargaFallida: 'No pudimos descargar este archivo. Inténtalo de nuevo.',
  vistaPreviaFallida: 'No pudimos cargar la vista previa.',
  noListo: 'Este archivo todavía no está listo.',
  bloqueadoPorSeguridad: 'Este archivo fue bloqueado por el análisis de seguridad.',
  descargaDesactivada: 'Tu oficina desactivó la descarga',
  vistaPreviaDesactivada: 'Tu oficina desactivó la vista previa',
  demasiadasSolicitudes: 'Estás haciendo solicitudes demasiado rápido. Espera un momento e inténtalo de nuevo.',
  sobrecarga: 'Estamos recibiendo más solicitudes de lo normal. Inténtalo de nuevo en un momento.',
  sinConexion: 'No hay conexión. Revisa tu internet e inténtalo de nuevo.',
  sinSesion: 'Tu sesión no tiene un cliente asociado. Vuelve a iniciar sesión.',
  archivoVacio: (nombre: string) => `${nombre} está vacío. Elige un archivo con contenido.`,
  tipoNoAdmitido: (nombre: string) => `${nombre} no es un tipo de archivo que tu oficina acepte.`,
};

/** Error con un texto ya listo para mostrar. */
export class ErrorDocumentos extends Error {}

export function estadoHttp(error: unknown): number | null {
  return error instanceof HttpErrorResponse ? error.status : null;
}

/** `code` del cuerpo del error del backend (`{ code, message }`). */
export function codigoError(error: unknown): string | null {
  if (!(error instanceof HttpErrorResponse)) return null;
  let cuerpo: unknown = error.error;
  if (typeof cuerpo === 'string' && cuerpo.trim().startsWith('{')) {
    try {
      cuerpo = JSON.parse(cuerpo);
    } catch {
      return null;
    }
  }
  const c = objeto(cuerpo);
  return c ? texto(c['code']) : null;
}

/** Rechazo del servidor que no se arregla reintentando; null = fallo pasajero. */
export function rechazoDefinitivo(error: unknown, nombre: string): string | null {
  switch (codigoError(error)) {
    case 'File.UnsupportedType':
      return MENSAJES.tipoNoAdmitido(nombre);
    case 'File.TooLarge':
      return `${nombre} pesa más de lo que tu oficina permite.`;
    case 'File.InvalidSize':
      return MENSAJES.archivoVacio(nombre);
    case 'StorageQuota.Exceeded':
      return 'El almacenamiento de tu oficina está lleno, así que este archivo no se puede enviar. Contacta a tu oficina.';
    default:
      return null;
  }
}

/** El texto de "espera y reintenta" si el error es de límite de peticiones o de red; si no, el de reserva. */
export function mensajeError(error: unknown, porDefecto: string): string {
  if (error instanceof ErrorDocumentos) return error.message;
  if (!(error instanceof HttpErrorResponse)) return porDefecto;
  if (error.status === 0) return MENSAJES.sinConexion;
  const codigo = codigoError(error);
  if (error.status === 429 && (codigo === null || codigo === 'RateLimit.Exceeded')) return MENSAJES.demasiadasSolicitudes;
  if (error.status === 503 && (codigo === null || codigo === 'LoadShedding.Active')) return MENSAJES.sobrecarga;
  return porDefecto;
}
