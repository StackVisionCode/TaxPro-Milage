import Foundation
import Observation

/// Soporte: bandeja de solicitudes (activas / cerradas) con sus respuestas sin leer, conversación de una
/// solicitud, crear y reabrir. Equivale a `support.service.ts`, `customer-support.component.ts`,
/// `support-inbox.logic.ts` y `ticket-chat.component.ts` del portal web.
///
/// La conversación de un ticket es una conversación de Communication: el historial llega por REST y los
/// mensajes se mandan y se reciben por el socket compartido (`chat.message.send` / `chat.message.new`).
@MainActor
protocol ServicioSoporte: AnyObject, Observable {
    var acceso: AccesoModuloComunicacion { get }

    /// Todas las solicitudes (abiertas y cerradas).
    var tickets: [TicketSoporte] { get }
    var cargando: Bool { get }
    /// Si ya se cargó la lista alguna vez.
    var cargado: Bool { get }
    var errorCarga: String? { get }
    /// La conversación abierta; nil = ninguna.
    var hilo: HiloTicket? { get }
    /// Para la raíz: respuestas de soporte sin leer.
    var respuestasSinLeer: Int { get }

    func refrescarAcceso() async
    /// `GET /communication/support?view=customer&includeClosed=true&size=100`.
    func cargar(silencioso: Bool) async
    /// Solo el contador para la raíz (`unreadByKind.Support` de `GET /communication/conversations?page=1&size=1`).
    func refrescarContador() async
    /// `POST /communication/support`. Devuelve el id del ticket nuevo (la lista ya queda recargada).
    func crear(asunto: String, categoria: CategoriaTicket, mensaje: String) async throws -> String
    /// `POST /communication/support/{id}/reopen`.
    func reabrir(id: String) async throws

    /// Abre la conversación de un ticket: carga los últimos 50 mensajes y los da por leídos.
    func abrirHilo(_ ticket: TicketSoporte) async
    /// Vuelve a cargar la conversación abierta (reintento).
    func recargarHilo() async
    /// La pantalla de la conversación se cerró.
    func cerrarHilo()
    /// Manda un mensaje a la conversación abierta (`chat.message.send`).
    func enviar(_ texto: String) async throws
}

extension ServicioSoporte {
    var activas: [TicketSoporte] { tickets.filter { !$0.terminado } }
    var cerradas: [TicketSoporte] { tickets.filter(\.terminado) }
    var sinLeerActivas: Int { activas.reduce(0) { $0 + $1.sinLeer } }
    var sinLeerCerradas: Int { cerradas.reduce(0) { $0 + $1.sinLeer } }
    func filas(_ filtro: FiltroSoporte, busqueda: String) -> [TicketSoporte] {
        BandejaSoporte.filas(tickets, filtro: filtro, busqueda: busqueda)
    }
    func ticket(id: String) -> TicketSoporte? { tickets.first { $0.id == id } }
}

/// Soporte contra la API y el socket compartido.
@MainActor @Observable
final class ServicioSoporteAPI: ServicioSoporte {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var tickets: [TicketSoporte] = []
    private(set) var cargando = false
    private(set) var cargado = false
    private(set) var errorCarga: String?
    private(set) var hilo: HiloTicket?
    private(set) var respuestasSinLeer = 0

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []

    private static let base = "/communication/support"

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        escuchar()
    }

    func refrescarAcceso() async {
        guard let datos = await AccesoComunicaciones.cargar(api: api) else { return }
        acceso = datos.estado(.soporte)
    }

    // MARK: Bandeja

    func cargar(silencioso: Bool) async {
        let cuenta = sesion.identidad
        if !silencioso {
            cargando = true
            errorCarga = nil
        }
        defer { if !silencioso { cargando = false } }
        do {
            let pagina: PaginaComunicacion<TicketSoporte> = try await api.pedir(
                .get, Self.base, consulta: ["view": "customer", "includeClosed": "true", "size": "100"])
            guard sesion.identidad == cuenta else { return }
            var lista = pagina.items
            // El ticket abierto se da por leído aunque el servidor aún no lo refleje
            if let abierto = hilo?.idTicket, let i = lista.firstIndex(where: { $0.id == abierto }) { lista[i].unreadCount = 0 }
            tickets = lista
            cargado = true
            errorCarga = nil
            recontar()
        } catch is CancellationError {
        } catch {
            guard !silencioso else { return }
            errorCarga = MensajesError.general(error, porDefecto: "No pudimos cargar tus solicitudes.")
        }
    }

    private func recontar() { respuestasSinLeer = tickets.reduce(0) { $0 + $1.sinLeer } }

    private struct RespuestaNoLeidos: Decodable {
        var unreadByKind: [String: Int]?
    }

    func refrescarContador() async {
        let cuenta = sesion.identidad
        guard let respuesta: RespuestaNoLeidos = try? await api.pedir(.get, "/communication/conversations",
                                                                     consulta: ["page": "1", "size": "1"]),
              sesion.identidad == cuenta, let soporte = respuesta.unreadByKind?["Support"] else { return }
        // Con la bandeja cargada manda ella (se actualiza en vivo); si no, el total del servidor
        if !cargado { respuestasSinLeer = soporte }
    }

    func crear(asunto: String, categoria: CategoriaTicket, mensaje: String) async throws -> String {
        let titulo = asunto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty else { throw ErrorApp.mensaje("Escribe un asunto.") }
        let texto = mensaje.trimmingCharacters(in: .whitespacesAndNewlines)
        let solicitud = SolicitudTicket(subject: String(titulo.prefix(LimitesSoporte.asunto)), category: categoria.rawValue,
                                        priority: "Normal", initialMessage: texto.isEmpty ? nil : String(texto.prefix(LimitesSoporte.mensaje)))
        let creado: TicketCreado = try await api.pedir(.post, Self.base, cuerpo: solicitud)
        await cargar(silencioso: cargado)
        return creado.ticketId
    }

    func reabrir(id: String) async throws {
        try await api.enviar(.post, Self.base + "/\(ServicioLlamadasAPI.segmento(id))/reopen", cuerpo: [String: String]())
        if hilo?.idTicket == id { hilo?.archivado = false }
        await cargar(silencioso: true)
    }

    // MARK: Conversación

    private struct PaginaMensajes: Decodable {
        struct Meta: Decodable { var isArchived: Bool? }
        var items: [MensajeHiloComunicacion]
        var conversation: Meta?

        private enum Claves: String, CodingKey { case items, conversation }
        init(from decoder: Decoder) throws {
            if let lista = try? decoder.singleValueContainer().decode([MensajeHiloComunicacion].self) {
                items = lista
                return
            }
            let c = try decoder.container(keyedBy: Claves.self)
            items = try c.decodeIfPresent([MensajeHiloComunicacion].self, forKey: .items) ?? []
            conversation = try c.decodeIfPresent(Meta.self, forKey: .conversation)
        }
    }

    func abrirHilo(_ ticket: TicketSoporte) async {
        hilo = HiloTicket(idTicket: ticket.id, idConversacion: ticket.conversationId)
        if let i = tickets.firstIndex(where: { $0.id == ticket.id }), tickets[i].sinLeer > 0 {
            tickets[i].unreadCount = 0
            recontar()
        }
        await recargarHilo()
    }

    func recargarHilo() async {
        guard let abierto = hilo else { return }
        hilo?.cargando = true
        hilo?.error = nil
        do {
            let ruta = "/communication/conversations/\(ServicioLlamadasAPI.segmento(abierto.idConversacion))/messages"
            let pagina: PaginaMensajes = try await api.pedir(.get, ruta, consulta: ["take": "50"])
            guard hilo?.idConversacion == abierto.idConversacion else { return }
            // El API manda el más nuevo primero; lo que llegó en vivo mientras tanto se conserva
            var mensajes = Array(pagina.items.reversed())
            let conocidos = Set(mensajes.map(\.id))
            mensajes += (hilo?.mensajes ?? []).filter { !conocidos.contains($0.id) }
            hilo?.mensajes = mensajes.sorted { $0.createdAtUtc < $1.createdAtUtc }
            hilo?.archivado = pagina.conversation?.isArchived ?? false
            hilo?.cargando = false
            if let ultimo = pagina.items.first { await marcarLeido(conversacion: abierto.idConversacion, ultimo: ultimo.id) }
        } catch is CancellationError {
            hilo?.cargando = false
        } catch {
            guard hilo?.idConversacion == abierto.idConversacion else { return }
            hilo?.cargando = false
            hilo?.error = MensajesError.general(error, porDefecto: "No pudimos cargar esta conversación.")
        }
    }

    func cerrarHilo() { hilo = nil }

    private struct ComandoEnviar: Encodable {
        var clientKey: String
        var conversationId: String
        var body: String
    }

    func enviar(_ texto: String) async throws {
        let cuerpo = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(LimitesSoporte.mensaje))
        guard !cuerpo.isEmpty, let abierto = hilo else { return }
        guard !abierto.archivado, ticket(id: abierto.idTicket)?.terminado != true else {
            throw ErrorApp.mensaje("Esta solicitud está cerrada.")
        }
        // El mensaje propio vuelve por `chat.message.new`, igual que en la web: no se pinta nada antes de la confirmación
        try await tiempoReal.comando("chat.message.send", ComandoEnviar(clientKey: tiempoReal.nuevaClave(),
                                                                        conversationId: abierto.idConversacion, body: cuerpo))
    }

    /// `POST /communication/conversations/{id}/read` (`ChatService.markRead`).
    private func marcarLeido(conversacion: String, ultimo: String) async {
        try? await api.enviar(.post, "/communication/conversations/\(ServicioLlamadasAPI.segmento(conversacion))/read",
                              cuerpo: ["lastReadMessageId": ultimo])
    }

    // MARK: Tiempo real

    private struct ConversacionActualizada: Decodable, Sendable {
        var conversationId: String
        var isArchived: Bool?
    }

    private func escuchar() {
        let mensajes = tiempoReal.suscribir("chat.message.new", como: MensajeHiloComunicacion.self)
        let actualizadas = tiempoReal.suscribir("chat.conversation.updated", como: ConversacionActualizada.self)
        let conexiones = tiempoReal.conexiones()
        let cuentas = tiempoReal.cambiosDeCuenta()
        escuchas = [
            Task { [weak self] in
                for await mensaje in mensajes { await self?.recibir(mensaje) }
            },
            Task { [weak self] in
                for await cambio in actualizadas { self?.recibir(cambio) }
            },
            Task { [weak self] in
                for await esReconexion in conexiones where esReconexion { await self?.trasReconectar() }
            },
            Task { [weak self] in
                for await _ in cuentas { self?.limpiar() }
            },
        ]
    }

    private func recibir(_ mensaje: MensajeHiloComunicacion) async {
        if let tipo = mensaje.conversationKind, tipo != "Support" { return }
        if hilo?.idConversacion == mensaje.conversationId {
            if hilo?.mensajes.contains(where: { $0.id == mensaje.id }) == false { hilo?.mensajes.append(mensaje) }
            await marcarLeido(conversacion: mensaje.conversationId, ultimo: mensaje.id)
        }
        if let nueva = BandejaSoporte.aplicar(mensaje, a: tickets, miId: sesion.idUsuario ?? "", idAbierto: hilo?.idTicket) {
            tickets = nueva
            recontar()
        } else if mensaje.conversationKind == "Support" {
            // Un ticket que aún no está en la lista
            if cargado { await cargar(silencioso: true) } else { await refrescarContador() }
        }
    }

    private func recibir(_ cambio: ConversacionActualizada) {
        guard hilo?.idConversacion == cambio.conversationId, let archivado = cambio.isArchived else { return }
        hilo?.archivado = archivado
        Task { await cargar(silencioso: true) }
    }

    private func trasReconectar() async {
        if cargado { await cargar(silencioso: true) } else { await refrescarContador() }
        if hilo != nil { await recargarHilo() }
    }

    private func limpiar() {
        tickets = []
        cargado = false
        errorCarga = nil
        hilo = nil
        respuestasSinLeer = 0
        acceso = .disponible
    }
}
