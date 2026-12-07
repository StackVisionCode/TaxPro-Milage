import Foundation

// Piezas PURAS de la señalización de audio/video (sin WebRTC ni UIKit): las cargas de los eventos del
// socket tal como las manda y las espera el portal web (`calls.service.ts`, `meetings.service.ts`,
// `communication.model.ts`), la política de recuperación ICE (`ice-recovery-policy.ts`) y el ajuste de
// Opus en el SDP (`applyOpusSdpOptions` de `peer-connection-factory.ts`).
// Se pueden compilar y probar solas junto con `Datos/Modelos/JSON.swift`.

// MARK: - offer / answer / ice

/// `kind` de `call.signal` / `meeting.signal`.
enum ClaseSenal: String, Codable, Equatable, Sendable {
    case offer, answer, ice
}

/// `RTCSessionDescriptionInit` del navegador: `{ "type": "offer" | "answer", "sdp": "…" }`.
struct DescripcionSenal: Equatable {
    var tipo: ClaseSenal
    var sdp: String

    init(tipo: ClaseSenal, sdp: String) {
        self.tipo = tipo
        self.sdp = sdp
    }

    /// nil si la carga no es una descripción utilizable.
    init?(_ valor: ValorJSON) {
        guard let tipo = valor["type"]?.comoTexto.flatMap(ClaseSenal.init(rawValue:)), tipo != .ice,
              let sdp = valor["sdp"]?.comoTexto, !sdp.isEmpty else { return nil }
        self.tipo = tipo
        self.sdp = sdp
    }

    var json: ValorJSON { .objeto(["type": .texto(tipo.rawValue), "sdp": .texto(sdp)]) }
}

/// `RTCIceCandidate.toJSON()` del navegador: `{ candidate, sdpMid, sdpMLineIndex, usernameFragment }`.
struct CandidatoSenal: Equatable {
    var candidate: String
    var sdpMid: String?
    var sdpMLineIndex: Int?
    var usernameFragment: String?

    init(candidate: String, sdpMid: String?, sdpMLineIndex: Int?, usernameFragment: String? = nil) {
        self.candidate = candidate
        self.sdpMid = sdpMid
        self.sdpMLineIndex = sdpMLineIndex
        self.usernameFragment = usernameFragment
    }

    /// nil si no trae candidato (el aviso de "fin de candidatos" del navegador llega con el texto vacío).
    init?(_ valor: ValorJSON) {
        guard let candidate = valor["candidate"]?.comoTexto, !candidate.isEmpty else { return nil }
        self.candidate = candidate
        if case .texto(let mid)? = valor["sdpMid"] { sdpMid = mid }
        if case .numero(let indice)? = valor["sdpMLineIndex"] { sdpMLineIndex = Int(indice) }
        if case .texto(let fragmento)? = valor["usernameFragment"] { usernameFragment = fragmento }
        // Sin mid ni índice el candidato no se puede asignar a ninguna línea de medios
        guard sdpMid != nil || sdpMLineIndex != nil else { return nil }
    }

    var json: ValorJSON {
        .objeto([
            "candidate": .texto(candidate),
            "sdpMid": sdpMid.map(ValorJSON.texto) ?? .nulo,
            "sdpMLineIndex": sdpMLineIndex.map(ValorJSON.entero) ?? .nulo,
            "usernameFragment": usernameFragment.map(ValorJSON.texto) ?? .nulo,
        ])
    }
}

// MARK: - Llamadas 1:1

/// `call.signal` (cliente → servidor, sin ack).
struct ComandoSenalLlamada: Encodable {
    var callId: String
    var targetPeerUserId: String
    var kind: ClaseSenal
    var data: ValorJSON
}

/// `call.signal_from`.
struct SenalDeLlamada: Decodable, Sendable {
    var callId: String
    var fromPeerUserId: String?
    var kind: String
    var data: ValorJSON
}

/// `call.peer_joined`: el par entró a la sala de la llamada; el servidor reparte quién cede en una colisión.
struct ParDeLlamadaUnido: Decodable, Sendable {
    var callId: String
    var peerUserId: String?
    var displayName: String?
    var isPolite: Bool?
}

/// `call.media_status` (cliente → servidor, sin ack) y `call.media_status_changed` (servidor → cliente).
struct EstadoMediosLlamada: Codable, Sendable {
    var callId: String
    var audioEnabled: Bool
    var videoEnabled: Bool
    var screenSharing: Bool
}

/// `call.upgraded_to_video`.
struct LlamadaSubidaAVideo: Decodable, Sendable {
    var callId: String
}

/// `call.upgrade_to_video` (con ack).
struct ComandoLlamadaConClave: Encodable {
    var clientKey: String
    var callId: String
}

/// `call.rejoin` (con ack `{ state }`).
struct ComandoSoloLlamada: Encodable {
    var callId: String
}

/// `call.consent.respond` (sin ack). `response`: Accepted | Rejected.
struct RespuestaConsentimientoLlamada: Encodable {
    var callId: String
    var response: String
}

/// `call.duration.warning` / `meeting.duration.warning`.
struct AvisoDeDuracion: Decodable, Sendable {
    var callId: String?
    var meetingId: String?
    var remainingSeconds: Double?
    var endsAtUtc: Date?
}

// MARK: - Grabación (llamadas y reuniones)

/// `*.recording.consent_requested`.
struct ConsentimientoGrabacionPedido: Decodable, Sendable {
    var callId: String?
    var meetingId: String?
    var requestedByUserId: String?
}

/// `*.recording.state_changed` (y `recording` de la instantánea de la sala).
/// `state`: Idle | Requesting | Recording | Stopping | Composing | Processing | Ready | Failed.
struct EstadoGrabacionSenal: Codable, Equatable, Sendable {
    var callId: String?
    var meetingId: String?
    var state: String

    var grabando: Bool { state == "Recording" }
    var pidiendo: Bool { state == "Requesting" }
}

/// `call.recording.capture_requested` / `capture_stopped`: solo interesa de qué llamada es.
struct CapturaGrabacionLlamada: Decodable, Sendable {
    var callId: String?
}

// MARK: - Reuniones (malla)

/// Participante de la sala (`MeetingParticipantDto` / `MeetingSnapshotParticipant`).
/// `status`: Waiting | Joined | Left | Removed (ausente = dentro, instantáneas viejas).
struct ParticipanteSala: Codable, Equatable, Sendable {
    var userId: String
    var displayName: String?
    var role: String?
    var status: String?
    var joinOrder: Int?
    var audioEnabled: Bool?
    var videoEnabled: Bool?
    var screenSharing: Bool?

    /// Sigue dentro de la reunión (`isInside`).
    var dentro: Bool { status == nil || status == "Joined" }
    var salio: Bool { status == "Left" || status == "Removed" }
}

/// Instantánea de la sala (`MeetingSnapshotDto`): viene en el ack de `meeting.join` / `meeting.rejoin`
/// y en el evento `meeting.snapshot` (al ser admitido desde la sala de espera).
struct InstantaneaSala: Codable, Equatable, Sendable {
    var meetingId: String
    var status: String?
    /// Mesh | Sfu.
    var strategy: String?
    var hostUserId: String?
    var conversationId: String?
    var participants: [ParticipanteSala]?
    var yourRole: String?
    var maxDurationMinutes: Double?
    var endsAtUtc: Date?
    var endReason: String?
    /// Estado de la última grabación al entrar o volver (nil = nunca se grabó).
    var recording: EstadoGrabacionSenal?

    var esSFU: Bool { strategy == "Sfu" }
}

/// Servidores ICE (`GET /communication/webrtc/ice` y `iceServers` del ack de `meeting.join`).
struct RespuestaICE: Codable, Equatable, Sendable {
    var iceServers: [ServidorICE]
    var expiresAtUtc: String?
}

/// `RTCIceServer`: `urls` puede ser un texto o una lista.
struct ServidorICE: Codable, Equatable, Sendable {
    var urls: [String]
    var username: String?
    var credential: String?

    /// Respaldo si `/webrtc/ice` falla (el mismo que usa la web: mejor que no conectar).
    static let respaldo = [ServidorICE(urls: ["stun:stun.l.google.com:19302"])]

    init(urls: [String], username: String? = nil, credential: String? = nil) {
        self.urls = urls
        self.username = username
        self.credential = credential
    }

    private enum Claves: String, CodingKey { case urls, username, credential }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Claves.self)
        if let una = try? c.decode(String.self, forKey: .urls) {
            urls = [una]
        } else {
            urls = (try? c.decode([String].self, forKey: .urls)) ?? []
        }
        username = try? c.decodeIfPresent(String.self, forKey: .username)
        credential = try? c.decodeIfPresent(String.self, forKey: .credential)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Claves.self)
        try c.encode(urls, forKey: .urls)
        try c.encodeIfPresent(username, forKey: .username)
        try c.encodeIfPresent(credential, forKey: .credential)
    }
}

/// `meeting.signal` (cliente → servidor, sin ack).
struct ComandoSenalSala: Encodable {
    var meetingId: String
    var targetPeerUserId: String
    var kind: ClaseSenal
    var data: ValorJSON
}

/// `meeting.signal.from`.
struct SenalDeSala: Decodable, Sendable {
    var meetingId: String
    var fromPeerUserId: String
    var kind: String
    var data: ValorJSON
}

/// `meeting.media_status` (cliente → servidor, sin ack).
struct EstadoMediosSala: Encodable {
    var meetingId: String
    var audioEnabled: Bool
    var videoEnabled: Bool
    var screenSharing: Bool
}

/// `meeting.participant.changed`: el participante viene anidado con su `status`.
struct CambioParticipanteSala: Decodable, Sendable {
    var meetingId: String
    var participant: ParticipanteSala?
}

/// `meeting.state.changed`. `status`: Scheduled | Live | Ended | Cancelled | Expired.
struct EstadoSala: Decodable, Sendable {
    var meetingId: String
    var status: String?
    var hostUserId: String?
    var endReason: String?
}

/// `meeting.ended` (`reason`) y `meeting.you.removed` (`reason`).
struct FinDeSala: Decodable, Sendable {
    var meetingId: String
    var reason: String?
}

/// Eventos de sala de los que solo interesa la reunión (`meeting.you.muted`, `meeting.cancelled`,
/// `meeting.rescheduled`, `meeting.participant.denied`).
struct SoloReunion: Codable, Sendable {
    var meetingId: String
}

/// `meeting.host.changed`.
struct CambioDeAnfitrion: Decodable, Sendable {
    var meetingId: String
    var newHostUserId: String?
}

/// `meeting.chat.send` (con ack).
struct ComandoChatSala: Encodable {
    var clientKey: String
    var meetingId: String
    var body: String
}

/// `meeting.chat.message.new` (misma forma que `MessageDto`). `kind`: Text | Attachment | System.
struct MensajeChatSala: Decodable, Sendable {
    var id: String
    var conversationId: String?
    var senderId: String?
    var senderDisplayName: String?
    var kind: String?
    var body: String?
    var attachmentFileId: String?
}

/// `meeting.consent.respond` (sin ack). `response`: Accepted | Rejected.
struct RespuestaConsentimientoSala: Encodable {
    var meetingId: String
    var response: String
}

/// Ack de `meeting.rejoin`.
struct RespuestaReingresoSala: Decodable {
    var snapshot: InstantaneaSala
}

// MARK: - Política de medios

/// Lo que la app lee de `GET /communication/media-policy` (`MediaPolicyDto`). Todo opcional: un campo
/// que falte no tumba la llamada, pero si la respuesta no trae `version` no es la política (igual que
/// `isMediaPolicyDto` en la web) y la llamada no se arma.
struct PoliticaMedios: Decodable, Equatable, Sendable {
    struct PerfilVideo: Decodable, Equatable, Sendable {
        var maxWidth: Double?
        var maxHeight: Double?
        var maxFps: Double?
    }
    struct Video: Decodable, Equatable, Sendable {
        var camera: PerfilVideo?
        var meshCamera: PerfilVideo?
    }
    struct Audio: Decodable, Equatable, Sendable {
        var opusFec: Bool?
        var opusDtx: Bool?
        var maxAverageBitrateKbps: Double?
    }
    struct Preferencias: Decodable, Equatable, Sendable {
        var joinMuted: Bool?
        var joinCameraOff: Bool?
        var preferAudioOnly: Bool?
    }

    var version: Double
    var video: Video?
    var audio: Audio?
    var preferences: Preferencias?

    /// Opus para el SDP que se manda (`opus:` de `PeerLinkOptions`); nil si la política no trae audio.
    var opus: OpcionesOpus? {
        guard let audio else { return nil }
        return OpcionesOpus(fec: audio.opusFec ?? true, dtx: audio.opusDtx ?? false,
                            maxKbpsPromedio: audio.maxAverageBitrateKbps.flatMap { $0 > 0 ? Int($0) : nil })
    }
    var prefiereSoloAudio: Bool { preferences?.preferAudioOnly ?? false }
}

// MARK: - Cortesía en la negociación

enum CortesiaMalla {
    /// En una reunión en malla ambos lados calculan lo mismo: cede (es "polite") el de `userId` menor.
    /// La web compara con `<` de JavaScript (por unidades UTF-16), no por orden alfabético localizado.
    static func cedo(yo: String, par: String) -> Bool {
        Array(yo.utf16).lexicographicallyPrecedes(Array(par.utf16))
    }
}

// MARK: - Recuperación ICE (`ice-recovery-policy.ts`)

/// Estado agregado del enlace que ve la persona.
enum EstadoEnlaceMedios: Equatable {
    case bien, reconectando, caido

    /// Varios enlaces en uno: cualquiera caído manda; si no, cualquiera reconectando.
    static func agregado(_ estados: [EstadoEnlaceMedios]) -> EstadoEnlaceMedios {
        if estados.contains(.caido) { return .caido }
        return estados.contains(.reconectando) ? .reconectando : .bien
    }
}

struct PoliticaRecuperacionICE: Equatable {
    /// Reintentos de ICE antes de declarar el enlace caído.
    var maxReinicios = 3
    /// Cuánto se tolera `disconnected` antes de reiniciar (suele recuperarse solo).
    var graciaDesconectado: TimeInterval = 4

    enum Accion: Equatable {
        case recuperado, reiniciarYa, reiniciarTrasGracia, rendirse, nada
    }

    /// `estado`: `failed` si la conexión entera falló; si no, el estado ICE
    /// (`new`, `checking`, `connected`, `completed`, `disconnected`, `failed`, `closed`).
    func decidir(estado: String, reiniciosHechos: Int) -> Accion {
        switch estado {
        case "connected", "completed": return .recuperado
        case "failed": return reiniciosHechos < maxReinicios ? .reiniciarYa : .rendirse
        case "disconnected": return reiniciosHechos < maxReinicios ? .reiniciarTrasGracia : .rendirse
        default: return .nada
        }
    }
}

// MARK: - Opus en el SDP

struct OpcionesOpus: Equatable {
    var fec: Bool
    var dtx: Bool
    /// kbps; nil = no fijar `maxaveragebitrate`.
    var maxKbpsPromedio: Int?
}

enum SDPOpus {
    /// Pone `useinbandfec`, `usedtx` y `maxaveragebitrate` en el `a=fmtp` de cada carga Opus (añade la
    /// línea si no existe). Conserva el salto de línea original. Sin Opus devuelve el SDP intacto.
    static func aplicar(_ sdp: String, _ opciones: OpcionesOpus) -> String {
        let salto = sdp.contains("\r\n") ? "\r\n" : "\n"
        let lineas = sdp.components(separatedBy: salto)
        var cargas: [String] = []
        for linea in lineas {
            if let carga = cargaOpus(deRtpmap: linea), !cargas.contains(carga) { cargas.append(carga) }
        }
        guard !cargas.isEmpty else { return sdp }
        var deseados: [(String, String)] = [("useinbandfec", opciones.fec ? "1" : "0"), ("usedtx", opciones.dtx ? "1" : "0")]
        if let kbps = opciones.maxKbpsPromedio, kbps > 0 { deseados.append(("maxaveragebitrate", String(kbps * 1000))) }

        var salida: [String] = []
        for linea in lineas {
            if let (carga, parametros) = fmtp(linea), cargas.contains(carga) {
                salida.append("a=fmtp:\(carga) \(fusionar(parametros, deseados))")
                continue
            }
            salida.append(linea)
            if let carga = cargaOpus(deRtpmap: linea), !lineas.contains(where: { $0.hasPrefix("a=fmtp:\(carga) ") }) {
                salida.append("a=fmtp:\(carga) \(fusionar("", deseados))")
            }
        }
        return salida.joined(separator: salto)
    }

    /// "a=rtpmap:111 opus/48000/2" → "111".
    private static func cargaOpus(deRtpmap linea: String) -> String? {
        guard linea.hasPrefix("a=rtpmap:") else { return nil }
        let resto = linea.dropFirst("a=rtpmap:".count)
        guard let espacio = resto.firstIndex(of: " ") else { return nil }
        let carga = resto[..<espacio]
        guard !carga.isEmpty, carga.allSatisfy(\.isNumber),
              resto[resto.index(after: espacio)...].lowercased().hasPrefix("opus/48000") else { return nil }
        return String(carga)
    }

    /// "a=fmtp:111 minptime=10;useinbandfec=1" → ("111", "minptime=10;useinbandfec=1").
    private static func fmtp(_ linea: String) -> (String, String)? {
        guard linea.hasPrefix("a=fmtp:") else { return nil }
        let resto = linea.dropFirst("a=fmtp:".count)
        guard let espacio = resto.firstIndex(of: " ") else { return nil }
        let carga = resto[..<espacio]
        guard !carga.isEmpty, carga.allSatisfy(\.isNumber) else { return nil }
        return (String(carga), String(resto[resto.index(after: espacio)...]))
    }

    private static func fusionar(_ existentes: String, _ deseados: [(String, String)]) -> String {
        var orden: [String] = []
        var valores: [String: String] = [:]
        func poner(_ clave: String, _ valor: String) {
            if valores[clave] == nil { orden.append(clave) }
            valores[clave] = valor
        }
        for parte in existentes.split(separator: ";") {
            let trozos = parte.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1).map(String.init)
            guard let clave = trozos.first, !clave.isEmpty else { continue }
            poner(clave, trozos.count > 1 ? trozos[1] : "")
        }
        for (clave, valor) in deseados { poner(clave, valor) }
        return orden.map { clave in
            let valor = valores[clave] ?? ""
            return valor.isEmpty ? clave : "\(clave)=\(valor)"
        }.joined(separator: ";")
    }
}

// MARK: - Textos

/// Mensajes para la persona de los finales de llamada y de reunión (`handleStateChanged`,
/// `meetingEndedMessage`, `youRemovedMessage`), en español.
enum TextosMedios {
    /// Motivo que se enseña al terminar una llamada. `status`/`endReason` de `call.state_changed`.
    static func finDeLlamada(status: String, endReason: String?, soyQuienLlamo: Bool, nombre: String) -> String {
        switch status {
        case "MissedCall": return soyQuienLlamo ? "\(nombre) no contestó" : "Llamada perdida"
        case "Rejected": return soyQuienLlamo ? "Llamada rechazada" : "Llamada terminada"
        case "Cancelled": return "Llamada cancelada"
        case "Failed": return "No se pudo conectar la llamada"
        default:
            switch endReason {
            case "MaxDurationReached": return "La llamada terminó: se alcanzó el límite de tiempo"
            case "Abandoned", "IceFailed": return "La llamada terminó: se perdió la conexión"
            default: return "Llamada terminada"
            }
        }
    }

    static func finDeReunion(_ motivo: String?) -> String {
        switch motivo {
        case "MaxDurationReached": return "La reunión terminó: se alcanzó el límite de tiempo"
        case "NoParticipants": return "La reunión terminó: todos salieron"
        case "Host": return "El anfitrión terminó la reunión"
        default: return "La reunión terminó"
        }
    }

    static func expulsion(_ motivo: String?) -> String {
        switch motivo {
        case "RemovedByHost": return "El anfitrión te sacó de la reunión"
        case "Grace": return "Se perdió la conexión: saliste de la reunión"
        case "MeetingEnded": return "La reunión terminó"
        default: return "Tu sesión terminó"
        }
    }

    /// "Quedan 10 minutos" (600 s → 10; 60 s → 1).
    static func tiempoRestante(_ segundos: Double, de que: String) -> String {
        let minutos = max(1, Int((segundos / 60).rounded()))
        return minutos == 1 ? "Queda 1 minuto de \(que)" : "Quedan \(minutos) minutos de \(que)"
    }
}
