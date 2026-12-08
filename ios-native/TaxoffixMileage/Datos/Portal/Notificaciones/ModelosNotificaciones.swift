import Foundation

// Bandeja de notificaciones de Communication (`notifications-inbox.service.ts`, `notification-kind.ts`,
// `notification-i18n.ts` y `notification-route-resolver.service.ts` del portal web).

/// Notificación de la bandeja (`NotificationDto`).
struct Notificacion: Codable, Hashable, Identifiable {
    var id: String
    /// Tipo del evento, por ejemplo `tasks.client_request_created`.
    var kind: String
    /// `Low`, `Normal`, `High`, `Urgent`.
    var priority: String
    var category: String?
    var resourceType: String?
    var resourceId: String?
    var resourceContext: [String: String]
    var metadata: [String: String] = [:]
    var titleKey: String?
    var bodyKey: String?
    var params: [String: String]
    var title: String
    var body: String
    var occurredAtUtc: Date?
    var createdAtUtc: Date
    var readAtUtc: Date?

    var leida: Bool { readAtUtc != nil }
    var urgente: Bool { priority == "Urgent" }
    var prioridadAlta: Bool { priority == "High" }
    /// Cuándo ocurrió (o cuándo se creó, si no viene).
    var momento: Date { occurredAtUtc ?? createdAtUtc }

    init(id: String, kind: String, priority: String = "Normal", category: String? = nil, resourceType: String? = nil,
         resourceId: String? = nil, resourceContext: [String: String] = [:], titleKey: String? = nil, bodyKey: String? = nil,
         params: [String: String] = [:], title: String, body: String, occurredAtUtc: Date? = nil, createdAtUtc: Date,
         readAtUtc: Date? = nil) {
        self.id = id
        self.kind = kind
        self.priority = priority
        self.category = category
        self.resourceType = resourceType
        self.resourceId = resourceId
        self.resourceContext = resourceContext
        self.titleKey = titleKey
        self.bodyKey = bodyKey
        self.params = params
        self.title = title
        self.body = body
        self.occurredAtUtc = occurredAtUtc
        self.createdAtUtc = createdAtUtc
        self.readAtUtc = readAtUtc
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        priority = try c.decodeIfPresent(String.self, forKey: .priority) ?? "Normal"
        category = try c.decodeIfPresent(String.self, forKey: .category)
        resourceType = try c.decodeIfPresent(String.self, forKey: .resourceType)
        resourceId = try c.decodeIfPresent(String.self, forKey: .resourceId)
        // Los valores deberían ser texto; un número suelto no tumba toda la lista
        let textos: (CodingKeys) -> [String: String] = { clave in
            ((try? c.decodeIfPresent([String: ValorJSON].self, forKey: clave)) ?? [:]).compactMapValues(\.comoTexto)
        }
        resourceContext = textos(.resourceContext)
        metadata = textos(.metadata)
        params = textos(.params)
        titleKey = try c.decodeIfPresent(String.self, forKey: .titleKey)
        bodyKey = try c.decodeIfPresent(String.self, forKey: .bodyKey)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        occurredAtUtc = try c.decodeIfPresent(Date.self, forKey: .occurredAtUtc)
        createdAtUtc = try c.decodeIfPresent(Date.self, forKey: .createdAtUtc) ?? .now
        readAtUtc = try c.decodeIfPresent(Date.self, forKey: .readAtUtc)
    }
}

/// `GET /communication/notifications`.
struct PaginaNotificaciones: Decodable {
    var items: [Notificacion]
    var page: Int?
    var size: Int?
    /// Total de filas bajo el filtro actual.
    var total: Int?
    var unreadCount: Int?
    var asOfUtc: Date?
}

/// Respuesta común de contador: `unread-count`, `read`, `read-all` y las operaciones en lote.
struct ContadorNotificaciones: Decodable {
    var count: Int?
    var unreadCount: Int?
    var cutoffUtc: Date?
    var asOfUtc: Date?

    var sinLeer: Int? { unreadCount ?? count }
}

/// Fila de `GET /notifications/preferences`.
struct PreferenciaAviso: Decodable, Equatable, Identifiable {
    /// `OfficeUpdates`, `Promotions`…
    var category: String
    /// `Push`, `InApp`, `Email`…
    var channel: String
    var enabled: Bool
    var locked: Bool?
    var available: Bool?
    var id: String { "\(category):\(channel)" }
}

enum FiltroNotificaciones: Hashable, CaseIterable {
    case todas, sinLeer
}

// MARK: - Destino del enlace "Abrir"

/// A dónde lleva una notificación DENTRO de la app. Es el mapa de `NotificationRouteResolver` (por `resourceType`):
/// nunca una URL. Lo que no tiene pantalla propia devuelve nil y se muestra una indicación de texto.
///
/// Quien navega instala el manejador con `.alAbrirDestinoNotificacion { destino in … }` (ver
/// `Pantallas/Notificaciones/DestinoNotificacion+Entorno.swift`).
enum DestinoNotificacion: Hashable {
    /// Formulario que pidió la oficina (`/client/forms/:id`).
    case formulario(idSolicitud: String)
    /// Solicitud de documentos (`/client/requests?requestId=`).
    case solicitud(id: String?)
    /// Tarea o recordatorio (`/client/requests?taskId=`).
    case tarea(id: String?)
    /// Reunión (`/client/meetings?meetingId=`): se abre la lista, nunca la sala en vivo.
    case reunion(id: String?)
    /// Cita del calendario (`/client/calendar?appointmentId=`).
    case cita(id: String?)
    /// Llamada con grabación (`/client/calls?callId=`).
    case llamada(id: String)
    /// Conversación del chat (`/client/chat?conversation=`).
    case conversacion(id: String?)
    /// Documento (`/client/documents?fileId=&requestId=`).
    case documento(idArchivo: String?, idSolicitud: String?)
    /// Envío de estados de cuenta (`/client/financial?batchId=`).
    case finanzas(idLote: String?)
    /// Ticket de soporte (`/client/support?ticketId=`).
    case soporte(idTicket: String?)

    /// Nombre de la sección, para decir dónde encontrarlo si nadie enruta.
    var seccion: String {
        switch self {
        case .formulario, .solicitud, .tarea: return "Solicitudes"
        case .reunion: return "Reuniones"
        case .cita: return "Calendario"
        case .llamada: return "Llamadas"
        case .conversacion: return "Mensajes"
        case .documento: return "Documentos"
        case .finanzas: return "Finanzas"
        case .soporte: return "Soporte"
        }
    }
}

extension Notificacion {
    /// Destino dentro de la app, o nil si el portal no tiene pantalla para ese recurso.
    var destino: DestinoNotificacion? {
        let contexto = resourceContext
        let id = resourceId.flatMap { $0.isEmpty ? nil : $0 }
        func valor(_ clave: String) -> String? { contexto[clave].flatMap { $0.isEmpty ? nil : $0 } }
        // Aviso de campaña: su acción es una lista cerrada (hoy solo el chat), nunca una URL
        if ["campaign.office_update", "campaign.promotion"].contains(kind),
           (contexto["campaignAction"] ?? metadata["campaignAction"]) == "Messages" {
            return .conversacion(id: nil)
        }
        switch (resourceType ?? "").lowercased() {
        case "form_request", "client_form":
            guard let solicitud = valor("requestId") ?? valor("formRequestId") ?? id else { return nil }
            return .formulario(idSolicitud: solicitud)
        case "client_request": return .solicitud(id: valor("requestId") ?? id)
        case "task", "reminder": return .tarea(id: valor("taskId") ?? id)
        case "meeting": return .reunion(id: valor("meetingId") ?? id)
        case "appointment": return .cita(id: valor("appointmentId") ?? id)
        case "recording": return valor("callId").map { .llamada(id: $0) }
        case "conversation": return .conversacion(id: valor("conversationId") ?? id)
        case "customer_documents", "document", "file":
            return .documento(idArchivo: valor("fileId") ?? id, idSolicitud: valor("requestId"))
        case "financial_import_batch": return .finanzas(idLote: valor("batchId") ?? id)
        case "support_ticket": return .soporte(idTicket: valor("ticketId") ?? id)
        default: return nil
        }
    }

    /// Indicación cuando no hay pantalla propia (`actionHint`).
    var indicacion: String {
        switch (resourceType ?? "").lowercased() {
        case "signature_request":
            return "Abre el correo que te acabamos de enviar para revisar y firmar el documento. El enlace de firma es personal y está en tu bandeja de entrada."
        case "invoice", "billing":
            return "La factura se envió a tu correo. Si necesitas otra copia, comunícate con tu oficina."
        case "email_thread":
            return "Abre el mensaje directamente desde la cuenta de correo donde lo recibiste."
        case "recording":
            return "Tu oficina te compartirá los detalles. No necesitas hacer nada desde la app."
        default:
            return "No necesitas hacer nada desde la app para esta notificación."
        }
    }
}

// MARK: - Presentación

/// Icono y tono del mosaico de una notificación.
struct VistaTipoNotificacion: Hashable {
    enum Tono: Hashable { case cielo, menta, lila, mantequilla, rosa, neutro }
    var simbolo: String
    var tono: Tono
}

extension Notificacion {
    /// Icono por tipo. Parte de `notificationKindView` (tipos antiguos) y lo extiende a los tipos actuales
    /// (`tasks.…`, `calendar.…`, `communication.…`) y al recurso, que en la web caen en la campana genérica.
    var vistaTipo: VistaTipoNotificacion {
        let tipo = kind.lowercased()
        let recurso = (resourceType ?? "").lowercased()
        switch tipo {
        case "document_requested": return .init(simbolo: "doc.text", tono: .mantequilla)
        case "document_accepted", "document_signed", "signature.document.signed", "signature.request.completed",
             "calendar.booking_confirmed":
            return .init(simbolo: "checkmark.circle", tono: .menta)
        case "document_rejected", "tasks.client_request_document_rejected", "tasks.attachment_rejected", "signature.signer.rejected",
             "calendar.booking_declined", "calendar.appointment_cancelled":
            return .init(simbolo: "xmark.circle", tono: .rosa)
        case "message": return .init(simbolo: "bubble.left", tono: .cielo)
        case "call_missed", "communication.call.missed": return .init(simbolo: "phone.down", tono: .rosa)
        case "meeting_invitation", "communication.meeting.invitation_created": return .init(simbolo: "video", tono: .lila)
        case "system_alert", "auth.security_alert": return .init(simbolo: "exclamationmark.circle", tono: .mantequilla)
        case "signature.signer.invited": return .init(simbolo: "signature", tono: .mantequilla)
        case "billing.invoice_sent_to_customer": return .init(simbolo: "dollarsign.circle", tono: .menta)
        default: break
        }
        if tipo.hasPrefix("calendar.") || recurso == "appointment" { return .init(simbolo: "calendar", tono: .lila) }
        if tipo.hasPrefix("tasks.") || tipo.hasPrefix("reminders.") || ["client_request", "task", "reminder", "form_request", "client_form"].contains(recurso) {
            return .init(simbolo: "doc.text", tono: .mantequilla)
        }
        if recurso == "meeting" || recurso == "recording" { return .init(simbolo: "video", tono: .lila) }
        if recurso == "conversation" { return .init(simbolo: "bubble.left", tono: .cielo) }
        if tipo.hasPrefix("financial.") || recurso == "financial_import_batch" { return .init(simbolo: "chart.bar", tono: .cielo) }
        if tipo.hasPrefix("cloudstorage.") || ["customer_documents", "document", "file"].contains(recurso) {
            return .init(simbolo: "folder", tono: .cielo)
        }
        if recurso == "support_ticket" { return .init(simbolo: "lifepreserver", tono: .cielo) }
        return .init(simbolo: "bell", tono: .neutro)
    }

    /// Título y cuerpo en español: por `titleKey`/`bodyKey` (`notif.<kind>.title|body`), por `kind`, o el texto del servidor.
    var texto: (titulo: String, cuerpo: String) {
        (TextosNotificacion.traducir(clave: titleKey, tipo: kind, parametros: params, titulo: true, respaldo: title),
         TextosNotificacion.traducir(clave: bodyKey, tipo: kind, parametros: params, titulo: false, respaldo: body))
    }

    /// Categoría para el detalle.
    var categoriaVisible: String {
        guard let category, !category.isEmpty else { return "General" }
        return TextosNotificacion.categorias[category.lowercased()] ?? category
    }

    var prioridadVisible: String {
        switch priority {
        case "Urgent": return "Urgente"
        case "High": return "Alta"
        case "Low": return "Baja"
        default: return "Normal"
        }
    }
}

/// Catálogo en español de `notification-i18n.ts` (título, cuerpo) por tipo de evento.
enum TextosNotificacion {
    static let categorias: [String: String] = [
        "general": "General", "documents": "Documentos", "document": "Documentos", "tasks": "Tareas", "task": "Tareas",
        "calendar": "Calendario", "communication": "Comunicación", "billing": "Facturación", "security": "Seguridad",
        "signature": "Firmas", "financial": "Finanzas", "support": "Soporte", "system": "Sistema",
    ]

    static func traducir(clave: String?, tipo: String?, parametros: [String: String], titulo: Bool, respaldo: String) -> String {
        var copia: (String, String)?
        var esTitulo = titulo
        if let clave, clave.hasPrefix("notif.") {
            let resto = clave.dropFirst("notif.".count)
            if resto.hasSuffix(".title") {
                copia = porTipo[String(resto.dropLast(".title".count))]
                if copia != nil { esTitulo = true }
            } else if resto.hasSuffix(".body") {
                copia = porTipo[String(resto.dropLast(".body".count))]
                if copia != nil { esTitulo = false }
            }
        }
        if copia == nil, let tipo { copia = porTipo[tipo] }
        guard let copia else { return respaldo }
        let plantilla = esTitulo ? copia.0 : copia.1
        return plantilla.isEmpty ? respaldo : interpolar(plantilla, parametros)
    }

    /// Sustituye `{nombre}` por su parámetro (vacío si falta).
    private static func interpolar(_ plantilla: String, _ parametros: [String: String]) -> String {
        guard plantilla.contains("{") else { return plantilla }
        var salida = ""
        var resto = Substring(plantilla)
        while let abre = resto.firstIndex(of: "{"), let cierra = resto[abre...].firstIndex(of: "}") {
            let nombre = String(resto[resto.index(after: abre)..<cierra])
            salida += resto[..<abre]
            if nombre.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
                salida += parametros[nombre] ?? ""
            } else {
                salida += resto[abre...cierra]
            }
            resto = resto[resto.index(after: cierra)...]
        }
        return salida + resto
    }

    static let porTipo: [String: (String, String)] = [
        "cloudstorage.file.blocked_by_policy": ("Archivo bloqueado", "Un archivo fue bloqueado porque va contra nuestra política de contenido."),
        "cloudstorage.file.pending_review": ("Archivo en revisión", "Un archivo está en revisión según nuestra política de contenido. Estará disponible cuando se apruebe."),
        "cloudstorage.file.infected": ("Amenaza detectada en un archivo", "Revisa el archivo afectado y toma una acción."),
        "cloudstorage.storage_limit_exceeded": ("Límite de almacenamiento alcanzado", "Libera espacio o actualiza la configuración de almacenamiento."),
        "cloudstorage.sharelink.folder_item_added": ("Nuevo elemento en una carpeta compartida", "Se agregó un elemento a una carpeta que compartiste."),
        "cloudstorage.file.blocked_by_dmca_takedown": ("Archivo restringido por un aviso legal", "Revisa la restricción legal aplicada a este archivo."),
        "cloudstorage.file.reinstated_from_takedown": ("Acceso al archivo restaurado", "Se levantó la restricción legal de este archivo."),
        "cloudstorage.file.legal_hold_placed": ("Archivo bajo retención legal", "El archivo no puede eliminarse mientras la retención esté activa."),
        "cloudstorage.file.legal_hold_lifted": ("Retención legal levantada", "El archivo ya no está bajo retención legal."),
        "cloudstorage.customer_document_uploaded": ("Un cliente subió documentos", "Hay nuevos documentos del cliente listos para revisar."),
        "signature.signer.invited": ("Firma solicitada", "Hay un documento esperando tu firma."),
        "signature.document.signed": ("Documento firmado", "Un firmante completó un documento."),
        "signature.request.completed": ("Solicitud de firma completada", "Se completaron todas las firmas requeridas."),
        "signature.signer.rejected": ("Firma rechazada", "Un firmante rechazó la solicitud de firma."),
        "signature.request.expired": ("Solicitud de firma vencida", "La solicitud venció antes de completarse."),
        "signature.request.canceled_by_another": ("Solicitud de firma cancelada", "Otro participante canceló la solicitud."),
        "correspondence.customer_email_received": ("Nuevo correo de un cliente", "Abre la conversación para revisar el nuevo mensaje."),
        "tasks.task_assigned": ("Tarea asignada", "Abre la tarea para revisar los detalles."),
        "tasks.task_overdue": ("Tarea vencida", "Una tarea asignada está vencida."),
        "tasks.attachment_rejected": ("Adjunto de tarea rechazado", "Revisa el adjunto rechazado y los cambios solicitados."),
        "tasks.client_request_created": ("Nueva solicitud de tu oficina", "Abre la solicitud para ver lo que se necesita."),
        "tasks.client_request_fulfilled": ("Solicitud del cliente completada", "Los elementos solicitados están listos para revisión."),
        "tasks.client_request_document_rejected": ("Un documento necesita cambios", "Tu oficina rechazó un documento de esta solicitud."),
        "tasks.waiting_on_client": ("Tarea esperando tu respuesta", "Tu oficina necesita información para continuar esta tarea."),
        "reminders.due": ("Recordatorio pendiente", "Un recordatorio programado está pendiente."),
        "calendar.appointment_scheduled": ("Cita programada", "Se agregó una nueva cita a tu calendario."),
        "calendar.attendee_added": ("Agregado a una cita", "Fuiste agregado como participante de una cita."),
        "calendar.booking_confirmed": ("Cita confirmada", "Tu oficina confirmó la cita que pediste."),
        "calendar.booking_declined": ("Cita no confirmada", "Tu oficina no pudo confirmar la hora que pediste."),
        "calendar.appointment_updated": ("Cita actualizada", "Se cambiaron los detalles de la cita."),
        "calendar.appointment_rescheduled": ("Cita reprogramada", "Se cambió la hora de la cita."),
        "calendar.appointment_cancelled": ("Cita cancelada", "Se canceló una cita."),
        "calendar.attendee_responded": ("Respuesta de cita recibida", "Un participante respondió a la cita."),
        "calendar.appointment_starting_soon": ("La cita comenzará pronto", "Tu cita comenzará pronto."),
        "communication.meeting.invitation_created": ("Invitación a reunión", "Fuiste invitado a una reunión."),
        "communication.call.missed": ("Llamada perdida", "Perdiste una llamada."),
        "communication.call.recording_ready": ("Grabación de llamada lista", "La grabación de la llamada está lista para revisar."),
        "communication.call.recording_failed": ("Falló la grabación de la llamada", "No se pudo procesar la grabación de la llamada."),
        "communication.meeting.recording_ready": ("Grabación de reunión lista", "La grabación de la reunión está lista para revisar."),
        "communication.meeting.recording_failed": ("Falló la grabación de la reunión", "No se pudo procesar la grabación de la reunión."),
        "auth.security_alert": ("Alerta de seguridad", "Revisa la actividad de seguridad reciente de tu cuenta."),
        "billing.invoice_sent_to_customer": ("Nueva factura", "Tu oficina te envió una factura."),
        "financial.portal_import_batch.completed": ("Tus estados de cuenta fueron procesados",
                                                    "{completedDocuments} de {totalDocuments} estados de cuenta procesados. Tu oficina revisará los resultados."),
        "documents.generation_failed": ("Falló la generación del documento", "Revisa el documento fallido e intenta nuevamente."),
    ]
}
