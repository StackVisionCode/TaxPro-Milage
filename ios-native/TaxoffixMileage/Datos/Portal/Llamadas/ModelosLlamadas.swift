import Foundation

// Modelos de llamadas 1:1 con la oficina. Reflejan `communication.model.ts` (CallHistoryItem,
// IncomingCallDto, CallStateDto) y las reglas de presentación de `customer-calls.component.ts`.

/// Tipo de llamada (`CallKind`).
enum TipoLlamada: String, Codable, Equatable, Hashable {
    case audio = "Audio"
    case video = "Video"
}

/// Con quién habló en la oficina; `displayName` vacío si nunca contestó.
struct ContraparteLlamada: Codable, Equatable, Hashable {
    var userId: String?
    var displayName: String?
    var customerId: String?
}

/// Grabación de una llamada del historial. nil = no se grabó. `viewable` = la oficina la comparte en el portal.
struct GrabacionLlamada: Codable, Equatable, Hashable {
    var state: String
    var transcriptReady: Bool?
    var viewable: Bool?
}

/// Qué se ofrece sobre la grabación de una fila (`recordingView`).
enum VistaGrabacionLlamada: Equatable {
    /// Lista y compartida: se puede ver.
    case ver
    /// Todavía se está procesando.
    case procesando
    /// Grabada, pero la oficina la conserva sin compartirla.
    case conservada
    case ninguna
}

/// Una llamada del historial (`CallHistoryItem`).
/// `status`: Ringing | Accepted | Rejected | Cancelled | MissedCall | Active | Ended | Failed.
struct LlamadaHistorial: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var kind: String
    var status: String
    var callerUserId: String?
    var calleeUserId: String?
    var conversationId: String?
    var ringingAtUtc: Date
    var endedAtUtc: Date?
    var durationSeconds: Double?
    var recordingFileId: String?
    var endReason: String?
    /// Relativa al cliente: incoming | outgoing.
    var direction: String
    var counterpart: ContraparteLlamada?
    var recording: GrabacionLlamada?

    var tipo: TipoLlamada { kind == "Video" ? .video : .audio }
    var esVideo: Bool { tipo == .video }
    var entrante: Bool { direction == "incoming" }
    /// Perdida para el cliente: la oficina llamó y no contestó.
    var perdida: Bool { status == "MissedCall" && entrante }
    var nombre: String {
        let n = counterpart?.displayName?.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? "Tu oficina" : n
    }

    /// `summary` de la web, con el estilo corto del diseño ("Video saliente", "Llamada perdida").
    var resumen: String {
        switch status {
        case "MissedCall": return entrante ? (esVideo ? "Videollamada perdida" : "Llamada perdida") : "Sin respuesta"
        case "Rejected": return "Rechazada"
        case "Cancelled": return "Cancelada"
        case "Failed": return "Llamada fallida"
        default:
            if esVideo { return entrante ? "Video entrante" : "Video saliente" }
            return entrante ? "Entrante" : "Saliente"
        }
    }

    var duracion: String? { FormatoDuracionComunicacion.duracion(durationSeconds) }
    /// "Video saliente · 18 min".
    var detalle: String { [resumen, duracion].compactMap { $0 }.joined(separator: " · ") }

    var vistaGrabacion: VistaGrabacionLlamada {
        guard let recording, recording.state != "Idle", recording.state != "Failed" else { return .ninguna }
        if recording.state != "Ready" { return .procesando }
        return recording.viewable == true ? .ver : .conservada
    }

    /// Título del reproductor (`recordingTitle`).
    var tituloGrabacion: String { "\(esVideo ? "Videollamada" : "Llamada") con \(nombre)" }
}

/// Llamadas de un mismo día, para la lista agrupada.
struct GrupoLlamadasDia: Identifiable, Equatable {
    var dia: Date
    var llamadas: [LlamadaHistorial]
    var id: Date { dia }

    /// Agrupa conservando el orden del servidor (más reciente primero).
    static func agrupar(_ llamadas: [LlamadaHistorial], calendario: Calendar = .current) -> [GrupoLlamadasDia] {
        var grupos: [GrupoLlamadasDia] = []
        for llamada in llamadas {
            let dia = calendario.startOfDay(for: llamada.ringingAtUtc)
            if let ultimo = grupos.indices.last, grupos[ultimo].dia == dia {
                grupos[ultimo].llamadas.append(llamada)
            } else {
                grupos.append(GrupoLlamadasDia(dia: dia, llamadas: [llamada]))
            }
        }
        return grupos
    }
}

/// `call.incoming`: la oficina está llamando.
struct LlamadaEntrante: Codable, Equatable, Hashable, Identifiable, Sendable {
    var callId: String
    var kind: String
    var callerUserId: String
    var callerDisplayName: String?
    var callerAvatarFileId: String?
    var conversationId: String?
    var ringingAtUtc: Date?

    var id: String { callId }
    var tipo: TipoLlamada { kind == "Video" ? .video : .audio }
    var nombre: String {
        let n = callerDisplayName?.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? "Tu oficina" : n
    }
}

/// `call.state_changed`. `endReason`: Hangup | Missed | Rejected | Cancelled | IceFailed | MaxDurationReached | Abandoned.
struct EstadoLlamadaSenal: Codable, Equatable, Sendable {
    var callId: String
    var status: String
    var endReason: String?

    var sonando: Bool { status == "Ringing" }
    var terminada: Bool { ["Rejected", "Cancelled", "MissedCall", "Ended", "Failed"].contains(status) }
}

/// Ack de `call.initiate`.
struct LlamadaIniciada: Codable, Equatable, Sendable {
    var callId: String
    var ringingAtUtc: Date?
}

/// Textos de error de la señalización de llamadas (`callInitiateErrorMessage`).
enum TextosLlamadas {
    static func errorAlIniciar(_ error: Error) -> String {
        if let e = error as? ErrorTiempoReal {
            switch e.codigo {
            case "Calls.Disabled": return "Las llamadas están desactivadas en esta oficina."
            case "Calls.VideoDisabled": return "Las videollamadas están desactivadas en esta oficina. Inicia una llamada de audio."
            case "Call.LimitReached":
                return e.mensaje.range(of: "monthly", options: .caseInsensitive) != nil
                    ? "Esta oficina ya usó sus minutos de llamadas del mes."
                    : "Esta oficina alcanzó su límite de llamadas en curso. Inténtalo en unos minutos."
            default: break
            }
            if e.esDeConexion { return "Sin conexión con el servicio de llamadas. Revisa tu internet e inténtalo de nuevo." }
        }
        return MensajesError.general(error, porDefecto: "No se pudo iniciar la llamada.")
    }

    static func errorAlRechazar(_ error: Error) -> String {
        if let e = error as? ErrorTiempoReal, e.esDeConexion {
            return "No se pudo rechazar: sin conexión con el servicio de llamadas."
        }
        return MensajesError.general(error, porDefecto: "No se pudo rechazar la llamada.")
    }
}
