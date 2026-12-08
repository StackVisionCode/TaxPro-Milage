import Foundation
import Observation

/// Llamadas con la oficina: historial paginado con búsqueda y filtro de grabadas, grabaciones,
/// llamada entrante en tiempo real y los comandos de señalización. Equivale a `calls.service.ts` y
/// `customer-calls.component.ts` del portal web.
///
/// El audio/video en vivo NO está aquí: lo lleva el `ProveedorMedios` (`ProveedorMediosWebRTC`), que usa
/// estos comandos de señalización. La interfaz solo llama directamente a `rechazar` y `silenciarEntrante`.
@MainActor
protocol ServicioLlamadas: AnyObject, Observable {
    // MARK: Acceso
    /// Si el módulo se muestra (plan de la oficina + permiso del cliente).
    var acceso: AccesoModuloComunicacion { get }
    /// Si puede iniciar llamadas de audio / de video (`PORTAL_ACTIONS.startAudioCall / startVideoCall`).
    var puedeLlamarAudio: Bool { get }
    var puedeLlamarVideo: Bool { get }

    // MARK: Historial
    var llamadas: [LlamadaHistorial] { get }
    var total: Int { get }
    var cargando: Bool { get }
    var cargandoMas: Bool { get }
    /// Texto del error de la última carga; nil si fue bien.
    var errorCarga: String? { get }
    /// Filtros de la última carga.
    var soloGrabadas: Bool { get }
    var busqueda: String { get }

    // MARK: Para la raíz de la app
    /// Llamadas perdidas desde la última vez que se abrió la pantalla.
    var perdidasSinVer: Int { get }
    /// La llamada que está sonando ahora; nil = ninguna.
    var entrante: LlamadaEntrante? { get }
    /// Último `call.state_changed` recibido (para un futuro `ProveedorMedios`).
    var ultimoEstado: EstadoLlamadaSenal? { get }
    /// El preparador asignado (a quien llama "Llamar a mi oficina"); nil si aún no se cargó o no hay.
    var preparador: ContactoOficina? { get }

    /// Vuelve a consultar el acceso por módulo.
    func refrescarAcceso() async
    /// Primera página con esos filtros (`GET /communication/calls`).
    func cargar(soloGrabadas: Bool, busqueda: String) async
    /// Página siguiente con los mismos filtros.
    func cargarMas() async
    /// Una llamada propia por id (`GET /communication/calls/{id}`).
    func llamada(id: String) async throws -> LlamadaHistorial
    /// Grabación de una llamada (`GET /communication/calls/{id}/recording`). 403 = la oficina no la comparte.
    func grabacion(idLlamada: String) async throws -> DetalleGrabacion
    /// Filas de la transcripción de una grabación.
    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion]
    /// Carga el preparador asignado (`GET /communication/directory/my-office`).
    func cargarPreparador() async
    /// Recalcula las perdidas sin ver (lo llama la raíz al entrar y al volver a primer plano).
    func refrescarPerdidas() async
    /// La persona abrió la pantalla de llamadas: las perdidas quedan vistas.
    func marcarPerdidasVistas()

    // MARK: Señalización
    /// `call.initiate`. Solo para un `ProveedorMedios`: hace sonar el teléfono de la oficina.
    func iniciar(a idUsuario: String, tipo: TipoLlamada, idConversacion: String?) async throws -> LlamadaIniciada
    /// `call.accept`. Solo para un `ProveedorMedios`.
    func aceptar(idLlamada: String) async throws
    /// `call.reject`: rechaza la llamada entrante de verdad.
    func rechazar(idLlamada: String) async throws
    /// `call.cancel`: cancela una llamada saliente que aún suena.
    func cancelar(idLlamada: String) async throws
    /// `call.end`: cuelga una llamada en curso.
    func terminar(idLlamada: String) async throws
    /// Deja de mostrar la llamada entrante en este iPhone sin rechazarla (sigue sonando en el portal web).
    func silenciarEntrante()
    /// Muestra una llamada que suena y llegó por push, sin el evento del socket.
    func presentar(_ llamada: LlamadaHistorial)
}

extension ServicioLlamadas {
    var hayMas: Bool { llamadas.count < total }
    var puedeLlamar: Bool { puedeLlamarAudio || puedeLlamarVideo }
    var grupos: [GrupoLlamadasDia] { GrupoLlamadasDia.agrupar(llamadas) }
}

/// Llamadas contra la API y el socket compartido.
@MainActor @Observable
final class ServicioLlamadasAPI: ServicioLlamadas {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var puedeLlamarAudio = true
    private(set) var puedeLlamarVideo = true
    private(set) var llamadas: [LlamadaHistorial] = []
    private(set) var total = 0
    private(set) var cargando = false
    private(set) var cargandoMas = false
    private(set) var errorCarga: String?
    private(set) var soloGrabadas = false
    private(set) var busqueda = ""
    private(set) var perdidasSinVer = 0
    private(set) var entrante: LlamadaEntrante?
    private(set) var ultimoEstado: EstadoLlamadaSenal?
    private(set) var preparador: ContactoOficina?

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var pagina = 1
    @ObservationIgnored private var solicitud = 0
    @ObservationIgnored private var silenciadas: Set<String> = []
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []

    private static let base = "/communication"
    private static let tamanoPagina = 20

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        escuchar()
    }

    // MARK: Acceso

    func refrescarAcceso() async {
        guard let datos = await AccesoComunicaciones.cargar(api: api) else { return }
        acceso = datos.estado(.llamadas)
        puedeLlamarAudio = datos.estado(.llamarAudio).estaDisponible
        puedeLlamarVideo = datos.estado(.llamarVideo).estaDisponible
    }

    // MARK: Historial

    private func pedirPagina(_ pagina: Int, tamano: Int, soloGrabadas: Bool, busqueda: String) async throws -> PaginaComunicacion<LlamadaHistorial> {
        var consulta = ["page": String(pagina), "size": String(tamano)]
        if soloGrabadas { consulta["recorded"] = "true" }
        let q = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { consulta["q"] = q }
        return try await api.pedir(.get, Self.base + "/calls", consulta: consulta)
    }

    func cargar(soloGrabadas: Bool, busqueda: String) async {
        let texto = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        self.soloGrabadas = soloGrabadas
        self.busqueda = texto
        solicitud += 1
        let mia = solicitud
        let cuenta = sesion.identidad
        cargando = true
        errorCarga = nil
        defer { if mia == solicitud { cargando = false } }
        do {
            let respuesta = try await pedirPagina(1, tamano: Self.tamanoPagina, soloGrabadas: soloGrabadas, busqueda: texto)
            guard mia == solicitud, sesion.identidad == cuenta else { return }
            pagina = 1
            llamadas = respuesta.items
            total = respuesta.totalCount ?? respuesta.items.count
            if !soloGrabadas, texto.isEmpty { contarPerdidas(respuesta.items) }
        } catch is CancellationError {
        } catch {
            guard mia == solicitud else { return }
            errorCarga = MensajesError.general(error, porDefecto: "No pudimos cargar tus llamadas.")
        }
    }

    func cargarMas() async {
        guard !cargandoMas, !cargando, hayMas else { return }
        let mia = solicitud
        cargandoMas = true
        defer { cargandoMas = false }
        guard let respuesta = try? await pedirPagina(pagina + 1, tamano: Self.tamanoPagina, soloGrabadas: soloGrabadas, busqueda: busqueda),
              mia == solicitud else { return }
        pagina += 1
        let vistas = Set(llamadas.map(\.id))
        llamadas += respuesta.items.filter { !vistas.contains($0.id) }
        total = respuesta.totalCount ?? llamadas.count
        // Una página vacía corta la paginación aunque el total diga otra cosa
        if respuesta.items.isEmpty { total = llamadas.count }
    }

    func llamada(id: String) async throws -> LlamadaHistorial {
        try await api.pedir(.get, Self.base + "/calls/\(Self.segmento(id))")
    }

    func grabacion(idLlamada: String) async throws -> DetalleGrabacion {
        try await api.pedir(.get, Self.base + "/calls/\(Self.segmento(idLlamada))/recording")
    }

    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion] {
        guard let transcripcion = grabacion.transcript else { return [] }
        return try await LectorTranscripcion.descargar(transcripcion)
    }

    func cargarPreparador() async {
        let cuenta = sesion.identidad
        guard let contactos: [ContactoOficina] = try? await api.pedir(.get, Self.base + "/directory/my-office"),
              sesion.identidad == cuenta else { return }
        preparador = contactos.first(where: \.esPreparadorPrincipal) ?? contactos.first
    }

    // MARK: Perdidas

    private var clavePerdidas: String { "llamadas.perdidasVistas.\(sesion.identidad ?? "sinCuenta")" }
    private var perdidasVistasHasta: Date {
        Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: clavePerdidas))
    }

    private func contarPerdidas(_ recientes: [LlamadaHistorial]) {
        let desde = perdidasVistasHasta
        perdidasSinVer = recientes.filter { $0.perdida && $0.ringingAtUtc > desde }.count
    }

    func refrescarPerdidas() async {
        let cuenta = sesion.identidad
        guard let respuesta = try? await pedirPagina(1, tamano: Self.tamanoPagina, soloGrabadas: false, busqueda: ""),
              sesion.identidad == cuenta else { return }
        contarPerdidas(respuesta.items)
    }

    func marcarPerdidasVistas() {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: clavePerdidas)
        perdidasSinVer = 0
    }

    // MARK: Señalización

    private struct ComandoLlamada: Encodable {
        var clientKey: String
        var callId: String?
        var calleeUserId: String?
        var kind: String?
        var conversationId: String?
    }

    private func comando(_ evento: String, idLlamada: String) async throws {
        try await tiempoReal.comando(evento, ComandoLlamada(clientKey: tiempoReal.nuevaClave(), callId: idLlamada))
    }

    func iniciar(a idUsuario: String, tipo: TipoLlamada, idConversacion: String?) async throws -> LlamadaIniciada {
        try await tiempoReal.comando("call.initiate", ComandoLlamada(clientKey: tiempoReal.nuevaClave(), calleeUserId: idUsuario,
                                                                     kind: tipo.rawValue, conversationId: idConversacion))
    }

    func aceptar(idLlamada: String) async throws {
        try await comando("call.accept", idLlamada: idLlamada)
        if entrante?.callId == idLlamada { entrante = nil }
    }

    func rechazar(idLlamada: String) async throws {
        try await comando("call.reject", idLlamada: idLlamada)
        if entrante?.callId == idLlamada { entrante = nil }
    }

    func cancelar(idLlamada: String) async throws { try await comando("call.cancel", idLlamada: idLlamada) }
    func terminar(idLlamada: String) async throws { try await comando("call.end", idLlamada: idLlamada) }

    func silenciarEntrante() {
        if let id = entrante?.callId { silenciadas.insert(id) }
        entrante = nil
    }

    func presentar(_ llamada: LlamadaHistorial) {
        guard llamada.status == "Ringing", llamada.entrante,
              let quien = llamada.callerUserId ?? llamada.counterpart?.userId else { return }
        recibir(LlamadaEntrante(callId: llamada.id, kind: llamada.kind, callerUserId: quien,
                                callerDisplayName: llamada.counterpart?.displayName, callerAvatarFileId: nil,
                                conversationId: llamada.conversationId, ringingAtUtc: llamada.ringingAtUtc))
    }

    // MARK: Tiempo real

    private func escuchar() {
        let entrantes = tiempoReal.suscribir("call.incoming", como: LlamadaEntrante.self)
        let estados = tiempoReal.suscribir("call.state_changed", como: EstadoLlamadaSenal.self)
        let conexiones = tiempoReal.conexiones()
        let cuentas = tiempoReal.cambiosDeCuenta()
        escuchas = [
            Task { [weak self] in
                for await llamada in entrantes { self?.recibir(llamada) }
            },
            Task { [weak self] in
                for await estado in estados { self?.recibir(estado) }
            },
            Task { [weak self] in
                for await esReconexion in conexiones where esReconexion { await self?.trasReconectar() }
            },
            Task { [weak self] in
                for await _ in cuentas { self?.limpiar() }
            },
        ]
    }

    private func recibir(_ llamada: LlamadaEntrante) {
        // Una sola a la vez: la segunda la resuelve el servidor (ocupado) o el portal web
        guard entrante == nil, !silenciadas.contains(llamada.callId) else { return }
        entrante = llamada
    }

    private func recibir(_ estado: EstadoLlamadaSenal) {
        ultimoEstado = estado
        guard let actual = entrante, actual.callId == estado.callId, !estado.sonando else {
            if estado.terminada { silenciadas.remove(estado.callId) }
            return
        }
        entrante = nil
        if estado.status == "MissedCall" { perdidasSinVer += 1 }
    }

    /// El servidor no reenvía lo perdido: si la llamada que se mostraba ya no suena, se retira.
    private func trasReconectar() async {
        if let actual = entrante {
            let vigente = try? await llamada(id: actual.callId)
            // Sin respuesta del servidor no se sabe: sigue sonando
            if entrante?.callId == actual.callId, let vigente, vigente.status != "Ringing" { entrante = nil }
        }
        await refrescarPerdidas()
    }

    private func limpiar() {
        solicitud += 1
        llamadas = []
        total = 0
        errorCarga = nil
        entrante = nil
        ultimoEstado = nil
        preparador = nil
        perdidasSinVer = 0
        silenciadas = []
        acceso = .disponible
        puedeLlamarAudio = true
        puedeLlamarVideo = true
    }

    static func segmento(_ texto: String) -> String {
        texto.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? texto
    }
}
