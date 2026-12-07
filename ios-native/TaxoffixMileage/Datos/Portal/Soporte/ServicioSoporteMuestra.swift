import Foundation
import Observation

/// Soporte de muestra (vistas previas y `-uiPreviewData`): sin servidor ni socket. Los mensajes enviados
/// se guardan en memoria; soporte no contesta.
@MainActor @Observable
final class ServicioSoporteMuestra: ServicioSoporte {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var tickets: [TicketSoporte]
    private(set) var cargando = false
    private(set) var cargado = true
    private(set) var errorCarga: String?
    private(set) var hilo: HiloTicket?
    var respuestasSinLeer: Int { tickets.reduce(0) { $0 + $1.sinLeer } }

    @ObservationIgnored private var conversaciones: [String: [MensajeHiloComunicacion]]
    private static let miId = "usr-0001"

    init() {
        tickets = MuestrasSoporte.tickets()
        conversaciones = MuestrasSoporte.conversaciones()
    }

    /// Para vistas previas del estado "módulo no disponible".
    init(acceso: AccesoModuloComunicacion) {
        tickets = MuestrasSoporte.tickets()
        conversaciones = MuestrasSoporte.conversaciones()
        self.acceso = acceso
    }

    private func pausa() async { try? await Task.sleep(for: .seconds(0.35)) }

    func refrescarAcceso() async {}

    func cargar(silencioso: Bool) async {
        guard !silencioso else { return }
        cargando = true
        await pausa()
        cargando = false
    }

    func refrescarContador() async {}

    func crear(asunto: String, categoria: CategoriaTicket, mensaje: String) async throws -> String {
        let titulo = asunto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty else { throw ErrorApp.mensaje("Escribe un asunto.") }
        await pausa()
        let id = String(Int.random(in: 48_300...49_999)) + "-muestra"
        let conversacion = "conv-\(id)"
        let texto = mensaje.trimmingCharacters(in: .whitespacesAndNewlines)
        var ultimo: UltimoMensajeTicket?
        if !texto.isEmpty {
            let primero = MuestrasSoporte.mensaje(UUID().uuidString, conversacion, Self.miId, "María Fernández", texto, haceMinutos: 0)
            conversaciones[conversacion] = [primero]
            ultimo = UltimoMensajeTicket(fromMe: true, kind: "Text", preview: texto, isDeleted: false, createdAtUtc: .now)
        }
        tickets.insert(TicketSoporte(id: id, conversationId: conversacion, subject: titulo, category: categoria.rawValue,
                                     priority: "Normal", status: "Open", openedAtUtc: .now, unreadCount: 0, lastMessage: ultimo), at: 0)
        return id
    }

    func reabrir(id: String) async throws {
        await pausa()
        guard let i = tickets.firstIndex(where: { $0.id == id }) else { throw ErrorAPI(estado: 404) }
        tickets[i].status = "Open"
        tickets[i].resolvedAtUtc = nil
        tickets[i].closedAtUtc = nil
        if hilo?.idTicket == id { hilo?.archivado = false }
    }

    func abrirHilo(_ ticket: TicketSoporte) async {
        hilo = HiloTicket(idTicket: ticket.id, idConversacion: ticket.conversationId)
        if let i = tickets.firstIndex(where: { $0.id == ticket.id }) { tickets[i].unreadCount = 0 }
        await recargarHilo()
    }

    func recargarHilo() async {
        guard let abierto = hilo else { return }
        hilo?.cargando = true
        await pausa()
        guard hilo?.idConversacion == abierto.idConversacion else { return }
        hilo?.mensajes = conversaciones[abierto.idConversacion] ?? []
        hilo?.archivado = ticket(id: abierto.idTicket)?.status == "Closed"
        hilo?.cargando = false
    }

    func cerrarHilo() { hilo = nil }

    func enviar(_ texto: String) async throws {
        let cuerpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cuerpo.isEmpty, let abierto = hilo else { return }
        guard ticket(id: abierto.idTicket)?.terminado != true else { throw ErrorApp.mensaje("Esta solicitud está cerrada.") }
        await pausa()
        let nuevo = MuestrasSoporte.mensaje(UUID().uuidString, abierto.idConversacion, Self.miId, "María Fernández", cuerpo, haceMinutos: 0)
        conversaciones[abierto.idConversacion, default: []].append(nuevo)
        if hilo?.idConversacion == abierto.idConversacion { hilo?.mensajes.append(nuevo) }
        if let lista = BandejaSoporte.aplicar(nuevo, a: tickets, miId: Self.miId, idAbierto: abierto.idTicket) { tickets = lista }
    }
}

/// Datos de ejemplo de soporte.
enum MuestrasSoporte {
    static func mensaje(_ id: String, _ conversacion: String, _ quien: String, _ nombre: String, _ texto: String,
                        haceMinutos: Double) -> MensajeHiloComunicacion {
        MensajeHiloComunicacion(id: id, conversationId: conversacion, senderId: quien, senderDisplayName: nombre,
                                conversationKind: "Support", kind: "Text", body: texto, attachmentFileId: nil,
                                isEdited: false, isDeleted: false, createdAtUtc: Date.now.addingTimeInterval(-haceMinutos * 60))
    }

    private static func ticket(_ id: String, _ asunto: String, _ categoria: String, _ estado: String, abiertoHaceDias: Double,
                               sinLeer: Int = 0, mio: Bool, vista: String, haceMinutos: Double) -> TicketSoporte {
        TicketSoporte(id: id, conversationId: "conv-\(id)", subject: asunto, category: categoria, priority: "Normal", status: estado,
                      openedAtUtc: Date.now.addingTimeInterval(-abiertoHaceDias * 86_400), unreadCount: sinLeer,
                      lastMessage: UltimoMensajeTicket(fromMe: mio, kind: "Text", preview: vista, isDeleted: false,
                                                       createdAtUtc: Date.now.addingTimeInterval(-haceMinutos * 60)))
    }

    static func tickets() -> [TicketSoporte] {
        [
            ticket("48291", "No puedo descargar mi declaración 2024", "Technical", "WaitingCustomer", abiertoHaceDias: 1, sinLeer: 1,
                   mio: false, vista: "Volvimos a compartir el archivo, inténtalo de nuevo.", haceMinutos: 42),
            ticket("48107", "Actualizar mi dirección de facturación", "Billing", "Claimed", abiertoHaceDias: 6,
                   mio: true, vista: "Gracias, quedo atento.", haceMinutos: 7_400),
            ticket("47650", "No me llega el código de verificación", "Account", "Resolved", abiertoHaceDias: 20,
                   mio: false, vista: "Listo, ya puedes entrar con tu nuevo número.", haceMinutos: 27_000),
            ticket("47201", "¿Cómo exporto mis recorridos?", "Other", "Closed", abiertoHaceDias: 41,
                   mio: true, vista: "Perfecto, muchas gracias.", haceMinutos: 58_000),
            ticket("46988", "Error al subir un documento", "Technical", "Closed", abiertoHaceDias: 60,
                   mio: false, vista: "Cerramos la solicitud por inactividad.", haceMinutos: 80_000),
            ticket("46512", "Cambio de correo de la cuenta", "Account", "Closed", abiertoHaceDias: 90,
                   mio: false, vista: "Tu correo quedó actualizado.", haceMinutos: 125_000),
        ]
    }

    static func conversaciones() -> [String: [MensajeHiloComunicacion]] {
        let yo = "usr-0001", soporte = "usr-soporte"
        return [
            "conv-48291": [
                mensaje("s1", "conv-48291", yo, "María Fernández", "Hola. Al tocar \"Descargar\" en mi declaración 2024 me sale un error.", haceMinutos: 1_500),
                mensaje("s2", "conv-48291", soporte, "Soporte TaxOffix", "Hola, María. Gracias por avisar. ¿Te pasa desde el teléfono o desde la computadora?", haceMinutos: 1_440),
                mensaje("s3", "conv-48291", yo, "María Fernández", "Desde los dos.", haceMinutos: 1_400),
                mensaje("s4", "conv-48291", soporte, "Soporte TaxOffix", "Volvimos a compartir el archivo, inténtalo de nuevo.", haceMinutos: 42),
            ],
            "conv-48107": [
                mensaje("s5", "conv-48107", yo, "María Fernández", "Necesito cambiar la dirección que aparece en mis facturas.", haceMinutos: 8_600),
                mensaje("s6", "conv-48107", soporte, "Soporte TaxOffix", "Con gusto. Lo estamos revisando con tu oficina y te avisamos.", haceMinutos: 7_500),
                mensaje("s7", "conv-48107", yo, "María Fernández", "Gracias, quedo atento.", haceMinutos: 7_400),
            ],
            "conv-47650": [
                mensaje("s8", "conv-47650", yo, "María Fernández", "No me llega el código por SMS.", haceMinutos: 28_000),
                mensaje("s9", "conv-47650", soporte, "Soporte TaxOffix", "Listo, ya puedes entrar con tu nuevo número.", haceMinutos: 27_000),
            ],
            "conv-47201": [
                mensaje("s10", "conv-47201", soporte, "Soporte TaxOffix", "Desde Historial puedes compartir cada recorrido.", haceMinutos: 58_100),
                mensaje("s11", "conv-47201", yo, "María Fernández", "Perfecto, muchas gracias.", haceMinutos: 58_000),
            ],
        ]
    }
}
