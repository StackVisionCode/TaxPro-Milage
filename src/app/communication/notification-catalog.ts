import { campaignActionButton } from './campaign-action';
import { AppNotice } from './communication.model';

/**
 * Textos, íconos y destinos de las notificaciones, iguales a los del iPhone
 * (`ModelosNotificaciones.swift`) y al portal web (`notification-i18n`, `notification-route-resolver`).
 */

/** A dónde lleva una notificación dentro de la app. */
export type NoticeTarget =
  | { kind: 'conversation'; id: string | null }
  | { kind: 'meeting'; id: string | null }
  | { kind: 'call'; id: string }
  | { kind: 'route'; path: string; query?: Record<string, string>; section: string };

function value(n: AppNotice, key: string): string | null {
  const raw = n.resourceContext?.[key];
  return raw ? String(raw) : null;
}

/** El id va en la ruta: si no tiene forma de id se abre la lista. */
function requestRoute(base: string, id: string | null): NoticeTarget {
  return { kind: 'route', path: id && /^[\w-]+$/.test(id) ? base + id : '/portal/requests', section: 'Solicitudes' };
}

/** Datos de un aviso del teléfono (push o local) que apuntan a una solicitud o formulario → su ruta; si no, null. */
export function pushRequestPath(data: Record<string, unknown>): string | null {
  const text = (key: string) => (typeof data[key] === 'string' ? (data[key] as string) : '');
  if (!['form_request', 'client_form', 'client_request'].includes(text('resourceType').toLowerCase())) return null;
  const target = noticeTarget({
    kind: '',
    resourceType: text('resourceType'),
    resourceId: text('resourceId'),
    resourceContext: { requestId: text('requestId'), formRequestId: text('formRequestId') },
    metadata: {},
  } as unknown as AppNotice);
  return target?.kind === 'route' ? target.path : null;
}

/** Destino de la notificación, o null si no se puede abrir nada desde la app. */
export function noticeTarget(n: AppNotice): NoticeTarget | null {
  const id = n.resourceId || null;
  // Aviso de campaña: su acción es una lista cerrada (hoy solo el chat).
  if (campaignActionButton(n, 'es')?.section === 'chat') return { kind: 'conversation', id: null };
  switch ((n.resourceType ?? '').toLowerCase()) {
    // Directo al formulario o a la solicitud, donde se sube el documento.
    case 'form_request':
    case 'client_form':
      return requestRoute('/portal/requests/forms/', value(n, 'requestId') ?? value(n, 'formRequestId') ?? id);
    case 'client_request':
      return requestRoute('/portal/requests/', value(n, 'requestId') ?? id);
    case 'task':
    case 'reminder':
      return requestRoute('/portal/requests/', null);
    case 'meeting':
      return { kind: 'meeting', id: value(n, 'meetingId') ?? id };
    case 'appointment': {
      const appointmentId = value(n, 'appointmentId') ?? id;
      return {
        kind: 'route',
        path: '/portal/calendar',
        section: 'Calendario',
        ...(appointmentId ? { query: { appointmentId } } : {}),
      };
    }
    case 'recording': {
      const callId = value(n, 'callId');
      if (callId) return { kind: 'call', id: callId };
      const meetingId = value(n, 'meetingId');
      return meetingId ? { kind: 'meeting', id: meetingId } : null;
    }
    case 'call':
      return id || value(n, 'callId') ? { kind: 'call', id: (value(n, 'callId') ?? id)! } : null;
    case 'conversation':
      return { kind: 'conversation', id: value(n, 'conversationId') ?? id };
    case 'customer_documents':
    case 'document':
    case 'file': {
      const fileId = value(n, 'fileId') ?? id;
      return {
        kind: 'route',
        path: '/portal/documents',
        section: 'Documentos',
        ...(fileId ? { query: { fileId } } : {}),
      };
    }
    case 'financial_import_batch': {
      const batchId = value(n, 'batchId') ?? id;
      return {
        kind: 'route',
        path: '/portal/finances',
        section: 'Finanzas',
        ...(batchId ? { query: { batchId } } : {}),
      };
    }
    case 'support_ticket': {
      const ticket = value(n, 'ticketId') ?? id;
      return { kind: 'route', path: '/portal/support', section: 'Soporte', ...(ticket ? { query: { ticket } } : {}) };
    }
  }
  // Backends anteriores: el contexto trae el recurso aunque el tipo no lo diga.
  const meetingId = value(n, 'meetingId');
  if (meetingId) return { kind: 'meeting', id: meetingId };
  const callId = value(n, 'callId');
  return callId ? { kind: 'call', id: callId } : null;
}

/** Qué hacer cuando la notificación no tiene destino dentro de la app. */
export function noticeHint(n: AppNotice): string {
  switch ((n.resourceType ?? '').toLowerCase()) {
    case 'signature_request':
      return 'Abre el correo que te acabamos de enviar para revisar y firmar el documento. El enlace de firma es personal y está en tu bandeja de entrada.';
    case 'invoice':
    case 'billing':
      return 'La factura se envió a tu correo. Si necesitas otra copia, comunícate con tu oficina.';
    case 'email_thread':
      return 'Abre el mensaje directamente desde la cuenta de correo donde lo recibiste.';
    case 'recording':
      return 'Tu oficina te compartirá los detalles. No necesitas hacer nada desde la app.';
    default:
      return 'No necesitas hacer nada desde la app para esta notificación.';
  }
}

export function noticeLook(n: AppNotice): { icon: string; tone: string } {
  const kind = (n.kind ?? '').toLowerCase();
  const resource = (n.resourceType ?? '').toLowerCase();
  switch (kind) {
    case 'document_requested':
      return { icon: 'document-text-outline', tone: 'butter' };
    case 'document_accepted':
    case 'document_signed':
    case 'signature.document.signed':
    case 'signature.request.completed':
    case 'calendar.booking_confirmed':
      return { icon: 'checkmark-circle-outline', tone: 'mint' };
    case 'document_rejected':
    case 'tasks.client_request_document_rejected':
    case 'tasks.attachment_rejected':
    case 'signature.signer.rejected':
    case 'calendar.booking_declined':
    case 'calendar.appointment_cancelled':
      return { icon: 'close-circle-outline', tone: 'rose' };
    case 'message':
      return { icon: 'chatbubble-outline', tone: '' };
    case 'call_missed':
    case 'communication.call.missed':
      return { icon: 'call-outline', tone: 'rose' };
    case 'meeting_invitation':
    case 'communication.meeting.invitation_created':
      return { icon: 'videocam-outline', tone: 'lilac' };
    case 'system_alert':
    case 'auth.security_alert':
      return { icon: 'alert-circle-outline', tone: 'butter' };
    case 'signature.signer.invited':
      return { icon: 'create-outline', tone: 'butter' };
    case 'billing.invoice_sent_to_customer':
      return { icon: 'cash-outline', tone: 'mint' };
  }
  if (kind.startsWith('calendar.') || resource === 'appointment') return { icon: 'calendar-outline', tone: 'lilac' };
  if (
    kind.startsWith('tasks.') ||
    kind.startsWith('reminders.') ||
    ['client_request', 'task', 'reminder', 'form_request', 'client_form'].includes(resource)
  )
    return { icon: 'document-text-outline', tone: 'butter' };
  if (resource === 'meeting' || resource === 'recording' || n.resourceContext?.['meetingId'])
    return { icon: 'videocam-outline', tone: 'lilac' };
  if (resource === 'conversation') return { icon: 'chatbubble-outline', tone: '' };
  if (resource === 'call' || n.resourceContext?.['callId']) return { icon: 'call-outline', tone: 'rose' };
  if (kind.startsWith('financial.') || resource === 'financial_import_batch')
    return { icon: 'bar-chart-outline', tone: '' };
  if (kind.startsWith('cloudstorage.') || ['customer_documents', 'document', 'file'].includes(resource))
    return { icon: 'folder-outline', tone: '' };
  if (resource === 'support_ticket') return { icon: 'help-buoy-outline', tone: '' };
  return { icon: 'notifications-outline', tone: 'neutral' };
}

const CATEGORIES: Record<string, string> = {
  general: 'General',
  documents: 'Documentos',
  document: 'Documentos',
  tasks: 'Tareas',
  task: 'Tareas',
  calendar: 'Calendario',
  communication: 'Comunicación',
  billing: 'Facturación',
  security: 'Seguridad',
  signature: 'Firmas',
  financial: 'Finanzas',
  support: 'Soporte',
  system: 'Sistema',
};
export function noticeCategory(n: AppNotice): string {
  if (!n.category) return 'General';
  return CATEGORIES[n.category.toLowerCase()] ?? n.category;
}
export function noticePriority(n: AppNotice): string {
  return n.priority === 'Urgent' ? 'Urgente' : n.priority === 'High' ? 'Alta' : n.priority === 'Low' ? 'Baja' : 'Normal';
}

/** Título y cuerpo en español por tipo; si el tipo no está aquí se usa el texto del servidor. */
const BY_KIND: Record<string, [string, string]> = {
  'cloudstorage.file.blocked_by_policy': ['Archivo bloqueado', 'Un archivo fue bloqueado porque va contra nuestra política de contenido.'],
  'cloudstorage.file.pending_review': ['Archivo en revisión', 'Un archivo está en revisión según nuestra política de contenido. Estará disponible cuando se apruebe.'],
  'cloudstorage.file.infected': ['Amenaza detectada en un archivo', 'Revisa el archivo afectado y toma una acción.'],
  'cloudstorage.storage_limit_exceeded': ['Límite de almacenamiento alcanzado', 'Libera espacio o actualiza la configuración de almacenamiento.'],
  'cloudstorage.sharelink.folder_item_added': ['Nuevo elemento en una carpeta compartida', 'Se agregó un elemento a una carpeta que compartiste.'],
  'cloudstorage.file.blocked_by_dmca_takedown': ['Archivo restringido por un aviso legal', 'Revisa la restricción legal aplicada a este archivo.'],
  'cloudstorage.file.reinstated_from_takedown': ['Acceso al archivo restaurado', 'Se levantó la restricción legal de este archivo.'],
  'cloudstorage.file.legal_hold_placed': ['Archivo bajo retención legal', 'El archivo no puede eliminarse mientras la retención esté activa.'],
  'cloudstorage.file.legal_hold_lifted': ['Retención legal levantada', 'El archivo ya no está bajo retención legal.'],
  'cloudstorage.customer_document_uploaded': ['Un cliente subió documentos', 'Hay nuevos documentos del cliente listos para revisar.'],
  'signature.signer.invited': ['Firma solicitada', 'Hay un documento esperando tu firma.'],
  'signature.document.signed': ['Documento firmado', 'Un firmante completó un documento.'],
  'signature.request.completed': ['Solicitud de firma completada', 'Se completaron todas las firmas requeridas.'],
  'signature.signer.rejected': ['Firma rechazada', 'Un firmante rechazó la solicitud de firma.'],
  'signature.request.expired': ['Solicitud de firma vencida', 'La solicitud venció antes de completarse.'],
  'signature.request.canceled_by_another': ['Solicitud de firma cancelada', 'Otro participante canceló la solicitud.'],
  'correspondence.customer_email_received': ['Nuevo correo de un cliente', 'Abre la conversación para revisar el nuevo mensaje.'],
  'tasks.task_assigned': ['Tarea asignada', 'Abre la tarea para revisar los detalles.'],
  'tasks.task_overdue': ['Tarea vencida', 'Una tarea asignada está vencida.'],
  'tasks.attachment_rejected': ['Adjunto de tarea rechazado', 'Revisa el adjunto rechazado y los cambios solicitados.'],
  'tasks.client_request_created': ['Nueva solicitud de tu oficina', 'Abre la solicitud para ver lo que se necesita.'],
  'tasks.client_request_fulfilled': ['Solicitud del cliente completada', 'Los elementos solicitados están listos para revisión.'],
  'tasks.client_request_document_rejected': ['Un documento necesita cambios', 'Tu oficina rechazó un documento de esta solicitud.'],
  'tasks.waiting_on_client': ['Tarea esperando tu respuesta', 'Tu oficina necesita información para continuar esta tarea.'],
  'reminders.due': ['Recordatorio pendiente', 'Un recordatorio programado está pendiente.'],
  'calendar.appointment_scheduled': ['Cita programada', 'Se agregó una nueva cita a tu calendario.'],
  'calendar.attendee_added': ['Agregado a una cita', 'Fuiste agregado como participante de una cita.'],
  'calendar.booking_confirmed': ['Cita confirmada', 'Tu oficina confirmó la cita que pediste.'],
  'calendar.booking_declined': ['Cita no confirmada', 'Tu oficina no pudo confirmar la hora que pediste.'],
  'calendar.appointment_updated': ['Cita actualizada', 'Se cambiaron los detalles de la cita.'],
  'calendar.appointment_rescheduled': ['Cita reprogramada', 'Se cambió la hora de la cita.'],
  'calendar.appointment_cancelled': ['Cita cancelada', 'Se canceló una cita.'],
  'calendar.attendee_responded': ['Respuesta de cita recibida', 'Un participante respondió a la cita.'],
  'calendar.appointment_starting_soon': ['La cita comenzará pronto', 'Tu cita comenzará pronto.'],
  'communication.meeting.invitation_created': ['Invitación a reunión', 'Fuiste invitado a una reunión.'],
  'communication.call.missed': ['Llamada perdida', 'Perdiste una llamada.'],
  'communication.call.recording_ready': ['Grabación de llamada lista', 'La grabación de la llamada está lista para revisar.'],
  'communication.call.recording_failed': ['Falló la grabación de la llamada', 'No se pudo procesar la grabación de la llamada.'],
  'communication.meeting.recording_ready': ['Grabación de reunión lista', 'La grabación de la reunión está lista para revisar.'],
  'communication.meeting.recording_failed': ['Falló la grabación de la reunión', 'No se pudo procesar la grabación de la reunión.'],
  'auth.security_alert': ['Alerta de seguridad', 'Revisa la actividad de seguridad reciente de tu cuenta.'],
  'billing.invoice_sent_to_customer': ['Nueva factura', 'Tu oficina te envió una factura.'],
  'financial.portal_import_batch.completed': [
    'Tus estados de cuenta fueron procesados',
    '{completedDocuments} de {totalDocuments} estados de cuenta procesados. Tu oficina revisará los resultados.',
  ],
  'documents.generation_failed': ['Falló la generación del documento', 'Revisa el documento fallido e intenta nuevamente.'],
};

function translate(
  key: string | null | undefined,
  n: AppNotice,
  title: boolean,
  fallback: string
): string {
  let copy: [string, string] | undefined;
  let asTitle = title;
  if (key?.startsWith('notif.')) {
    const rest = key.slice('notif.'.length);
    if (rest.endsWith('.title')) {
      copy = BY_KIND[rest.slice(0, -'.title'.length)];
      if (copy) asTitle = true;
    } else if (rest.endsWith('.body')) {
      copy = BY_KIND[rest.slice(0, -'.body'.length)];
      if (copy) asTitle = false;
    }
  }
  copy ??= BY_KIND[n.kind];
  const template = copy?.[asTitle ? 0 : 1];
  if (!template) return fallback;
  const params = n.params ?? {};
  return template.replace(/\{(\w+)\}/g, (_, name: string) => {
    const param = params[name];
    return param == null ? '' : String(param);
  });
}
/** Título y cuerpo que se muestran. */
export function noticeText(n: AppNotice): { title: string; body: string } {
  return {
    title: translate(n.titleKey, n, true, n.title ?? ''),
    body: translate(n.bodyKey, n, false, n.body ?? ''),
  };
}
