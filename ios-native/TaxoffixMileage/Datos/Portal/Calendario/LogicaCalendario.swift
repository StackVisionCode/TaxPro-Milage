import Foundation

/// Vistas de /client/calendar.
enum VistaCalendario: String, CaseIterable, Identifiable, Hashable {
    case semana, mes, agenda

    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .semana: return "Semana"
        case .mes: return "Mes"
        case .agenda: return "Agenda"
        }
    }
}

/// Huecos de un día del selector de horarios.
struct DiaConHuecos: Equatable, Identifiable {
    var clave: String
    var huecos: [HuecoReserva]
    var id: String { clave }
}

/// Mañana (< 12 h), Tarde (< 17 h) o Noche, en la zona de la oficina.
struct FranjaHorarios: Equatable, Identifiable {
    var titulo: String
    var huecos: [HuecoReserva]
    var id: String { titulo }
}

/// Lógica pura del calendario y de la reserva (`calendar.logic.ts`, `calendar-search.logic.ts`, `slot-picker`).
enum LogicaCalendario {
    // MARK: Vistas

    /// Días visibles de cada vista a partir del día ancla.
    static func diasVisibles(_ vista: VistaCalendario, ancla: String) -> [String] {
        switch vista {
        case .semana: return FechasCalendario.dias(desde: FechasCalendario.inicioDeSemana(ancla), cuantos: 7)
        case .mes: return FechasCalendario.rejillaDelMes(ancla)
        case .agenda: return FechasCalendario.dias(desde: ancla, cuantos: LimitesCalendario.diasDeAgenda)
        }
    }

    /// Ancla siguiente (`direccion` 1) o anterior (−1) según la vista.
    static func moverAncla(_ vista: VistaCalendario, ancla: String, direccion: Int) -> String {
        switch vista {
        case .semana: return FechasCalendario.sumar(ancla, dias: 7 * direccion)
        case .agenda: return FechasCalendario.sumar(ancla, dias: LimitesCalendario.diasDeAgenda * direccion)
        case .mes: return FechasCalendario.moverMes(ancla, meses: direccion)
        }
    }

    // MARK: Entradas

    /// Citas + reuniones de Communication + pendientes con fecha, en orden de inicio. La sala de una cita
    /// virtual también llega como reunión: se muestra solo la cita.
    static func construirEntradas(citas: [CitaPortal], reuniones: [ReunionCalendario],
                                  pedidos: [PendienteConFecha], formularios: [PendienteConFecha]) -> [EntradaCalendario] {
        let enlazadas = Set(citas.filter { !$0.cancelada }.compactMap(\.meetingId))
        var entradas: [EntradaCalendario] = citas.map { cita in
            EntradaCalendario(clave: cita.clave, clase: .cita, idRecurso: cita.id, titulo: cita.title,
                              startUtc: cita.startUtc, endUtc: cita.endUtc, cancelada: cita.cancelada,
                              pendiente: cita.pendiente, cita: cita)
        }
        for reunion in reuniones where !enlazadas.contains(reunion.id) {
            guard reunion.status == "Scheduled" || reunion.status == "Live",
                  let inicio = reunion.scheduledForUtc ?? reunion.startedAtUtc, !inicio.isEmpty else { continue }
            entradas.append(EntradaCalendario(clave: "m:\(reunion.id)", clase: .reunion, idRecurso: reunion.id,
                                              titulo: reunion.title, startUtc: inicio, endUtc: reunion.endsAtUtc,
                                              enVivo: reunion.status == "Live",
                                              minutosProgramados: reunion.scheduledDurationMinutes))
        }
        for pedido in pedidos where pedido.status == "Pending" {
            guard let vence = pedido.dueAtUtc, !vence.isEmpty else { continue }
            entradas.append(EntradaCalendario(clave: "r:\(pedido.id)", clase: .vencimiento, idRecurso: pedido.id,
                                              titulo: pedido.title, startUtc: pedido.dueOn ?? vence, endUtc: nil,
                                              destino: .solicitudes))
        }
        for formulario in formularios where formulario.status == "Pending" || formulario.status == "Returned" {
            guard let vence = formulario.dueAtUtc, !vence.isEmpty else { continue }
            entradas.append(EntradaCalendario(clave: "f:\(formulario.id)", clase: .vencimiento, idRecurso: formulario.id,
                                              titulo: formulario.title, startUtc: formulario.dueOn ?? vence, endUtc: nil,
                                              destino: .formulario(id: formulario.id)))
        }
        // Orden estable por inicio; lo que no tiene fecha legible se descarta.
        return entradas.enumerated()
            .compactMap { indice, entrada in entrada.inicio.map { (indice, $0, entrada) } }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
            .map(\.2)
    }

    /// Día de una entrada. Un vencimiento es una fecha civil: va en su día tal cual, sin pasar por la zona.
    static func claveDia(_ entrada: EntradaCalendario, zona: String) -> String {
        if entrada.clase == .vencimiento { return FechasCalendario.claveCivil(entrada.startUtc) }
        return entrada.inicio.map { FechasCalendario.claveDia($0, zona: zona) } ?? ""
    }

    /// Entradas por día, en orden.
    static func agruparPorDia(_ entradas: [EntradaCalendario], zona: String) -> [String: [EntradaCalendario]] {
        var dias: [String: [EntradaCalendario]] = [:]
        for entrada in entradas { dias[claveDia(entrada, zona: zona), default: []].append(entrada) }
        return dias
    }

    // MARK: Horarios

    /// Huecos repartidos en los días visibles (los que caen fuera se descartan).
    static func huecosPorDia(_ huecos: [HuecoReserva], dias: [String], zona: String) -> [DiaConHuecos] {
        var mapa: [String: [HuecoReserva]] = [:]
        let ordenados = huecos.compactMap { h in h.inicio.map { ($0, h) } }.sorted { $0.0 < $1.0 }
        for (inicio, hueco) in ordenados { mapa[FechasCalendario.claveDia(inicio, zona: zona), default: []].append(hueco) }
        return dias.map { DiaConHuecos(clave: $0, huecos: mapa[$0] ?? []) }
    }

    /// Mañana / Tarde / Noche; las franjas vacías no se devuelven.
    static func franjas(_ huecos: [HuecoReserva], zona: String) -> [FranjaHorarios] {
        var grupos = [FranjaHorarios(titulo: "Mañana", huecos: []), FranjaHorarios(titulo: "Tarde", huecos: []),
                      FranjaHorarios(titulo: "Noche", huecos: [])]
        for hueco in huecos {
            guard let inicio = hueco.inicio else { continue }
            let hora = FechasCalendario.horaDelDia(inicio, zona: zona)
            grupos[hora < 12 ? 0 : hora < 17 ? 1 : 2].huecos.append(hueco)
        }
        return grupos.filter { !$0.huecos.isEmpty }
    }

    /// Mover la cita pide los huecos de su mismo tipo y preparador; sin reserva activa no se mueve en línea.
    static func destinoParaMover(_ cita: CitaPortal, opciones: OpcionesReserva?) -> (typeId: String, preparerUserId: String)? {
        guard opciones?.enabled == true else { return nil }
        return (cita.typeId, cita.preparerUserId)
    }

    // MARK: Búsqueda

    /// Con "Todas" hace falta texto; con otro filtro el chip solo ya alcanza.
    static func puedeBuscar(texto: String, estado: EstadoBusquedaCitas) -> Bool {
        texto.trimmingCharacters(in: .whitespacesAndNewlines).count >= LimitesCalendario.letrasMinimasDeBusqueda
            || estado != .todas
    }

    // MARK: Resumen para el inicio

    /// Instante con el que se ordena una entrada: su inicio, o la medianoche de la oficina si es un vencimiento.
    private static func momento(_ entrada: EntradaCalendario, zona: String) -> Date? {
        if entrada.clase == .vencimiento {
            let clave = FechasCalendario.claveCivil(entrada.startUtc)
            return clave.isEmpty ? nil : FechasCalendario.inicioUTC(clave, zona: zona)
        }
        return entrada.inicio
    }

    /// Sigue vigente: una cita o reunión que no terminó, o un vencimiento de hoy en adelante.
    private static func vigente(_ entrada: EntradaCalendario, zona: String, ahora: Date) -> Bool {
        guard !entrada.cancelada else { return false }
        if entrada.clase == .vencimiento {
            return claveDia(entrada, zona: zona) >= FechasCalendario.hoy(zona: zona, ahora: ahora)
        }
        if entrada.enVivo { return true }
        guard let inicio = entrada.inicio else { return false }
        return (entrada.fin ?? inicio) >= ahora
    }

    /// La próxima entrada vigente (la más cercana).
    static func proximo(_ entradas: [EntradaCalendario], zona: String, ahora: Date = .now) -> ProximoEvento? {
        let formato = FormatoCalendario(zona: zona)
        let hoy = formato.hoy(ahora: ahora)
        let candidata = entradas
            .filter { vigente($0, zona: zona, ahora: ahora) }
            .compactMap { e in momento(e, zona: zona).map { ($0, e) } }
            .min { $0.0 < $1.0 }
        guard let (_, entrada) = candidata else { return nil }
        let dia = claveDia(entrada, zona: zona)
        let esHoy = dia == hoy
        let cuando: String
        if entrada.clase == .vencimiento {
            cuando = "Vence \(formato.vencimientoRelativo(dia, ahora: ahora))"
        } else if entrada.enVivo {
            cuando = "En vivo ahora"
        } else if esHoy {
            cuando = "Hoy, \(formato.hora(entrada.inicio))"
        } else if dia == FechasCalendario.sumar(hoy, dias: 1) {
            cuando = "Mañana, \(formato.hora(entrada.inicio))"
        } else {
            cuando = formato.diaYHora(entrada.inicio)
        }
        return ProximoEvento(entrada: entrada, titulo: entrada.titulo,
                             inicio: entrada.clase == .vencimiento ? nil : entrada.inicio, cuando: cuando, esHoy: esHoy)
    }

    /// Hay alguna entrada vigente en el día de hoy de la oficina.
    static func hayAlgoHoy(_ entradas: [EntradaCalendario], zona: String, ahora: Date = .now) -> Bool {
        let hoy = FechasCalendario.hoy(zona: zona, ahora: ahora)
        return entradas.contains { vigente($0, zona: zona, ahora: ahora) && claveDia($0, zona: zona) == hoy }
    }
}

// MARK: - Acceso (`portal-features.ts` + `PortalAccessStore`)

/// Requisito de una pantalla o de un botón: módulo del plan + permisos.
struct RequisitoPortal: Equatable {
    /// Módulo comercial del plan de la oficina; nil = no depende del plan.
    var modulo: String?
    /// Con cualquiera de estos alcanza. Vacío = basta la sesión.
    var algunoDe: [String] = []
    /// Todos estos, además.
    var todos: [String] = []

    /// Pantalla Calendario: módulo `planner` + `calendar.portal.read`.
    static let calendario = RequisitoPortal(modulo: "planner", algunoDe: ["calendar.portal.read"])
    /// Reservar, cancelar y mover sus citas: `planner` + `calendar.portal.book`.
    static let reservarCita = RequisitoPortal(modulo: "planner", algunoDe: ["calendar.portal.book"])
    /// Reuniones: módulo `meetings` + `communication.meeting.join`.
    static let reuniones = RequisitoPortal(modulo: "meetings", algunoDe: ["communication.meeting.join"])
}

/// Lo que se sabe del acceso del cliente (GET /auth/me/access, con respaldo en los permisos de GET /auth/me).
struct AccesoPortal: Equatable {
    /// Permisos efectivos; nil = todavía no se sabe.
    var permisos: Set<String>?
    /// Módulos del plan; nil = no se conoce el plan (no se esconde nada por un plan desconocido).
    var modulos: Set<String>?

    static let desconocido = AccesoPortal(permisos: nil, modulos: nil)

    func tiene(_ permiso: String) -> Bool { permisos?.contains(permiso) ?? true }

    func moduloActivo(_ modulo: String?) -> Bool {
        guard let modulo, let modulos else { return true }
        return modulos.contains(modulo)
    }

    /// El estado de algo y, si no está, por qué. El plan se mira primero: es la explicación más honesta.
    func estado(_ requisito: RequisitoPortal) -> DisponibilidadModulo {
        guard moduloActivo(requisito.modulo) else { return .noDisponible(.plan) }
        // Sin respuesta del servidor no se bloquea la pantalla: quien autoriza es el backend.
        guard let permisos else { return .disponible }
        let alguno = requisito.algunoDe.isEmpty || requisito.algunoDe.contains { permisos.contains($0) }
        let todos = requisito.todos.allSatisfy { permisos.contains($0) }
        return alguno && todos ? .disponible : .noDisponible(.permiso)
    }

    func puede(_ requisito: RequisitoPortal) -> Bool { estado(requisito).estaDisponible }
}

// MARK: - Errores

/// Textos de los errores de Calendar (`calendarErrorMessage`): los códigos conocidos no usan el mensaje del backend.
enum ErroresCalendario {
    static let horaOcupada = "Calendar.SlotTaken"

    static func codigo(_ error: Error) -> String? { (error as? ErrorAPI)?.codigo }

    static func mensaje(_ error: Error, porDefecto: String = "No se pudo completar la solicitud.") -> String {
        guard let api = error as? ErrorAPI else {
            return (error as? ErrorApp)?.errorDescription ?? porDefecto
        }
        if api.sinConexion { return ErrorAPI.mensajeSinConexion }
        switch api.codigo {
        case horaOcupada: return "Esa hora se acaba de ocupar. Elige otra."
        case "Calendar.ChangeTooLate": return "Falta muy poco para la cita y ya no se puede cambiar en línea. Contacta a la oficina."
        case "Calendar.BookingNotAvailable": return "La reserva no está disponible en este momento."
        case "Calendar.DailyCapReached": return "Llegaste al límite de reservas de hoy. Prueba otro día o contacta a la oficina."
        case "Calendar.RangeTooLong": return "Ese rango es demasiado largo. Elige uno más corto."
        default: return porDefecto
        }
    }

    /// Texto del error de la búsqueda (429 = demasiadas búsquedas seguidas).
    static func mensajeBusqueda(_ error: Error) -> String {
        if let api = error as? ErrorAPI {
            if api.sinConexion { return ErrorAPI.mensajeSinConexion }
            if api.estado == 429 { return "Estás buscando muy rápido. Inténtalo de nuevo en un momento." }
        }
        return "No pudimos buscar tus citas."
    }
}
