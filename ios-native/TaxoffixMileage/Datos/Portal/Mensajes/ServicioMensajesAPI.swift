import Foundation
import Observation

/// Chat real: REST para historial y adjuntos, socket (`TiempoReal`) para todo lo que cambia algo.
@MainActor @Observable
final class ServicioMensajesAPI: ServicioMensajes {
    private static let base = "/communication"
    private static let pagina = 50
    private static let tiposDeChat = ["Direct", "Group"]

    // MARK: Estado observable

    private(set) var motivoNoDisponible: MotivoMensajesNoDisponible?
    private(set) var puedeEnviar = true
    private(set) var puedeIniciarConversacion = true
    private(set) var puedeLlamar = true
    private(set) var puedeVideollamar = true
    var idUsuario: String { sesion.idUsuario ?? "" }
    var conectado: Bool { tiempoReal.conectado }

    private(set) var conversaciones: [Conversacion] = []
    private(set) var cargandoConversaciones = false
    private(set) var errorConversaciones: String?
    private(set) var totalSinLeer = 0
    private(set) var oficina: [PersonaOficina] = []
    private(set) var presencia: [String: PresenciaChat] = [:]
    private(set) var vistasPrevias: [String: String] = [:]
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
    private(set) var adjuntos: [String: VistaAdjunto] = [:]
    private(set) var subiendoAdjunto = false
    private(set) var politicaReacciones: PoliticaReacciones?
    private var archivada = false

    var bloqueoRedaccion: BloqueoRedaccion? {
        ReglasChat.bloqueo(conversacion: conversacionAbierta, archivada: archivada, puedeEnviar: puedeEnviar)
    }

    // MARK: Interior

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var iniciado = false
    @ObservationIgnored private var duenio: String?
    @ObservationIgnored private var politicaEdicion: PoliticaEdicion?
    @ObservationIgnored private var cursorAnterior: String?
    @ObservationIgnored private var visible = true
    @ObservationIgnored private var sinLeerOculto: String?
    @ObservationIgnored private var tareasEscritura: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var tareasGrabacion: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var ultimoAvisoEscritura = Date.distantPast
    @ObservationIgnored private var tareaDejarDeEscribir: Task<Void, Never>?
    @ObservationIgnored private var tareaInsignia: Task<Void, Never>?
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        duenio = sesion.identidad
        sesion.alCambiar { [weak self] _ in self?.revisarCuenta() }
        escuchar()
    }

    // MARK: Arranque y acceso

    private struct AccesoPortal: Decodable {
        var effectivePermissions: [String]?
        var modules: [String]?
    }

    func iniciar() async {
        guard sesion.tokenAcceso != nil else { return }
        if !iniciado {
            iniciado = true
            await cargarAcceso()
        }
        guard disponible else { return }
        tiempoReal.conectar()
        await cargarConversaciones()
        await refrescarSinLeer()
        await cargarOficina()
    }

    /// `GET /auth/me/access`: permisos efectivos y módulos del plan. Si falla no se esconde nada: decide el servidor.
    private func cargarAcceso() async {
        guard let acceso: AccesoPortal = try? await api.pedir(.get, "/auth/me/access") else { return }
        let permisos = Set(acceso.effectivePermissions ?? [])
        let modulos = acceso.modules.map(Set.init)
        let conModulo = modulos?.contains("comms") ?? true
        let conChat = permisos.contains("communication.chat.start") || permisos.contains("communication.chat.reply")
        motivoNoDisponible = !conModulo ? .plan : !conChat ? .permiso : nil
        puedeEnviar = conModulo && permisos.contains("communication.chat.reply")
        puedeIniciarConversacion = conModulo && permisos.contains("communication.chat.start")
        let palanca = permisos.contains("portal.calls.use")
        puedeLlamar = conModulo && palanca && permisos.contains("communication.call.start")
        puedeVideollamar = conModulo && palanca && permisos.contains("communication.videocall.start")
    }

    private func revisarCuenta() {
        guard sesion.identidad != duenio else { return }
        duenio = sesion.identidad
        limpiar()
    }

    private func limpiar() {
        iniciado = false
        motivoNoDisponible = nil
        puedeEnviar = true
        puedeIniciarConversacion = true
        puedeLlamar = true
        puedeVideollamar = true
        conversaciones = []
        errorConversaciones = nil
        totalSinLeer = 0
        oficina = []
        presencia = [:]
        vistasPrevias = [:]
        conversacionPorAbrir = nil
        cerrar()
    }

    // MARK: Lista

    func cargarConversaciones() async {
        guard let ambito = sesion.identidad else { return }
        cargandoConversaciones = true
        defer { cargandoConversaciones = false }
        do {
            let pagina: PaginaConversaciones = try await api.pedir(.get, "\(Self.base)/conversations", consulta: [
                "page": "1", "size": "50", "includeArchived": "false", "kinds": Self.tiposDeChat.joined(separator: ","),
            ])
            guard sesion.identidad == ambito else { return }
            conversaciones = pagina.items ?? []
            errorConversaciones = nil
            if let sinLeer = pagina.unreadByKind { aplicarSinLeer(sinLeer) }
            consultarPresencia(conversaciones.filter(\.esDirecta).compactMap { $0.otroParticipante(yo: idUsuario)?.userId })
        } catch is CancellationError {
        } catch {
            guard sesion.identidad == ambito else { return }
            if let api = error as? ErrorAPI, api.estado == 403 {
                motivoNoDisponible = api.codigo?.localizedCaseInsensitiveContains("module") == true ? .plan : .permiso
            } else {
                errorConversaciones = mensajeDeError(error, porDefecto: "No se pudieron cargar tus conversaciones.")
            }
        }
    }

    func refrescarSinLeer() async {
        guard sesion.tokenAcceso != nil, disponible else { return }
        guard let pagina: PaginaConversaciones = try? await api.pedir(.get, "\(Self.base)/conversations",
                                                                      consulta: ["page": "1", "size": "1"]),
              let sinLeer = pagina.unreadByKind else { return }
        aplicarSinLeer(sinLeer)
    }

    private func aplicarSinLeer(_ porTipo: [String: Int]) {
        totalSinLeer = max(0, (porTipo["Direct"] ?? 0) + (porTipo["Group"] ?? 0))
    }

    /// Varios mensajes o lecturas seguidos → una sola consulta (como `ChatBadgeService`).
    private func refrescarInsigniaPronto() {
        tareaInsignia?.cancel()
        tareaInsignia = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.refrescarSinLeer()
        }
    }

    private func cargarOficina() async {
        guard let personas: [PersonaOficina] = try? await api.pedir(.get, "\(Self.base)/directory/my-office") else { return }
        oficina = personas
        consultarPresencia(personas.map(\.userId))
    }

    private struct CargaPresencia: Encodable { var userIds: [String] }

    private func consultarPresencia(_ ids: [String]) {
        let unicos = Array(Set(ids.filter { !$0.isEmpty }))
        guard !unicos.isEmpty else { return }
        tiempoReal.emitir("chat.presence.query", CargaPresencia(userIds: unicos))
    }

    // MARK: Conversación abierta

    func abrir(_ idConversacion: String) async {
        if idConversacionAbierta != idConversacion {
            cerrar()
            idConversacionAbierta = idConversacion
        }
        sinLeerOculto = nil
        ponerEnCero(idConversacion)
        await cargarMensajes(idConversacion)
        if let otro = conversacionAbierta?.otroParticipante(yo: idUsuario) { consultarPresencia([otro.userId]) }
    }

    func cerrar() {
        dejarDeEscribir()
        idConversacionAbierta = nil
        mensajes = []
        pendientes = []
        cargandoMensajes = false
        errorMensajes = nil
        cargandoAnteriores = false
        hayAnteriores = false
        cursorAnterior = nil
        escribiendo = []
        grabando = []
        politicaReacciones = nil
        politicaEdicion = nil
        archivada = false
        sinLeerOculto = nil
        for (_, t) in tareasEscritura { t.cancel() }
        for (_, t) in tareasGrabacion { t.cancel() }
        tareasEscritura = [:]
        tareasGrabacion = [:]
    }

    func pantallaVisible(_ visible: Bool) {
        self.visible = visible
        guard visible, let id = idConversacionAbierta, let ultimo = sinLeerOculto else { return }
        sinLeerOculto = nil
        marcarLeido(id, hasta: ultimo)
        ponerEnCero(id)
    }

    private func ponerEnCero(_ idConversacion: String) {
        guard let i = conversaciones.firstIndex(where: { $0.id == idConversacion }), conversaciones[i].unreadCount != 0 else { return }
        totalSinLeer = max(0, totalSinLeer - conversaciones[i].unreadCount)
        conversaciones[i].unreadCount = 0
        refrescarInsigniaPronto()
    }

    private func rutaConversacion(_ id: String) -> String {
        "\(Self.base)/conversations/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)"
    }

    private func cargarMensajes(_ id: String) async {
        cargandoMensajes = mensajes.isEmpty
        defer { if idConversacionAbierta == id { cargandoMensajes = false } }
        do {
            let pagina: PaginaMensajes = try await api.pedir(.get, "\(rutaConversacion(id))/messages",
                                                             consulta: ["take": String(Self.pagina)])
            guard idConversacionAbierta == id else { return }
            // Llegan del más reciente al más viejo; lo ya recibido por socket se conserva
            mensajes = ReglasChat.fusionar(pagina.items, con: mensajes.filter { m in !pagina.items.contains { $0.id == m.id } })
            errorMensajes = nil
            cursorAnterior = pagina.nextBeforeUtc
            hayAnteriores = pagina.nextBeforeUtc != nil || pagina.items.count >= Self.pagina
            politicaEdicion = pagina.editPolicy
            politicaReacciones = pagina.reactionPolicy
            archivada = pagina.conversation?.isArchived ?? false
            resolverAdjuntos(pagina.items)
            if let ultimo = mensajes.last {
                recordarVistaPrevia(ultimo)
                if visible { marcarLeido(id, hasta: ultimo.id) } else { sinLeerOculto = ultimo.id }
            }
        } catch is CancellationError {
        } catch {
            guard idConversacionAbierta == id else { return }
            errorMensajes = mensajeDeError(error, porDefecto: "No se pudieron cargar los mensajes.")
        }
    }

    func cargarAnteriores() async {
        guard let id = idConversacionAbierta, let masViejo = mensajes.first, hayAnteriores, !cargandoAnteriores else { return }
        cargandoAnteriores = true
        defer { cargandoAnteriores = false }
        let antes = cursorAnterior ?? FechasAPI.texto(masViejo.createdAtUtc)
        do {
            let pagina: PaginaMensajes = try await api.pedir(.get, "\(rutaConversacion(id))/messages",
                                                             consulta: ["take": String(Self.pagina), "before": antes])
            guard idConversacionAbierta == id else { return }
            let conocidos = Set(mensajes.map(\.id))
            let nuevos = pagina.items.filter { !conocidos.contains($0.id) }
            mensajes = ReglasChat.fusionar(nuevos, con: mensajes)
            cursorAnterior = pagina.nextBeforeUtc
            // Sin cursor del servidor y sin nada nuevo, no hay más que pedir (evita repetir la misma página)
            hayAnteriores = pagina.nextBeforeUtc != nil || (pagina.items.count >= Self.pagina && !nuevos.isEmpty)
            resolverAdjuntos(pagina.items)
        } catch {
            // Se queda como estaba: la persona puede volver a deslizar hacia arriba
        }
    }

    // MARK: Leído / entregado

    private struct CargaLeido: Encodable { var clientKey: String; var conversationId: String; var lastReadMessageId: String }
    private struct CargaEntregado: Encodable { var clientKey: String; var conversationId: String; var upToMessageId: String }

    private func marcarLeido(_ idConversacion: String, hasta idMensaje: String) {
        let carga = CargaLeido(clientKey: tiempoReal.nuevaClave(), conversationId: idConversacion, lastReadMessageId: idMensaje)
        Task { [tiempoReal] in try? await tiempoReal.comando("chat.message.mark_read", carga) }
        refrescarInsigniaPronto()
    }

    private func marcarEntregado(_ idConversacion: String, hasta idMensaje: String) {
        guard tiempoReal.conectado else { return }
        let carga = CargaEntregado(clientKey: tiempoReal.nuevaClave(), conversationId: idConversacion, upToMessageId: idMensaje)
        Task { [tiempoReal] in try? await tiempoReal.comando("chat.message.mark_delivered", carga) }
    }

    // MARK: Enviar

    private struct CargaEnvio: Encodable {
        var clientKey: String
        var conversationId: String
        var body: String?
        var attachmentFileId: String?
        /// Solo en notas de voz.
        var audioDurationMs: Int?
        var audioWaveform: [Int]?
    }

    /// El ack trae el mensaje completo (app híbrida) o solo su id (portal web); en ese caso llega por `chat.message.new`.
    private struct RespuestaEnvio: Decodable {
        var message: Mensaje?
        var messageId: String?
    }

    func enviar(texto: String) {
        let cuerpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = idConversacionAbierta, !cuerpo.isEmpty, cuerpo.utf16.count <= LimitesMensaje.maximo,
              bloqueoRedaccion == nil else { return }
        let pendiente = MensajePendiente(id: tiempoReal.nuevaClave(), conversationId: id, texto: cuerpo, idArchivo: nil,
                                         nombreArchivo: nil, creado: .now, estado: .enviando)
        pendientes.append(pendiente)
        dejarDeEscribir()
        Task { await publicar(pendiente.id) }
    }

    func reintentar(_ pendiente: MensajePendiente) {
        guard let i = pendientes.firstIndex(where: { $0.id == pendiente.id }), pendientes[i].fallido else { return }
        pendientes[i].estado = .enviando
        Task { await publicar(pendiente.id) }
    }

    func descartar(_ pendiente: MensajePendiente) {
        pendientes.removeAll { $0.id == pendiente.id }
    }

    /// Publica un pendiente con SU clave: si el primer intento sí llegó, el servidor no lo duplica.
    private func publicar(_ clave: String) async {
        guard let pendiente = pendientes.first(where: { $0.id == clave }) else { return }
        do {
            let respuesta: RespuestaEnvio = try await tiempoReal.comando("chat.message.send", CargaEnvio(
                clientKey: pendiente.id, conversationId: pendiente.conversationId, body: pendiente.texto,
                attachmentFileId: pendiente.idArchivo, audioDurationMs: pendiente.duracionAudioMs, audioWaveform: pendiente.ondaAudio))
            pendientes.removeAll { $0.id == clave }
            if let mensaje = respuesta.message { recibirMensaje(mensaje) }
        } catch {
            guard let i = pendientes.firstIndex(where: { $0.id == clave }) else { return }
            let codigo = (error as? ErrorTiempoReal)?.codigo
            let porDefecto = codigo == "Chat.Message.TooLong" ? "Los mensajes admiten hasta 4,000 caracteres."
                                                             : "No se pudo enviar. Toca para reintentar."
            pendientes[i].estado = .fallido(mensajeDeError(error, porDefecto: porDefecto))
        }
    }

    private struct SolicitudSubida: Encodable { var originalName: String; var contentType: String; var sizeBytes: Int }
    private struct SubidaIniciada: Decodable { var fileId: String; var uploadUrl: String; var formData: [String: String]? }

    func enviarAdjunto(datos: Data, nombre: String, tipo: String) async throws {
        try await subirYPublicar(datos: datos, nombre: nombre, tipo: tipo, duracionMs: nil, onda: nil)
    }

    func enviarNotaDeVoz(datos: Data, duracionMs: Int, onda: [Int]) async throws {
        // Mismo nombre y tipo que manda Safari desde el portal web: al declarar `audio/*` el servidor guarda
        // el archivo en la carpeta de notas de voz de la oficina
        try await subirYPublicar(datos: datos, nombre: "voice-note-\(Int(FechasAPI.ms())).mp4", tipo: "audio/mp4",
                                 duracionMs: duracionMs, onda: onda)
    }

    func avisarGrabacion(_ grabando: Bool) {
        guard let id = idConversacionAbierta else { return }
        tiempoReal.emitir(grabando ? "chat.recording.start" : "chat.recording.stop", CargaConversacion(conversationId: id))
    }

    private func subirYPublicar(datos: Data, nombre: String, tipo: String, duracionMs: Int?, onda: [Int]?) async throws {
        guard let id = idConversacionAbierta, bloqueoRedaccion == nil else { return }
        subiendoAdjunto = true
        defer { subiendoAdjunto = false }
        let ruta = "\(rutaConversacion(id))/attachments"
        let iniciada: SubidaIniciada = try await api.pedir(.post, "\(ruta)/upload", cuerpo: SolicitudSubida(
            originalName: nombre, contentType: tipo.isEmpty ? "application/octet-stream" : tipo, sizeBytes: datos.count))
        guard let destino = URL(string: iniciada.uploadUrl), ["https", "http"].contains(destino.scheme?.lowercased() ?? "") else {
            throw ErrorApp.mensaje("No se pudo subir el archivo.")
        }
        var partes = (iniciada.formData ?? [:]).sorted { $0.key < $1.key }.map { ParteFormulario.campo($0.key, $0.value) }
        partes.append(.archivo("file", archivo: nombre, tipo: tipo.isEmpty ? "application/octet-stream" : tipo, datos: datos))
        do {
            try await api.subirExterno(a: destino, partes: partes)
        } catch let error as ErrorAPI {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ErrorApp.mensaje("No se pudo subir el archivo.")
        }
        let idArchivo = iniciada.fileId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? iniciada.fileId
        try await api.enviar(.post, "\(ruta)/\(idArchivo)/complete", cuerpo: [String: String]())
        // Ya subido: desde aquí un fallo se reintenta sin volver a subir (misma clave, mismo archivo)
        let pendiente = MensajePendiente(id: tiempoReal.nuevaClave(), conversationId: id, texto: nil, idArchivo: iniciada.fileId,
                                         nombreArchivo: nombre, creado: .now, estado: .enviando,
                                         duracionAudioMs: duracionMs, ondaAudio: onda)
        pendientes.append(pendiente)
        await publicar(pendiente.id)
    }

    private struct CargaConversacion: Encodable { var conversationId: String }

    func avisarEscritura() {
        guard let id = idConversacionAbierta, bloqueoRedaccion == nil else { return }
        if Date.now.timeIntervalSince(ultimoAvisoEscritura) > 2 {
            tiempoReal.emitir("chat.typing.start", CargaConversacion(conversationId: id))
            ultimoAvisoEscritura = .now
        }
        tareaDejarDeEscribir?.cancel()
        tareaDejarDeEscribir = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.dejarDeEscribir()
        }
    }

    func dejarDeEscribir() {
        tareaDejarDeEscribir?.cancel()
        tareaDejarDeEscribir = nil
        guard ultimoAvisoEscritura != .distantPast else { return }
        ultimoAvisoEscritura = .distantPast
        if let id = idConversacionAbierta { tiempoReal.emitir("chat.typing.stop", CargaConversacion(conversationId: id)) }
    }

    // MARK: Editar, eliminar, reaccionar

    func puedeEditar(_ mensaje: Mensaje) -> Bool {
        esMio(mensaje) && mensaje.kind == "Text" && !mensaje.isDeleted && bloqueoRedaccion == nil
            && ReglasChat.enVentanaDeEdicion(mensaje, politica: politicaEdicion)
    }

    private struct CargaEdicion: Encodable { var clientKey: String; var messageId: String; var body: String }
    private struct CargaMensaje: Encodable { var clientKey: String; var messageId: String }
    private struct CargaReaccion: Encodable { var clientKey: String; var messageId: String; var emoji: String }

    func editar(_ mensaje: Mensaje, texto: String) async throws {
        let cuerpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cuerpo.isEmpty, cuerpo != mensaje.body else { return }
        try await tiempoReal.comando("chat.message.edit", CargaEdicion(clientKey: tiempoReal.nuevaClave(), messageId: mensaje.id, body: cuerpo))
        cambiar(mensaje.id) {
            $0.body = cuerpo
            $0.isEdited = true
            $0.editCount = (mensaje.editCount ?? 0) + 1
        }
    }

    func eliminar(_ mensaje: Mensaje) async throws {
        try await tiempoReal.comando("chat.message.delete", CargaMensaje(clientKey: tiempoReal.nuevaClave(), messageId: mensaje.id))
        cambiar(mensaje.id) {
            $0.isDeleted = true
            $0.body = nil
        }
    }

    func ediciones(de mensaje: Mensaje) async throws -> EdicionesMensaje {
        try await api.pedir(.get, "\(rutaConversacion(mensaje.conversationId))/messages/\(mensaje.id)/edits")
    }

    func alternarReaccion(_ mensaje: Mensaje, emoji: String) async throws {
        // El estado llega con el evento `chat.message.reaction.*` (también el mío)
        let evento = tengoReaccion(mensaje, emoji: emoji) ? "chat.message.reaction.remove" : "chat.message.reaction.add"
        try await tiempoReal.comando(evento, CargaReaccion(clientKey: tiempoReal.nuevaClave(), messageId: mensaje.id, emoji: emoji))
    }

    private func cambiar(_ idMensaje: String, _ cambio: (inout Mensaje) -> Void) {
        guard let i = mensajes.firstIndex(where: { $0.id == idMensaje }) else { return }
        cambio(&mensajes[i])
    }

    // MARK: Búsqueda, adjuntos, transcripción

    func buscar(_ texto: String) async throws -> [Mensaje] {
        let consulta = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = idConversacionAbierta, consulta.count >= 2 else { return [] }
        let pagina: PaginaMensajes = try await api.pedir(.get, "\(rutaConversacion(id))/messages/search",
                                                         consulta: ["q": consulta, "limit": "20"])
        return pagina.items
    }

    private struct EnlaceDescarga: Decodable { var downloadUrl: String }

    func descargarAdjunto(de mensaje: Mensaje) async throws -> URL {
        guard let idArchivo = mensaje.attachmentFileId else { throw ErrorApp.mensaje("Este archivo ya no está disponible.") }
        let ruta = "\(rutaConversacion(mensaje.conversationId))/attachments/\(idArchivo)/download-url"
        let enlace: EnlaceDescarga
        do {
            enlace = try await api.pedir(.post, ruta, cuerpo: [String: String]())
        } catch let error as ErrorAPI where !error.sinConexion {
            adjuntos[idArchivo] = VistaAdjunto(estado: .servidor("Deleted"), nombre: adjuntos[idArchivo]?.nombre,
                                               bytes: adjuntos[idArchivo]?.bytes, tipo: adjuntos[idArchivo]?.tipo)
            throw ErrorApp.mensaje("Este archivo ya no está disponible.")
        }
        guard let url = URL(string: enlace.downloadUrl), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
            throw ErrorApp.mensaje("Este archivo ya no está disponible.")
        }
        let temporal: URL
        do {
            (temporal, _) = try await URLSession.shared.download(from: url)
        } catch {
            throw ErrorAPI.sinRespuesta
        }
        // Se guarda con su nombre para que la vista previa reconozca el tipo
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent("adjuntos-chat/\(idArchivo)", isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let nombre = Self.nombreSeguro(adjuntos[idArchivo]?.nombre, mensaje: mensaje)
        let destino = carpeta.appendingPathComponent(nombre)
        try? FileManager.default.removeItem(at: destino)
        try FileManager.default.moveItem(at: temporal, to: destino)
        return destino
    }

    private static func nombreSeguro(_ nombre: String?, mensaje: Mensaje) -> String {
        let limpio = (nombre ?? "").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !limpio.isEmpty, limpio != ".", limpio != ".." { return limpio }
        return mensaje.esNotaDeVoz ? "nota-de-voz.m4a" : "archivo"
    }

    private struct TranscripcionActualizada: Decodable {
        var conversationId: String?
        var messageId: String
        var transcriptState: String?
        var transcriptText: String?
    }

    func pedirTranscripcion(_ mensaje: Mensaje) async throws {
        let antes = (mensaje.transcriptState, mensaje.transcriptText)
        cambiar(mensaje.id) {
            $0.transcriptState = "Processing"
            $0.transcriptText = nil
        }
        do {
            let r: TranscripcionActualizada = try await api.pedir(
                .post, "\(rutaConversacion(mensaje.conversationId))/messages/\(mensaje.id)/transcript", cuerpo: [String: String]())
            cambiar(mensaje.id) {
                $0.transcriptState = r.transcriptState
                $0.transcriptText = r.transcriptText
            }
        } catch {
            cambiar(mensaje.id) {
                $0.transcriptState = antes.0
                $0.transcriptText = antes.1
            }
            throw error
        }
    }

    /// Pide metadatos y estado de análisis de los adjuntos que aún no se conocen.
    private func resolverAdjuntos(_ lista: [Mensaje]) {
        for mensaje in lista {
            guard mensaje.esAdjunto, !mensaje.isDeleted, !mensaje.esNotaDeVoz, let idArchivo = mensaje.attachmentFileId else { continue }
            if let vista = adjuntos[idArchivo], vista.estado == .cargando || vista.disponible || vista.noDisponible { continue }
            adjuntos[idArchivo] = VistaAdjunto(estado: .cargando)
            let ruta = "\(rutaConversacion(mensaje.conversationId))/attachments/\(idArchivo)"
            Task { [weak self] in
                guard let self else { return }
                if let meta: MetaAdjunto = try? await self.api.pedir(.get, ruta) {
                    self.adjuntos[idArchivo] = VistaAdjunto(estado: .servidor(meta.status ?? "Pending"),
                                                            nombre: meta.fileName ?? meta.originalName,
                                                            bytes: meta.sizeBytes, tipo: meta.contentType)
                } else {
                    self.adjuntos[idArchivo] = VistaAdjunto(estado: .error)
                }
            }
        }
    }

    // MARK: Conversaciones: iniciar, silenciar, salir

    private struct CargaDirecto: Encodable { var recipientUserId: String; var clientKey: String }
    private struct DirectoIniciado: Decodable { var conversationId: String }
    private struct CargaSilencio: Encodable { var conversationId: String; var muted: Bool }
    private struct CargaSalir: Encodable { var clientKey: String; var conversationId: String }

    func iniciarConversacion(con idUsuario: String) async throws -> String {
        if let existente = conversaciones.first(where: { c in c.esDirecta && c.participants.contains { $0.userId == idUsuario } }) {
            return existente.id
        }
        let r: DirectoIniciado = try await tiempoReal.comando("chat.conversation.start_direct",
                                                               CargaDirecto(recipientUserId: idUsuario, clientKey: tiempoReal.nuevaClave()))
        await cargarConversaciones()
        return r.conversationId
    }

    func silenciar(_ idConversacion: String, _ silenciada: Bool) async throws {
        try await tiempoReal.comando("chat.conversation.mute", CargaSilencio(conversationId: idConversacion, muted: silenciada))
        if let i = conversaciones.firstIndex(where: { $0.id == idConversacion }) { conversaciones[i].isMuted = silenciada }
    }

    func salirDelGrupo(_ idConversacion: String) async throws {
        try await tiempoReal.comando("chat.conversation.remove_participant",
                                     CargaSalir(clientKey: tiempoReal.nuevaClave(), conversationId: idConversacion))
        conversaciones.removeAll { $0.id == idConversacion }
        if idConversacionAbierta == idConversacion { cerrar() }
    }

    // MARK: Errores

    func mensajeDeError(_ error: Error, porDefecto: String) -> String {
        if let socket = error as? ErrorTiempoReal {
            switch socket.codigo {
            case "Socket.NotConnected": return "Sin conexión con tu oficina. Revisa tu internet e inténtalo de nuevo."
            case "Socket.Timeout": return "El servidor no confirmó. Puedes reintentar."
            case "Chat.RateLimited": return "Vas muy rápido. Espera un momento e inténtalo de nuevo."
            case "Chat.Disabled": return "El chat no está disponible en este momento."
            case "Chat.NotAssignedPreparer", "Chat.CustomerToCustomerNotAllowed": return "No puedes escribirle a esta persona."
            case "Directory.Unresolved": return "Inténtalo de nuevo en un momento."
            case "Chat.Message.TooLong": return "Los mensajes admiten hasta 4,000 caracteres."
            case "Chat.Message.EditWindowExpired": return "Este mensaje ya no se puede editar."
            case "Chat.Message.EditLimitReached": return "Llegaste al límite de ediciones de este mensaje."
            case "Chat.Message.EditDisabled": return "Los mensajes de este chat no se pueden editar."
            case "Chat.Conversation.Archived": return "Esta conversación está cerrada."
            case "Chat.Conversation.NotParticipant": return "Ya no formas parte de esta conversación."
            case "Chat.Reaction.LimitReached": return "Llegaste al límite de reacciones de este mensaje."
            case "Chat.Reaction.InvalidEmoji": return "Esa reacción no está disponible."
            default: return porDefecto
            }
        }
        if let api = error as? ErrorAPI {
            if api.sinConexion { return ErrorAPI.mensajeSinConexion }
            if api.estado == 429 { return "Vas muy rápido. Espera un momento e inténtalo de nuevo." }
            if api.estado == 403 { return "Tu oficina no ha activado esta función para tu cuenta." }
            return porDefecto
        }
        if let propio = error as? ErrorApp { return propio.errorDescription ?? porDefecto }
        return porDefecto
    }

    // MARK: Tiempo real

    private func escuchar() {
        let tiempoReal = self.tiempoReal
        escuchas.append(Task { [weak self] in
            for await evento in tiempoReal.suscribirATodo() {
                guard let self else { return }
                if evento.nombre.hasPrefix("chat.") { self.recibir(evento) }
            }
        })
        escuchas.append(Task { [weak self] in
            for await esReconexion in tiempoReal.conexiones() {
                guard let self else { return }
                if esReconexion { await self.recuperar() }
            }
        })
    }

    /// El servidor no reenvía lo perdido durante la caída: lista, no leídos, hilo abierto y presencia por REST.
    private func recuperar() async {
        guard iniciado, disponible else { return }
        await cargarConversaciones()
        await refrescarSinLeer()
        if let id = idConversacionAbierta {
            await cargarMensajes(id)
            if let otro = conversacionAbierta?.otroParticipante(yo: idUsuario) { consultarPresencia([otro.userId]) }
        }
        // Lo que quedó "enviando" cuando se cortó ya falló su espera: se deja listo para reintentar con la misma clave
    }

    private struct EventoEscritura: Decodable { var conversationId: String; var userId: String?; var displayName: String? }
    private struct EventoEliminado: Decodable { var messageId: String }
    private struct EventoEditado: Decodable { var messageId: String; var body: String?; var editCount: Int? }
    private struct EventoReaccion: Decodable { var messageId: String; var conversationId: String?; var userId: String; var emoji: String }
    private struct EventoLeido: Decodable { var conversationId: String; var userId: String; var lastReadMessageId: String; var readAtUtc: Date? }
    private struct EventoEntregado: Decodable { var conversationId: String; var userId: String; var upToMessageId: String; var deliveredAtUtc: Date? }
    private struct EventoPresencia: Decodable { var userId: String; var status: String; var busyReason: String? }
    private struct EventoAdjunto: Decodable { var messageId: String?; var fileId: String; var status: String }
    private struct EventoActualizada: Decodable {
        var conversationId: String
        var isArchived: Bool?
        var title: String?
        var description: String?
        var avatarFileId: String?
        var adminsOnlyWrite: Bool?
        var isMuted: Bool?
    }
    private struct EventoAgregado: Decodable { var conversationId: String; var newParticipantUserId: String; var newParticipantDisplayName: String? }
    private struct EventoQuitado: Decodable { var conversationId: String; var removedParticipantUserId: String }
    private struct EventoRol: Decodable { var conversationId: String; var userId: String; var role: String }

    private func recibir(_ evento: EventoTiempoReal) {
        switch evento.nombre {
        case "chat.message.new":
            if let m = evento.leer(Mensaje.self) { recibirMensaje(m) }
        case "chat.message.edited":
            guard let e = evento.leer(EventoEditado.self) else { return }
            cambiar(e.messageId) {
                if let cuerpo = e.body { $0.body = cuerpo }
                $0.isEdited = true
                if let n = e.editCount { $0.editCount = n }
            }
        case "chat.message.deleted":
            guard let e = evento.leer(EventoEliminado.self) else { return }
            cambiar(e.messageId) {
                $0.isDeleted = true
                $0.body = nil
            }
        case "chat.message.reaction.added", "chat.message.reaction.removed":
            guard let e = evento.leer(EventoReaccion.self) else { return }
            let agregar = evento.nombre.hasSuffix("added")
            cambiar(e.messageId) {
                $0.reactions = ReglasChat.aplicarReaccion($0.reactions ?? [], emoji: e.emoji, usuario: e.userId, agregar: agregar)
            }
        case "chat.message.read":
            guard let e = evento.leer(EventoLeido.self), e.userId != idUsuario else { return }
            avanzarAcuses(e.conversationId, hasta: e.lastReadMessageId, leido: true, fecha: e.readAtUtc ?? .now)
        case "chat.message.delivered":
            guard let e = evento.leer(EventoEntregado.self), e.userId != idUsuario else { return }
            avanzarAcuses(e.conversationId, hasta: e.upToMessageId, leido: false, fecha: e.deliveredAtUtc ?? .now)
        case "chat.typing.started", "chat.recording.started":
            guard let e = evento.leer(EventoEscritura.self), e.userId != idUsuario, e.conversationId == idConversacionAbierta,
                  let nombre = e.displayName, !nombre.isEmpty else { return }
            marcarActividad(nombre, grabacion: evento.nombre.hasPrefix("chat.recording"))
        case "chat.typing.stopped", "chat.recording.stopped":
            guard let e = evento.leer(EventoEscritura.self), e.userId != idUsuario, let nombre = e.displayName else { return }
            quitarActividad(nombre, grabacion: evento.nombre.hasPrefix("chat.recording"))
        case "chat.presence.changed":
            guard let e = evento.leer(EventoPresencia.self) else { return }
            presencia[e.userId] = PresenciaChat(status: e.status, busyReason: e.busyReason)
        case "chat.message.attachment_flagged":
            guard let e = evento.leer(EventoAdjunto.self) else { return }
            if e.status == "Available" {
                adjuntos[e.fileId] = nil
                resolverAdjuntos(mensajes.filter { $0.attachmentFileId == e.fileId })
            } else {
                adjuntos[e.fileId] = VistaAdjunto(estado: .servidor(e.status), nombre: adjuntos[e.fileId]?.nombre,
                                                  bytes: adjuntos[e.fileId]?.bytes, tipo: adjuntos[e.fileId]?.tipo)
            }
        case "chat.message.transcript_updated":
            guard let e = evento.leer(TranscripcionActualizada.self) else { return }
            cambiar(e.messageId) {
                $0.transcriptState = e.transcriptState
                $0.transcriptText = e.transcriptText
            }
        case "chat.conversation.created":
            guard let c = evento.leer(Conversacion.self), Self.tiposDeChat.contains(c.kind) else { return }
            conversaciones.removeAll { $0.id == c.id }
            conversaciones.insert(c, at: 0)
        case "chat.conversation.updated":
            guard let e = evento.leer(EventoActualizada.self) else { return }
            if let archivadaAhora = e.isArchived, e.conversationId == idConversacionAbierta { archivada = archivadaAhora }
            guard let i = conversaciones.firstIndex(where: { $0.id == e.conversationId }) else { return }
            if let titulo = e.title, !titulo.isEmpty { conversaciones[i].title = titulo }
            if let v = e.description { conversaciones[i].description = v }
            if let v = e.avatarFileId { conversaciones[i].avatarFileId = v }
            if let v = e.adminsOnlyWrite { conversaciones[i].adminsOnlyWrite = v }
            if let v = e.isMuted { conversaciones[i].isMuted = v }
            if let v = e.isArchived { conversaciones[i].isArchived = v }
        case "chat.conversation.participant_added":
            guard let e = evento.leer(EventoAgregado.self), let i = conversaciones.firstIndex(where: { $0.id == e.conversationId }),
                  !conversaciones[i].participants.contains(where: { $0.userId == e.newParticipantUserId }) else { return }
            conversaciones[i].participants.append(ParticipanteConversacion(userId: e.newParticipantUserId,
                                                                           displayName: e.newParticipantDisplayName ?? "", role: "Member"))
        case "chat.conversation.participant_removed":
            guard let e = evento.leer(EventoQuitado.self) else { return }
            if e.removedParticipantUserId == idUsuario {
                conversaciones.removeAll { $0.id == e.conversationId }
                if idConversacionAbierta == e.conversationId { cerrar() }
            } else if let i = conversaciones.firstIndex(where: { $0.id == e.conversationId }) {
                conversaciones[i].participants.removeAll { $0.userId == e.removedParticipantUserId }
            }
        case "chat.conversation.participant_role_changed":
            guard let e = evento.leer(EventoRol.self), let i = conversaciones.firstIndex(where: { $0.id == e.conversationId }) else { return }
            if let p = conversaciones[i].participants.firstIndex(where: { $0.userId == e.userId }) {
                conversaciones[i].participants[p].role = e.role
            }
            if e.userId == idUsuario { conversaciones[i].myRole = e.role }
        default:
            break
        }
    }

    private func recibirMensaje(_ mensaje: Mensaje) {
        // Soporte y la sala de una reunión tienen su propio lugar; aquí solo 1:1 y grupos
        if let tipo = mensaje.conversationKind, !Self.tiposDeChat.contains(tipo) { return }
        let mio = esMio(mensaje)
        let yaEstaba = mensajes.contains { $0.id == mensaje.id }
        if mensaje.conversationId == idConversacionAbierta {
            mensajes = ReglasChat.fusionar(mensajes, con: [mensaje])
            if !mio { quitarActividad(mensaje.senderDisplayName, grabacion: false) }
            if visible || mio {
                marcarLeido(mensaje.conversationId, hasta: mensaje.id)
            } else {
                marcarEntregado(mensaje.conversationId, hasta: mensaje.id)
                sinLeerOculto = mensaje.id
            }
            resolverAdjuntos([mensaje])
        } else if !mio {
            // Conectado no es lo mismo que haberlo visto: solo "entregado"
            marcarEntregado(mensaje.conversationId, hasta: mensaje.id)
        }
        guard !yaEstaba else { return }
        recordarVistaPrevia(mensaje)
        if let i = conversaciones.firstIndex(where: { $0.id == mensaje.conversationId }) {
            var conversacion = conversaciones.remove(at: i)
            conversacion.lastMessageAtUtc = mensaje.createdAtUtc
            conversacion.updatedAtUtc = mensaje.createdAtUtc
            if !mio, mensaje.conversationId != idConversacionAbierta || !visible { conversacion.unreadCount += 1 }
            conversaciones.insert(conversacion, at: 0)
        } else if !cargandoConversaciones {
            // Conversación nueva (la oficina la creó y escribió): se trae la lista
            Task { await cargarConversaciones() }
        }
        refrescarInsigniaPronto()
    }

    private func recordarVistaPrevia(_ mensaje: Mensaje) {
        guard !mensaje.esSistema else { return }
        let texto = ResumenMensaje.texto(mensaje)
        guard !texto.isEmpty else { return }
        vistasPrevias[mensaje.conversationId] = esMio(mensaje) ? "Tú: \(texto)" : texto
    }

    /// Avanza los acuses de MIS mensajes hasta ese mensaje. "Leído" implica "entregado"; nunca retrocede.
    private func avanzarAcuses(_ idConversacion: String, hasta idMensaje: String, leido: Bool, fecha: Date) {
        guard idConversacion == idConversacionAbierta, let tope = mensajes.first(where: { $0.id == idMensaje })?.createdAtUtc else { return }
        let yo = idUsuario
        for i in mensajes.indices where mensajes[i].senderId == yo && mensajes[i].createdAtUtc <= tope {
            if mensajes[i].deliveredAtUtc == nil { mensajes[i].deliveredAtUtc = fecha }
            if leido, mensajes[i].readAtUtc == nil { mensajes[i].readAtUtc = fecha }
        }
    }

    /// Si se pierde el `…stopped`, el indicador se limpia solo (5 s escribiendo, 22 s grabando).
    private func marcarActividad(_ nombre: String, grabacion: Bool) {
        if grabacion {
            if !grabando.contains(nombre) { grabando.append(nombre) }
            tareasGrabacion[nombre]?.cancel()
            tareasGrabacion[nombre] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(22))
                guard !Task.isCancelled else { return }
                self?.quitarActividad(nombre, grabacion: true)
            }
        } else {
            if !escribiendo.contains(nombre) { escribiendo.append(nombre) }
            tareasEscritura[nombre]?.cancel()
            tareasEscritura[nombre] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                self?.quitarActividad(nombre, grabacion: false)
            }
        }
    }

    private func quitarActividad(_ nombre: String, grabacion: Bool) {
        if grabacion {
            tareasGrabacion.removeValue(forKey: nombre)?.cancel()
            grabando.removeAll { $0 == nombre }
        } else {
            tareasEscritura.removeValue(forKey: nombre)?.cancel()
            escribiendo.removeAll { $0 == nombre }
        }
    }
}
