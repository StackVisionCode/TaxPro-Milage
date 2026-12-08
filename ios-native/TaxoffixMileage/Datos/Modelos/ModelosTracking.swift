import Foundation

/// Estado del recorrido en curso (`TrackingState`). Se guarda con el mismo JSON que la app híbrida.
/// `startTime` y `lastUpdate` en ms desde 1970, `elapsedTime` en segundos, `currentDistance` en millas, `currentSpeed` en mph.
struct EstadoTracking: Codable, Equatable {
    var vehicleId: String? = nil
    var tripId: String? = nil
    var purpose: PropositoViaje? = nil
    var isTracking = false
    var isPaused = false
    var currentPosition: PuntoGPS? = nil
    var routePoints: [PuntoGPS] = []
    var startTime: Double? = nil
    var elapsedTime: Int = 0
    var currentDistance: Double = 0
    var currentSpeed: Double = 0
    var lastUpdate: Double? = nil
    /// Tras una pausa, lo que se movió el teléfono hasta el siguiente punto no cuenta (igual que en el servidor).
    var resumed: Bool? = nil

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vehicleId = try c.decodeIfPresent(String.self, forKey: .vehicleId)
        tripId = try c.decodeIfPresent(String.self, forKey: .tripId)
        purpose = try c.decodeIfPresent(PropositoViaje.self, forKey: .purpose)
        isTracking = try c.decodeIfPresent(Bool.self, forKey: .isTracking) ?? false
        isPaused = try c.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        currentPosition = try c.decodeIfPresent(PuntoGPS.self, forKey: .currentPosition)
        routePoints = try c.decodeIfPresent([PuntoGPS].self, forKey: .routePoints) ?? []
        startTime = try c.decodeIfPresent(Double.self, forKey: .startTime)
        elapsedTime = Int(try c.decodeIfPresent(Double.self, forKey: .elapsedTime) ?? 0)
        currentDistance = try c.decodeIfPresent(Double.self, forKey: .currentDistance) ?? 0
        currentSpeed = try c.decodeIfPresent(Double.self, forKey: .currentSpeed) ?? 0
        lastUpdate = try c.decodeIfPresent(Double.self, forKey: .lastUpdate)
        resumed = try c.decodeIfPresent(Bool.self, forKey: .resumed)
    }

    var fechaInicio: Date? { startTime.map(FechasAPI.fecha(ms:)) }
    /// Tracking activo y sin pausar.
    var registrando: Bool { isTracking && !isPaused }

    /// Agrega el punto a la ruta si es un avance real.
    mutating func avanzar(_ punto: PuntoGPS) -> Bool {
        guard let ultimo = routePoints.last, RutaViaje.esAvance(desde: ultimo, hasta: punto) else { return false }
        routePoints.append(punto)
        if resumed != true { currentDistance += Distancias.millas(ultimo, punto) }
        resumed = false
        return true
    }
}

/// Preferencias de tracking (`TrackingSettings`).
struct AjustesTracking: Codable, Equatable {
    var autoStopEnabled = true
    var autoStopTimeout = 5
    var defaultPurpose: PropositoViaje = .negocios
    var showNotifications = true
    var keepScreenOn = false
    var highAccuracyMode = true
    var drivingDetectionEnabled = true
}

/// Permiso de ubicación.
enum PermisoUbicacion: Equatable {
    case sinDecidir, denegado, enUso, siempre
    var concedido: Bool { self == .enUso || self == .siempre }
}

// DTOs del formato antiguo de tracking (`TripPayloadDto` y compañía). El backend /mobile ya no los recibe:
// el avance del recorrido viaja por la cola (`ColaViajes`). Se conservan por paridad con `interfaces.ts`.

struct PuntoGeoDto: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var timestamp: Double
}

struct CargaViajeDto: Codable, Equatable {
    var tripId: String
    var customerId: String
    var companyId: String
    var vehicleId: String
    var purpose: String
    var isTracking: Bool
    var isPaused: Bool
    var routePoints: [PuntoGeoDto]
    var currentPosition: PuntoGeoDto?
    var startTime: Double
    var lastUpdate: Double
    var elapsedTime: Double
    var currentDistance: Double
    var currentSpeed: Double
}

struct CargaTrackingDto: Codable, Equatable {
    var isTracking: Bool
    var isPaused: Bool
    var routePoints: [PuntoGeoDto]
    var currentPosition: PuntoGeoDto?
    var startTime: Double
    var lastUpdate: Double
    var elapsedTime: Double
    var currentDistance: Double
    var currentSpeed: Double
}

struct EstadisticasViajeDto: Codable, Equatable {
    var distanceMiles: Double
    var distanceKm: Double
    var durationSeconds: Double
    var totalPoints: Int
}
