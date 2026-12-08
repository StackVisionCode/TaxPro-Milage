import Foundation

// DTOs de los endpoints /mobile. Reflejan `mobile-api.ts`.

/// Recorrido tal como lo devuelve /mobile/trips (`MobileTrip`).
struct ViajeMovil: Codable, Equatable {
    var id: String
    var clientTripId: String
    var vehicleId: String
    var vehiclePlate: String? = nil
    var status: EstadoViaje
    var purpose: PropositoViaje
    var notes: String? = nil
    var startTime: Date
    var endTime: Date? = nil
    var distanceMeters: Double? = nil
    var distanceMiles: Double = 0
    var distanceKm: Double = 0
    var durationSeconds: Double = 0
    var averageSpeedMph: Double? = nil
    var maxSpeedMph: Double? = nil
    var revision: Int = 0
    var lastAcceptedPointSequence: Int = 0
    var mileageRateId: String? = nil
    var ratePerMile: Double? = nil
    var currency: String? = nil
    var estimatedAmount: Double? = nil
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var replayed: Bool? = nil
    var deduction: DeduccionViaje? = nil
    var routeIncomplete: Bool? = nil
}

extension ViajeMovil {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        clientTripId = try c.decodeIfPresent(String.self, forKey: .clientTripId) ?? id
        vehicleId = try c.decodeIfPresent(String.self, forKey: .vehicleId) ?? ""
        vehiclePlate = try c.decodeIfPresent(String.self, forKey: .vehiclePlate)
        status = try c.decode(EstadoViaje.self, forKey: .status)
        purpose = try c.decodeIfPresent(PropositoViaje.self, forKey: .purpose) ?? .negocios
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        startTime = try c.decode(Date.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        distanceMeters = try c.decodeIfPresent(Double.self, forKey: .distanceMeters)
        distanceMiles = try c.decodeIfPresent(Double.self, forKey: .distanceMiles) ?? 0
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm) ?? 0
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 0
        averageSpeedMph = try c.decodeIfPresent(Double.self, forKey: .averageSpeedMph)
        maxSpeedMph = try c.decodeIfPresent(Double.self, forKey: .maxSpeedMph)
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        lastAcceptedPointSequence = try c.decodeIfPresent(Int.self, forKey: .lastAcceptedPointSequence) ?? 0
        mileageRateId = try c.decodeIfPresent(String.self, forKey: .mileageRateId)
        ratePerMile = try c.decodeIfPresent(Double.self, forKey: .ratePerMile)
        currency = try c.decodeIfPresent(String.self, forKey: .currency)
        estimatedAmount = try c.decodeIfPresent(Double.self, forKey: .estimatedAmount)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        replayed = try c.decodeIfPresent(Bool.self, forKey: .replayed)
        deduction = try c.decodeIfPresent(DeduccionViaje.self, forKey: .deduction)
        routeIncomplete = try c.decodeIfPresent(Bool.self, forKey: .routeIncomplete)
    }
}

/// Punto de la ruta en el servidor (`MobilePoint`).
struct PuntoMovil: Codable, Equatable {
    var sequence: Int
    var observedAt: Date
    var latitude: Double
    var longitude: Double
    var accuracyMeters: Double? = nil
    var speedMetersPerSecond: Double? = nil
    var altitudeMeters: Double? = nil
    var heading: Double? = nil

    /// Equivale a `gpsPoint` de `mobile-api.ts`.
    var puntoGPS: PuntoGPS {
        PuntoGPS(latitude: latitude, longitude: longitude, altitude: altitudeMeters, accuracy: accuracyMeters,
                 speed: speedMetersPerSecond, heading: heading, timestamp: FechasAPI.ms(observedAt))
    }
}

/// Página de un listado (`MobilePage<T>` / `VehiclePage`).
struct PaginaMovil<T: Decodable>: Decodable {
    var items: [T]
    var page: Int
    var size: Int?
    var totalCount: Int?
    var totalPages: Int?
    var hasMore: Bool
}

/// Página de puntos por cursor (`PointPage`).
struct PaginaPuntos: Decodable {
    var items: [PuntoMovil]
    var nextAfter: Int
    var hasMore: Bool
}

/// Tasa del IRS vigente para un propósito (`MileageConfiguration`). Sin tasa: `mileageRate` nil.
struct ConfiguracionMillaje: Codable, Equatable {
    var date: String? = nil
    var purpose: PropositoViaje? = nil
    var distanceUnit: String? = nil
    var rateId: String? = nil
    var mileageRate: Double? = nil
    var currency: String? = nil
    var isConfigured: Bool? = nil
}

struct MillasPorProposito: Codable, Equatable {
    var purpose: PropositoViaje
    var miles: Double
}

/// Respuesta de GET /mobile/statistics (`MobileStatistics`).
struct EstadisticasMovil: Decodable, Equatable {
    var totalTrips: Int?
    var totalMiles: Double?
    var totalKilometers: Double?
    var totalDurationSeconds: Double?
    var tripsThisWeek: Int?
    var milesThisWeek: Double?
    var tripsThisMonth: Int?
    var milesThisMonth: Double?
    var tripsThisYear: Int?
    var milesThisYear: Double?
    var averageTripMiles: Double?
    var averageTripDuration: Double?
    var milesByPurpose: [MillasPorProposito]?
    var estimatedAmounts: [ImporteEstimado]?
    var tripsWithoutRate: Int?
    var deductionThisMonth: Double?
    var deductionThisYear: Double?
    var timeZone: String?
}
