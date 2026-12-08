import Foundation

/// Configuración de la app. Equivale a `src/environments/environment.ts` de la app híbrida.
enum Entorno {
    /// URL base del gateway. Sale del ajuste `TAXOFFIX_API_URL` (Info.plist, definido en project.yml);
    /// una variable de entorno con el mismo nombre al correr le gana.
    static let urlAPI: URL = {
        let valor = ProcessInfo.processInfo.environment["TAXOFFIX_API_URL"]
            ?? (Bundle.main.object(forInfoDictionaryKey: "TAXOFFIX_API_URL") as? String)
            ?? ""
        let limpio = valor.hasSuffix("/") ? String(valor.dropLast()) : valor
        return URL(string: limpio.isEmpty ? "https://api.taxoffix.io" : limpio) ?? URL(string: "https://api.taxoffix.io")!
    }()

    /// `-uiPreviewData`: servicios de muestra en memoria (sin servidor) y la app arranca con sesión.
    static var usaDatosDeMuestra: Bool { ProcessInfo.processInfo.arguments.contains("-uiPreviewData") }
    /// `-uiSinSesion` (junto con `-uiPreviewData`): arranca en el login.
    static var arrancaSinSesion: Bool { ProcessInfo.processInfo.arguments.contains("-uiSinSesion") }

    /// Rutas de la API (`environment.endpoints`).
    enum Rutas {
        static let login = "/auth/mobile/login"
        static let cerrarSesion = "/auth/logout"
        static let renovar = "/auth/mobile/refresh"
        static let tomarSesion = "/auth/mobile/session/takeover"
        static let perfil = "/auth/me"
        static let contacto = "/customers/me/contact"
        static let avatar = "/customers/me/avatar"
        static let avatares = "/storage/avatars"
        static let archivos = "/storage/files"
        static let viajes = "/mobile/trips"
        static let estadisticas = "/mobile/statistics"
        static let estadisticasDiarias = "/mobile/statistics/daily"
        static let vehiculos = "/mobile/vehicles"
        static let configuracionMillaje = "/mobile/mileage-configuration"
    }

    /// Parámetros del GPS (`environment.gpsConfig`).
    enum GPS {
        /// Precisión mínima aceptable, en metros.
        static let precisionMinima: Double = 50
        /// Velocidad (m/s, ~15 km/h) a partir de la cual se considera que la persona conduce.
        static let velocidadDeteccionConduccion: Double = 4.2
        /// Tiempo de conducción continua para avisar "¿iniciar tracking?".
        static let tiempoDeteccionConduccion: TimeInterval = 30
        /// Distancia mínima entre puntos de la ruta, en metros.
        static let distanciaMinima: Double = 10
        static let deteccionConduccionHabilitada = true
        /// Cada cuánto se manda el avance del recorrido a la cola de sincronización.
        static let intervaloSincronizacion: TimeInterval = 30
        /// Espera máxima al pedir una posición única.
        static let esperaPosicion: TimeInterval = 10
    }

    /// `environment.app`.
    enum App {
        static let nombre = "TaxOffix"
        static let moneda = "USD"
        static let unidadDistancia = "miles"
    }

    /// Centro del mapa cuando aún no hay posición (`environment.mapDefaults`): centro de EE. UU.
    enum Mapa {
        static let latitud = 39.8283
        static let longitud = -98.5795
        static let zoom = 4.0
    }

    /// Valores por defecto al crear un vehículo sin esos datos (`environment.color/make/model/year`).
    enum VehiculoPorDefecto {
        static let color = "Blue"
        static let marca = "Mark"
        static let modelo = "Model"
        static var anio: Int { Calendar.current.component(.year, from: .now) }
    }
}
