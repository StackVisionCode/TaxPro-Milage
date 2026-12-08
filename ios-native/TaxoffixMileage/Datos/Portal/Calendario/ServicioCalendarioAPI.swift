import Foundation
import Observation

/// Calendario contra la API real (`CalendarService` del portal web: `/calendar/portal`). El cliente sale del
/// token: nunca viaja su id. Suma las reuniones de Communication y los pendientes con fecha de Tasks.
@MainActor @Observable
final class ServicioCalendarioAPI: ServicioCalendario {
    private enum Rutas {
        static let citas = "/calendar/portal/appointments"
        static let busqueda = "/calendar/portal/appointments/search"
        static let opciones = "/calendar/portal/booking/options"
        static let huecos = "/calendar/portal/booking/slots"
        static let reservas = "/calendar/portal/bookings"
        static let acceso = "/auth/me/access"
        static let perfilOficina = "/tenants/current/client-profile"
        static let reuniones = "/communication/meetings"
        static let pedidos = "/tasks/portal/client-requests"
        static let formularios = "/tasks/portal/forms"

        static func cita(_ id: String, _ accion: String? = nil) -> String {
            var permitidos = CharacterSet.urlPathAllowed
            permitidos.remove(charactersIn: "/")
            let seguro = id.addingPercentEncoding(withAllowedCharacters: permitidos) ?? id
            return "\(citas)/\(seguro)" + (accion.map { "/\($0)" } ?? "")
        }
    }

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente

    private(set) var accesoListo = false
    private(set) var zonaHoraria = FechasCalendario.zonaPorDefecto
    private(set) var citas: [CitaPortal] = []
    private(set) var cargando = false
    private(set) var opcionesReserva: OpcionesReserva?
    private(set) var urlReservaDeLaOficina: URL?
    private(set) var proximo: ProximoEvento?
    private(set) var hayAlgoHoy = false

    private var acceso = AccesoPortal.desconocido
    private var reuniones: [ReunionCalendario] = []
    private var pedidos: [PendienteConFecha] = []
    private var formularios: [PendienteConFecha] = []

    @ObservationIgnored private var identidadPreparada: String?
    @ObservationIgnored private var zonaConfirmada = false
    @ObservationIgnored private var preparacion: Task<Void, Never>?
    @ObservationIgnored private var fuentesCargadas: Date?
    @ObservationIgnored private var generacion = 0

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        // Otra cuenta (o cierre de sesión): nada de la anterior puede quedar a la vista. Una renovación
        // del token no cambia la identidad y no borra nada.
        sesion.alCambiar { [weak self] _ in
            guard let self, self.sesion.identidad != self.identidadPreparada else { return }
            self.reiniciar()
        }
    }

    // MARK: Derivados

    var disponibilidad: DisponibilidadModulo { acceso.estado(.calendario) }
    var puedeReservar: Bool { acceso.puede(.reservarCita) }
    var puedeUsarReuniones: Bool { acceso.puede(.reuniones) }
    var entradas: [EntradaCalendario] {
        LogicaCalendario.construirEntradas(citas: citas, reuniones: puedeUsarReuniones ? reuniones : [],
                                           pedidos: pedidos, formularios: formularios)
    }

    private func reiniciar() {
        preparacion?.cancel()
        preparacion = nil
        identidadPreparada = nil
        zonaConfirmada = false
        fuentesCargadas = nil
        generacion += 1
        accesoListo = false
        acceso = .desconocido
        zonaHoraria = FechasCalendario.zonaPorDefecto
        citas = []; reuniones = []; pedidos = []; formularios = []
        opcionesReserva = nil
        urlReservaDeLaOficina = nil
        proximo = nil
        hayAlgoHoy = false
        cargando = false
    }

    // MARK: Acceso y zona

    private struct RespuestaAcceso: Decodable {
        var effectivePermissions: [String]?
        var modules: [String]?
    }

    private struct PerfilOficina: Decodable {
        var timeZoneId: String?
        var bookingUrl: String?
    }

    func preparar() async {
        if accesoListo, zonaConfirmada, identidadPreparada == sesion.identidad { return }
        if let enCurso = preparacion { return await enCurso.value }
        let tarea = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.cargarAcceso()
        }
        preparacion = tarea
        await tarea.value
        if preparacion == tarea { preparacion = nil }
    }

    private func cargarAcceso() async {
        let duenio = sesion.identidad
        async let bootstrap: RespuestaAcceso? = try? api.pedir(.get, Rutas.acceso)
        async let yo: RespuestaYo? = try? api.pedir(.get, Entorno.Rutas.perfil)
        async let oficina: PerfilOficina? = try? api.pedir(.get, Rutas.perfilOficina)
        let (b, y, o) = await (bootstrap, yo, oficina)
        guard sesion.identidad == duenio, !Task.isCancelled else { return }

        // Permisos efectivos del bootstrap; si no contestó, los del perfil de sesión (mismo respaldo que el web).
        let permisos = b?.effectivePermissions ?? y?.permissions
        acceso = AccesoPortal(permisos: permisos.map(Set.init) ?? acceso.permisos,
                              modulos: b?.modules.map(Set.init) ?? acceso.modulos)

        // Zona de negocio: la de la oficina (`tenant.defaultTimeZoneId`). El perfil público de la oficina trae
        // la misma zona y sirve de respaldo si /auth/me no contestó.
        if let zona = [y?.tenant.defaultTimeZoneId, o?.timeZoneId].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            zonaHoraria = FechasCalendario.zonaValida(zona)
            zonaConfirmada = true
        } else if y != nil {
            zonaHoraria = FechasCalendario.zonaPorDefecto
            zonaConfirmada = true
        }
        if let o { urlReservaDeLaOficina = Self.urlExternaSegura(o.bookingUrl) }
        identidadPreparada = duenio
        accesoListo = true
    }

    /// Solo http(s) sin espacios (`safeExternalUrl`).
    private static func urlExternaSegura(_ texto: String?) -> URL? {
        guard let limpio = texto?.trimmingCharacters(in: .whitespacesAndNewlines),
              limpio.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return URL(string: limpio)
    }

    // MARK: Carga

    func cargar(desde: String, hasta: String) async throws {
        await preparar()
        guard disponibilidad.estaDisponible else { citas = []; return }
        generacion += 1
        let turno = generacion
        cargando = true
        defer { if turno == generacion { cargando = false } }

        async let fuentes: Void = cargarFuentes(forzar: false)
        async let opciones: Void = cargarOpcionesSiFaltan()
        let nuevas = try await listar(desde: desde, hasta: hasta)
        _ = await (fuentes, opciones)
        // Una respuesta vieja (la persona ya cambió de semana) no pisa a la nueva.
        guard turno == generacion else { return }
        citas = nuevas
    }

    private func listar(desde: String, hasta: String) async throws -> [CitaPortal] {
        let rango = FechasCalendario.rango(primero: desde, ultimo: hasta, zona: zonaHoraria)
        return try await api.pedir(.get, Rutas.citas, consulta: ["from": rango.from, "to": rango.to])
    }

    /// Reuniones próximas y pendientes con fecha. Cada fuente falla por separado y conserva lo último conocido.
    private func cargarFuentes(forzar: Bool) async {
        if !forzar, let ultima = fuentesCargadas, Date.now.timeIntervalSince(ultima) < 60 { return }
        fuentesCargadas = .now
        let duenio = sesion.identidad
        async let r: [ReunionCalendario]? = puedeUsarReuniones ? try? listarReuniones() : []
        async let p: [PendienteConFecha]? = acceso.tiene("tasks.portal.client_requests")
            ? try? api.pedir(.get, Rutas.pedidos, consulta: ["onlyOpen": "false"]) : []
        async let f: [PendienteConFecha]? = acceso.tiene("tasks.portal.forms")
            ? try? api.pedir(.get, Rutas.formularios, consulta: ["onlyOpen": "false"]) : []
        let (nuevasReuniones, nuevosPedidos, nuevosFormularios) = await (r, p, f)
        guard sesion.identidad == duenio else { return }
        if let nuevasReuniones { reuniones = nuevasReuniones }
        if let nuevosPedidos { pedidos = nuevosPedidos }
        if let nuevosFormularios { formularios = nuevosFormularios }
    }

    /// El backend pagina (`{ items, totalCount, … }`); el portal acepta también un arreglo crudo.
    private struct PaginaReuniones: Decodable {
        var items: [ReunionCalendario]

        init(from decoder: Decoder) throws {
            if let lista = try? decoder.singleValueContainer().decode([ReunionCalendario].self) {
                items = lista
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = try c.decodeIfPresent([ReunionCalendario].self, forKey: .items) ?? []
        }
        private enum CodingKeys: String, CodingKey { case items }
    }

    private func listarReuniones() async throws -> [ReunionCalendario] {
        let pagina: PaginaReuniones = try await api.pedir(.get, Rutas.reuniones, consulta: ["scope": "upcoming"])
        return pagina.items
    }

    private func cargarOpcionesSiFaltan() async {
        guard puedeReservar, opcionesReserva == nil else { return }
        _ = try? await cargarOpcionesReserva()
    }

    func refrescarResumen() async {
        await preparar()
        guard disponibilidad.estaDisponible else { proximo = nil; hayAlgoHoy = false; return }
        let duenio = sesion.identidad
        let zona = zonaHoraria
        let hoy = FechasCalendario.hoy(zona: zona)
        async let fuentes: Void = cargarFuentes(forzar: true)
        let lista = try? await listar(desde: hoy, hasta: FechasCalendario.sumar(hoy, dias: LimitesCalendario.diasDeAgenda - 1))
        await fuentes
        guard sesion.identidad == duenio, let lista else { return }
        let entradas = LogicaCalendario.construirEntradas(citas: lista, reuniones: puedeUsarReuniones ? reuniones : [],
                                                          pedidos: pedidos, formularios: formularios)
        proximo = LogicaCalendario.proximo(entradas, zona: zona)
        hayAlgoHoy = LogicaCalendario.hayAlgoHoy(entradas, zona: zona)
    }

    // MARK: Citas

    func buscar(texto: String, estado: EstadoBusquedaCitas) async throws -> ResultadoBusquedaCitas {
        var consulta = ["status": estado.rawValue, "take": String(LimitesCalendario.resultadosDeBusqueda)]
        // Sin texto, `q` no viaja.
        let q = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { consulta["q"] = q }
        return try await api.pedir(.get, Rutas.busqueda, consulta: consulta)
    }

    func cita(id: String) async throws -> CitaPortal {
        try await api.pedir(.get, Rutas.cita(id))
    }

    @discardableResult
    func responder(_ cita: CitaPortal, con respuesta: RespuestaAsistente) async throws -> CitaPortal {
        try await api.enviar(.post, Rutas.cita(cita.id, "respond"), cuerpo: ["response": respuesta.rawValue])
        var actualizada = cita
        actualizada.myResponse = respuesta.rawValue
        reemplazar(cita, por: actualizada)
        return actualizada
    }

    /// `{ "reason": null }` viaja con la clave, igual que en el portal web.
    private struct CuerpoCancelar: Encodable {
        var reason: String?

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let reason { try c.encode(reason, forKey: .reason) } else { try c.encodeNil(forKey: .reason) }
        }
        private enum CodingKeys: String, CodingKey { case reason }
    }

    @discardableResult
    func cancelar(_ cita: CitaPortal, motivo: String?) async throws -> CitaPortal {
        let limpio = motivo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let razon = limpio.isEmpty ? nil : String(limpio.prefix(LimitesCalendario.largoMaximoDelMotivo))
        try await api.enviar(.post, Rutas.cita(cita.id, "cancel"), cuerpo: CuerpoCancelar(reason: razon))
        var actualizada = cita
        actualizada.status = EstadoCita.cancelada
        actualizada.canCancel = false
        actualizada.canReschedule = false
        reemplazar(cita, por: actualizada)
        Task { await refrescarResumen() }
        return actualizada
    }

    @discardableResult
    func mover(_ cita: CitaPortal, a inicioUtc: String) async throws -> CitaPortal {
        let movida: CitaPortal = try await api.pedir(.post, Rutas.cita(cita.id, "reschedule"), cuerpo: ["startUtc": inicioUtc])
        reemplazar(cita, por: movida)
        Task { await refrescarResumen() }
        return movida
    }

    /// Actualiza la cita en la lista sin volver a pedirla (una serie repite el id: se casa también el inicio).
    private func reemplazar(_ vieja: CitaPortal, por nueva: CitaPortal) {
        citas = citas.map { $0.id == vieja.id && $0.startUtc == vieja.startUtc ? nueva : $0 }
    }

    // MARK: Reserva

    @discardableResult
    func cargarOpcionesReserva() async throws -> OpcionesReserva {
        let opciones: OpcionesReserva = try await api.pedir(.get, Rutas.opciones)
        opcionesReserva = opciones
        return opciones
    }

    func huecos(tipo: String, preparador: String?, desde: String, citaAMover: String?) async throws -> [HuecoReserva] {
        await preparar()
        let ultimo = FechasCalendario.sumar(desde, dias: LimitesCalendario.diasDeHuecos - 1)
        let rango = FechasCalendario.rango(primero: desde, ultimo: ultimo, zona: zonaHoraria)
        var consulta = ["typeId": tipo, "from": rango.from, "to": rango.to]
        // Sin preparador = "Cualquiera disponible": el parámetro se omite.
        if let preparador, !preparador.isEmpty { consulta["preparerUserId"] = preparador }
        if let citaAMover, !citaAMover.isEmpty { consulta["rescheduleAppointmentId"] = citaAMover }
        let respuesta: HuecosReserva = try await api.pedir(.get, Rutas.huecos, consulta: consulta)
        return respuesta.slots
    }

    /// Cuerpo de POST /bookings. Sin preparador la clave `preparerUserId` no viaja.
    private struct CuerpoReserva: Encodable {
        var typeId: String
        var preparerUserId: String?
        var startUtc: String
    }

    func reservar(tipo: String, preparador: String?, inicioUtc: String, claveIdempotencia: String) async throws -> CitaPortal {
        let cuerpo = CuerpoReserva(typeId: tipo, preparerUserId: (preparador?.isEmpty == false) ? preparador : nil,
                                   startUtc: inicioUtc)
        let cita: CitaPortal = try await publicarConClave(Rutas.reservas, cuerpo: cuerpo, clave: claveIdempotencia)
        Task { await refrescarResumen() }
        return cita
    }

    // MARK: POST con `Idempotency-Key`

    private struct CuerpoError: Decodable {
        var code: String?
        var message: String?
        var detail: String?
        var title: String?
    }

    /// `ClienteAPI` no deja añadir cabeceras, y la reserva necesita `Idempotency-Key`. Esta petición repite lo
    /// esencial de `ClienteAPI.ejecutar`: token de acceso, una renovación ante un 401 y el mismo `ErrorAPI`.
    private func publicarConClave<T: Decodable>(_ ruta: String, cuerpo: some Encodable, clave: String) async throws -> T {
        guard let url = URL(string: api.base.absoluteString + ruta) else { throw ErrorApp.mensaje("Ruta inválida.") }
        var solicitud = URLRequest(url: url)
        solicitud.httpMethod = MetodoHTTP.post.rawValue
        solicitud.timeoutInterval = 30
        solicitud.setValue("application/json", forHTTPHeaderField: "Accept")
        solicitud.setValue("application/json", forHTTPHeaderField: "Content-Type")
        solicitud.setValue(clave, forHTTPHeaderField: "Idempotency-Key")
        solicitud.httpBody = try JSONEncoder.api.encode(cuerpo)

        let duenio = sesion.identidad
        var (datos, respuesta) = try await transportar(solicitud, token: sesion.tokenAcceso)
        if respuesta.statusCode == 401, sesion.identidad == duenio, sesion.tokenRenovacion?.isEmpty == false {
            let nuevo = try await api.renovarAcceso()
            guard sesion.identidad == duenio else { throw ErrorApp.cuentaCambio("la reserva") }
            (datos, respuesta) = try await transportar(solicitud, token: nuevo)
        }
        guard (200..<300).contains(respuesta.statusCode) else {
            let error = try? JSONDecoder().decode(CuerpoError.self, from: datos)
            throw ErrorAPI(estado: respuesta.statusCode, codigo: error?.code,
                           mensajeServidor: error?.message ?? error?.detail ?? error?.title)
        }
        do {
            return try JSONDecoder.api.decode(T.self, from: datos)
        } catch {
            throw ErrorApp.mensaje("La respuesta del servidor no se pudo leer.")
        }
    }

    private func transportar(_ solicitud: URLRequest, token: String?) async throws -> (Data, HTTPURLResponse) {
        var s = solicitud
        if let token { s.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (datos, respuesta) = try await URLSession.shared.data(for: s)
            guard let http = respuesta as? HTTPURLResponse else { throw ErrorAPI.sinRespuesta }
            return (datos, http)
        } catch let error as ErrorAPI {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ErrorAPI.sinRespuesta
        }
    }
}
