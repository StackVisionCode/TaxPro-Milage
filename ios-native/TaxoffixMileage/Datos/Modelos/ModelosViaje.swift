import Foundation
import CoreLocation

// Modelos de recorridos. Reflejan `interfaces.ts`; las propiedades llevan el mismo nombre que el JSON de la API.

/// Punto GPS (`GpsPoint`). `timestamp` va en milisegundos desde 1970, `speed` en m/s.
struct PuntoGPS: Codable, Equatable, Hashable {
    var latitude: Double
    var longitude: Double
    var altitude: Double? = nil
    var accuracy: Double? = nil
    var speed: Double? = nil
    var heading: Double? = nil
    var timestamp: Double

    var coordenada: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var fecha: Date { FechasAPI.fecha(ms: timestamp) }
}

/// Estado del recorrido, con los valores que usa la API.
enum EstadoViaje: String, Codable, CaseIterable, Hashable {
    case enCurso = "InProgress"
    case completado = "Completed"
    case pausado = "Paused"
    case cancelado = "Cancelled"

    init(from decoder: Decoder) throws {
        let texto = try decoder.singleValueContainer().decode(String.self)
        self = EstadoViaje.allCases.first { $0.rawValue.caseInsensitiveCompare(texto) == .orderedSame } ?? .completado
    }
    var etiqueta: String {
        switch self {
        case .enCurso: return "En curso"
        case .completado: return "Completado"
        case .pausado: return "Pausado"
        case .cancelado: return "Cancelado"
        }
    }
    var esTerminal: Bool { self == .completado || self == .cancelado }
}

/// Propósito del recorrido, con los valores que usa la API.
enum PropositoViaje: String, Codable, CaseIterable, Hashable, Identifiable {
    case negocios = "business"
    case medico = "medical"
    case mudanza = "moving"
    case personal = "personal"
    case beneficencia = "charity"

    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        let texto = try decoder.singleValueContainer().decode(String.self)
        self = PropositoViaje.allCases.first { $0.rawValue.caseInsensitiveCompare(texto) == .orderedSame } ?? .personal
    }
    /// Etiquetas del detalle de recorrido de la app híbrida.
    var etiqueta: String {
        switch self {
        case .negocios: return "Negocios"
        case .medico: return "Médico"
        case .mudanza: return "Mudanza"
        case .personal: return "Personal"
        case .beneficencia: return "Beneficencia"
        }
    }
    /// Símbolo SF sugerido.
    var simbolo: String {
        switch self {
        case .negocios: return "briefcase.fill"
        case .medico: return "cross.case.fill"
        case .mudanza: return "shippingbox.fill"
        case .personal: return "house.fill"
        case .beneficencia: return "heart.fill"
        }
    }
}

/// Si el servidor ya confirmó el recorrido.
enum EstadoSincronizacion: String, Codable, Hashable {
    case pendiente = "pending"
    case sincronizado = "synced"
}

/// Por qué un recorrido tiene, o no, deducción estimada con la tasa del IRS.
enum EstadoDeduccion: String, Codable, Hashable {
    case calculada = "Calculated"
    case pendiente = "Pending"
    case noDeducible = "NotDeductible"
    case faltaTasa = "RateMissing"
    case cancelado = "Cancelled"

    init(from decoder: Decoder) throws {
        self = EstadoDeduccion(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .pendiente
    }
}

/// Deducción que calcula el servidor (`TripDeduction`). Las fechas llegan como "yyyy-MM-dd".
struct DeduccionViaje: Codable, Equatable, Hashable {
    var status: EstadoDeduccion
    var ratePerMile: Double? = nil
    var amount: Double? = nil
    var effectiveFrom: String? = nil
    var effectiveTo: String? = nil
}

/// Recorrido (`Trip`). La deducción viene del servidor.
struct Viaje: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var clientTripId: String? = nil
    var revision: Int? = nil
    var lastAcceptedPointSequence: Int? = nil
    var estimatedAmount: Double? = nil
    var currency: String? = nil
    var ratePerMile: Double? = nil
    var deduction: DeduccionViaje? = nil
    /// Más del 10 % de la distancia son saltos sin señal; lo decide el servidor.
    var routeIncomplete: Bool? = nil
    var syncState: EstadoSincronizacion? = nil
    var vehicleId: String? = nil
    var vehiclePlate: String? = nil
    var startTime: Date
    var endTime: Date? = nil
    var status: EstadoViaje
    var purpose: PropositoViaje
    var notes: String? = nil
    var startLocation: PuntoGPS
    var endLocation: PuntoGPS? = nil
    var route: [PuntoGPS] = []
    var distanceMiles: Double
    var distanceKm: Double
    var durationSeconds: Double
    var averageSpeedMph: Double? = nil
    var maxSpeedMph: Double? = nil
    var startAddress: String? = nil
    var endAddress: String? = nil
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var syncedAt: Date? = nil

    /// Pendiente de que el servidor lo confirme: no se puede editar ni borrar todavía.
    var pendiente: Bool { syncState == .pendiente }
    /// Lo que diga el servidor; sin sincronizar, la misma regla sobre la ruta guardada.
    var rutaIncompleta: Bool { routeIncomplete ?? RutaViaje.incompleta(route) }
    /// Una máxima menor que la media no es real: el teléfono no informó la velocidad.
    var velocidadMaximaReal: Double? {
        guard let maxima = maxSpeedMph, maxima > 0, maxima >= averageSpeedMph ?? 0 else { return nil }
        return maxima
    }
}

extension Viaje {
    /// Equivale a `tripModel` de `mobile-api.ts`.
    init(movil t: ViajeMovil, ruta: [PuntoGPS] = []) {
        self.init(
            id: t.id, clientTripId: t.clientTripId, revision: t.revision,
            lastAcceptedPointSequence: t.lastAcceptedPointSequence, estimatedAmount: t.estimatedAmount,
            currency: t.currency, ratePerMile: t.ratePerMile, deduction: t.deduction, routeIncomplete: t.routeIncomplete,
            syncState: .sincronizado,
            vehicleId: t.vehicleId, vehiclePlate: t.vehiclePlate, startTime: t.startTime, endTime: t.endTime,
            status: t.status, purpose: t.purpose, notes: t.notes,
            startLocation: ruta.first ?? PuntoGPS(latitude: 0, longitude: 0, timestamp: FechasAPI.ms(t.startTime)),
            endLocation: ruta.last, route: ruta,
            distanceMiles: t.distanceMiles, distanceKm: t.distanceKm, durationSeconds: t.durationSeconds,
            averageSpeedMph: t.averageSpeedMph, maxSpeedMph: t.maxSpeedMph,
            createdAt: t.createdAt, updatedAt: t.updatedAt
        )
    }
}

/// Filtros de GET /mobile/trips (`TripFilters`).
struct FiltrosViaje: Equatable {
    var startDate: Date? = nil
    var endDate: Date? = nil
    var purpose: PropositoViaje? = nil
    var status: EstadoViaje? = nil
    var minDistance: Double? = nil
    var maxDistance: Double? = nil
    /// Con página, se trae solo esa; sin página, se recorren todas.
    var page: Int? = nil
    var limit: Int? = nil
    var sortBy: Orden? = nil
    var sortOrder: Sentido? = nil

    enum Orden: String { case fecha = "date", distancia = "distance", duracion = "duration" }
    enum Sentido: String { case ascendente = "asc", descendente = "desc" }
    init(startDate: Date? = nil, endDate: Date? = nil, purpose: PropositoViaje? = nil, status: EstadoViaje? = nil,
         minDistance: Double? = nil, maxDistance: Double? = nil, page: Int? = nil, limit: Int? = nil,
         sortBy: Orden? = nil, sortOrder: Sentido? = nil) {
        self.startDate = startDate; self.endDate = endDate; self.purpose = purpose; self.status = status
        self.minDistance = minDistance; self.maxDistance = maxDistance; self.page = page; self.limit = limit
        self.sortBy = sortBy; self.sortOrder = sortOrder
    }
}

/// Importe por moneda.
struct ImporteEstimado: Codable, Equatable, Hashable {
    var currency: String
    var amount: Double
}

/// Estadísticas del panel (`UserStatistics`).
struct EstadisticasUsuario: Equatable {
    var totalTrips = 0
    var totalMiles = 0.0
    var totalKilometers = 0.0
    var totalDurationSeconds = 0.0
    /// Suma en dólares de las deducciones calculadas; `tripsWithoutRate` son las que faltan.
    var totalDeductionAmount = 0.0
    var deductionThisMonth = 0.0
    var deductionThisYear = 0.0
    var estimatedAmounts: [ImporteEstimado] = []
    var tripsWithoutRate = 0
    var tripsThisWeek = 0
    var milesThisWeek = 0.0
    var tripsThisMonth = 0
    var milesThisMonth = 0.0
    var tripsThisYear = 0
    var milesThisYear = 0.0
    var averageTripMiles = 0.0
    var averageTripDuration = 0.0
    var averageTripsPerWeek = 0.0
    var milesByPurpose: [PropositoViaje: Double] = [:]
    var timeZone: String? = nil

    func millas(_ proposito: PropositoViaje) -> Double { milesByPurpose[proposito] ?? 0 }
}

/// Millas de un día (`DailyMileage`). `day` llega como "yyyy-MM-dd" en la zona horaria pedida.
struct MillajeDiario: Codable, Equatable, Hashable, Identifiable {
    var day: String
    var miles: Double
    var tripsCount: Int
    var id: String { day }

    /// El día en la zona local, sin pasar por UTC (igual que `formatDayLabel` del panel).
    var fecha: Date? {
        let partes = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard partes.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2]))
    }
}

/// `MonthlyMileage`.
struct MillajeMensual: Codable, Equatable, Hashable {
    var month: String
    var miles: Double
    var trips: Int
    var deduction: Double
}
