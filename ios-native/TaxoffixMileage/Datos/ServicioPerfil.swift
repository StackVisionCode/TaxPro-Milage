import Foundation
import Observation

/// Resultado de subir la foto de perfil: el servidor la revisa antes de publicarla.
enum ResultadoFotoPerfil: Equatable {
    case aprobada, pendiente, rechazada
    /// Texto del aviso, como en la app híbrida.
    var mensaje: String {
        switch self {
        case .aprobada: return "Foto de perfil actualizada"
        case .pendiente: return "La foto está en revisión y aparecerá cuando sea aprobada"
        case .rechazada: return "La foto no fue aprobada. Elige otra imagen."
        }
    }
}

/// Perfil, foto, vehículos y preferencias. Equivale a `tracking-api.service.ts` (vehículos y fotos), a la parte
/// de contacto/avatar de `customer-auth.service.ts` y a las preferencias de las pantallas de perfil y configuración.
/// Las pantallas leen `vehiculos`, `urlFotoPerfil` y `preferencias` (observables).
@MainActor
protocol ServicioPerfil: AnyObject, Observable {
    /// Último listado de vehículos cargado.
    var vehiculos: [Vehiculo] { get }
    /// Foto de perfil aprobada; nil = avatar por defecto.
    var urlFotoPerfil: URL? { get }
    /// Preferencias guardadas en el iPhone; se escriben al asignar (`preferencias.minutosAutoStop = 10`).
    var preferencias: Preferencias { get }

    func contacto() async throws -> ContactoCliente
    /// Vuelve a consultar la foto de perfil. No lanza: sin respuesta queda el avatar por defecto.
    func refrescarFotoPerfil() async
    /// Sube la foto (JPEG) y espera hasta ~25 s a que el servidor la apruebe.
    func subirFotoPerfil(_ jpeg: Data) async throws -> ResultadoFotoPerfil

    @discardableResult func cargarVehiculos() async throws -> [Vehiculo]
    func vehiculo(id: String) async throws -> Vehiculo
    @discardableResult func crearVehiculo(_ datos: DatosVehiculo) async throws -> Vehiculo
    @discardableResult func actualizarVehiculo(id: String, _ datos: DatosVehiculo) async throws -> Vehiculo
    func eliminarVehiculo(id: String) async throws
    /// El vehículo predeterminado o, si no hay, el primero. nil sin vehículos.
    func vehiculoPredeterminado() async throws -> Vehiculo?

    // Foto del vehículo. Las pantallas usan `Dependencias.fotosVehiculo`, que además espera la revisión.

    /// Sube o reemplaza la foto (JPEG). Al volver, el servidor aún la está revisando.
    func subirFotoVehiculo(_ jpeg: Data, id: String) async throws
    func quitarFotoVehiculo(id: String) async throws
    /// Vuelve a pedir un vehículo y lo actualiza en `vehiculos`.
    func refrescarVehiculo(id: String) async throws -> Vehiculo
    /// Descarga la foto vigente (o la heredada). nil si no tiene.
    func fotoVehiculo(_ vehiculo: Vehiculo) async throws -> Data?
}

extension ServicioPerfil {
    /// Deja este vehículo como predeterminado.
    @discardableResult func marcarPredeterminado(_ vehiculo: Vehiculo) async throws -> Vehiculo {
        guard let id = vehiculo.id else { throw ErrorApp.mensaje("El vehículo aún no está guardado.") }
        var datos = vehiculo.datos
        datos.isDefault = true
        let actualizado = try await actualizarVehiculo(id: id, datos)
        try await cargarVehiculos()
        return actualizado
    }

    /// Datos para un vehículo nuevo con los valores por defecto de la app híbrida. El primero queda predeterminado.
    func datosVehiculoNuevo(placa: String, marca: String? = nil, modelo: String? = nil, anio: Int? = nil,
                            color: String? = nil, millaje: Double? = nil) -> DatosVehiculo {
        func limpio(_ texto: String?) -> String? {
            let t = texto?.trimmingCharacters(in: .whitespaces) ?? ""
            return t.isEmpty ? nil : t
        }
        return DatosVehiculo(plate: placa.trimmingCharacters(in: .whitespaces).uppercased(),
                             make: limpio(marca) ?? Entorno.VehiculoPorDefecto.marca,
                             model: limpio(modelo) ?? Entorno.VehiculoPorDefecto.modelo,
                             year: anio ?? Entorno.VehiculoPorDefecto.anio,
                             color: limpio(color) ?? Entorno.VehiculoPorDefecto.color,
                             currentMileage: millaje ?? 0, isDefault: vehiculos.isEmpty)
    }
}

/// Perfil contra la API.
@MainActor @Observable
final class ServicioPerfilAPI: ServicioPerfil {
    private(set) var vehiculos: [Vehiculo] = []
    private(set) var urlFotoPerfil: URL?
    let preferencias: Preferencias

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    private let ruta = Entorno.Rutas.vehiculos

    init(api: ClienteAPI, sesion: SesionCliente, preferencias: Preferencias) {
        self.api = api
        self.sesion = sesion
        self.preferencias = preferencias
        var cuenta = sesion.identidad
        sesion.alCambiar { [weak self] _ in
            guard let self, self.sesion.identidad != cuenta else { return }
            cuenta = self.sesion.identidad
            self.vehiculos = []
            self.urlFotoPerfil = nil
        }
    }

    // MARK: Contacto y foto de perfil

    func contacto() async throws -> ContactoCliente { try await api.pedir(.get, Entorno.Rutas.contacto) }

    private func urlAvatar(_ idArchivo: String) -> URL? {
        URL(string: "\(api.base.absoluteString)\(Entorno.Rutas.avatares)/\(ColaViajes.segmento(idArchivo))")
    }

    /// Descarga la foto con la sesión del cliente y la deja en caché: devuelve la URL del archivo local.
    /// Si la descarga falla se cae a la URL directa (lo que se hacía antes).
    private func fotoLocal(_ idArchivo: String) async -> URL? {
        let ruta = "\(Entorno.Rutas.avatares)/\(ColaViajes.segmento(idArchivo))"
        guard let datos = try? await api.descargar(ruta), !datos.isEmpty else { return urlAvatar(idArchivo) }
        let carpeta = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("avatares", isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let nombre = idArchivo.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let destino = carpeta.appendingPathComponent(nombre.isEmpty ? "foto" : nombre)
        do {
            try datos.write(to: destino, options: .atomic)
            return destino
        } catch {
            return urlAvatar(idArchivo)
        }
    }

    func refrescarFotoPerfil() async {
        let cuenta = sesion.identidad
        let contacto = try? await contacto()
        guard sesion.identidad == cuenta else { return }
        guard let idArchivo = contacto?.avatarFileId else {
            urlFotoPerfil = nil
            return
        }
        let foto = await fotoLocal(idArchivo)
        guard sesion.identidad == cuenta else { return }
        urlFotoPerfil = foto
    }

    func subirFotoPerfil(_ jpeg: Data) async throws -> ResultadoFotoPerfil {
        let subida: RespuestaSubidaAvatar = try await api.subir(.put, Entorno.Rutas.avatar, partes: [
            .archivo("file", archivo: "profile.jpg", tipo: "image/jpeg", datos: jpeg),
        ])
        let resultado = await esperarAprobacion(subida.fileId)
        if resultado == .aprobada { urlFotoPerfil = await fotoLocal(subida.fileId) }
        return resultado
    }

    /// Consulta el contacto cada 2,5 s (hasta 10 veces) hasta saber qué decidió la moderación.
    private func esperarAprobacion(_ idArchivo: String) async -> ResultadoFotoPerfil {
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(2500))
            if Task.isCancelled { return .pendiente }
            guard let c = try? await contacto() else { continue }
            if c.avatarFileId == idArchivo { return .aprobada }
            if c.avatarModerationFileId == idArchivo, c.avatarModerationStatus == "blocked" { return .rechazada }
            if c.avatarModerationFileId == idArchivo, c.avatarModerationStatus == "under_review" { continue }
            if c.avatarUploadStatus == "failed" || c.pendingAvatarFileId != idArchivo { return .rechazada }
        }
        return .pendiente
    }

    // MARK: Vehículos

    @discardableResult
    func cargarVehiculos() async throws -> [Vehiculo] {
        let cuenta = sesion.identidad
        var todos: [Vehiculo] = []
        var pagina = 1
        while true {
            let resultado: PaginaMovil<Vehiculo> = try await api.pedir(.get, ruta, consulta: ["page": String(pagina), "size": "100"])
            todos += resultado.items
            guard resultado.hasMore else { break }
            pagina = resultado.page + 1
        }
        if sesion.identidad == cuenta { vehiculos = todos }
        return todos
    }

    func vehiculo(id: String) async throws -> Vehiculo {
        try await api.pedir(.get, "\(ruta)/\(ColaViajes.segmento(id))")
    }

    @discardableResult
    func crearVehiculo(_ datos: DatosVehiculo) async throws -> Vehiculo {
        let creado: Vehiculo = try await api.pedir(.post, ruta, cuerpo: datos)
        _ = try? await cargarVehiculos()
        return creado
    }

    @discardableResult
    func actualizarVehiculo(id: String, _ datos: DatosVehiculo) async throws -> Vehiculo {
        let actualizado: Vehiculo = try await api.pedir(.put, "\(ruta)/\(ColaViajes.segmento(id))", cuerpo: datos)
        if let i = vehiculos.firstIndex(where: { $0.id == id }) { vehiculos[i] = actualizado }
        return actualizado
    }

    func eliminarVehiculo(id: String) async throws {
        try await api.enviar(.delete, "\(ruta)/\(ColaViajes.segmento(id))")
        vehiculos.removeAll { $0.id == id }
    }

    func vehiculoPredeterminado() async throws -> Vehiculo? {
        let todos = try await cargarVehiculos()
        return todos.first(where: \.isDefault) ?? todos.first
    }

    // MARK: Fotos de vehículos

    private struct RespuestaDescarga: Decodable { var downloadUrl: String }

    /// Para el enlace temporal: sin token y sin dejar nada en el disco.
    @ObservationIgnored private let redFotos = URLSession(configuration: .ephemeral)

    private func rutaFoto(_ id: String) -> String { "\(ruta)/\(ColaViajes.segmento(id))/photo" }

    func subirFotoVehiculo(_ jpeg: Data, id: String) async throws {
        let subida: RespuestaSubidaFotoVehiculo = try await api.subir(.post, rutaFoto(id), partes: [
            .archivo("file", archivo: "vehicle.jpg", tipo: "image/jpeg", datos: jpeg),
        ])
        // Se conserva el `fileId` vigente: la foto anterior se ve hasta que la nueva esté lista
        guard let i = vehiculos.firstIndex(where: { $0.id == id }) else { return }
        vehiculos[i].vehiclePhoto = EstadoFotoVehiculo(fileId: vehiculos[i].vehiclePhoto?.fileId, status: subida.status, updatedAt: .now)
    }

    func quitarFotoVehiculo(id: String) async throws {
        try await api.enviar(.delete, rutaFoto(id))
        guard let i = vehiculos.firstIndex(where: { $0.id == id }) else { return }
        vehiculos[i].vehiclePhoto = EstadoFotoVehiculo(updatedAt: .now)
    }

    func refrescarVehiculo(id: String) async throws -> Vehiculo {
        let fresco = try await vehiculo(id: id)
        if let i = vehiculos.firstIndex(where: { $0.id == id }) { vehiculos[i] = fresco }
        return fresco
    }

    func fotoVehiculo(_ vehiculo: Vehiculo) async throws -> Data? {
        guard let clave = vehiculo.claveFoto else { return nil }
        let direccion: String
        if vehiculo.vehiclePhoto != nil, let id = vehiculo.id {
            let enlace: EnlaceFotoVehiculo = try await api.pedir(.get, rutaFoto(id))
            // Cambió mientras tanto: la próxima consulta del vehículo trae el id nuevo
            guard enlace.fileId == clave else { return nil }
            direccion = enlace.url
        } else if clave.hasPrefix("storage:") {
            let id = String(clave.dropFirst("storage:".count))
            let respuesta: RespuestaDescarga = try await api.pedir(
                .post, "\(Entorno.Rutas.archivos)/\(ColaViajes.segmento(id))/download-url", cuerpo: [String: String]())
            direccion = respuesta.downloadUrl
        } else {
            direccion = clave
        }
        guard let url = URL(string: direccion) else { return nil }
        let (datos, respuesta) = try await redFotos.data(from: url)
        guard let http = respuesta as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return datos
    }
}
