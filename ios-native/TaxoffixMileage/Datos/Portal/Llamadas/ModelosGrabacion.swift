import Foundation

// Modelos compartidos por Llamadas, Reuniones y Soporte: grabación con su transcripción
// (`RecordingDetailsDto`, `recording-transcript.util.ts`), mensajes de un hilo (`MessageDto`, lo que
// usan el chat de una reunión y el de un ticket) y utilidades de lectura de páginas.

// MARK: - Páginas

/// El backend pagina (`{ items, totalCount, … }`), pero algunas rutas devolvían el arreglo crudo: se aceptan los dos.
struct PaginaComunicacion<Elemento: Decodable>: Decodable {
    var items: [Elemento]
    var totalCount: Int?
    var page: Int?
    var size: Int?

    private enum Claves: String, CodingKey { case items, totalCount, page, size }

    init(from decoder: Decoder) throws {
        if let lista = try? decoder.singleValueContainer().decode([Elemento].self) {
            items = lista
            return
        }
        let c = try decoder.container(keyedBy: Claves.self)
        items = try c.decodeIfPresent([Elemento].self, forKey: .items) ?? []
        totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount)
        page = try c.decodeIfPresent(Int.self, forKey: .page)
        size = try c.decodeIfPresent(Int.self, forKey: .size)
    }
}

// MARK: - Duraciones

enum FormatoDuracionComunicacion {
    /// `formatDurationSeconds`: "45 min", "1h" o "1h 05m"; nil si no aplica.
    static func duracion(_ segundos: Double?) -> String? {
        guard let segundos, segundos > 0 else { return nil }
        let minutos = max(1, Int((segundos / 60).rounded()))
        if minutos < 60 { return "\(minutos) min" }
        let horas = minutos / 60, resto = minutos % 60
        return resto == 0 ? "\(horas)h" : "\(horas)h \(String(format: "%02d", resto))m"
    }

    /// `formatStay`: "45 s" para menos de un minuto; el resto como la duración.
    static func estancia(_ segundos: Double) -> String {
        if segundos <= 0 { return "—" }
        if segundos < 60 { return "\(Int(segundos.rounded())) s" }
        return duracion(segundos) ?? "—"
    }

    /// `formatClock`: "mm:ss" o "h:mm:ss".
    static func reloj(_ segundosTotales: Double) -> String {
        let s = max(0, Int(segundosTotales))
        let horas = s / 3600, minutos = (s % 3600) / 60, segundos = s % 60
        let mmss = String(format: "%02d:%02d", minutos, segundos)
        return horas > 0 ? "\(horas):\(mmss)" : mmss
    }
}

// MARK: - Grabación

/// URL firmada con vencimiento (~5 min). No lleva el token de la sesión.
struct URLFirmadaGrabacion: Codable, Equatable, Hashable {
    var url: String
    var expiresAtUtc: Date?
}

/// Transcripción de una grabación (`RecordingTranscriptDto`). `state`: Processing | Ready | Failed.
struct TranscripcionGrabacion: Codable, Equatable, Hashable {
    var state: String
    var language: String?
    var speakerCount: Int?
    var wordCount: Int?
    var txt: URLFirmadaGrabacion?
    var json: URLFirmadaGrabacion?
    var failureReason: String?
}

/// `GET /communication/meetings/{id}/recording` y `GET /communication/calls/{id}/recording` (`RecordingDetailsDto`).
/// `state`: Idle | Requesting | Recording | Stopping | Composing | Processing | Ready | Failed.
struct DetalleGrabacion: Codable, Equatable, Hashable {
    var recordingId: String?
    var sequence: Int?
    var state: String
    var captureMode: String?
    var startedAtUtc: Date?
    var stoppedAtUtc: Date?
    var durationSeconds: Double?
    var maxDurationSeconds: Double?
    var stopReason: String?
    var format: String?
    var sizeBytes: Double?
    var failureReason: String?
    var playback: URLFirmadaGrabacion?
    var transcript: TranscripcionGrabacion?
    /// D-71: todas las grabaciones de la reunión, de la primera a la última (los campos de arriba son de la última).
    var recordings: [DetalleGrabacion]?

    var lista: Bool { state == "Ready" }
    /// Las grabaciones entre las que se puede elegir (una sola en backends anteriores).
    var todas: [DetalleGrabacion] {
        if let recordings, !recordings.isEmpty { return recordings }
        return [self]
    }
    /// URL de reproducción, solo cuando la grabación está lista.
    var urlReproduccion: URL? { lista ? playback.flatMap { URL(string: $0.url) } : nil }
    /// Texto cuando todavía no hay nada que reproducir (`pendingLabel`).
    var textoPendiente: String? {
        if lista { return nil }
        return state == "Failed" ? "No se pudo procesar esta grabación."
            : "Esta grabación todavía se está procesando. Inténtalo de nuevo en unos minutos."
    }
}

/// Mensajes de error de una grabación (`errorText` del diálogo web).
enum TextosGrabacion {
    static let noCompartida = "Tu oficina no ha compartido esta grabación."
    static func error(_ error: Error) -> String {
        guard let api = error as? ErrorAPI else { return "No pudimos cargar esta grabación. Inténtalo de nuevo." }
        if api.sinConexion { return ErrorAPI.mensajeSinConexion }
        switch api.estado {
        case 403: return noCompartida
        case 404: return "Esta grabación ya no está disponible."
        default: return "No pudimos cargar esta grabación. Inténtalo de nuevo."
        }
    }
}

// MARK: - Transcripción

/// Una fila de la transcripción: momento, hablante y texto.
struct FilaTranscripcion: Equatable, Hashable, Identifiable {
    var startMs: Double
    var endMs: Double?
    var speaker: String?
    var text: String

    var id: String { "\(startMs)-\(text.hashValue)" }
    var segundos: Double { startMs / 1000 }
}

enum LectorTranscripcion {
    private struct Documento: Decodable {
        var version: Int?
        var segments: [Segmento]?
    }
    private struct Segmento: Decodable {
        var startMs: Double?
        var endMs: Double?
        var speakerName: String?
        var text: String?
    }

    /// Filas del JSON v2 (`{version:2, segments:[{startMs,endMs,speakerName,text}]}`); nil si no es reconocible.
    static func filas(json datos: Data) -> [FilaTranscripcion]? {
        guard let doc = try? JSONDecoder().decode(Documento.self, from: datos), let segmentos = doc.segments else { return nil }
        if let version = doc.version, version != 2 { return nil }
        var filas: [FilaTranscripcion] = []
        for s in segmentos {
            let texto = (s.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texto.isEmpty, let inicio = s.startMs else { continue }
            let hablante = s.speakerName?.trimmingCharacters(in: .whitespacesAndNewlines)
            filas.append(FilaTranscripcion(startMs: max(0, inicio), endMs: s.endMs,
                                           speaker: hablante?.isEmpty == false ? hablante : nil, text: texto))
        }
        return filas.sorted { $0.startMs < $1.startMs }
    }

    /// Filas del TXT (`[hh:mm:ss] Nombre: texto`); una línea sin marca de tiempo se suma a la fila anterior.
    static func filas(txt texto: String) -> [FilaTranscripcion] {
        var filas: [FilaTranscripcion] = []
        let conMarca = try? NSRegularExpression(pattern: #"^\[(\d{1,2}):(\d{2}):(\d{2})\]\s*(.*)$"#)
        let conHablante = try? NSRegularExpression(pattern: #"^([^:]{1,60}):\s+(.*)$"#)
        for cruda in texto.components(separatedBy: .newlines) {
            let linea = cruda.trimmingCharacters(in: .whitespaces)
            if linea.isEmpty { continue }
            let rango = NSRange(linea.startIndex..., in: linea)
            guard let m = conMarca?.firstMatch(in: linea, range: rango), m.numberOfRanges == 5 else {
                if filas.isEmpty { filas.append(FilaTranscripcion(startMs: 0, endMs: nil, speaker: nil, text: linea)) }
                else { filas[filas.count - 1].text += " " + linea }
                continue
            }
            func grupo(_ i: Int) -> String { Range(m.range(at: i), in: linea).map { String(linea[$0]) } ?? "" }
            let horas: Double = Double(grupo(1)) ?? 0
            let minutos: Double = Double(grupo(2)) ?? 0
            let segundos: Double = Double(grupo(3)) ?? 0
            let inicio: Double = (horas * 3600 + minutos * 60 + segundos) * 1000
            let resto = grupo(4)
            var hablante: String?
            var cuerpo = resto
            if let h = conHablante?.firstMatch(in: resto, range: NSRange(resto.startIndex..., in: resto)), h.numberOfRanges == 3,
               let r1 = Range(h.range(at: 1), in: resto), let r2 = Range(h.range(at: 2), in: resto) {
                hablante = resto[r1].trimmingCharacters(in: .whitespaces)
                cuerpo = String(resto[r2])
            }
            filas.append(FilaTranscripcion(startMs: inicio, endMs: nil, speaker: hablante,
                                           text: cuerpo.trimmingCharacters(in: .whitespaces)))
        }
        return filas
    }

    /// `formatTranscriptTime`: "0:42", "12:05" o "1:02:05".
    static func tiempo(ms: Double) -> String {
        let total = max(0, Int(ms / 1000))
        let horas = total / 3600, minutos = (total % 3600) / 60, segundos = total % 60
        return horas > 0 ? String(format: "%d:%02d:%02d", horas, minutos, segundos) : String(format: "%d:%02d", minutos, segundos)
    }

    /// Índice de la fila que se está reproduciendo (la última que ya empezó); nil antes de la primera.
    static func indiceActivo(_ filas: [FilaTranscripcion], ms: Double) -> Int? {
        var indice: Int?
        for (i, fila) in filas.enumerated() {
            if fila.startMs <= ms { indice = i } else { break }
        }
        return indice
    }

    /// Descarga y lee la transcripción: primero el JSON v2, de respaldo el TXT. Las URL firmadas van SIN el token
    /// de la sesión (el almacenamiento rechaza dos autenticaciones a la vez).
    static func descargar(_ transcripcion: TranscripcionGrabacion) async throws -> [FilaTranscripcion] {
        if let enlace = transcripcion.json?.url, let url = URL(string: enlace),
           let datos = try? await texto(url), let filas = filas(json: datos) {
            return filas
        }
        guard let enlace = transcripcion.txt?.url, let url = URL(string: enlace) else {
            throw ErrorApp.mensaje("Transcripción no disponible.")
        }
        let datos = try await texto(url)
        return filas(txt: String(decoding: datos, as: UTF8.self))
    }

    private static func texto(_ url: URL) async throws -> Data {
        let (datos, respuesta) = try await URLSession.shared.data(from: url)
        guard let http = respuesta as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ErrorApp.mensaje("Transcripción no disponible.")
        }
        return datos
    }
}

// MARK: - Mensajes de un hilo

/// Mensaje de una conversación de Communication (`MessageDto`), con lo que muestran el chat en solo lectura
/// de una reunión y la conversación de un ticket de soporte. `kind`: Text | Attachment | System.
struct MensajeHiloComunicacion: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var conversationId: String
    var senderId: String
    var senderDisplayName: String?
    var conversationKind: String?
    var kind: String?
    var body: String?
    var attachmentFileId: String?
    var isEdited: Bool?
    var isDeleted: Bool?
    var createdAtUtc: Date

    var eliminado: Bool { isDeleted ?? false }
    var editado: Bool { (isEdited ?? false) && !eliminado }
    var esTexto: Bool { (kind ?? "Text") == "Text" }
    /// Texto de la línea (`chatLine` / `text` de la web).
    var texto: String {
        if eliminado { return "Este mensaje fue eliminado" }
        if kind == "Attachment" { return "Compartió un archivo" }
        return body ?? ""
    }
}

/// Contacto de la oficina asignado al cliente (`GET /communication/directory/my-office`).
struct ContactoOficina: Codable, Equatable, Hashable, Identifiable {
    var userId: String
    var displayName: String
    var isPrimaryPreparer: Bool?

    var id: String { userId }
    var esPreparadorPrincipal: Bool { isPrimaryPreparer ?? false }
}
