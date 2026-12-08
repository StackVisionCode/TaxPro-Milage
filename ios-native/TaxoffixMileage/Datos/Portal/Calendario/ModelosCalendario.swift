import Foundation

// Modelos del calendario del portal (`core/calendar/calendar.model.ts`). Las propiedades llevan el nombre
// exacto del JSON; las fechas viajan como texto ISO y se leen con `FechasCalendario.instante` (sin zona = UTC).

/// Respuesta del cliente a una invitación (enum `AttendeeResponse` de Calendar).
enum RespuestaAsistente: String, Codable, CaseIterable, Hashable {
    case sinResponder = "NeedsAction"
    case aceptada = "Accepted"
    case rechazada = "Declined"
    case quizas = "Tentative"

    /// Las tres que el cliente puede elegir, en el orden del portal: Aceptar / Quizás / Rechazar.
    static let elegibles: [RespuestaAsistente] = [.aceptada, .quizas, .rechazada]

    var titulo: String {
        switch self {
        case .aceptada: return "Aceptar"
        case .quizas: return "Quizás"
        case .rechazada: return "Rechazar"
        case .sinResponder: return "Sin responder"
        }
    }
    var simbolo: String {
        switch self {
        case .aceptada: return "checkmark"
        case .quizas: return "questionmark"
        case .rechazada: return "xmark"
        case .sinResponder: return "circle"
        }
    }
}

/// Estados de una cita. El servidor puede mandar otros: por eso `status` es texto.
enum EstadoCita {
    static let confirmada = "Confirmed"
    static let solicitada = "Requested"
    static let cancelada = "Cancelled"
}

/// Una cita como la ve el cliente (GET /calendar/portal/appointments). Las series llegan expandidas:
/// cada ocurrencia trae `originalStartUtc`. Cancelar y mover los decide el servidor (`canCancel`, `canReschedule`).
struct CitaPortal: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var originalStartUtc: String? = nil
    var startUtc: String
    var endUtc: String
    var timeZoneId: String = ""
    var title: String
    var typeName: String? = nil
    var location: String? = nil
    var isVirtual: Bool = false
    var meetingId: String? = nil
    var preparerDisplayName: String = ""
    /// `Requested`: aparta la hora pero la oficina todavía no la confirmó (sin sala ni recordatorios).
    var status: String = EstadoCita.confirmada
    var myResponse: String? = nil
    var canCancel: Bool = false
    var canReschedule: Bool = false
    /// Para pedir los huecos al mover la cita: mismo tipo y mismo preparador.
    var typeId: String = ""
    var preparerUserId: String = ""

    init(id: String, originalStartUtc: String? = nil, startUtc: String, endUtc: String, timeZoneId: String = "",
         title: String, typeName: String? = nil, location: String? = nil, isVirtual: Bool = false,
         meetingId: String? = nil, preparerDisplayName: String = "", status: String = EstadoCita.confirmada,
         myResponse: String? = nil, canCancel: Bool = false, canReschedule: Bool = false, typeId: String = "",
         preparerUserId: String = "") {
        self.id = id; self.originalStartUtc = originalStartUtc; self.startUtc = startUtc; self.endUtc = endUtc
        self.timeZoneId = timeZoneId; self.title = title; self.typeName = typeName; self.location = location
        self.isVirtual = isVirtual; self.meetingId = meetingId; self.preparerDisplayName = preparerDisplayName
        self.status = status; self.myResponse = myResponse; self.canCancel = canCancel
        self.canReschedule = canReschedule; self.typeId = typeId; self.preparerUserId = preparerUserId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        originalStartUtc = try c.decodeIfPresent(String.self, forKey: .originalStartUtc)
        startUtc = try c.decode(String.self, forKey: .startUtc)
        endUtc = try c.decodeIfPresent(String.self, forKey: .endUtc) ?? startUtc
        timeZoneId = try c.decodeIfPresent(String.self, forKey: .timeZoneId) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        typeName = try c.decodeIfPresent(String.self, forKey: .typeName)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        isVirtual = try c.decodeIfPresent(Bool.self, forKey: .isVirtual) ?? false
        meetingId = try c.decodeIfPresent(String.self, forKey: .meetingId)
        preparerDisplayName = try c.decodeIfPresent(String.self, forKey: .preparerDisplayName) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? EstadoCita.confirmada
        myResponse = try c.decodeIfPresent(String.self, forKey: .myResponse)
        canCancel = try c.decodeIfPresent(Bool.self, forKey: .canCancel) ?? false
        canReschedule = try c.decodeIfPresent(Bool.self, forKey: .canReschedule) ?? false
        typeId = try c.decodeIfPresent(String.self, forKey: .typeId) ?? ""
        preparerUserId = try c.decodeIfPresent(String.self, forKey: .preparerUserId) ?? ""
    }

    /// Única aunque una serie repita el id en cada ocurrencia.
    var clave: String { "a:\(id):\(originalStartUtc ?? startUtc)" }
    var cancelada: Bool { status == EstadoCita.cancelada }
    /// Solicitud que la oficina todavía no confirmó.
    var pendiente: Bool { status == EstadoCita.solicitada }
    var inicio: Date? { FechasCalendario.instante(startUtc) }
    var fin: Date? { FechasCalendario.instante(endUtc) }
    var respuesta: RespuestaAsistente? { myResponse.flatMap(RespuestaAsistente.init(rawValue:)) }
    /// Ya terminó (`Date.parse(endUtc) < Date.now()`).
    func yaPaso(ahora: Date = .now) -> Bool { (fin ?? .distantFuture) < ahora }
}

/// Tipo de cita que el cliente puede reservar.
struct TipoReservable: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var name: String
    var durationMinutes: Int
    var isVirtual: Bool
    var colorHex: String

    init(id: String, name: String, durationMinutes: Int, isVirtual: Bool, colorHex: String) {
        self.id = id; self.name = name; self.durationMinutes = durationMinutes
        self.isVirtual = isVirtual; self.colorHex = colorHex
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        durationMinutes = try c.decodeIfPresent(Int.self, forKey: .durationMinutes) ?? 0
        isVirtual = try c.decodeIfPresent(Bool.self, forKey: .isVirtual) ?? false
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? ""
    }
}

struct PreparadorReservable: Codable, Equatable, Hashable, Identifiable {
    var userId: String
    var displayName: String
    var id: String { userId }
}

/// GET /calendar/portal/booking/options.
struct OpcionesReserva: Codable, Equatable {
    var enabled: Bool
    /// `NotEnabled` | `NoPreparer` | otro | nil.
    var reason: String? = nil
    var types: [TipoReservable] = []
    var preparers: [PreparadorReservable] = []
    var timeZoneId: String? = nil
    var customerChangeCutoffMinutes: Int = 0
    /// La oficina aprueba cada reserva: permite "Cualquiera disponible" y la cita nace `Requested`.
    var requiresApproval: Bool? = nil
    /// De dónde salen los preparadores: sus asignados (`Assigned`), o la oficina (`Office`) si no tiene ninguno.
    var preparerSource: String? = nil

    static let sinPreparador = "NoPreparer"
    static let noActivada = "NotEnabled"

    init(enabled: Bool, reason: String? = nil, types: [TipoReservable] = [], preparers: [PreparadorReservable] = [],
         timeZoneId: String? = nil, customerChangeCutoffMinutes: Int = 0, requiresApproval: Bool? = nil,
         preparerSource: String? = nil) {
        self.enabled = enabled; self.reason = reason; self.types = types; self.preparers = preparers
        self.timeZoneId = timeZoneId; self.customerChangeCutoffMinutes = customerChangeCutoffMinutes
        self.requiresApproval = requiresApproval; self.preparerSource = preparerSource
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        types = try c.decodeIfPresent([TipoReservable].self, forKey: .types) ?? []
        preparers = try c.decodeIfPresent([PreparadorReservable].self, forKey: .preparers) ?? []
        timeZoneId = try c.decodeIfPresent(String.self, forKey: .timeZoneId)
        customerChangeCutoffMinutes = try c.decodeIfPresent(Int.self, forKey: .customerChangeCutoffMinutes) ?? 0
        requiresApproval = try c.decodeIfPresent(Bool.self, forKey: .requiresApproval)
        preparerSource = try c.decodeIfPresent(String.self, forKey: .preparerSource)
    }

    /// Con aprobación la reserva es una solicitud: aparta la hora hasta que la oficina la confirme.
    var pideAprobacion: Bool { requiresApproval == true }
    var preparadoresDeLaOficina: Bool { preparerSource == "Office" }
    var faltaPreparador: Bool { reason == Self.sinPreparador }
    /// El asistente solo arranca con reserva activa, al menos un tipo y al menos un preparador.
    var sePuedeReservar: Bool { enabled && !types.isEmpty && !preparers.isEmpty }
}

/// Hueco libre (GET /calendar/portal/booking/slots).
struct HuecoReserva: Codable, Equatable, Hashable, Identifiable {
    var startUtc: String
    var endUtc: String
    var id: String { startUtc }
    var inicio: Date? { FechasCalendario.instante(startUtc) }
    var fin: Date? { FechasCalendario.instante(endUtc) }
}

struct HuecosReserva: Codable, Equatable {
    var slots: [HuecoReserva] = []
    var timeZoneId: String? = nil

    init(slots: [HuecoReserva] = [], timeZoneId: String? = nil) { self.slots = slots; self.timeZoneId = timeZoneId }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = try c.decodeIfPresent([HuecoReserva].self, forKey: .slots) ?? []
        timeZoneId = try c.decodeIfPresent(String.self, forKey: .timeZoneId)
    }
}

/// Filtro de la búsqueda; `All` excluye las canceladas.
enum EstadoBusquedaCitas: String, Codable, CaseIterable, Hashable, Identifiable {
    case todas = "All"
    case proximas = "Upcoming"
    case pasadas = "Past"
    case pendientes = "Requests"
    case canceladas = "Cancelled"

    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .todas: return "Todas"
        case .proximas: return "Próximas"
        case .pasadas: return "Pasadas"
        case .pendientes: return "Pendientes"
        case .canceladas: return "Canceladas"
        }
    }
}

/// Fila de GET /calendar/portal/appointments/search. En una serie, `startUtc` es su próxima ocurrencia.
struct CitaEncontrada: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var startUtc: String
    var endUtc: String
    var title: String
    var location: String? = nil
    var appointmentTypeId: String? = nil
    var typeName: String? = nil
    var colorHex: String? = nil
    var status: String = EstadoCita.confirmada
    var isUpcoming: Bool = false
    var isVirtual: Bool = false
    var isRecurring: Bool = false
    var organizerUserId: String? = nil
    var customerId: String? = nil

    init(id: String, startUtc: String, endUtc: String, title: String, location: String? = nil,
         appointmentTypeId: String? = nil, typeName: String? = nil, colorHex: String? = nil,
         status: String = EstadoCita.confirmada, isUpcoming: Bool = false, isVirtual: Bool = false,
         isRecurring: Bool = false, organizerUserId: String? = nil, customerId: String? = nil) {
        self.id = id; self.startUtc = startUtc; self.endUtc = endUtc; self.title = title; self.location = location
        self.appointmentTypeId = appointmentTypeId; self.typeName = typeName; self.colorHex = colorHex
        self.status = status; self.isUpcoming = isUpcoming; self.isVirtual = isVirtual
        self.isRecurring = isRecurring; self.organizerUserId = organizerUserId; self.customerId = customerId
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startUtc = try c.decode(String.self, forKey: .startUtc)
        endUtc = try c.decodeIfPresent(String.self, forKey: .endUtc) ?? startUtc
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        location = try c.decodeIfPresent(String.self, forKey: .location)
        appointmentTypeId = try c.decodeIfPresent(String.self, forKey: .appointmentTypeId)
        typeName = try c.decodeIfPresent(String.self, forKey: .typeName)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? EstadoCita.confirmada
        isUpcoming = try c.decodeIfPresent(Bool.self, forKey: .isUpcoming) ?? false
        isVirtual = try c.decodeIfPresent(Bool.self, forKey: .isVirtual) ?? false
        isRecurring = try c.decodeIfPresent(Bool.self, forKey: .isRecurring) ?? false
        organizerUserId = try c.decodeIfPresent(String.self, forKey: .organizerUserId)
        customerId = try c.decodeIfPresent(String.self, forKey: .customerId)
    }

    var cancelada: Bool { status == EstadoCita.cancelada }
    var pendiente: Bool { status == EstadoCita.solicitada }
    var inicio: Date? { FechasCalendario.instante(startUtc) }
}

/// Ya viene ordenada: próximas primero (la más cercana), luego pasadas (la más reciente).
struct ResultadoBusquedaCitas: Codable, Equatable {
    var items: [CitaEncontrada] = []
    var hasMore: Bool = false

    init(items: [CitaEncontrada] = [], hasMore: Bool = false) { self.items = items; self.hasMore = hasMore }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([CitaEncontrada].self, forKey: .items) ?? []
        hasMore = try c.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
    }

    /// Próximas y pasadas, sin reordenar: el servidor ya las ordena.
    var proximas: [CitaEncontrada] { items.filter(\.isUpcoming) }
    var pasadas: [CitaEncontrada] { items.filter { !$0.isUpcoming } }
}

/// Límites que impone el backend.
enum LimitesCalendario {
    static let diasMaximosDeLista = 62
    static let diasMaximosDeHuecos = 14
    static let letrasMinimasDeBusqueda = 2
    static let resultadosDeBusqueda = 20
    /// Días que cubre la vista Agenda.
    static let diasDeAgenda = 30
    /// Días que muestra el selector de horarios.
    static let diasDeHuecos = 7
    static let largoMaximoDelMotivo = 500
}

// MARK: - Fuentes que el calendario suma (solo los campos que usa)

/// Reunión de Communication (GET /communication/meetings?scope=upcoming, `MeetingListItem`).
struct ReunionCalendario: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var title: String
    var status: String
    var scheduledForUtc: String? = nil
    var startedAtUtc: String? = nil
    var endsAtUtc: String? = nil
    var scheduledDurationMinutes: Int? = nil

    init(id: String, title: String, status: String, scheduledForUtc: String? = nil, startedAtUtc: String? = nil,
         endsAtUtc: String? = nil, scheduledDurationMinutes: Int? = nil) {
        self.id = id; self.title = title; self.status = status; self.scheduledForUtc = scheduledForUtc
        self.startedAtUtc = startedAtUtc; self.endsAtUtc = endsAtUtc
        self.scheduledDurationMinutes = scheduledDurationMinutes
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
        scheduledForUtc = try c.decodeIfPresent(String.self, forKey: .scheduledForUtc)
        startedAtUtc = try c.decodeIfPresent(String.self, forKey: .startedAtUtc)
        endsAtUtc = try c.decodeIfPresent(String.self, forKey: .endsAtUtc)
        scheduledDurationMinutes = try c.decodeIfPresent(Int.self, forKey: .scheduledDurationMinutes)
    }
}

/// Pendiente con fecha: un pedido de documentos (GET /tasks/portal/client-requests) o un formulario
/// (GET /tasks/portal/forms). `dueOn` es la fecha civil; `dueAtUtc` el instante de antes.
struct PendienteConFecha: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var title: String
    var status: String
    var dueAtUtc: String? = nil
    var dueOn: String? = nil

    init(id: String, title: String, status: String, dueAtUtc: String? = nil, dueOn: String? = nil) {
        self.id = id; self.title = title; self.status = status; self.dueAtUtc = dueAtUtc; self.dueOn = dueOn
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
        dueAtUtc = try c.decodeIfPresent(String.self, forKey: .dueAtUtc)
        dueOn = try c.decodeIfPresent(String.self, forKey: .dueOn)
    }
}

// MARK: - Entrada del calendario (cita, reunión o vencimiento)

enum ClaseEntrada: String, Hashable {
    case cita, reunion, vencimiento
}

/// A dónde lleva un vencimiento: la bandeja de pedidos o un formulario concreto.
enum DestinoVencimiento: Hashable {
    case solicitudes
    case formulario(id: String)
}

/// `CalendarEntry` de `calendar.logic.ts`.
struct EntradaCalendario: Equatable, Hashable, Identifiable {
    /// Única aunque una serie repita el id en cada ocurrencia.
    var clave: String
    var clase: ClaseEntrada
    var idRecurso: String
    var titulo: String
    var startUtc: String
    var endUtc: String?
    var cancelada = false
    /// Solicitud que la oficina todavía no confirmó.
    var pendiente = false
    var enVivo = false
    var destino: DestinoVencimiento? = nil
    var cita: CitaPortal? = nil
    /// Duración programada de una reunión sin hora de fin.
    var minutosProgramados: Int? = nil

    var id: String { clave }
    var inicio: Date? { FechasCalendario.instante(startUtc) }
    var fin: Date? { endUtc.flatMap(FechasCalendario.instante) }
    /// Minutos entre inicio y fin; nil en los vencimientos y si no hay fin.
    var minutos: Int? {
        guard clase != .vencimiento else { return nil }
        if let inicio, let fin, fin > inicio { return Int((fin.timeIntervalSince(inicio) / 60).rounded()) }
        return minutosProgramados
    }
}

// MARK: - Acceso al módulo

/// Por qué algo no está disponible (`PortalUnavailableReason`). Decide qué se le dice al cliente.
enum MotivoNoDisponible: String, Hashable {
    /// La oficina no contrató ese módulo.
    case plan
    /// La oficina le quitó ese acceso a este cliente.
    case permiso
}

enum DisponibilidadModulo: Equatable {
    case disponible
    case noDisponible(MotivoNoDisponible)

    var estaDisponible: Bool { self == .disponible }
    /// Texto para la pantalla de "módulo no disponible"; nunca nombra planes ni precios.
    var mensaje: String? {
        switch self {
        case .disponible: return nil
        case .noDisponible(.plan): return "Tu oficina no tiene activado el calendario. Escríbele si necesitas agendar una cita."
        case .noDisponible(.permiso): return "Tu oficina no te ha dado acceso al calendario. Escríbele para pedirlo."
        }
    }
}

/// Lo que la pantalla de inicio enseña del calendario: lo próximo y si hay algo hoy.
struct ProximoEvento: Equatable, Hashable {
    var entrada: EntradaCalendario
    var titulo: String
    /// Inicio de la cita o reunión; en un vencimiento, nil (es un día, no una hora).
    var inicio: Date?
    /// "Hoy, 3:00 p. m." / "mar 24, 11:00 a. m." / "Vence hoy".
    var cuando: String
    var esHoy: Bool
}
