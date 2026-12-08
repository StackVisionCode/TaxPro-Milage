import Foundation

/// Almacenamiento clave-valor de texto. Equivale a Capacitor Preferences en la app híbrida
/// (`mobile-tracking-platform.service.ts`): cola de recorridos, recorrido en curso, caché y preferencias.
protocol AlmacenLocal: AnyObject {
    func leer(_ clave: String) -> String?
    func escribir(_ clave: String, _ valor: String)
    func eliminar(_ clave: String)
    func claves() -> [String]
}

/// UserDefaults con el mismo prefijo que usa la app híbrida (Preferences con `group: 'TaxProMileage'`).
/// Como el bundle id es el mismo, los recorridos pendientes de la app híbrida siguen ahí al actualizar a la nativa.
final class AlmacenPreferencias: AlmacenLocal {
    private let defaults: UserDefaults
    private let prefijo: String
    init(defaults: UserDefaults = .standard, prefijo: String = "TaxProMileage.") {
        self.defaults = defaults
        self.prefijo = prefijo
    }
    func leer(_ clave: String) -> String? { defaults.string(forKey: prefijo + clave) }
    func escribir(_ clave: String, _ valor: String) { defaults.set(valor, forKey: prefijo + clave) }
    func eliminar(_ clave: String) { defaults.removeObject(forKey: prefijo + clave) }
    func claves() -> [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefijo) }.map { String($0.dropFirst(prefijo.count)) }
    }
}

/// Almacén en memoria, para las muestras y las vistas previas.
final class AlmacenEnMemoria: AlmacenLocal {
    private var valores: [String: String] = [:]
    func leer(_ clave: String) -> String? { valores[clave] }
    func escribir(_ clave: String, _ valor: String) { valores[clave] = valor }
    func eliminar(_ clave: String) { valores[clave] = nil }
    func claves() -> [String] { Array(valores.keys) }
}

/// Claves del almacén local (`tracking-storage-keys.ts` y las que usan las pantallas de la app híbrida).
enum ClavesAlmacen {
    static func cola(_ ambito: String) -> String { "mobile_sync_v1:\(ambito)" }
    static func tracking(_ ambito: String) -> String { "mobile_tracking_v1:\(ambito)" }
    static func cacheViajes(_ ambito: String) -> String { "mobile_cache_v1:\(ambito)" }
    /// Último vehículo usado: permite iniciar un recorrido sin señal.
    static func vehiculo(_ ambito: String) -> String { "mobile_vehicle_v1:\(ambito)" }
    static let trackingTemporal = "taxpro_temp_tracking"
    static let minutosAutoStop = "autoStopMinutes"
    static let deteccionConduccion = "drivingDetectionEnabled"
    static let propositoPorDefecto = "defaultPurpose"
    static let modoOscuro = "darkMode"
    static let notificaciones = "notificationsEnabled"
    static let idioma = "language"
    static let tamanoLetra = "fontSize"
    static let configuracionIRS = "irsConfiguration"
    static let biometriaActiva = "biometric_login_enabled"

    /// Lo que el cierre de sesión NO borra: recorridos pendientes de confirmar por el servidor.
    static func esPendienteDeTracking(_ clave: String) -> Bool {
        clave.hasPrefix("mobile_sync_v1:") || clave.hasPrefix("mobile_tracking_v1:") || clave.hasPrefix("pending_trip_")
            || clave == "pending_trips" || clave == trackingTemporal
    }
}
