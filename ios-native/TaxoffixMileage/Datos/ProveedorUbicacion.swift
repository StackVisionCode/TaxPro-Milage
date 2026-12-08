import CoreLocation
import Foundation

/// Envoltura de CoreLocation: permisos, posición única y seguimiento continuo (también en segundo plano).
@MainActor
final class ProveedorUbicacion: NSObject, CLLocationManagerDelegate {
    private let gestor = CLLocationManager()
    private var esperasPermiso: [CheckedContinuation<CLAuthorizationStatus, Never>] = []
    private var esperasPosicion: [UUID: CheckedContinuation<CLLocation?, Never>] = [:]
    private var siguiendo = false
    /// Cada posición nueva mientras se sigue.
    var alRecibir: ((CLLocation) -> Void)?
    /// Cambio del permiso.
    var alCambiarPermiso: ((PermisoUbicacion) -> Void)?

    override init() {
        super.init()
        gestor.delegate = self
        gestor.desiredAccuracy = kCLLocationAccuracyBest
        gestor.distanceFilter = kCLDistanceFilterNone
        gestor.activityType = .automotiveNavigation
        gestor.pausesLocationUpdatesAutomatically = false
    }

    var permiso: PermisoUbicacion { Self.permiso(gestor.authorizationStatus) }

    static func permiso(_ estado: CLAuthorizationStatus) -> PermisoUbicacion {
        switch estado {
        case .authorizedAlways: return .siempre
        case .authorizedWhenInUse: return .enUso
        case .denied, .restricted: return .denegado
        default: return .sinDecidir
        }
    }

    /// Pide el permiso "mientras se usa" si aún no se decidió. Con el modo de fondo de ubicación,
    /// un recorrido iniciado con la app abierta sigue registrándose con la pantalla apagada.
    func pedirPermiso() async -> PermisoUbicacion {
        guard gestor.authorizationStatus == .notDetermined else { return permiso }
        let estado = await withCheckedContinuation { (c: CheckedContinuation<CLAuthorizationStatus, Never>) in
            esperasPermiso.append(c)
            gestor.requestWhenInUseAuthorization()
        }
        return Self.permiso(estado)
    }

    /// Una posición reciente, o nil si no llega dentro de la espera.
    func posicionUnica(espera: TimeInterval = Entorno.GPS.esperaPosicion) async -> CLLocation? {
        guard permiso.concedido else { return nil }
        let id = UUID()
        return await withCheckedContinuation { (c: CheckedContinuation<CLLocation?, Never>) in
            esperasPosicion[id] = c
            // Con el seguimiento activo llega sola con la próxima actualización
            if !siguiendo { gestor.requestLocation() }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(espera))
                self?.esperasPosicion.removeValue(forKey: id)?.resume(returning: nil)
            }
        }
    }

    /// Empieza a entregar posiciones. `enFondo`: sigue con la app en segundo plano (solo durante un recorrido).
    func seguir(enFondo: Bool) {
        // `allowsBackgroundLocationUpdates` exige el modo de fondo "location" en Info.plist
        let modos = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        if modos.contains("location") {
            gestor.allowsBackgroundLocationUpdates = enFondo
            gestor.showsBackgroundLocationIndicator = enFondo
        }
        siguiendo = true
        gestor.startUpdatingLocation()
    }

    func parar() {
        guard siguiendo else { return }
        siguiendo = false
        gestor.stopUpdatingLocation()
        if gestor.allowsBackgroundLocationUpdates { gestor.allowsBackgroundLocationUpdates = false }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let estado = manager.authorizationStatus
        Task { @MainActor in
            if estado != .notDetermined {
                let esperas = self.esperasPermiso
                self.esperasPermiso = []
                for e in esperas { e.resume(returning: estado) }
            }
            self.alCambiarPermiso?(Self.permiso(estado))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            if let ultima = locations.last {
                let esperas = self.esperasPosicion
                self.esperasPosicion = [:]
                for e in esperas.values { e.resume(returning: ultima) }
            }
            guard self.siguiendo else { return }
            for posicion in locations { self.alRecibir?(posicion) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Los fallos puntuales del GPS no detienen el recorrido; la posición única vence por tiempo
    }
}

extension PuntoGPS {
    init(_ posicion: CLLocation) {
        self.init(latitude: posicion.coordinate.latitude, longitude: posicion.coordinate.longitude,
                  altitude: posicion.verticalAccuracy >= 0 ? posicion.altitude : nil,
                  accuracy: posicion.horizontalAccuracy >= 0 ? posicion.horizontalAccuracy : nil,
                  speed: posicion.speed >= 0 ? posicion.speed : nil,
                  heading: posicion.course >= 0 ? posicion.course : nil,
                  timestamp: FechasAPI.ms(posicion.timestamp))
    }
}

/// Qué posiciones forman la ruta y dónde faltó la señal. Mismas reglas que `trip-route.ts`.
enum RutaViaje {
    /// Salto entre dos puntos que ya no se puede dar por camino recorrido; el mismo valor usan servidor y CRM.
    static let metrosHueco: Double = 250

    struct Tramo {
        var hueco: Bool
        var puntos: [PuntoGPS]
    }

    /// Deja fuera el ruido de un vehículo parado, los saltos imposibles y las posiciones imprecisas; tras 30 s
    /// sin puntos acepta hasta 100 m de precisión si el avance supera ese margen.
    static func esAvance(desde ultimo: PuntoGPS, hasta punto: PuntoGPS) -> Bool {
        let ms = punto.timestamp - ultimo.timestamp
        guard ms > 0 else { return false }
        let metros = Distancias.metros(ultimo, punto)
        // Más de 200 mph es un error del GPS
        guard metros >= Entorno.GPS.distanciaMinima, metros / (ms / 1000) <= 90 else { return false }
        let precision = punto.accuracy ?? 0
        if precision > Entorno.GPS.precisionMinima { return precision <= 100 && ms >= 30_000 && metros > precision }
        return (punto.speed ?? 0) >= 2.2 || metros > max(15, precision)
    }

    static func tramos(_ ruta: [PuntoGPS]) -> [Tramo] {
        var tramos: [Tramo] = []
        var actual = Array(ruta.prefix(1))
        for (anterior, punto) in zip(ruta, ruta.dropFirst()) {
            if Distancias.metros(anterior, punto) <= metrosHueco {
                actual.append(punto)
                continue
            }
            if actual.count > 1 { tramos.append(Tramo(hueco: false, puntos: actual)) }
            tramos.append(Tramo(hueco: true, puntos: [anterior, punto]))
            actual = [punto]
        }
        if actual.count > 1 { tramos.append(Tramo(hueco: false, puntos: actual)) }
        return tramos
    }

    /// Más del 10 % de la distancia son saltos sin señal.
    static func incompleta(_ ruta: [PuntoGPS]) -> Bool {
        let saltos = zip(ruta, ruta.dropFirst()).map { Distancias.metros($0.0, $0.1) }
        let total = saltos.reduce(0, +)
        let huecos = saltos.filter { $0 > metrosHueco }.reduce(0, +)
        return huecos > total * 0.1
    }
}

/// Distancias sobre la esfera, con los mismos radios que la app híbrida.
enum Distancias {
    static let mphPorMetroSegundo = 2.237
    static let kmPorMilla = 1.609344

    /// Millas entre dos puntos (haversine, radio 3959 mi).
    static func millas(_ a: PuntoGPS, _ b: PuntoGPS) -> Double { haversine(a, b, radio: 3959) }
    /// Metros entre dos puntos (haversine, radio 6 371 000 m).
    static func metros(_ a: PuntoGPS, _ b: PuntoGPS) -> Double { haversine(a, b, radio: 6_371_000) }
    /// Millas de una ruta completa.
    static func millas(_ ruta: [PuntoGPS]) -> Double {
        zip(ruta, ruta.dropFirst()).reduce(0) { $0 + millas($1.0, $1.1) }
    }

    private static func haversine(_ a: PuntoGPS, _ b: PuntoGPS, radio: Double) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * rad
        let dLon = (b.longitude - a.longitude) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * rad) * cos(b.latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return radio * 2 * atan2(sqrt(h), sqrt(1 - h))
    }

    /// Velocidad media en mph.
    static func velocidadMedia(millas: Double, segundos: Double) -> Double { segundos == 0 ? 0 : millas / segundos * 3600 }
    /// Velocidad máxima en mph de una ruta (los puntos guardan m/s).
    static func velocidadMaxima(_ ruta: [PuntoGPS]) -> Double {
        ruta.compactMap(\.speed).map { $0 * mphPorMetroSegundo }.max() ?? 0
    }
}
