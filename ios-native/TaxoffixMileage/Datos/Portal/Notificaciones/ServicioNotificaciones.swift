import Foundation
import Observation

/// Bandeja de notificaciones de la oficina. Equivale a `notifications-inbox.service.ts` y al estado de
/// `notification-center.component.ts`. Este módulo no depende del plan ni de un permiso (`portal-features.ts`:
/// `notifications` → `module: null`, `anyOf: []`): siempre está disponible con sesión.
///
/// Las notificaciones push (APNs) quedan fuera: esto es la bandeja dentro de la app, por REST y socket.
@MainActor
protocol ServicioNotificaciones: AnyObject, Observable {
    /// Lo cargado bajo el filtro actual, de la más reciente a la más vieja.
    var notificaciones: [Notificacion] { get }
    /// Total sin leer: la insignia de la campana.
    var sinLeer: Int { get }
    /// Total de filas del servidor bajo el filtro actual.
    var total: Int { get }
    var filtro: FiltroNotificaciones { get }
    var cargando: Bool { get }
    var cargandoMas: Bool { get }
    var hayMas: Bool { get }
    var error: String? { get }
    /// Hay una operación en lote o "marcar todo" en curso.
    var operando: Bool { get }

    /// Trae el contador y empieza a escuchar el tiempo real. Para la insignia: llámalo al entrar a la app.
    func iniciar() async
    func refrescarSinLeer() async
    /// Primera página bajo el filtro actual.
    func cargar() async
    /// Página siguiente (se añade al final).
    func cargarMas() async
    func cambiarFiltro(_ filtro: FiltroNotificaciones) async

    /// Marca una como leída (al abrirla). No lanza: si falla se queda sin leer.
    func marcarLeida(_ id: String) async
    func marcarLeidas(_ ids: Set<String>) async throws
    func marcarNoLeidas(_ ids: Set<String>) async throws
    func marcarTodasLeidas() async throws
    func eliminar(_ ids: Set<String>) async throws

    /// Qué avisos quiere recibir la persona (la misma API que el portal).
    func preferencias() async throws -> [PreferenciaAviso]
    func guardar(_ preferencia: PreferenciaAviso, activa: Bool) async throws
}

extension ServicioNotificaciones {
    func notificacion(id: String) -> Notificacion? { notificaciones.first { $0.id == id } }
}

// MARK: - Real

@MainActor @Observable
final class ServicioNotificacionesAPI: ServicioNotificaciones {
    private static let base = "/communication/notifications"
    private static let rutaPreferencias = "/notifications/preferences"
    private static let tamano = 20

    private(set) var notificaciones: [Notificacion] = []
    private(set) var sinLeer = 0
    private(set) var total = 0
    private(set) var filtro: FiltroNotificaciones = .todas
    private(set) var cargando = false
    private(set) var cargandoMas = false
    private(set) var hayMas = false
    private(set) var error: String?
    private(set) var operando = false

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var pagina = 1
    @ObservationIgnored private var listaCargada = false
    @ObservationIgnored private var ultimoCorte = Date.distantPast
    @ObservationIgnored private var duenio: String?
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        duenio = sesion.identidad
        sesion.alCambiar { [weak self] _ in self?.revisarCuenta() }
        escuchar()
    }

    private func revisarCuenta() {
        guard sesion.identidad != duenio else { return }
        duenio = sesion.identidad
        notificaciones = []
        sinLeer = 0
        total = 0
        filtro = .todas
        hayMas = false
        error = nil
        pagina = 1
        listaCargada = false
        ultimoCorte = .distantPast
    }

    func iniciar() async {
        guard sesion.tokenAcceso != nil else { return }
        tiempoReal.conectar()
        await refrescarSinLeer()
    }

    func refrescarSinLeer() async {
        guard sesion.tokenAcceso != nil,
              let r: ContadorNotificaciones = try? await api.pedir(.get, "\(Self.base)/unread-count") else { return }
        aplicar(r)
    }

    /// El contador solo avanza con respuestas más recientes que la última aplicada (`asOfUtc`).
    private func aplicar(_ contador: ContadorNotificaciones) {
        guard let valor = contador.sinLeer else { return }
        aplicarSinLeer(valor, corte: contador.asOfUtc)
    }

    private func aplicarSinLeer(_ valor: Int, corte: Date?) {
        if let corte {
            guard corte > ultimoCorte else { return }
            ultimoCorte = corte
        }
        sinLeer = max(0, valor)
    }

    private func pedirPagina(_ numero: Int) async throws -> PaginaNotificaciones {
        try await api.pedir(.get, Self.base, consulta: [
            "page": String(numero), "size": String(Self.tamano), "unreadOnly": filtro == .sinLeer ? "true" : "false",
        ])
    }

    func cargar() async {
        guard let ambito = sesion.identidad else { return }
        let filtroPedido = filtro
        cargando = true
        defer { cargando = false }
        do {
            let r = try await pedirPagina(1)
            guard sesion.identidad == ambito, filtro == filtroPedido else { return }
            notificaciones = r.items
            pagina = 1
            listaCargada = true
            total = r.total ?? r.items.count
            hayMas = (r.total ?? 0) > 0 ? notificaciones.count < (r.total ?? 0) : r.items.count >= Self.tamano
            error = nil
            if let n = r.unreadCount { aplicarSinLeer(n, corte: r.asOfUtc) }
        } catch is CancellationError {
        } catch {
            guard sesion.identidad == ambito else { return }
            self.error = MensajesError.general(error, porDefecto: "No se pudieron cargar tus notificaciones.")
        }
    }

    func cargarMas() async {
        guard hayMas, !cargandoMas, !cargando else { return }
        let filtroPedido = filtro
        cargandoMas = true
        defer { cargandoMas = false }
        guard let r = try? await pedirPagina(pagina + 1), filtro == filtroPedido else { return }
        pagina += 1
        let conocidas = Set(notificaciones.map(\.id))
        let nuevas = r.items.filter { !conocidas.contains($0.id) }
        notificaciones.append(contentsOf: nuevas)
        total = r.total ?? total
        hayMas = !r.items.isEmpty && ((r.total ?? 0) > 0 ? pagina * Self.tamano < (r.total ?? 0) : r.items.count >= Self.tamano)
        if let n = r.unreadCount { aplicarSinLeer(n, corte: r.asOfUtc) }
    }

    func cambiarFiltro(_ filtro: FiltroNotificaciones) async {
        guard self.filtro != filtro else { return }
        self.filtro = filtro
        notificaciones = []
        hayMas = false
        await cargar()
    }

    // MARK: Acciones

    private struct CargaIds: Encodable { var ids: [String] }
    private struct CargaCorte: Encodable { var upToCreatedAtUtc: String }

    func marcarLeida(_ id: String) async {
        guard let n = notificacion(id: id), !n.leida else { return }
        let ruta = "\(Self.base)/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)/read"
        guard let r: ContadorNotificaciones = try? await api.pedir(.post, ruta, cuerpo: [String: String]()) else { return }
        ponerLeida(id)
        aplicar(r)
    }

    func marcarLeidas(_ ids: Set<String>) async throws {
        try await enLote("mark-many-read", ids) { lista in
            for i in lista.indices where ids.contains(lista[i].id) && lista[i].readAtUtc == nil { lista[i].readAtUtc = .now }
            if self.filtro == .sinLeer { lista.removeAll { ids.contains($0.id) } }
        }
    }

    func marcarNoLeidas(_ ids: Set<String>) async throws {
        try await enLote("mark-many-unread", ids) { lista in
            for i in lista.indices where ids.contains(lista[i].id) { lista[i].readAtUtc = nil }
        }
    }

    func eliminar(_ ids: Set<String>) async throws {
        let antes = total
        total = max(0, total - notificaciones.filter { ids.contains($0.id) }.count)
        do {
            try await enLote("delete-many", ids) { lista in lista.removeAll { ids.contains($0.id) } }
        } catch {
            total = antes
            throw error
        }
    }

    /// Cambio optimista + operación en lote; si falla se deshace y se vuelve a pedir el contador.
    func preferencias() async throws -> [PreferenciaAviso] { try await api.pedir(.get, Self.rutaPreferencias) }

    func guardar(_ preferencia: PreferenciaAviso, activa: Bool) async throws {
        try await api.enviar(.put, Self.rutaPreferencias, cuerpo: ValorJSON.objeto([
            "category": .texto(preferencia.category), "channel": .texto(preferencia.channel), "enabled": .booleano(activa),
        ]))
    }

    private func enLote(_ operacion: String, _ ids: Set<String>, cambio: (inout [Notificacion]) -> Void) async throws {
        guard !ids.isEmpty, !operando else { return }
        operando = true
        defer { operando = false }
        let antes = notificaciones
        cambio(&notificaciones)
        do {
            let r: ContadorNotificaciones = try await api.pedir(.post, "\(Self.base)/\(operacion)", cuerpo: CargaIds(ids: ids.sorted()))
            aplicar(r)
        } catch {
            notificaciones = antes
            await refrescarSinLeer()
            throw error
        }
    }

    func marcarTodasLeidas() async throws {
        guard !operando else { return }
        operando = true
        defer { operando = false }
        let corte = Date.now
        let antes = notificaciones
        ponerLeidasHasta(corte)
        do {
            let r: ContadorNotificaciones = try await api.pedir(.post, "\(Self.base)/read-all",
                                                                cuerpo: CargaCorte(upToCreatedAtUtc: FechasAPI.texto(corte)))
            if let confirmado = r.cutoffUtc { ponerLeidasHasta(confirmado) }
            aplicar(r)
            if filtro == .sinLeer { notificaciones.removeAll(where: \.leida) }
        } catch {
            notificaciones = antes
            await refrescarSinLeer()
            throw error
        }
    }

    private func ponerLeida(_ id: String) {
        guard let i = notificaciones.firstIndex(where: { $0.id == id }), notificaciones[i].readAtUtc == nil else { return }
        notificaciones[i].readAtUtc = .now
    }

    private func ponerLeidasHasta(_ corte: Date) {
        for i in notificaciones.indices where notificaciones[i].readAtUtc == nil && notificaciones[i].createdAtUtc <= corte {
            notificaciones[i].readAtUtc = .now
        }
    }

    // MARK: Tiempo real

    private struct EventoContador: Decodable { var count: Int; var asOfUtc: Date? }
    private struct EventoLeida: Decodable { var notificationId: String }
    private struct EventoTodasLeidas: Decodable { var cutoffUtc: Date }

    private func escuchar() {
        let tiempoReal = self.tiempoReal
        escuchas.append(Task { [weak self] in
            for await evento in tiempoReal.suscribirATodo() {
                guard let self else { return }
                if evento.nombre.hasPrefix("notification.") { self.recibir(evento) }
            }
        })
        escuchas.append(Task { [weak self] in
            for await esReconexion in tiempoReal.conexiones() {
                guard let self else { return }
                // El contador (y la lista, si está cargada) pudo cambiar durante la caída
                if esReconexion {
                    await self.refrescarSinLeer()
                    if self.listaCargada { await self.cargar() }
                }
            }
        })
    }

    private func recibir(_ evento: EventoTiempoReal) {
        switch evento.nombre {
        case "notification.received", "notification.updated":
            // Una fila agrupada ("3 correos nuevos") vuelve arriba con su contador nuevo
            guard let n = evento.leer(Notificacion.self) else { return }
            let nueva = !notificaciones.contains { $0.id == n.id }
            if listaCargada, filtro == .todas || !n.leida {
                notificaciones.removeAll { $0.id == n.id }
                notificaciones.insert(n, at: 0)
                if nueva { total += 1 }
            }
            // Por si el evento del contador no llega
            if evento.nombre == "notification.received", nueva, !n.leida { Task { await self.refrescarSinLeer() } }
        case "notification.unread_count.changed":
            guard let e = evento.leer(EventoContador.self) else { return }
            aplicarSinLeer(e.count, corte: e.asOfUtc)
        case "notification.read.confirmed":
            guard let e = evento.leer(EventoLeida.self) else { return }
            ponerLeida(e.notificationId)
        case "notification.read_all.confirmed":
            guard let e = evento.leer(EventoTodasLeidas.self) else { return }
            ponerLeidasHasta(e.cutoffUtc)
        default:
            break
        }
    }
}

// MARK: - Muestra

@MainActor @Observable
final class ServicioNotificacionesMuestra: ServicioNotificaciones {
    private(set) var notificaciones: [Notificacion] = []
    private(set) var sinLeer = 0
    var total: Int { notificaciones.count }
    private(set) var filtro: FiltroNotificaciones = .todas
    private(set) var cargando = false
    let cargandoMas = false
    let hayMas = false
    private(set) var error: String?
    private(set) var operando = false

    @ObservationIgnored private var todas: [Notificacion] = []
    @ObservationIgnored private var filasPreferencias = [
        PreferenciaAviso(category: "OfficeUpdates", channel: "InApp", enabled: true),
        PreferenciaAviso(category: "Promotions", channel: "InApp", enabled: false),
    ]

    func preferencias() async throws -> [PreferenciaAviso] { filasPreferencias }
    func guardar(_ preferencia: PreferenciaAviso, activa: Bool) async throws {
        if let i = filasPreferencias.firstIndex(where: { $0.id == preferencia.id }) { filasPreferencias[i].enabled = activa }
    }

    init() {
        let ahora = Date.now
        let hace: (Double) -> Date = { ahora.addingTimeInterval(-$0 * 3600) }
        todas = [
            Notificacion(id: "n1", kind: "document_rejected", priority: "Urgent", category: "Documents",
                         resourceType: "client_request", resourceId: "sol-1098", title: "1099-INT no aceptado",
                         body: "La foto está borrosa.", createdAtUtc: hace(1)),
            Notificacion(id: "n2", kind: "message", category: "Communication", resourceType: "conversation",
                         resourceId: "c-marta", title: "Mensaje de Marta Peña", body: "¿Puedes enviarme el 1098?", createdAtUtc: hace(2)),
            Notificacion(id: "n3", kind: "meeting_invitation", category: "Communication",
                         resourceType: "meeting", resourceId: "reu-1", title: "Reunión programada", body: "Vie 20 nov · 10:00 AM",
                         createdAtUtc: hace(3)),
            Notificacion(id: "n4", kind: "document_accepted", category: "Documents", resourceType: "document",
                         resourceId: "doc-licencia", title: "Licencia aceptada", body: "Tu oficina aceptó el documento.",
                         createdAtUtc: hace(26), readAtUtc: hace(20)),
            Notificacion(id: "n5", kind: "call_missed", priority: "High", category: "Communication",
                         title: "Llamada perdida", body: "Marta Peña te llamó.", createdAtUtc: hace(29)),
            Notificacion(id: "n6", kind: "billing.invoice_sent_to_customer", category: "Billing", resourceType: "invoice",
                         title: "Nueva factura", body: "Tu oficina te envió una factura.", createdAtUtc: hace(24 * 9), readAtUtc: hace(24 * 8)),
        ]
        filtrar()
    }

    private func filtrar() {
        notificaciones = filtro == .sinLeer ? todas.filter { !$0.leida } : todas
        sinLeer = todas.filter { !$0.leida }.count
    }

    func iniciar() async {}
    func refrescarSinLeer() async {}
    func cargar() async { filtrar() }
    func cargarMas() async {}

    func cambiarFiltro(_ filtro: FiltroNotificaciones) async {
        self.filtro = filtro
        filtrar()
    }

    func marcarLeida(_ id: String) async {
        if let i = todas.firstIndex(where: { $0.id == id }), todas[i].readAtUtc == nil { todas[i].readAtUtc = .now }
        filtrar()
    }

    func marcarLeidas(_ ids: Set<String>) async throws {
        var lista = todas
        for i in lista.indices where ids.contains(lista[i].id) && lista[i].readAtUtc == nil { lista[i].readAtUtc = .now }
        todas = lista
        filtrar()
    }

    func marcarNoLeidas(_ ids: Set<String>) async throws {
        var lista = todas
        for i in lista.indices where ids.contains(lista[i].id) { lista[i].readAtUtc = nil }
        todas = lista
        filtrar()
    }

    func marcarTodasLeidas() async throws {
        try await marcarLeidas(Set(todas.map(\.id)))
    }

    func eliminar(_ ids: Set<String>) async throws {
        todas.removeAll { ids.contains($0.id) }
        filtrar()
    }
}
