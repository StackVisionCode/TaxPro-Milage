import Foundation
import Observation

/// Reuniones con la oficina: listas (próximas y en vivo / pasadas), unirse con código, invitaciones,
/// ficha de una reunión pasada, su chat en solo lectura, su grabación y la comprobación previa a la
/// antesala. Equivale a `meetings.service.ts`, `customer-meetings-dashboard` y `meeting-details-dialog`.
///
/// Entrar de verdad a la sala (audio/video) es cosa de un `ProveedorMedios`; aquí queda cableada la
/// señalización (`unirsePorSenalizacion` / `salirPorSenalizacion`), que la interfaz no usa sin él.
@MainActor
protocol ServicioReuniones: AnyObject, Observable {
    var acceso: AccesoModuloComunicacion { get }

    /// Próximas y en vivo (última carga).
    var proximas: [ReunionResumen] { get }
    /// Pasadas (última carga).
    var pasadas: [ReunionResumen] { get }
    /// Qué pestaña se está cargando con indicador; nil = ninguna.
    var cargando: AmbitoReuniones? { get }
    /// Error de la última carga de cada pestaña.
    var errorProximas: String? { get }
    var errorPasadas: String? { get }
    /// Si ya se cargó alguna vez cada pestaña (para distinguir "vacío" de "aún no se sabe").
    var proximasCargadas: Bool { get }
    var pasadasCargadas: Bool { get }

    func refrescarAcceso() async
    /// Carga una pestaña (`GET /communication/meetings?scope=`). `silencioso` no enseña indicador ni borra el error.
    func cargar(_ ambito: AmbitoReuniones, silencioso: Bool) async
    /// Valida un código (`GET /communication/meetings/by-code/{code}`); lanza con el texto de la web si no existe.
    func buscarPorCodigo(_ codigo: String) async throws -> ReunionPorCodigo
    /// Qué se sabe de la reunión antes de entrar (sin unirse).
    func comprobar(_ destino: DestinoReunion) async -> ComprobacionReunion
    /// Ficha de una reunión pasada (`GET …/{id}/summary`). 403 = no participé.
    func ficha(id: String) async throws -> FichaReunion
    /// Chat de la sala, más nuevo primero (`GET …/{id}/chat?take=50&before=`).
    func chat(id: String, antes: String?) async throws -> PaginaChatReunion
    /// Grabación (`GET …/{id}/recording`). 403 = la oficina no la comparte; 404 = no hay.
    func grabacion(idReunion: String) async throws -> DetalleGrabacion
    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion]
    /// Nombre del anfitrión si es alguien de mi oficina que ya se conoce.
    func nombreAnfitrion(de reunion: ReunionResumen) -> String?

    // MARK: Señalización (solo para un `ProveedorMedios`)
    /// `meeting.join`. Traduce el ack y sus errores a `ResultadoUnionReunion`.
    func unirsePorSenalizacion(_ destino: DestinoReunion, codigoAcceso: String?, microfono: Bool, camara: Bool)
        async throws -> (resultado: ResultadoUnionReunion, respuesta: RespuestaUnionReunion?)
    /// `meeting.leave`.
    func salirPorSenalizacion(idReunion: String) async throws
}

extension ServicioReuniones {
    /// Las que están en vivo ahora.
    var enVivo: [ReunionResumen] { proximas.filter(\.enVivo) }
    /// Para la raíz: hay una reunión en vivo.
    var hayEnVivo: Bool { !enVivo.isEmpty }
    /// Para la raíz: cuántas próximas (incluye las que están en vivo).
    var cantidadProximas: Int { proximas.filter(\.abrible).count }
    /// Próximas que no están en vivo.
    var programadas: [ReunionResumen] { proximas.filter { !$0.enVivo } }

    func lista(_ ambito: AmbitoReuniones) -> [ReunionResumen] { ambito == .proximas ? proximas : pasadas }
    func error(_ ambito: AmbitoReuniones) -> String? { ambito == .proximas ? errorProximas : errorPasadas }
    func cargada(_ ambito: AmbitoReuniones) -> Bool { ambito == .proximas ? proximasCargadas : pasadasCargadas }

    /// Estado previo de una reunión conocida de la lista.
    func comprobacion(de reunion: ReunionResumen, destino: DestinoReunion) -> ComprobacionReunion {
        let estado: EstadoAntesalaReunion
        switch reunion.status {
        case "Live": estado = .enVivo
        case "Scheduled": estado = .esperandoInicio
        case "Ended": estado = .terminada
        case "Cancelled": estado = .cancelada
        case "Expired": estado = .vencida
        default: estado = .sinConfirmar
        }
        return ComprobacionReunion(destino: destino, titulo: reunion.title, anfitrion: nombreAnfitrion(de: reunion), estado: estado,
                                   participantes: reunion.joinedParticipantsCount,
                                   fecha: reunion.startedAtUtc ?? reunion.scheduledForUtc, reunion: reunion)
    }
}

/// Reuniones contra la API y el socket compartido.
@MainActor @Observable
final class ServicioReunionesAPI: ServicioReuniones {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var proximas: [ReunionResumen] = []
    private(set) var pasadas: [ReunionResumen] = []
    private(set) var cargando: AmbitoReuniones?
    private(set) var errorProximas: String?
    private(set) var errorPasadas: String?
    private(set) var proximasCargadas = false
    private(set) var pasadasCargadas = false

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var oficina: [String: String] = [:]
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []

    private static let base = "/communication/meetings"

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        escuchar()
    }

    func refrescarAcceso() async {
        guard let datos = await AccesoComunicaciones.cargar(api: api) else { return }
        acceso = datos.estado(.reuniones)
    }

    // MARK: Listas

    func cargar(_ ambito: AmbitoReuniones, silencioso: Bool) async {
        let cuenta = sesion.identidad
        if !silencioso {
            cargando = ambito
            if ambito == .proximas { errorProximas = nil } else { errorPasadas = nil }
        }
        defer { if !silencioso, cargando == ambito { cargando = nil } }
        do {
            let pagina: PaginaComunicacion<ReunionResumen> = try await api.pedir(.get, Self.base, consulta: ["scope": ambito.rawValue])
            guard sesion.identidad == cuenta else { return }
            if ambito == .proximas {
                proximas = pagina.items
                proximasCargadas = true
                errorProximas = nil
            } else {
                pasadas = pagina.items
                pasadasCargadas = true
                errorPasadas = nil
            }
            if oficina.isEmpty { await cargarOficina() }
        } catch is CancellationError {
        } catch {
            // Un refresco de fondo fallido no rompe la vista
            guard !silencioso else { return }
            let texto = MensajesError.general(error, porDefecto: "No pudimos cargar tus reuniones.")
            if ambito == .proximas { errorProximas = texto } else { errorPasadas = texto }
        }
    }

    private func cargarOficina() async {
        guard let contactos: [ContactoOficina] = try? await api.pedir(.get, "/communication/directory/my-office") else { return }
        oficina = Dictionary(contactos.map { ($0.userId, $0.displayName) }, uniquingKeysWith: { a, _ in a })
    }

    func nombreAnfitrion(de reunion: ReunionResumen) -> String? {
        reunion.hostUserId.flatMap { oficina[$0] }
    }

    // MARK: Código, comprobación, ficha

    func buscarPorCodigo(_ codigo: String) async throws -> ReunionPorCodigo {
        let limpio = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { throw ErrorApp.mensaje("Escribe el código de la reunión.") }
        do {
            return try await api.pedir(.get, Self.base + "/by-code/\(ServicioLlamadasAPI.segmento(limpio))")
        } catch let error as ErrorAPI where error.sinConexion {
            throw ErrorApp.mensaje(ErrorAPI.mensajeSinConexion)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ErrorApp.mensaje(TextosReuniones.codigoNoEncontrado)
        }
    }

    func comprobar(_ destino: DestinoReunion) async -> ComprobacionReunion {
        switch destino {
        case .codigo(let codigo):
            do {
                let datos = try await buscarPorCodigo(codigo)
                // Si esa reunión está en mi lista, se sabe además si ya empezó
                let conocida = proximas.first { $0.shortCode?.caseInsensitiveCompare(codigo) == .orderedSame }
                var base = conocida.map { comprobacion(de: $0, destino: destino) }
                    ?? ComprobacionReunion(destino: destino, titulo: datos.title ?? "Reunión", anfitrion: datos.host, estado: .sinConfirmar)
                if let titulo = datos.title, !titulo.isEmpty { base.titulo = titulo }
                base.anfitrion = datos.host ?? base.anfitrion
                base.requiereCodigoAcceso = datos.requiresPasscode ?? false
                base.requiereInvitacion = datos.requiresInvitation ?? false
                return base
            } catch {
                let sinRed = (error as? ErrorApp) == .mensaje(ErrorAPI.mensajeSinConexion)
                return ComprobacionReunion(destino: destino, titulo: "Reunión", estado: sinRed ? .sinConfirmar : .noEncontrada)
            }
        case .id(let id), .invitacion(let id, _):
            if let conocida = (proximas + pasadas).first(where: { $0.id == id }), conocida.enVivo {
                return comprobacion(de: conocida, destino: destino)
            }
            // Puede haber empezado o terminado desde la última carga
            await cargar(.proximas, silencioso: true)
            if let conocida = proximas.first(where: { $0.id == id }) { return comprobacion(de: conocida, destino: destino) }
            if !pasadasCargadas { await cargar(.pasadas, silencioso: true) }
            if let conocida = pasadas.first(where: { $0.id == id }) { return comprobacion(de: conocida, destino: destino) }
            // Fuera de mis listas (p. ej. una invitación nueva): la web entra igual y decide el `meeting.join`
            return ComprobacionReunion(destino: destino, titulo: "Reunión", estado: .sinConfirmar)
        }
    }

    func ficha(id: String) async throws -> FichaReunion {
        try await api.pedir(.get, Self.base + "/\(ServicioLlamadasAPI.segmento(id))/summary")
    }

    func chat(id: String, antes: String?) async throws -> PaginaChatReunion {
        var consulta = ["take": "50"]
        if let antes { consulta["before"] = antes }
        return try await api.pedir(.get, Self.base + "/\(ServicioLlamadasAPI.segmento(id))/chat", consulta: consulta)
    }

    func grabacion(idReunion: String) async throws -> DetalleGrabacion {
        try await api.pedir(.get, Self.base + "/\(ServicioLlamadasAPI.segmento(idReunion))/recording")
    }

    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion] {
        guard let transcripcion = grabacion.transcript else { return [] }
        return try await LectorTranscripcion.descargar(transcripcion)
    }

    // MARK: Señalización

    private struct ComandoUnirse: Encodable {
        var clientKey: String
        var meetingId: String
        var passcode: String?
        var invitationToken: String?
        var audioDefault: Bool
        var videoDefault: Bool
    }
    private struct ComandoSalir: Encodable {
        var clientKey: String
        var meetingId: String
    }

    func unirsePorSenalizacion(_ destino: DestinoReunion, codigoAcceso: String?, microfono: Bool, camara: Bool)
        async throws -> (resultado: ResultadoUnionReunion, respuesta: RespuestaUnionReunion?) {
        let codigo = codigoAcceso?.trimmingCharacters(in: .whitespacesAndNewlines)
        let comando = ComandoUnirse(clientKey: tiempoReal.nuevaClave(), meetingId: destino.idParaUnirse,
                                    passcode: codigo?.isEmpty == false ? codigo : nil,
                                    invitationToken: destino.tokenInvitacion, audioDefault: microfono, videoDefault: camara)
        do {
            let respuesta: RespuestaUnionReunion = try await tiempoReal.comando("meeting.join", comando)
            if respuesta.snapshot?.status == "Ended" { return (.terminada, respuesta) }
            return (respuesta.requiresAdmission == true ? .esperandoAnfitrion : .dentro, respuesta)
        } catch let error as ErrorTiempoReal {
            switch error.codigo {
            case "Meeting.InvalidPasscode": return (.requiereCodigoAcceso(incorrecto: codigo?.isEmpty == false), nil)
            case "Meeting.NotFound", "Meeting.Invitation.NotFound": return (.noEncontrada, nil)
            default: throw error
            }
        }
    }

    func salirPorSenalizacion(idReunion: String) async throws {
        try await tiempoReal.comando("meeting.leave", ComandoSalir(clientKey: tiempoReal.nuevaClave(), meetingId: idReunion))
    }

    // MARK: Tiempo real

    /// Igual que el dashboard web: una invitación, un inicio o un fin (y cada reconexión) refrescan las listas sin indicador.
    private func escuchar() {
        let eventos = ["meeting.invited", "meeting.started", "meeting.ended", "meeting.cancelled", "meeting.rescheduled"]
        escuchas = eventos.map { nombre in
            let flujo = tiempoReal.suscribir(nombre)
            return Task { [weak self] in
                for await _ in flujo { await self?.refrescarEnSilencio() }
            }
        }
        let conexiones = tiempoReal.conexiones()
        escuchas.append(Task { [weak self] in
            for await esReconexion in conexiones where esReconexion { await self?.refrescarEnSilencio() }
        })
        let cuentas = tiempoReal.cambiosDeCuenta()
        escuchas.append(Task { [weak self] in
            for await _ in cuentas { self?.limpiar() }
        })
    }

    private func refrescarEnSilencio() async {
        await cargar(.proximas, silencioso: true)
        if pasadasCargadas { await cargar(.pasadas, silencioso: true) }
    }

    private func limpiar() {
        proximas = []
        pasadas = []
        proximasCargadas = false
        pasadasCargadas = false
        errorProximas = nil
        errorPasadas = nil
        oficina = [:]
        acceso = .disponible
    }
}
