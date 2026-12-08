import Foundation

// Modelos de reuniones (video con la oficina). Reflejan `communication.model.ts` (MeetingListItem,
// MeetingSummary, MeetingChatHistory, MeetingByCode) y las reglas de `customer-meetings-dashboard`
// y `meeting-details-dialog` del portal web. El cliente solo se une: nunca agenda ni es anfitrión.

/// Pestañas de la lista (`scope` del API).
enum AmbitoReuniones: String, CaseIterable, Hashable {
    case proximas = "upcoming"
    case pasadas = "past"

    var titulo: String { self == .proximas ? "Próximas y en vivo" : "Pasadas" }
}

/// Una reunión de la lista (`MeetingListItem`).
/// `status`: Scheduled | Live | Ended | Cancelled | Expired. `strategy`: Mesh | Sfu.
struct ReunionResumen: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var title: String
    var status: String
    var shortCode: String?
    var strategy: String?
    var hostUserId: String?
    var scheduledForUtc: Date?
    var startedAtUtc: Date?
    var endedAtUtc: Date?
    var scheduledDurationMinutes: Double?
    var maxDurationMinutes: Double?
    var endsAtUtc: Date?
    var endReason: String?
    var durationSeconds: Double?
    var continuationOfMeetingId: String?
    var joinedParticipantsCount: Int?
    var transcriptFileId: String?
    /// `Ready` = la grabación se puede reproducir; nil = sin grabación.
    var recordingState: String?

    var enVivo: Bool { status == "Live" }
    var programada: Bool { status == "Scheduled" }
    var terminada: Bool { status == "Ended" }
    /// Se puede abrir la antesala (`isOpenable`).
    var abrible: Bool { enVivo || programada }
    /// La ficha existe para reuniones que llegaron a hacerse (`hasDetails`).
    var tieneFicha: Bool { terminada && startedAtUtc != nil }
    var tieneGrabacion: Bool { recordingState == "Ready" }
    var participantes: Int { joinedParticipantsCount ?? 0 }
    /// Terminada: cuándo se hizo; si no, cuándo está agendada (`dateOf`).
    var fecha: Date? { terminada ? (startedAtUtc ?? scheduledForUtc) : scheduledForUtc }

    /// Texto del estado para la fila.
    var estadoTexto: String {
        switch status {
        case "Live": return "En vivo"
        case "Scheduled": return "Programada"
        case "Ended": return "Terminada"
        case "Cancelled": return "Cancelada"
        case "Expired": return "No se realizó"
        default: return status
        }
    }

    /// Detalle de una pasada (`pastDetail`): duración real y motivo corto.
    var detallePasada: String? {
        guard terminada else { return nil }
        let partes = [FormatoDuracionComunicacion.duracion(durationSeconds),
                      endReason == "MaxDurationReached" ? "Límite de tiempo" : nil].compactMap { $0 }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }
}

/// Participante de la ficha (`MeetingSummaryParticipant`). `role`: Host | Cohost | Attendee.
struct ParticipanteReunion: Codable, Equatable, Hashable, Identifiable {
    var userId: String
    var displayName: String
    var avatarFileId: String?
    var role: String?
    var actorType: String?
    var firstJoinedAtUtc: Date?
    var lastLeftAtUtc: Date?
    var attendedSeconds: Double?
    var sessions: Int?
    var speakingSeconds: Double?
    var screenShares: Int?
    var handsRaised: Int?

    var id: String { userId }
    /// Etiqueta del participante (`badge`).
    var insignia: String? {
        if role == "Host" { return "Anfitrión" }
        if role == "Cohost" { return "Coanfitrión" }
        if actorType == "Guest" { return "Invitado" }
        return nil
    }
    /// Tiempo en la reunión, sumando reingresos.
    var estancia: String { FormatoDuracionComunicacion.estancia(attendedSeconds ?? 0) }
}

/// Datos de la reunión dentro de su ficha.
struct ReunionDeFicha: Codable, Equatable, Hashable {
    var id: String
    var title: String
    var status: String
    var shortCode: String?
    var hostUserId: String?
    var hostName: String?
    var scheduledForUtc: Date?
    var startedAtUtc: Date?
    var endedAtUtc: Date?
    var durationSeconds: Double?
    /// Host | MaxDurationReached | NoParticipants | Offboarding | Backfill.
    var endReason: String?
    var transcriptFileId: String?
    var recordingState: String?

    /// `END_REASON_TEXT`.
    var motivoFin: String? {
        switch endReason {
        case "Host": return "La terminó el anfitrión"
        case "MaxDurationReached": return "Se alcanzó el límite de tiempo"
        case "NoParticipants": return "Todos salieron"
        case "Offboarding": return "La cerró tu oficina"
        case "Backfill": return "Se cerró automáticamente"
        default: return nil
        }
    }
}

struct TotalesReunion: Codable, Equatable, Hashable {
    var attendees: Int?
    var peakConcurrent: Int?
    var screenShares: Int?
    var handsRaised: Int?
    var reactions: Int?
}

/// Ficha de una reunión en la que participé (`GET /communication/meetings/{id}/summary`).
struct FichaReunion: Codable, Equatable, Hashable {
    var meeting: ReunionDeFicha
    var participants: [ParticipanteReunion]
    var totals: TotalesReunion?

    var tieneGrabacion: Bool { meeting.recordingState == "Ready" }
    var asistentes: Int { totals?.attendees ?? participants.count }
}

/// Chat de la sala en solo lectura (`GET /communication/meetings/{id}/chat`), más nuevo primero.
struct PaginaChatReunion: Codable, Equatable {
    var conversationId: String?
    var isArchived: Bool?
    var items: [MensajeHiloComunicacion]
    var nextBeforeUtc: String?
}

/// Lo que se sabe de una reunión por su código (`GET /communication/meetings/by-code/{code}`). No trae el id.
struct ReunionPorCodigo: Codable, Equatable, Hashable {
    var title: String?
    var host: String?
    var requiresPasscode: Bool?
    var requiresInvitation: Bool?
}

// MARK: - Entrada a una reunión

/// A qué reunión se quiere entrar. Es el punto de entrada para otros módulos (Calendario, Notificaciones):
///
/// ```swift
/// @State private var destinoReunion: DestinoReunion?
/// …
/// Button("Unirse") { destinoReunion = .id("uuid-de-la-reunion") }
/// …
/// .presentaAntesalaReunion($destinoReunion)        // Pantallas/Reuniones/PantallaAntesalaReunion.swift
/// ```
enum DestinoReunion: Equatable, Hashable, Identifiable {
    /// Por id (desde la lista, el calendario o una notificación). Ruta web `/client/meetings/join/:id`.
    case id(String)
    /// Por código corto. Ruta web `/client/meetings/by-code/:code`.
    case codigo(String)
    /// Por enlace de invitación. Ruta web `/client/meetings/accept/:id?token=`.
    case invitacion(id: String, token: String)

    var id: String {
        switch self {
        case .id(let id): return "id:\(id)"
        case .codigo(let codigo): return "codigo:\(codigo)"
        case .invitacion(let id, _): return "invitacion:\(id)"
        }
    }

    /// Lo que se manda como `meetingId` en `meeting.join` (la web manda el código tal cual cuando entra por código).
    var idParaUnirse: String {
        switch self {
        case .id(let id), .invitacion(let id, _): return id
        case .codigo(let codigo): return codigo
        }
    }
    var tokenInvitacion: String? {
        if case .invitacion(_, let token) = self { return token }
        return nil
    }

    /// Aceptar una invitación (`customer-meeting-invitation-join`): el token no se "acepta" con una llamada aparte,
    /// viaja en el `meeting.join`. Sin id o sin token el enlace no sirve.
    static func deInvitacion(idReunion: String?, token: String?) throws -> DestinoReunion {
        let id = idReunion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let t = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty, !t.isEmpty else { throw ErrorApp.mensaje(TextosReuniones.invitacionIncompleta) }
        return .invitacion(id: id, token: t)
    }
}

/// Estado de una reunión antes de entrar, con lo que se puede saber sin unirse.
enum EstadoAntesalaReunion: Equatable {
    /// En vivo: se puede entrar ya.
    case enVivo
    /// Agendada y aún sin empezar: hay que esperar a que la oficina la inicie.
    case esperandoInicio
    /// No se pudo confirmar el estado (por código o por invitación): lo decide el `meeting.join`.
    case sinConfirmar
    case terminada
    case cancelada
    /// Agendada que nunca arrancó.
    case vencida
    case noEncontrada
}

/// Comprobación previa a la antesala.
struct ComprobacionReunion: Equatable {
    var destino: DestinoReunion
    var titulo: String
    var anfitrion: String?
    var estado: EstadoAntesalaReunion
    var requiereCodigoAcceso = false
    var requiereInvitacion = false
    var participantes: Int?
    var fecha: Date?
    var reunion: ReunionResumen?

    /// Se puede intentar entrar.
    var sePuedeEntrar: Bool { [.enVivo, .esperandoInicio, .sinConfirmar].contains(estado) }
    /// Mensaje cuando no se puede entrar.
    var mensajeBloqueo: String? {
        switch estado {
        case .terminada: return "Esta reunión ya terminó."
        case .cancelada: return "Tu oficina canceló esta reunión."
        case .vencida: return "Esta reunión no llegó a realizarse."
        case .noEncontrada: return TextosReuniones.noEncontrada
        default: return nil
        }
    }
}

/// Ack de `meeting.join` (`MeetingJoinAck`). La instantánea trae la estrategia (Mesh | Sfu), los
/// participantes y el tope de tiempo; `iceServers` solo viene para invitados (los demás lo piden por HTTP).
struct RespuestaUnionReunion: Codable, Equatable {
    typealias Instantanea = InstantaneaSala
    var snapshot: InstantaneaSala?
    var requiresAdmission: Bool?
    var rejoined: Bool?
    var iceServers: RespuestaICE?
}

enum TextosReuniones {
    static let codigoNoEncontrado = "No encontramos una reunión con ese código. Revísalo o abre la reunión desde tu invitación."
    static let noEncontrada = "No encontramos esta reunión. Ábrela desde tu lista de Reuniones o pide a tu oficina que reenvíe la invitación."
    static let invitacionIncompleta = "Al enlace le falta información. Abre la reunión desde tu lista de Reuniones o pide a tu oficina que reenvíe la invitación."

    static func errorFicha(_ error: Error) -> String {
        if let api = error as? ErrorAPI {
            if api.sinConexion { return ErrorAPI.mensajeSinConexion }
            if api.estado == 403 { return "No participaste en esta reunión." }
        }
        return "No pudimos cargar esta reunión. Inténtalo de nuevo."
    }
}
