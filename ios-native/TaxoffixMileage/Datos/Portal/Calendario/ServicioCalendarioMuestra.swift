import Foundation
import Observation

/// Calendario en memoria con datos de ejemplo (`-uiPreviewData` y vistas previas). Las fechas se calculan
/// respecto de hoy para que la semana visible siempre tenga contenido.
@MainActor @Observable
final class ServicioCalendarioMuestra: ServicioCalendario {
    private(set) var accesoListo = false
    let disponibilidad: DisponibilidadModulo
    let puedeReservar: Bool
    let puedeUsarReuniones = true
    let zonaHoraria = "America/New_York"
    private(set) var citas: [CitaPortal] = []
    private(set) var cargando = false
    private(set) var opcionesReserva: OpcionesReserva?
    let urlReservaDeLaOficina: URL? = nil
    private(set) var proximo: ProximoEvento?
    private(set) var hayAlgoHoy = false

    /// Todas las citas de la muestra; `citas` es el recorte del último rango pedido.
    private var todas: [CitaPortal]
    private var reuniones: [ReunionCalendario]
    private var pedidos: [PendienteConFecha]
    private var formularios: [PendienteConFecha]
    @ObservationIgnored private let opciones: OpcionesReserva
    @ObservationIgnored private var rangoActual: (desde: String, hasta: String)?
    @ObservationIgnored private var reservasPorClave: [String: CitaPortal] = [:]

    private static let marta = PreparadorReservable(userId: "prep-marta", displayName: "Marta Peña")
    private static let luis = PreparadorReservable(userId: "prep-luis", displayName: "Luis Ortega")
    private static let tipos = [
        TipoReservable(id: "tipo-planificacion", name: "Planificación fiscal", durationMinutes: 30, isVirtual: true, colorHex: "#8B5CF6"),
        TipoReservable(id: "tipo-revision", name: "Revisión de declaración", durationMinutes: 45, isVirtual: true, colorHex: "#1466FF"),
        TipoReservable(id: "tipo-firma", name: "Firma de documentos", durationMinutes: 20, isVirtual: false, colorHex: "#0F7A5C"),
        TipoReservable(id: "tipo-consulta", name: "Consulta general", durationMinutes: 60, isVirtual: false, colorHex: "#D97706"),
    ]

    /// - Parameters:
    ///   - disponibilidad: para previsualizar el módulo desactivado (`.noDisponible(.plan)`).
    ///   - reservaAbierta: `false` deja la reserva sin abrir ("Escribe a tu oficina").
    ///   - pideAprobacion: `true` = la reserva es una solicitud que la oficina confirma.
    init(disponibilidad: DisponibilidadModulo = .disponible, reservaAbierta: Bool = true, pideAprobacion: Bool = true) {
        self.disponibilidad = disponibilidad
        self.puedeReservar = true
        opciones = reservaAbierta
            ? OpcionesReserva(enabled: true, reason: nil, types: Self.tipos, preparers: [Self.marta, Self.luis],
                              timeZoneId: "America/New_York", customerChangeCutoffMinutes: 1440,
                              requiresApproval: pideAprobacion, preparerSource: "Assigned")
            : OpcionesReserva(enabled: false, reason: OpcionesReserva.sinPreparador, timeZoneId: "America/New_York")

        let zona = "America/New_York"
        let hoy = FechasCalendario.hoy(zona: zona)
        func iso(_ dias: Int, _ hora: Int, _ minuto: Int = 0) -> String {
            let inicio = FechasCalendario.inicioUTC(FechasCalendario.sumar(hoy, dias: dias), zona: zona)
            return FechasAPI.texto(inicio.addingTimeInterval(Double(hora * 3600 + minuto * 60)))
        }
        func cita(_ id: String, dias: Int, hora: Int, minuto: Int = 0, minutos: Int, titulo: String, tipo: TipoReservable,
                  preparador elegido: PreparadorReservable? = nil, estado: String = EstadoCita.confirmada,
                  respuesta: RespuestaAsistente? = .sinResponder, lugar: String? = nil) -> CitaPortal {
            let preparador = elegido ?? Self.marta
            let confirmada = estado == EstadoCita.confirmada
            let futura = dias > 0 || (dias == 0 && hora >= 0)
            return CitaPortal(
                id: id, startUtc: iso(dias, hora, minuto), endUtc: iso(dias, hora, minuto + minutos), timeZoneId: zona,
                title: titulo, typeName: tipo.name, location: lugar, isVirtual: tipo.isVirtual,
                meetingId: tipo.isVirtual && confirmada ? "reunion-\(id)" : nil,
                preparerDisplayName: preparador.displayName, status: estado, myResponse: respuesta?.rawValue,
                canCancel: estado != EstadoCita.cancelada && futura && dias >= 0,
                canReschedule: confirmada && dias >= 0, typeId: tipo.id, preparerUserId: preparador.userId)
        }
        let t = Self.tipos
        todas = [
            cita("cita-inicial", dias: -6, hora: 14, minutos: 60, titulo: "Consulta inicial", tipo: t[3],
                 respuesta: .aceptada, lugar: "1200 Brickell Ave, Suite 410, Miami, FL"),
            cita("cita-cancelada", dias: -1, hora: 11, minutos: 30, titulo: "Seguimiento de reembolso", tipo: t[0],
                 estado: EstadoCita.cancelada, respuesta: nil),
            cita("cita-revision", dias: 0, hora: 10, minutos: 30, titulo: "Revisión de tu declaración", tipo: t[1]),
            cita("cita-planificacion", dias: 0, hora: 15, minutos: 60, titulo: "Sesión de planificación fiscal", tipo: t[0],
                 estado: EstadoCita.solicitada, respuesta: nil),
            cita("cita-firma", dias: 2, hora: 9, minuto: 30, minutos: 20, titulo: "Firma de documentos", tipo: t[2],
                 preparador: Self.luis, respuesta: .aceptada, lugar: "1200 Brickell Ave, Suite 410, Miami, FL"),
            cita("cita-trimestral", dias: 9, hora: 13, minuto: 30, minutos: 45, titulo: "Impuestos estimados del trimestre",
                 tipo: t[1], respuesta: .quizas),
            cita("cita-cierre", dias: 23, hora: 16, minutos: 30, titulo: "Cierre de año", tipo: t[0], preparador: Self.luis),
        ]
        reuniones = [
            // La sala de la cita de hoy también llega como reunión: el calendario muestra solo la cita.
            ReunionCalendario(id: "reunion-cita-revision", title: "Revisión de tu declaración", status: "Scheduled",
                              scheduledForUtc: iso(0, 10), endsAtUtc: iso(0, 10, 30), scheduledDurationMinutes: 30),
            ReunionCalendario(id: "reunion-seguimiento", title: "Reunión de seguimiento con tu oficina", status: "Scheduled",
                              scheduledForUtc: iso(1, 11), endsAtUtc: iso(1, 11, 45), scheduledDurationMinutes: 45),
        ]
        pedidos = [
            PendienteConFecha(id: "pedido-estados", title: "Estados de cuenta (ene–jun)", status: "Pending",
                              dueAtUtc: iso(0, 23, 59), dueOn: hoy),
            PendienteConFecha(id: "pedido-w2", title: "Formulario W-2 de 2026", status: "Pending",
                              dueAtUtc: iso(5, 23, 59), dueOn: FechasCalendario.sumar(hoy, dias: 5)),
        ]
        formularios = [
            PendienteConFecha(id: "formulario-organizador", title: "Organizador fiscal 2026", status: "Returned",
                              dueAtUtc: iso(3, 23, 59), dueOn: FechasCalendario.sumar(hoy, dias: 3)),
        ]
        if disponibilidad.estaDisponible {
            opcionesReserva = opciones
            recalcularResumen()
        }
        accesoListo = true
    }

    var entradas: [EntradaCalendario] {
        LogicaCalendario.construirEntradas(citas: citas, reuniones: reuniones, pedidos: pedidos, formularios: formularios)
    }

    private func pausa() async { try? await Task.sleep(nanoseconds: 250_000_000) }

    private func recalcularResumen() {
        let entradas = LogicaCalendario.construirEntradas(citas: todas, reuniones: reuniones, pedidos: pedidos,
                                                          formularios: formularios)
        proximo = LogicaCalendario.proximo(entradas, zona: zonaHoraria)
        hayAlgoHoy = LogicaCalendario.hayAlgoHoy(entradas, zona: zonaHoraria)
    }

    private func recortar() {
        guard let rango = rangoActual else { return }
        citas = todas
            .filter { c in
                guard let inicio = c.inicio else { return false }
                let dia = FechasCalendario.claveDia(inicio, zona: zonaHoraria)
                return dia >= rango.desde && dia <= rango.hasta
            }
            .sorted { ($0.inicio ?? .distantPast) < ($1.inicio ?? .distantPast) }
    }

    // MARK: ServicioCalendario

    func preparar() async {}

    func cargar(desde: String, hasta: String) async throws {
        guard disponibilidad.estaDisponible else { return }
        cargando = true
        await pausa()
        rangoActual = (desde, hasta)
        recortar()
        cargando = false
    }

    func refrescarResumen() async {
        guard disponibilidad.estaDisponible else { return }
        recalcularResumen()
    }

    func buscar(texto: String, estado: EstadoBusquedaCitas) async throws -> ResultadoBusquedaCitas {
        await pausa()
        let aguja = texto.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ahora = Date.now
        let coincidencias = todas.filter { c in
            let pasada = c.yaPaso(ahora: ahora)
            switch estado {
            case .todas: if c.cancelada { return false }
            case .proximas: if pasada || c.cancelada { return false }
            case .pasadas: if !pasada || c.cancelada { return false }
            case .pendientes: if !c.pendiente { return false }
            case .canceladas: if !c.cancelada { return false }
            }
            guard !aguja.isEmpty else { return true }
            return c.title.lowercased().contains(aguja) || (c.location ?? "").lowercased().contains(aguja)
        }
        let filas = coincidencias.map { c in
            CitaEncontrada(id: c.id, startUtc: c.startUtc, endUtc: c.endUtc, title: c.title, location: c.location,
                           appointmentTypeId: c.typeId, typeName: c.typeName,
                           colorHex: Self.tipos.first { $0.id == c.typeId }?.colorHex, status: c.status,
                           isUpcoming: !c.yaPaso(ahora: ahora), isVirtual: c.isVirtual)
        }
        // Próximas primero (la más cercana), luego pasadas (la más reciente).
        let proximas = filas.filter(\.isUpcoming).sorted { ($0.inicio ?? .distantPast) < ($1.inicio ?? .distantPast) }
        let pasadas = filas.filter { !$0.isUpcoming }.sorted { ($0.inicio ?? .distantPast) > ($1.inicio ?? .distantPast) }
        return ResultadoBusquedaCitas(items: proximas + pasadas, hasMore: false)
    }

    func cita(id: String) async throws -> CitaPortal {
        await pausa()
        guard let cita = todas.first(where: { $0.id == id }) else {
            throw ErrorAPI(estado: 404, codigo: "Calendar.NotFound")
        }
        return cita
    }

    private func guardar(_ cita: CitaPortal) {
        if let indice = todas.firstIndex(where: { $0.id == cita.id }) { todas[indice] = cita } else { todas.append(cita) }
        recortar()
        recalcularResumen()
    }

    @discardableResult
    func responder(_ cita: CitaPortal, con respuesta: RespuestaAsistente) async throws -> CitaPortal {
        await pausa()
        var actualizada = cita
        actualizada.myResponse = respuesta.rawValue
        guardar(actualizada)
        return actualizada
    }

    @discardableResult
    func cancelar(_ cita: CitaPortal, motivo: String?) async throws -> CitaPortal {
        await pausa()
        var actualizada = cita
        actualizada.status = EstadoCita.cancelada
        actualizada.canCancel = false
        actualizada.canReschedule = false
        guardar(actualizada)
        return actualizada
    }

    @discardableResult
    func mover(_ cita: CitaPortal, a inicioUtc: String) async throws -> CitaPortal {
        await pausa()
        guard let inicio = FechasCalendario.instante(inicioUtc) else { throw ErrorApp.mensaje("Hora inválida.") }
        let duracion = (cita.fin ?? inicio).timeIntervalSince(cita.inicio ?? inicio)
        var movida = cita
        movida.startUtc = inicioUtc
        movida.endUtc = FechasAPI.texto(inicio.addingTimeInterval(max(duracion, 0)))
        guardar(movida)
        return movida
    }

    @discardableResult
    func cargarOpcionesReserva() async throws -> OpcionesReserva {
        await pausa()
        opcionesReserva = opciones
        return opciones
    }

    func huecos(tipo: String, preparador: String?, desde: String, citaAMover: String?) async throws -> [HuecoReserva] {
        await pausa()
        let minutos = Self.tipos.first { $0.id == tipo }?.durationMinutes ?? 30
        let ahora = Date.now
        // Marta atiende por la mañana y la tarde; Luis, tarde y noche. "Cualquiera" = la unión.
        let horasMarta = [(9, 0), (9, 30), (11, 0), (13, 30), (15, 0)]
        let horasLuis = [(13, 30), (15, 0), (16, 30), (18, 0), (18, 30)]
        let horas: [(Int, Int)]
        switch preparador {
        case Self.marta.userId: horas = horasMarta
        case Self.luis.userId: horas = horasLuis
        default: horas = [(9, 0), (9, 30), (11, 0), (13, 30), (15, 0), (16, 30), (18, 0), (18, 30)]
        }
        var resultado: [HuecoReserva] = []
        for (indice, dia) in FechasCalendario.dias(desde: desde, cuantos: LimitesCalendario.diasDeHuecos).enumerated() {
            let semana = FechasCalendario.diaDeLaSemana(dia)
            guard semana != 0, semana != 6 else { continue }   // fin de semana cerrado
            let base = FechasCalendario.inicioUTC(dia, zona: zonaHoraria)
            for (posicion, hora) in horas.enumerated() where (posicion + indice) % 4 != 3 {
                let inicio = base.addingTimeInterval(Double(hora.0 * 3600 + hora.1 * 60))
                guard inicio > ahora else { continue }
                resultado.append(HuecoReserva(startUtc: FechasAPI.texto(inicio),
                                              endUtc: FechasAPI.texto(inicio.addingTimeInterval(Double(minutos * 60)))))
            }
        }
        return resultado
    }

    func reservar(tipo: String, preparador: String?, inicioUtc: String, claveIdempotencia: String) async throws -> CitaPortal {
        await pausa()
        if let repetida = reservasPorClave[claveIdempotencia] { return repetida }
        guard let elegido = Self.tipos.first(where: { $0.id == tipo }),
              let inicio = FechasCalendario.instante(inicioUtc) else {
            throw ErrorAPI(estado: 400, codigo: "Calendar.BookingNotAvailable")
        }
        let persona = [Self.marta, Self.luis].first { $0.userId == preparador } ?? Self.marta
        let solicitud = opciones.pideAprobacion
        let nueva = CitaPortal(
            id: "cita-\(claveIdempotencia.prefix(8))", startUtc: inicioUtc,
            endUtc: FechasAPI.texto(inicio.addingTimeInterval(Double(elegido.durationMinutes * 60))),
            timeZoneId: zonaHoraria, title: elegido.name, typeName: elegido.name,
            location: elegido.isVirtual ? nil : "1200 Brickell Ave, Suite 410, Miami, FL", isVirtual: elegido.isVirtual,
            meetingId: elegido.isVirtual && !solicitud ? "reunion-\(claveIdempotencia.prefix(8))" : nil,
            preparerDisplayName: persona.displayName,
            status: solicitud ? EstadoCita.solicitada : EstadoCita.confirmada,
            myResponse: solicitud ? nil : RespuestaAsistente.aceptada.rawValue, canCancel: true,
            canReschedule: !solicitud, typeId: elegido.id, preparerUserId: persona.userId)
        reservasPorClave[claveIdempotencia] = nueva
        guardar(nueva)
        return nueva
    }
}
