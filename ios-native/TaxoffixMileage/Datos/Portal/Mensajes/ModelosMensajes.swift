import Foundation

// Modelos del chat de Communication (`core/communication/communication.model.ts` del portal web y
// `communication.model.ts` de la app híbrida). Las propiedades llevan el nombre del JSON.

/// Participante de una conversación (`ConversationParticipant`).
struct ParticipanteConversacion: Codable, Hashable, Identifiable {
    var userId: String
    var displayName: String
    var isPrimaryPreparer: Bool
    var avatarFileId: String?
    /// Rol dentro de un grupo: `Owner`, `Admin`, `Member`.
    var role: String?
    var actorType: String?

    var id: String { userId }

    init(userId: String, displayName: String, isPrimaryPreparer: Bool = false, avatarFileId: String? = nil,
         role: String? = nil, actorType: String? = nil) {
        self.userId = userId
        self.displayName = displayName
        self.isPrimaryPreparer = isPrimaryPreparer
        self.avatarFileId = avatarFileId
        self.role = role
        self.actorType = actorType
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = try c.decode(String.self, forKey: .userId)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        isPrimaryPreparer = try c.decodeIfPresent(Bool.self, forKey: .isPrimaryPreparer) ?? false
        avatarFileId = try c.decodeIfPresent(String.self, forKey: .avatarFileId)
        role = try c.decodeIfPresent(String.self, forKey: .role)
        actorType = try c.decodeIfPresent(String.self, forKey: .actorType)
    }
}

/// Fila de la lista de conversaciones (`ConversationListItem`).
struct Conversacion: Codable, Hashable, Identifiable {
    var id: String
    /// `Direct`, `Group`, `Support`, `Meeting`.
    var kind: String
    var title: String?
    var lastMessageAtUtc: Date?
    var updatedAtUtc: Date?
    var participants: [ParticipanteConversacion]
    var unreadCount: Int
    var description: String?
    var avatarFileId: String?
    /// Modo anuncio: en el grupo solo escriben los administradores.
    var adminsOnlyWrite: Bool?
    var isArchived: Bool?
    var isMuted: Bool?
    var myRole: String?
    /// Lo manda el backend al token móvil (app híbrida): la conversación ya no admite mensajes.
    var isClosedForWriting: Bool?

    var esGrupo: Bool { kind == "Group" }
    var esDirecta: Bool { kind == "Direct" }
    var esSoporte: Bool { kind == "Support" }
    var cerrada: Bool { isArchived == true || isClosedForWriting == true }
    var soyAdministrador: Bool { myRole == "Owner" || myRole == "Admin" }

    init(id: String, kind: String, title: String? = nil, lastMessageAtUtc: Date? = nil, updatedAtUtc: Date? = nil,
         participants: [ParticipanteConversacion] = [], unreadCount: Int = 0, description: String? = nil,
         avatarFileId: String? = nil, adminsOnlyWrite: Bool? = nil, isArchived: Bool? = nil, isMuted: Bool? = nil,
         myRole: String? = nil, isClosedForWriting: Bool? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.lastMessageAtUtc = lastMessageAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.participants = participants
        self.unreadCount = unreadCount
        self.description = description
        self.avatarFileId = avatarFileId
        self.adminsOnlyWrite = adminsOnlyWrite
        self.isArchived = isArchived
        self.isMuted = isMuted
        self.myRole = myRole
        self.isClosedForWriting = isClosedForWriting
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "Direct"
        title = try c.decodeIfPresent(String.self, forKey: .title)
        lastMessageAtUtc = try c.decodeIfPresent(Date.self, forKey: .lastMessageAtUtc)
        updatedAtUtc = try c.decodeIfPresent(Date.self, forKey: .updatedAtUtc)
        participants = try c.decodeIfPresent([ParticipanteConversacion].self, forKey: .participants) ?? []
        unreadCount = try c.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
        description = try c.decodeIfPresent(String.self, forKey: .description)
        avatarFileId = try c.decodeIfPresent(String.self, forKey: .avatarFileId)
        adminsOnlyWrite = try c.decodeIfPresent(Bool.self, forKey: .adminsOnlyWrite)
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived)
        isMuted = try c.decodeIfPresent(Bool.self, forKey: .isMuted)
        myRole = try c.decodeIfPresent(String.self, forKey: .myRole)
        isClosedForWriting = try c.decodeIfPresent(Bool.self, forKey: .isClosedForWriting)
    }

    /// El otro participante de una conversación directa (o el primero, si no se sabe quién soy).
    func otroParticipante(yo: String) -> ParticipanteConversacion? {
        participants.first { $0.userId != yo } ?? participants.first
    }

    /// Nombre que se muestra: el título o el del otro participante.
    func nombre(yo: String) -> String {
        if let title, !title.isEmpty { return title }
        let otro = otroParticipante(yo: yo)?.displayName ?? ""
        return otro.isEmpty ? "Conversación" : otro
    }

    /// Segunda línea cuando no se conoce el último mensaje: rol o tamaño del grupo.
    var rol: String {
        if esGrupo {
            let n = participants.count
            return "Grupo · \(n) \(n == 1 ? "miembro" : "miembros")"
        }
        return esSoporte ? "Soporte" : "Preparador"
    }
}

/// Reacción agregada de un mensaje.
struct ReaccionMensaje: Codable, Hashable {
    var emoji: String
    var count: Int
    var userIds: [String]
}

/// Mensaje (`MessageDto`).
struct Mensaje: Codable, Hashable, Identifiable {
    var id: String
    var conversationId: String
    var senderId: String
    var senderDisplayName: String
    var conversationKind: String?
    /// `Text`, `Attachment`, `System`.
    var kind: String
    /// Solo `System`: `Call`, `Membership`, `Notice`.
    var systemKind: String?
    var body: String?
    var attachmentFileId: String?
    var replyToMessageId: String?
    var isEdited: Bool
    var editCount: Int?
    var isDeleted: Bool
    var createdAtUtc: Date
    var editedAtUtc: Date?
    /// Acuses sobre MI mensaje: nil = enviado, fecha = entregado / leído.
    var deliveredAtUtc: Date?
    var readAtUtc: Date?
    /// Nota de voz: duración en ms y picos 0–100.
    var audioDurationMs: Double?
    var audioWaveform: [Double]?
    var transcriptText: String?
    /// `NotRequested`, `Processing`, `Ready`, `Failed`, `Skipped`.
    var transcriptState: String?
    var reactions: [ReaccionMensaje]?

    var esSistema: Bool { kind == "System" }
    var esAdjunto: Bool { kind == "Attachment" || (attachmentFileId != nil && kind != "System") }
    /// Adjunto de audio con metadatos de nota de voz.
    var esNotaDeVoz: Bool {
        !isDeleted && esAdjunto && attachmentFileId != nil && (audioDurationMs != nil || !(audioWaveform ?? []).isEmpty)
    }
    var estadoAcuse: AcuseMensaje { readAtUtc != nil ? .leido : deliveredAtUtc != nil ? .entregado : .enviado }

    init(id: String, conversationId: String, senderId: String, senderDisplayName: String, kind: String = "Text",
         systemKind: String? = nil, body: String? = nil, attachmentFileId: String? = nil, isEdited: Bool = false,
         editCount: Int? = nil, isDeleted: Bool = false, createdAtUtc: Date, deliveredAtUtc: Date? = nil,
         readAtUtc: Date? = nil, audioDurationMs: Double? = nil, audioWaveform: [Double]? = nil,
         transcriptText: String? = nil, transcriptState: String? = nil, reactions: [ReaccionMensaje]? = nil) {
        self.id = id
        self.conversationId = conversationId
        self.senderId = senderId
        self.senderDisplayName = senderDisplayName
        self.kind = kind
        self.systemKind = systemKind
        self.body = body
        self.attachmentFileId = attachmentFileId
        self.isEdited = isEdited
        self.editCount = editCount
        self.isDeleted = isDeleted
        self.createdAtUtc = createdAtUtc
        self.deliveredAtUtc = deliveredAtUtc
        self.readAtUtc = readAtUtc
        self.audioDurationMs = audioDurationMs
        self.audioWaveform = audioWaveform
        self.transcriptText = transcriptText
        self.transcriptState = transcriptState
        self.reactions = reactions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        conversationId = try c.decode(String.self, forKey: .conversationId)
        senderId = try c.decodeIfPresent(String.self, forKey: .senderId) ?? ""
        senderDisplayName = try c.decodeIfPresent(String.self, forKey: .senderDisplayName) ?? ""
        conversationKind = try c.decodeIfPresent(String.self, forKey: .conversationKind)
        attachmentFileId = try c.decodeIfPresent(String.self, forKey: .attachmentFileId)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? (attachmentFileId == nil ? "Text" : "Attachment")
        systemKind = try c.decodeIfPresent(String.self, forKey: .systemKind)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        replyToMessageId = try c.decodeIfPresent(String.self, forKey: .replyToMessageId)
        isEdited = try c.decodeIfPresent(Bool.self, forKey: .isEdited) ?? false
        editCount = try c.decodeIfPresent(Int.self, forKey: .editCount)
        isDeleted = try c.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        createdAtUtc = try c.decodeIfPresent(Date.self, forKey: .createdAtUtc) ?? .now
        editedAtUtc = try c.decodeIfPresent(Date.self, forKey: .editedAtUtc)
        deliveredAtUtc = try c.decodeIfPresent(Date.self, forKey: .deliveredAtUtc)
        readAtUtc = try c.decodeIfPresent(Date.self, forKey: .readAtUtc)
        audioDurationMs = try c.decodeIfPresent(Double.self, forKey: .audioDurationMs)
        audioWaveform = try c.decodeIfPresent([Double].self, forKey: .audioWaveform)
        transcriptText = try c.decodeIfPresent(String.self, forKey: .transcriptText)
        transcriptState = try c.decodeIfPresent(String.self, forKey: .transcriptState)
        reactions = try c.decodeIfPresent([ReaccionMensaje].self, forKey: .reactions)
    }
}

/// Acuse de un mensaje propio.
enum AcuseMensaje: Equatable {
    case enviado, entregado, leido

    var texto: String {
        switch self {
        case .enviado: return "Enviado"
        case .entregado: return "Entregado"
        case .leido: return "Visto"
        }
    }
}

/// Ventana de edición del chat (`ChatEditPolicy`): minutos desde el envío (0 = no se edita) y tope de ediciones.
struct PoliticaEdicion: Codable, Hashable {
    var windowMinutes: Int
    var maxEdits: Int
}

/// Reacciones permitidas (`ChatReactionPolicy`): tope por persona y catálogo.
struct PoliticaReacciones: Codable, Hashable {
    var maxPerUser: Int
    var catalog: [String]
}

/// Tipo y estado de una conversación; llega con su historial (`ConversationMeta`).
struct MetaConversacion: Codable, Hashable {
    var id: String
    var kind: String
    var isArchived: Bool?
    var meetingId: String?
    var supportTicketId: String?
}

/// `GET /communication/conversations/:id/messages` — más reciente primero.
struct PaginaMensajes: Decodable {
    var items: [Mensaje]
    /// Cursor de la página anterior (lo usa la app híbrida). Si falta se usa la fecha del mensaje más viejo.
    var nextBeforeUtc: String?
    var editPolicy: PoliticaEdicion?
    var reactionPolicy: PoliticaReacciones?
    var conversation: MetaConversacion?

    private enum Claves: String, CodingKey { case items, nextBeforeUtc, editPolicy, reactionPolicy, conversation }

    init(from decoder: Decoder) throws {
        // El portal web tolera también una lista suelta
        if let c = try? decoder.container(keyedBy: Claves.self) {
            items = try c.decodeIfPresent([Mensaje].self, forKey: .items) ?? []
            nextBeforeUtc = try c.decodeIfPresent(String.self, forKey: .nextBeforeUtc)
            editPolicy = try c.decodeIfPresent(PoliticaEdicion.self, forKey: .editPolicy)
            reactionPolicy = try c.decodeIfPresent(PoliticaReacciones.self, forKey: .reactionPolicy)
            conversation = try c.decodeIfPresent(MetaConversacion.self, forKey: .conversation)
        } else {
            items = try decoder.singleValueContainer().decode([Mensaje].self)
        }
    }
}

/// `GET /communication/conversations`.
struct PaginaConversaciones: Decodable {
    var items: [Conversacion]?
    var totalCount: Int?
    /// No leídos por tipo (`Direct`, `Group`, `Support`, `Meeting`).
    var unreadByKind: [String: Int]?
}

/// Persona a la que el cliente puede escribir (`GET /communication/directory/my-office`): su preparador,
/// el resto de su equipo asignado y los administradores de la oficina. El servidor ya las manda
/// ordenadas (preparador, equipo, oficina) y sin duplicados; una lista vacía = chat apagado.
struct PersonaOficina: Codable, Hashable, Identifiable {
    var userId: String
    var displayName: String
    /// `true` solo cuando `relation == "preparer"` (se conserva por compatibilidad).
    var isPrimaryPreparer: Bool
    /// `preparer`, `team` u `office`. Un servidor anterior no lo manda.
    var relation: String?
    /// `nil` = mostrar iniciales.
    var avatarFileId: String?

    var id: String { userId }

    /// Etiqueta bajo el nombre, según la relación con el cliente.
    var etiqueta: String {
        switch relation ?? (isPrimaryPreparer ? "preparer" : "office") {
        case "preparer": return "Tu preparador"
        case "team": return "Tu equipo"
        default: return "Tu oficina"
        }
    }

    init(userId: String, displayName: String, isPrimaryPreparer: Bool = true, relation: String? = nil,
         avatarFileId: String? = nil) {
        self.userId = userId
        self.displayName = displayName
        self.isPrimaryPreparer = isPrimaryPreparer
        self.relation = relation
        self.avatarFileId = avatarFileId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = try c.decode(String.self, forKey: .userId)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        isPrimaryPreparer = try c.decodeIfPresent(Bool.self, forKey: .isPrimaryPreparer) ?? false
        relation = try c.decodeIfPresent(String.self, forKey: .relation)
        avatarFileId = try c.decodeIfPresent(String.self, forKey: .avatarFileId)
    }
}

/// Presencia de una persona (`chat.presence.changed`).
struct PresenciaChat: Hashable {
    /// `Online`, `Busy`, `Offline`.
    var status: String
    /// `Call`, `Meeting` o nil.
    var busyReason: String?

    var enLinea: Bool { status == "Online" }
    var ocupado: Bool { status == "Busy" }
    var texto: String {
        switch status {
        case "Online": return "En línea"
        case "Busy": return busyReason == "Call" ? "En una llamada" : busyReason == "Meeting" ? "En una reunión" : "Ocupado"
        default: return "Desconectado"
        }
    }
}

/// Metadatos de un adjunto (`GET …/attachments/:fileId`).
struct MetaAdjunto: Decodable {
    var fileId: String?
    var fileName: String?
    /// La app híbrida lo recibe como `originalName`.
    var originalName: String?
    var sizeBytes: Double?
    var contentType: String?
    var status: String?
}

/// Estado de un adjunto en pantalla.
struct VistaAdjunto: Hashable {
    enum Estado: Hashable {
        case cargando, error
        /// `Pending`, `Available`, `Infected`, `Deleted`, `BlockedByPolicy`, `PendingReview`.
        case servidor(String)
    }
    var estado: Estado
    var nombre: String?
    var bytes: Double?
    var tipo: String?

    var disponible: Bool { estado == .servidor("Available") }
    var noDisponible: Bool {
        estado == .servidor("Infected") || estado == .servidor("BlockedByPolicy") || estado == .servidor("Deleted")
    }
    /// Texto bajo el nombre del archivo.
    var detalle: String {
        switch estado {
        case .cargando: return "Cargando…"
        case .error: return "No se pudo cargar"
        case .servidor("Available"):
            let partes = [FormatoAdjunto.extensionMayuscula(nombre), bytes.map(FormatoAdjunto.tamano)].compactMap { $0 }
            return partes.isEmpty ? "Listo" : partes.joined(separator: " · ")
        case .servidor("PendingReview"): return "En revisión"
        case .servidor("BlockedByPolicy"): return "Bloqueado: va contra nuestra política de contenido"
        case .servidor("Deleted"): return "Ya no está disponible"
        case .servidor("Infected"): return "Retirado por seguridad"
        default: return "Analizando…"
        }
    }
}

enum FormatoAdjunto {
    static func tamano(_ bytes: Double) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: Int64(bytes))
    }

    static func extensionMayuscula(_ nombre: String?) -> String? {
        guard let nombre, let punto = nombre.lastIndex(of: "."), nombre.index(after: punto) < nombre.endIndex else { return nil }
        let ext = nombre[nombre.index(after: punto)...]
        return ext.count <= 5 ? ext.uppercased() : nil
    }
}

/// Versiones anteriores de un mensaje editado (`GET …/messages/:id/edits`).
struct EdicionesMensaje: Decodable {
    struct Version: Decodable, Identifiable {
        var revision: Int
        var body: String
        var replacedAtUtc: Date
        var id: Int { revision }
    }
    var messageId: String
    var currentBody: String
    var editedAtUtc: Date?
    var versions: [Version]
}

/// Mensaje propio que todavía no confirmó el servidor. Conserva su clave de cliente: reintentar no lo duplica.
struct MensajePendiente: Identifiable, Hashable {
    enum Estado: Hashable { case enviando, fallido(String) }
    /// La clave de cliente (`clientKey`) del envío.
    var id: String
    var conversationId: String
    var texto: String?
    /// Adjunto ya subido que falta publicar (reintento sin volver a subir).
    var idArchivo: String?
    var nombreArchivo: String?
    var creado: Date
    var estado: Estado
    /// Nota de voz: duración y onda (hasta 48 niveles de 0 a 100) que viajan con el adjunto de audio.
    var duracionAudioMs: Int?
    var ondaAudio: [Int]?

    var fallido: Bool { if case .fallido = estado { return true } else { return false } }
}

/// Por qué el módulo no está disponible (`PortalUnavailableReason`).
enum MotivoMensajesNoDisponible: Equatable {
    /// La oficina no contrató el módulo de comunicación.
    case plan
    /// La oficina le quitó el chat a este cliente.
    case permiso

    var titulo: String { "Mensajes no disponible" }
    var mensaje: String {
        switch self {
        case .plan: return "Tu oficina no tiene activados los mensajes. Comunícate con ella por sus canales habituales."
        case .permiso: return "Tu oficina no ha activado los mensajes para tu cuenta. Pídele que te dé acceso."
        }
    }
}

/// Por qué no se puede escribir en la conversación abierta.
enum BloqueoRedaccion: Equatable {
    case cerrada, soloAdministradores, sinPermiso

    var texto: String {
        switch self {
        case .cerrada: return "Esta conversación está cerrada."
        case .soloAdministradores: return "Solo los administradores pueden enviar mensajes en este grupo."
        case .sinPermiso: return "Puedes leer esta conversación, pero tu oficina no ha activado las respuestas para ti."
        }
    }
    var simbolo: String {
        switch self {
        case .cerrada, .sinPermiso: return "lock"
        case .soloAdministradores: return "megaphone"
        }
    }
}

/// Límites del texto (los mismos que valida el servidor: `Chat.Message.TooLong`).
enum LimitesMensaje {
    static let maximo = 4000
    static let aviso = 3500
}
