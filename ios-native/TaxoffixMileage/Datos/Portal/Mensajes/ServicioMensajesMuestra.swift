import Foundation
import Observation

/// Chat en memoria con datos de ejemplo (`-uiPreviewData` y vistas previas). No usa red ni socket.
@MainActor @Observable
final class ServicioMensajesMuestra: ServicioMensajes {
    private(set) var motivoNoDisponible: MotivoMensajesNoDisponible?
    private(set) var puedeEnviar = true
    private(set) var puedeIniciarConversacion = true
    private(set) var puedeLlamar = true
    private(set) var puedeVideollamar = true
    let idUsuario = "yo"
    let conectado = true

    private(set) var conversaciones: [Conversacion]
    private(set) var cargandoConversaciones = false
    private(set) var errorConversaciones: String?
    var totalSinLeer: Int { conversaciones.reduce(0) { $0 + $1.unreadCount } }
    private(set) var oficina: [PersonaOficina]
    private(set) var presencia: [String: PresenciaChat]
    private(set) var vistasPrevias: [String: String]
    var conversacionPorAbrir: String?

    private(set) var idConversacionAbierta: String?
    private(set) var mensajes: [Mensaje] = []
    private(set) var pendientes: [MensajePendiente] = []
    private(set) var cargandoMensajes = false
    private(set) var errorMensajes: String?
    private(set) var cargandoAnteriores = false
    private(set) var hayAnteriores = false
    private(set) var escribiendo: [String] = []
    private(set) var grabando: [String] = []
    private(set) var adjuntos: [String: VistaAdjunto]
    private(set) var subiendoAdjunto = false
    private(set) var politicaReacciones: PoliticaReacciones? = PoliticaReacciones(maxPerUser: 3, catalog: ["👍", "❤️", "😂", "🎉", "🙏", "👀"])

    var bloqueoRedaccion: BloqueoRedaccion? {
        ReglasChat.bloqueo(conversacion: conversacionAbierta, archivada: false, puedeEnviar: puedeEnviar)
    }

    @ObservationIgnored private var hilos: [String: [Mensaje]]
    @ObservationIgnored private var contador = 0

    init() {
        let ahora = Date.now
        let hace: (Double) -> Date = { ahora.addingTimeInterval(-$0 * 60) }
        let yo = ParticipanteConversacion(userId: "yo", displayName: "Enger Douglas", role: "Member", actorType: "CustomerPortal")
        let marta = ParticipanteConversacion(userId: "marta", displayName: "Marta Peña", isPrimaryPreparer: true, role: "Owner")
        let jose = ParticipanteConversacion(userId: "jose", displayName: "José Ramírez", role: "Admin")

        conversaciones = [
            Conversacion(id: "c-marta", kind: "Direct", lastMessageAtUtc: hace(4), updatedAtUtc: hace(4),
                         participants: [yo, marta], unreadCount: 2),
            Conversacion(id: "c-jose", kind: "Direct", lastMessageAtUtc: hace(60 * 26), updatedAtUtc: hace(60 * 26),
                         participants: [yo, jose], unreadCount: 0),
            Conversacion(id: "c-oficina", kind: "Group", title: "Peña Tax Services", lastMessageAtUtc: hace(60 * 24 * 6),
                         updatedAtUtc: hace(60 * 24 * 6), participants: [yo, marta, jose], unreadCount: 1,
                         description: "Avisos de la oficina para sus clientes.", adminsOnlyWrite: true, isMuted: false, myRole: "Member"),
        ]
        oficina = [
            PersonaOficina(userId: "marta", displayName: "Marta Peña", isPrimaryPreparer: true, relation: "preparer"),
            PersonaOficina(userId: "jose", displayName: "José Ramírez", isPrimaryPreparer: false, relation: "team"),
            PersonaOficina(userId: "carlos", displayName: "Carlos Castillo", isPrimaryPreparer: false, relation: "office"),
        ]
        presencia = ["marta": PresenciaChat(status: "Online", busyReason: nil), "jose": PresenciaChat(status: "Offline", busyReason: nil)]
        vistasPrevias = [
            "c-marta": "¿Puedes enviarme el 1098 hoy?",
            "c-jose": "Tú: Listo, ya subí el recibo.",
            "c-oficina": "Tu solicitud fue aprobada.",
        ]
        adjuntos = ["f-carta": VistaAdjunto(estado: .servidor("Available"), nombre: "Carta de compromiso 2025.pdf",
                                            bytes: 186_368, tipo: "application/pdf")]
        hilos = [
            "c-marta": [
                Mensaje(id: "m0", conversationId: "c-marta", senderId: "marta", senderDisplayName: "Marta Peña", kind: "System",
                        systemKind: "Call", body: "Llamada de voz · 6 min", createdAtUtc: hace(60 * 25)),
                Mensaje(id: "m1", conversationId: "c-marta", senderId: "marta", senderDisplayName: "Marta Peña",
                        body: "¡Hola Enger! Ya tengo tu 1098. ¿Puedes enviarme el W-2 desde casa? El mío está en la oficina.",
                        createdAtUtc: hace(14), reactions: [ReaccionMensaje(emoji: "👍", count: 1, userIds: ["yo"])]),
                Mensaje(id: "m2", conversationId: "c-marta", senderId: "yo", senderDisplayName: "Enger Douglas",
                        body: "Claro, lo subo esta noche.", isEdited: true, editCount: 1, createdAtUtc: hace(12),
                        deliveredAtUtc: hace(12), readAtUtc: hace(11)),
                Mensaje(id: "m3", conversationId: "c-marta", senderId: "marta", senderDisplayName: "Marta Peña", kind: "Attachment",
                        attachmentFileId: "f-carta", createdAtUtc: hace(8)),
                Mensaje(id: "m4", conversationId: "c-marta", senderId: "marta", senderDisplayName: "Marta Peña", kind: "Attachment",
                        attachmentFileId: "f-voz", createdAtUtc: hace(6), audioDurationMs: 18_000,
                        audioWaveform: [12, 30, 55, 80, 42, 66, 90, 35, 20, 58, 74, 40, 28, 62, 85, 47, 33, 70, 52, 25, 44, 68, 38, 16],
                        transcriptState: "NotRequested"),
                Mensaje(id: "m5", conversationId: "c-marta", senderId: "marta", senderDisplayName: "Marta Peña",
                        body: "¿Puedes enviarme el 1098 hoy?", createdAtUtc: hace(4)),
            ],
            "c-jose": [
                Mensaje(id: "j1", conversationId: "c-jose", senderId: "jose", senderDisplayName: "José Ramírez",
                        body: "Nos falta el recibo de la donación de marzo.", createdAtUtc: hace(60 * 27)),
                Mensaje(id: "j2", conversationId: "c-jose", senderId: "yo", senderDisplayName: "Enger Douglas",
                        body: "Listo, ya subí el recibo.", createdAtUtc: hace(60 * 26), deliveredAtUtc: hace(60 * 26)),
            ],
            "c-oficina": [
                Mensaje(id: "o1", conversationId: "c-oficina", senderId: "marta", senderDisplayName: "Marta Peña", kind: "System",
                        systemKind: "Membership", body: "Marta Peña te agregó al grupo", createdAtUtc: hace(60 * 24 * 9)),
                Mensaje(id: "o2", conversationId: "c-oficina", senderId: "jose", senderDisplayName: "José Ramírez",
                        body: "Tu solicitud fue aprobada.", createdAtUtc: hace(60 * 24 * 6)),
            ],
        ]
    }

    func iniciar() async {}
    func cargarConversaciones() async {}
    func refrescarSinLeer() async {}

    func abrir(_ idConversacion: String) async {
        idConversacionAbierta = idConversacion
        mensajes = hilos[idConversacion] ?? []
        pendientes = []
        escribiendo = idConversacion == "c-marta" ? ["Marta Peña"] : []
        if let i = conversaciones.firstIndex(where: { $0.id == idConversacion }) { conversaciones[i].unreadCount = 0 }
    }

    func cerrar() {
        if let id = idConversacionAbierta { hilos[id] = mensajes }
        idConversacionAbierta = nil
        mensajes = []
        pendientes = []
        escribiendo = []
    }

    func pantallaVisible(_ visible: Bool) {}
    func cargarAnteriores() async {}

    private func nuevoId() -> String {
        contador += 1
        return "local-\(contador)"
    }

    private func agregar(_ mensaje: Mensaje) {
        mensajes.append(mensaje)
        hilos[mensaje.conversationId] = mensajes
        vistasPrevias[mensaje.conversationId] = "Tú: \(ResumenMensaje.texto(mensaje))"
        if let i = conversaciones.firstIndex(where: { $0.id == mensaje.conversationId }) {
            var c = conversaciones.remove(at: i)
            c.lastMessageAtUtc = mensaje.createdAtUtc
            conversaciones.insert(c, at: 0)
        }
    }

    func enviar(texto: String) {
        let cuerpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = idConversacionAbierta, !cuerpo.isEmpty, bloqueoRedaccion == nil else { return }
        escribiendo = []
        agregar(Mensaje(id: nuevoId(), conversationId: id, senderId: idUsuario, senderDisplayName: "Enger Douglas",
                        body: cuerpo, createdAtUtc: .now, deliveredAtUtc: .now))
    }

    func enviarAdjunto(datos: Data, nombre: String, tipo: String) async throws {
        guard let id = idConversacionAbierta, bloqueoRedaccion == nil else { return }
        let idArchivo = "f-\(nuevoId())"
        adjuntos[idArchivo] = VistaAdjunto(estado: .servidor("Pending"), nombre: nombre, bytes: Double(datos.count), tipo: tipo)
        agregar(Mensaje(id: nuevoId(), conversationId: id, senderId: idUsuario, senderDisplayName: "Enger Douglas",
                        kind: "Attachment", attachmentFileId: idArchivo, createdAtUtc: .now))
    }

    func enviarNotaDeVoz(datos: Data, duracionMs: Int, onda: [Int]) async throws {
        throw ErrorApp.mensaje("Las notas de voz no se pueden enviar con los datos de muestra.")
    }

    func avisarGrabacion(_ grabando: Bool) {}
    func reintentar(_ pendiente: MensajePendiente) {}
    func descartar(_ pendiente: MensajePendiente) { pendientes.removeAll { $0.id == pendiente.id } }
    func avisarEscritura() {}
    func dejarDeEscribir() {}

    func puedeEditar(_ mensaje: Mensaje) -> Bool {
        esMio(mensaje) && mensaje.kind == "Text" && !mensaje.isDeleted && bloqueoRedaccion == nil
    }

    private func cambiar(_ id: String, _ cambio: (inout Mensaje) -> Void) {
        guard let i = mensajes.firstIndex(where: { $0.id == id }) else { return }
        cambio(&mensajes[i])
    }

    func editar(_ mensaje: Mensaje, texto: String) async throws {
        let cuerpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cuerpo.isEmpty else { return }
        cambiar(mensaje.id) {
            $0.body = cuerpo
            $0.isEdited = true
            $0.editCount = ($0.editCount ?? 0) + 1
        }
    }

    func eliminar(_ mensaje: Mensaje) async throws {
        cambiar(mensaje.id) {
            $0.isDeleted = true
            $0.body = nil
        }
    }

    func ediciones(de mensaje: Mensaje) async throws -> EdicionesMensaje {
        EdicionesMensaje(messageId: mensaje.id, currentBody: mensaje.body ?? "", editedAtUtc: mensaje.createdAtUtc.addingTimeInterval(60),
                         versions: [.init(revision: 1, body: "Claro, lo subo mañana.", replacedAtUtc: mensaje.createdAtUtc.addingTimeInterval(60))])
    }

    func alternarReaccion(_ mensaje: Mensaje, emoji: String) async throws {
        let agregar = !tengoReaccion(mensaje, emoji: emoji)
        cambiar(mensaje.id) {
            $0.reactions = ReglasChat.aplicarReaccion($0.reactions ?? [], emoji: emoji, usuario: idUsuario, agregar: agregar)
        }
    }

    func buscar(_ texto: String) async throws -> [Mensaje] {
        let consulta = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard consulta.count >= 2 else { return [] }
        return mensajes.filter { !$0.esSistema && ($0.body ?? "").localizedCaseInsensitiveContains(consulta) }.reversed()
    }

    func descargarAdjunto(de mensaje: Mensaje) async throws -> URL {
        throw ErrorApp.mensaje("Los archivos de ejemplo no se pueden abrir.")
    }

    func pedirTranscripcion(_ mensaje: Mensaje) async throws {
        cambiar(mensaje.id) {
            $0.transcriptState = "Ready"
            $0.transcriptText = "Hola Enger, te dejo la carta de compromiso para que la revises cuando puedas."
        }
    }

    func iniciarConversacion(con idUsuario: String) async throws -> String {
        guard let c = conversaciones.first(where: { c in c.esDirecta && c.participants.contains { $0.userId == idUsuario } }) else {
            throw ErrorApp.mensaje("No se pudo abrir la conversación.")
        }
        return c.id
    }

    func silenciar(_ idConversacion: String, _ silenciada: Bool) async throws {
        if let i = conversaciones.firstIndex(where: { $0.id == idConversacion }) { conversaciones[i].isMuted = silenciada }
    }

    func salirDelGrupo(_ idConversacion: String) async throws {
        conversaciones.removeAll { $0.id == idConversacion }
        if idConversacionAbierta == idConversacion { cerrar() }
    }

    func mensajeDeError(_ error: Error, porDefecto: String) -> String {
        (error as? ErrorApp)?.errorDescription ?? porDefecto
    }
}
