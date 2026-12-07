import Foundation
import SwiftUI

// Modelos de soporte. Reflejan `communication.model.ts` (SupportTicketDto, OpenTicketRequest) y las reglas
// de `support-inbox.logic.ts` y `customer-support.component.ts`. Los tickets van al soporte de la plataforma.

/// Categoría de una solicitud (`SupportTicketCategory`).
enum CategoriaTicket: String, Codable, CaseIterable, Hashable, Identifiable {
    case facturacion = "Billing"
    case tecnico = "Technical"
    case cuenta = "Account"
    case otro = "Other"

    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .facturacion: return "Facturación"
        case .tecnico: return "Técnico"
        case .cuenta: return "Cuenta"
        case .otro: return "Otro"
        }
    }
    static func titulo(de valor: String) -> String { CategoriaTicket(rawValue: valor)?.titulo ?? valor }
}

/// Estado de un ticket (`SupportTicketStatus`) con su etiqueta y tono (`TICKET_STATUS`).
enum EstadoTicket: String, Hashable {
    case abierto = "Open"
    case enProgreso = "Claimed"
    case esperandoCliente = "WaitingCustomer"
    case esperandoSoporte = "WaitingAgent"
    case resuelto = "Resolved"
    case cerrado = "Closed"

    var titulo: String {
        switch self {
        case .abierto: return "Abierto"
        case .enProgreso: return "En progreso"
        case .esperandoCliente: return "Esperando tu respuesta"
        case .esperandoSoporte: return "Esperando a soporte"
        case .resuelto: return "Resuelto"
        case .cerrado: return "Cerrado"
        }
    }
    var tono: TonoPastel {
        switch self {
        case .abierto, .enProgreso, .esperandoSoporte: return .cielo
        case .esperandoCliente: return .mantequilla
        case .resuelto: return .menta
        case .cerrado: return .neutro
        }
    }
}

/// Último mensaje de un ticket, para la vista previa de la fila.
struct UltimoMensajeTicket: Codable, Equatable, Hashable {
    var fromMe: Bool?
    var kind: String?
    var preview: String?
    var isDeleted: Bool?
    var createdAtUtc: Date?
}

/// Un ticket de soporte (`SupportTicketDto`).
struct TicketSoporte: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var tenantId: String?
    var agentTenantId: String?
    var openedByUserId: String?
    var assignedAgentId: String?
    var conversationId: String
    var subject: String
    var category: String
    var priority: String?
    var status: String
    var openedAtUtc: Date
    var claimedAtUtc: Date?
    var resolvedAtUtc: Date?
    var closedAtUtc: Date?
    var unreadCount: Int?
    var lastMessage: UltimoMensajeTicket?

    var estado: EstadoTicket? { EstadoTicket(rawValue: status) }
    var estadoTitulo: String { estado?.titulo ?? status }
    var estadoTono: TonoPastel { estado?.tono ?? .neutro }
    /// Resuelto o cerrado (`isTicketFinished`).
    var terminado: Bool { status == "Resolved" || status == "Closed" }
    var sinLeer: Int { unreadCount ?? 0 }
    /// Última actividad: el último mensaje o, si no hay, la apertura (`ticketActivityAt`).
    var actividad: Date { lastMessage?.createdAtUtc ?? openedAtUtc }
    var categoriaTitulo: String { CategoriaTicket.titulo(de: category) }
    /// Número corto para la fila ("#48291"): los primeros caracteres del id, como referencia visible.
    var referencia: String { "#" + id.prefix(8).uppercased() }

    /// Vista previa de la fila: quién habló y qué dijo (`ticketPreview`).
    var vistaPrevia: String {
        guard let ultimo = lastMessage else { return "Aún no hay mensajes" }
        let quien = ultimo.fromMe == true ? "Tú" : "Soporte"
        if ultimo.isDeleted == true { return "\(quien): mensaje eliminado" }
        if ultimo.kind == "Attachment" { return "\(quien): compartió un archivo" }
        if ultimo.kind == "System" { return ultimo.preview ?? "" }
        return "\(quien): \(ultimo.preview ?? "")"
    }
}

/// Pestañas de la bandeja.
enum FiltroSoporte: String, CaseIterable, Hashable {
    case activas, cerradas
}

enum BandejaSoporte {
    /// Filas de la pestaña: primero las que traen respuestas nuevas, luego por última actividad (`inboxRows`).
    static func filas(_ tickets: [TicketSoporte], filtro: FiltroSoporte, busqueda: String) -> [TicketSoporte] {
        let termino = busqueda.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cerradas = filtro == .cerradas
        return tickets
            .filter { $0.terminado == cerradas }
            .filter { termino.isEmpty || $0.subject.lowercased().contains(termino) || $0.id.lowercased().hasPrefix(termino.replacingOccurrences(of: "#", with: "")) }
            .sorted { a, b in
                if (a.sinLeer > 0) != (b.sinLeer > 0) { return a.sinLeer > 0 }
                return a.actividad > b.actividad
            }
    }

    /// Un mensaje en vivo de un ticket: actualiza su vista previa y, si no es mío ni es el ticket abierto, suma a
    /// sus no leídos. nil si el mensaje no es de ningún ticket conocido (`applyIncoming`).
    static func aplicar(_ mensaje: MensajeHiloComunicacion, a tickets: [TicketSoporte], miId: String, idAbierto: String?) -> [TicketSoporte]? {
        guard let indice = tickets.firstIndex(where: { $0.conversationId == mensaje.conversationId }) else { return nil }
        var lista = tickets
        let mio = mensaje.senderId == miId
        if !mio, lista[indice].id != idAbierto { lista[indice].unreadCount = lista[indice].sinLeer + 1 }
        lista[indice].lastMessage = UltimoMensajeTicket(fromMe: mio, kind: mensaje.kind, preview: mensaje.eliminado ? nil : mensaje.body,
                                                        isDeleted: mensaje.eliminado, createdAtUtc: mensaje.createdAtUtc)
        return lista
    }
}

/// `POST /communication/support` (`OpenTicketRequest`).
struct SolicitudTicket: Codable, Equatable {
    var subject: String
    var category: String
    var priority: String
    var initialMessage: String?
}

/// Respuesta de `POST /communication/support`: solo los ids.
struct TicketCreado: Codable, Equatable {
    var ticketId: String
    var conversationId: String?
}

/// Conversación del ticket abierto. Los mensajes van del más viejo al más nuevo.
struct HiloTicket: Equatable {
    var idTicket: String
    var idConversacion: String
    var mensajes: [MensajeHiloComunicacion] = []
    var cargando = true
    var error: String?
    /// La conversación quedó archivada (ticket cerrado): solo lectura.
    var archivado = false
}

enum LimitesSoporte {
    /// `SUBJECT_MAX`.
    static let asunto = 200
    /// `MESSAGE_MAX`.
    static let mensaje = 4000
}

enum TextosSoporte {
    static func errorAlCrear(_ error: Error) -> String {
        if let api = error as? ErrorAPI, api.estado == 429 { return "Demasiados intentos. Espera un momento e inténtalo de nuevo." }
        return MensajesError.general(error, porDefecto: "No se pudo abrir tu solicitud. Inténtalo de nuevo.")
    }
    static func errorAlReabrir(_ error: Error) -> String {
        if let api = error as? ErrorAPI, api.estado == 429 { return "Demasiados intentos. Espera un momento e inténtalo de nuevo." }
        return MensajesError.general(error, porDefecto: "No se pudo reabrir esta solicitud.")
    }
    static func errorAlEnviar(_ error: Error) -> String {
        if let e = error as? ErrorTiempoReal {
            if e.codigo == "Chat.Conversation.Archived" { return "Esta solicitud está cerrada." }
            if e.codigo.localizedCaseInsensitiveContains("RateLimit") || e.codigo.localizedCaseInsensitiveContains("Throttl") {
                return "Vas muy rápido. Espera un momento e inténtalo de nuevo."
            }
            if e.esDeConexion { return "Sin conexión con soporte. Revisa tu internet e inténtalo de nuevo." }
        }
        return MensajesError.general(error, porDefecto: "No se pudo enviar el mensaje.")
    }
}
