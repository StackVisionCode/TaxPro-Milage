import Foundation
import Observation

/// Chat con la oficina (pestaña Mensajes). Equivale a `chat.service.ts` + `chat-badge.service.ts` +
/// el estado de `customer-taxtalk.component.ts` del portal web, y a la parte de chat de
/// `communication.page.ts` de la app híbrida.
///
/// Hay UNA conversación abierta a la vez (`abrir` / `cerrar`); su estado vive en el servicio para que
/// los eventos de tiempo real lo actualicen aunque la vista se redibuje.
@MainActor
protocol ServicioMensajes: AnyObject, Observable {
    // MARK: Acceso (regla de `portal-features.ts`: módulo `comms` + permisos `communication.chat.*`)

    /// nil = el módulo está disponible. Si no, por qué (plan de la oficina o permiso del cliente).
    var motivoNoDisponible: MotivoMensajesNoDisponible? { get }
    /// `communication.chat.reply`: escribir, adjuntar.
    var puedeEnviar: Bool { get }
    /// `communication.chat.start`: abrir el chat con el preparador desde "Mi oficina".
    var puedeIniciarConversacion: Bool { get }
    /// `communication.call.start` + `portal.calls.use`.
    var puedeLlamar: Bool { get }
    /// `communication.videocall.start` + `portal.calls.use`.
    var puedeVideollamar: Bool { get }
    /// Mi id de usuario (para saber qué mensajes son míos).
    var idUsuario: String { get }
    /// El socket de tiempo real está conectado.
    var conectado: Bool { get }

    // MARK: Lista

    var conversaciones: [Conversacion] { get }
    var cargandoConversaciones: Bool { get }
    var errorConversaciones: String? { get }
    /// No leídos de conversaciones directas y grupos: la insignia de la pestaña Chat.
    var totalSinLeer: Int { get }
    /// "Mi oficina": el preparador asignado.
    var oficina: [PersonaOficina] { get }
    /// Presencia por id de usuario (vacío hasta que el servidor la informa).
    var presencia: [String: PresenciaChat] { get }
    /// Último mensaje conocido por conversación (solo los vistos en esta sesión; el API de la lista no lo trae).
    var vistasPrevias: [String: String] { get }
    /// Enlace profundo: asigna el id de una conversación y `PantallaMensajes` la abre (y lo vuelve a nil).
    var conversacionPorAbrir: String? { get set }

    // MARK: Conversación abierta

    var idConversacionAbierta: String? { get }
    /// Del más viejo al más nuevo.
    var mensajes: [Mensaje] { get }
    /// Envíos propios sin confirmar (enviando o fallidos), de la conversación abierta.
    var pendientes: [MensajePendiente] { get }
    var cargandoMensajes: Bool { get }
    var errorMensajes: String? { get }
    var cargandoAnteriores: Bool { get }
    var hayAnteriores: Bool { get }
    /// Nombres de quienes están escribiendo.
    var escribiendo: [String] { get }
    /// Nombres de quienes están grabando una nota de voz.
    var grabando: [String] { get }
    /// Estado de cada adjunto por id de archivo.
    var adjuntos: [String: VistaAdjunto] { get }
    var subiendoAdjunto: Bool { get }
    var politicaReacciones: PoliticaReacciones? { get }
    /// nil = se puede escribir.
    var bloqueoRedaccion: BloqueoRedaccion? { get }

    // MARK: Acciones

    /// Carga el acceso, la lista, "Mi oficina" y los no leídos. Se puede llamar varias veces.
    func iniciar() async
    func cargarConversaciones() async
    func refrescarSinLeer() async

    func abrir(_ idConversacion: String) async
    func cerrar()
    /// La pantalla del hilo está a la vista (app activa). Con `false`, lo que llega queda "entregado" y se marca leído al volver.
    func pantallaVisible(_ visible: Bool)
    func cargarAnteriores() async

    /// Envía texto. No lanza: el envío queda en `pendientes` hasta confirmarse (o como fallido, para reintentar).
    func enviar(texto: String)
    /// Sube el archivo (flujo mediado por Communication) y lo publica.
    func enviarAdjunto(datos: Data, nombre: String, tipo: String) async throws
    /// Nota de voz (`sendVoiceNote`): sube el audio (AAC en contenedor MP4, `audio/mp4`, como Safari) por la
    /// misma ruta de adjuntos y publica el mensaje con su duración y su onda (hasta 48 niveles de 0 a 100).
    func enviarNotaDeVoz(datos: Data, duracionMs: Int, onda: [Int]) async throws
    /// Avisa a los demás de que se está grabando una nota de voz (`chat.recording.start` / `chat.recording.stop`).
    /// Mientras se graba hay que repetir el `true` cada 12 s (el servidor lo deja caducar).
    func avisarGrabacion(_ grabando: Bool)
    func reintentar(_ pendiente: MensajePendiente)
    func descartar(_ pendiente: MensajePendiente)
    func avisarEscritura()
    func dejarDeEscribir()

    func puedeEditar(_ mensaje: Mensaje) -> Bool
    func editar(_ mensaje: Mensaje, texto: String) async throws
    func eliminar(_ mensaje: Mensaje) async throws
    func ediciones(de mensaje: Mensaje) async throws -> EdicionesMensaje
    /// Pone o quita mi reacción.
    func alternarReaccion(_ mensaje: Mensaje, emoji: String) async throws
    func buscar(_ texto: String) async throws -> [Mensaje]
    /// Descarga el adjunto a un archivo temporal y devuelve su ubicación (para vista previa / compartir).
    func descargarAdjunto(de mensaje: Mensaje) async throws -> URL
    func pedirTranscripcion(_ mensaje: Mensaje) async throws

    /// Abre (o encuentra) el chat directo con esa persona de la oficina. Devuelve el id de la conversación.
    func iniciarConversacion(con idUsuario: String) async throws -> String
    func silenciar(_ idConversacion: String, _ silenciada: Bool) async throws
    func salirDelGrupo(_ idConversacion: String) async throws

    /// Texto para la persona según el error (límite de frecuencia, permiso, sin conexión…).
    func mensajeDeError(_ error: Error, porDefecto: String) -> String
}

extension ServicioMensajes {
    var disponible: Bool { motivoNoDisponible == nil }

    func esMio(_ mensaje: Mensaje) -> Bool { mensaje.senderId == idUsuario }

    var conversacionAbierta: Conversacion? {
        guard let id = idConversacionAbierta else { return nil }
        return conversaciones.first { $0.id == id }
    }

    /// Presencia del otro participante de una conversación directa.
    func presencia(de conversacion: Conversacion) -> PresenciaChat? {
        guard conversacion.esDirecta, let otro = conversacion.otroParticipante(yo: idUsuario) else { return nil }
        return presencia[otro.userId]
    }

    /// "Marta está escribiendo…"
    var textoEscribiendo: String? {
        if !grabando.isEmpty {
            return "\(grabando.joined(separator: ", ")) \(grabando.count == 1 ? "está" : "están") grabando una nota de voz…"
        }
        guard !escribiendo.isEmpty else { return nil }
        let nombres = escribiendo.map { $0.split(separator: " ").first.map(String.init) ?? $0 }
        return "\(nombres.joined(separator: ", ")) \(nombres.count == 1 ? "está" : "están") escribiendo…"
    }

    /// Reacciones que puedo usar sobre un mensaje.
    var puedeReaccionar: Bool { politicaReacciones != nil && bloqueoRedaccion != .cerrada }

    func tengoReaccion(_ mensaje: Mensaje, emoji: String) -> Bool {
        mensaje.reactions?.contains { $0.emoji == emoji && $0.userIds.contains(idUsuario) } ?? false
    }
}

/// Texto corto de un mensaje para la lista y los resultados de búsqueda.
enum ResumenMensaje {
    static func texto(_ mensaje: Mensaje) -> String {
        if mensaje.isDeleted { return "Mensaje eliminado" }
        if mensaje.esNotaDeVoz {
            if let transcrito = mensaje.transcriptText, !transcrito.isEmpty { return "Nota de voz · \(transcrito)" }
            return "Nota de voz"
        }
        if let cuerpo = mensaje.body, !cuerpo.isEmpty { return cuerpo }
        return mensaje.attachmentFileId != nil ? "Archivo adjunto" : ""
    }
}

/// Reglas puras del hilo, compartidas por el servicio real y el de muestra.
enum ReglasChat {
    /// ¿Se ofrece "Editar"? Mismo criterio que `isWithinEditWindow` (el servidor manda).
    static func enVentanaDeEdicion(_ mensaje: Mensaje, politica: PoliticaEdicion?, ahora: Date = .now) -> Bool {
        guard let politica else { return true }
        if politica.windowMinutes <= 0 || (mensaje.editCount ?? 0) >= politica.maxEdits { return false }
        return ahora <= mensaje.createdAtUtc.addingTimeInterval(Double(politica.windowMinutes) * 60)
    }

    /// Suma o quita a una persona de un emoji; sin fichas en cero (`applyReaction`).
    static func aplicarReaccion(_ reacciones: [ReaccionMensaje], emoji: String, usuario: String, agregar: Bool) -> [ReaccionMensaje] {
        var lista = reacciones
        if let i = lista.firstIndex(where: { $0.emoji == emoji }) {
            let tiene = lista[i].userIds.contains(usuario)
            if agregar, !tiene {
                lista[i].userIds.append(usuario)
                lista[i].count += 1
            } else if !agregar, tiene {
                lista[i].userIds.removeAll { $0 == usuario }
                lista[i].count -= 1
                if lista[i].count <= 0 { lista.remove(at: i) }
            }
        } else if agregar {
            lista.append(ReaccionMensaje(emoji: emoji, count: 1, userIds: [usuario]))
        }
        return lista
    }

    /// Inserta o reemplaza por id y deja la lista del más viejo al más nuevo.
    static func fusionar(_ mensajes: [Mensaje], con nuevos: [Mensaje]) -> [Mensaje] {
        var porId: [String: Mensaje] = [:]
        var orden: [String] = []
        for m in mensajes + nuevos {
            if porId[m.id] == nil { orden.append(m.id) }
            porId[m.id] = m
        }
        return orden.compactMap { porId[$0] }.sorted { $0.createdAtUtc < $1.createdAtUtc }
    }

    static func bloqueo(conversacion: Conversacion?, archivada: Bool, puedeEnviar: Bool) -> BloqueoRedaccion? {
        if archivada || conversacion?.cerrada == true { return .cerrada }
        if let c = conversacion, c.esGrupo, c.adminsOnlyWrite == true, !c.soyAdministrador { return .soloAdministradores }
        return puedeEnviar ? nil : .sinPermiso
    }
}
