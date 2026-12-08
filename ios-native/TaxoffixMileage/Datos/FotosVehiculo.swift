import Observation
import UIKit

/// Lo que se ve junto a la foto de un vehículo mientras se sube, se revisa o falla.
enum FaseFotoVehiculo: Equatable {
    case subiendo, verificando, enRevision
    case fallo(String, reintentable: Bool)

    var texto: String {
        switch self {
        case .subiendo: return "Subiendo foto…"
        case .verificando: return "Verificando foto…"
        case .enRevision: return "Foto en revisión."
        case .fallo(let mensaje, _): return mensaje
        }
    }
}

/// Subida, verificación y caché en memoria de las fotos de vehículos (`/mobile/vehicles/{id}/photo`).
/// Vive en `Dependencias`: si la persona sale del perfil a mitad de la subida, al volver sigue viendo el avance.
@MainActor @Observable
final class FotosVehiculo {
    enum Desenlace: Equatable { case actualizada, enProceso, fallo(String) }

    /// Se apaga si el servidor responde que el usuario no tiene permiso.
    private(set) var puedeCambiar = true
    /// Imagen por `fileId` (o por `photo` la heredada): con el mismo id la foto es la misma.
    private var imagenes: [String: UIImage] = [:]
    private var subidas: [String: Subida] = [:]

    /// Imagen elegida que aún no es la foto vigente.
    private struct Subida {
        let id = UUID()
        let jpeg: Data
        let previa: UIImage?
        var enviando = true
        /// Fallo antes del 202, con el que se puede reintentar sin volver a elegir la imagen.
        var fallo: String?
    }

    static let maximoBytes = 8 * 1024 * 1024
    static let ladoMinimo: CGFloat = 200
    private static let esperas: [Double] = [3, 6, 12, 24]

    @ObservationIgnored private let perfil: any ServicioPerfil
    @ObservationIgnored private let identidad: () -> String?
    @ObservationIgnored private var cuenta: String?
    /// Descargas en vuelo: la pantalla y el fin de una subida pueden pedir la misma foto a la vez.
    @ObservationIgnored private var descargas: [String: Task<UIImage?, Never>] = [:]

    init(perfil: any ServicioPerfil, identidad: @escaping () -> String?) {
        self.perfil = perfil
        self.identidad = identidad
        cuenta = identidad()
    }

    // MARK: Lo que muestra la tarjeta

    /// Foto vigente. Mientras se revisa una nueva se sigue viendo la anterior.
    func imagen(_ vehiculo: Vehiculo) -> UIImage? { vehiculo.claveFoto.flatMap { imagenes[$0] } }

    /// Imagen recién elegida, para enseñarla atenuada si el vehículo aún no tiene foto.
    func previa(_ vehiculo: Vehiculo) -> UIImage? {
        switch fase(vehiculo) {
        case .subiendo, .verificando, .enRevision: return vehiculo.id.flatMap { subidas[$0]?.previa }
        default: return nil
        }
    }

    func fase(_ vehiculo: Vehiculo) -> FaseFotoVehiculo? {
        if let id = vehiculo.id, let subida = subidas[id] {
            if subida.enviando { return .subiendo }
            if let fallo = subida.fallo { return .fallo(fallo, reintentable: true) }
        }
        switch vehiculo.vehiclePhoto?.status {
        case EstadoFotoVehiculo.procesando: return .verificando
        case EstadoFotoVehiculo.enRevision: return .enRevision
        case EstadoFotoVehiculo.fallida:
            return .fallo(MensajesFotoVehiculo.fallo(vehiculo.vehiclePhoto?.failureCode), reintentable: false)
        default: return nil
        }
    }

    // MARK: Acciones

    /// Descarga las fotos vigentes que aún no están en memoria. Una que falle se queda con el icono.
    func cargar(_ vehiculos: [Vehiculo]) async {
        soltarSiCambioLaCuenta()
        let duenio = cuenta
        for vehiculo in vehiculos {
            guard let clave = vehiculo.claveFoto, imagenes[clave] == nil else { continue }
            let descarga = descargas[clave] ?? Task { [perfil] in
                (try? await perfil.fotoVehiculo(vehiculo)).flatMap { UIImage(data: $0) }
            }
            descargas[clave] = descarga
            let imagen = await descarga.value
            descargas[clave] = nil
            guard identidad() == duenio else { return }
            if let imagen { imagenes[clave] = imagen }
            if Task.isCancelled { return }
        }
    }

    /// Sube la foto y espera el resultado del antivirus (consultas a los 3, 6, 12 y 24 s).
    func cambiar(_ vehiculo: Vehiculo, jpeg: Data) async -> Desenlace {
        soltarSiCambioLaCuenta()
        guard let id = vehiculo.id, subidas[id]?.enviando != true else { return .enProceso }
        let imagen = UIImage(data: jpeg)
        guard jpeg.count <= Self.maximoBytes else { return .fallo(MensajesFotoVehiculo.muyPesada) }
        if let imagen, min(imagen.size.width, imagen.size.height) * imagen.scale < Self.ladoMinimo {
            return .fallo(MensajesFotoVehiculo.muyPequena)
        }
        let duenio = cuenta
        let subida = Subida(jpeg: jpeg, previa: imagen)
        subidas[id] = subida
        do {
            try await perfil.subirFotoVehiculo(jpeg, id: id)
            guard identidad() == duenio else { return .enProceso }
            subidas[id]?.enviando = false
        } catch {
            guard identidad() == duenio else { return .enProceso }
            let mensaje = MensajesFotoVehiculo.error(error)
            let api = error as? ErrorAPI
            if let api, (400..<500).contains(api.estado), api.estado != 429 {
                // El servidor no la acepta: repetir la misma imagen no sirve y la tarjeta vuelve a como estaba
                subidas[id] = nil
                if api.estado == 403, api.codigo != MensajesFotoVehiculo.sinAcceso { puedeCambiar = false }
            } else {
                subidas[id]?.enviando = false
                subidas[id]?.fallo = mensaje
            }
            return .fallo(mensaje)
        }
        return await esperarResultado(id, subida: subida.id, duenio: duenio)
    }

    func reintentar(_ vehiculo: Vehiculo) async -> Desenlace {
        guard let id = vehiculo.id, let subida = subidas[id], subida.fallo != nil else { return .enProceso }
        return await cambiar(vehiculo, jpeg: subida.jpeg)
    }

    func quitar(_ vehiculo: Vehiculo) async throws {
        guard let id = vehiculo.id else { return }
        try await perfil.quitarFotoVehiculo(id: id)
        subidas[id] = nil
    }

    // MARK: Interior

    private func esperarResultado(_ id: String, subida: UUID, duenio: String?) async -> Desenlace {
        for espera in Self.esperas {
            guard perfil.vehiculos.first(where: { $0.id == id })?.vehiclePhoto?.status != EstadoFotoVehiculo.enRevision else { break }
            try? await Task.sleep(for: .seconds(espera))
            // Otra subida, quitar la foto o cambiar de cuenta dejan sin efecto esta espera
            guard identidad() == duenio, subidas[id]?.id == subida else { return .enProceso }
            guard let fresco = try? await perfil.refrescarVehiculo(id: id) else { continue }
            guard identidad() == duenio, subidas[id]?.id == subida else { return .enProceso }
            switch fresco.vehiclePhoto?.status {
            case EstadoFotoVehiculo.lista:
                await cargar([fresco])
                if subidas[id]?.id == subida { subidas[id] = nil }
                return .actualizada
            case EstadoFotoVehiculo.fallida:
                subidas[id] = nil
                return .fallo(MensajesFotoVehiculo.fallo(fresco.vehiclePhoto?.failureCode))
            default: continue
            }
        }
        return .enProceso
    }

    private func soltarSiCambioLaCuenta() {
        let actual = identidad()
        guard actual != cuenta else { return }
        cuenta = actual
        imagenes = [:]
        subidas = [:]
        puedeCambiar = true
    }
}

/// Textos por `code` / `failureCode` del servidor; nunca su `message`. Los mismos de `vehicle-photo-messages.ts`.
enum MensajesFotoVehiculo {
    static let sinAcceso = "Mobile.ApplicationAccessNotIncluded"
    static let muyPesada = "Esta foto es demasiado grande. El tamaño máximo es 8 MB."
    static let muyPequena = "Esta imagen es demasiado pequeña. Usa una de al menos 200 píxeles por lado."

    static func error(_ error: Error) -> String {
        guard let api = error as? ErrorAPI else { return "No pudimos guardar la foto. Inténtalo de nuevo." }
        switch api.codigo {
        case "Vehicle.Photo.Empty": return "Elige una foto para subir."
        case "Vehicle.Photo.TooLarge": return muyPesada
        case "Vehicle.Photo.UnsupportedFormat": return "Este tipo de archivo no es compatible. Usa una imagen JPEG, PNG o WebP."
        case "Vehicle.Photo.Animated": return "No se admiten imágenes animadas."
        case "Vehicle.Photo.TooManyPixels": return "Esta imagen es demasiado grande para procesarla. Elige una más pequeña."
        case "Vehicle.Photo.TooSmall": return muyPequena
        case "Vehicle.Photo.Corrupt": return "Esta imagen está dañada y no se puede abrir."
        case "Vehicle.Photo.StorageUnavailable": return "No pudimos guardar la foto en este momento. Inténtalo de nuevo."
        case "Vehicle.Photo.NotFound": return "Este vehículo no tiene foto."
        case "Vehicle.NotFound": return "No se encontró el vehículo."
        case sinAcceso: return "Tu oficina no tiene activa la app móvil: por ahora no puedes cambiar la foto."
        default: break
        }
        switch api.estado {
        case 0: return "La subida se interrumpió. Revisa tu conexión y vuelve a intentarlo."
        case 403: return "No puedes cambiar la foto de este vehículo."
        case 413: return muyPesada
        case 429:
            guard let segundos = api.reintentarEnSegundos, segundos > 0 else {
                return "Demasiados intentos. Inténtalo de nuevo en un minuto."
            }
            return "Demasiados intentos. Inténtalo de nuevo en \(segundos) s."
        default: return "No pudimos guardar la foto. Inténtalo de nuevo."
        }
    }

    /// Fallo posterior al 202.
    static func fallo(_ codigo: String?) -> String {
        switch codigo {
        case "infected": return "Esta foto no pasó la revisión de seguridad. Elige otra."
        case "blocked": return "Esta foto no está permitida. Elige otra."
        case "storage_full": return "No se pudo guardar la foto. Comunícate con tu oficina de impuestos."
        case "timed_out": return "La verificación de la foto tardó demasiado. Inténtalo de nuevo."
        default: return "No pudimos procesar esta foto. Inténtalo de nuevo."
        }
    }
}
