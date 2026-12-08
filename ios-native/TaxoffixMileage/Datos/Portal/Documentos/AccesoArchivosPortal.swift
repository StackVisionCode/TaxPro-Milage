import Foundation

// Acceso por módulo (`core/access/portal-features.ts` + `portal-access.store.ts`) y la cadena de subida
// (`core/storage/document-upload.service.ts`). Lo comparten Documentos y Finanzas.

// MARK: - Disponibilidad

/// Por qué algo no está disponible: la oficina no contrató el módulo, o le quitó ese acceso a este cliente.
enum MotivoNoDisponibleArchivos: Equatable {
    case plan, permiso
}

enum DisponibilidadArchivosPortal: Equatable {
    case disponible
    case noDisponible(MotivoNoDisponibleArchivos)

    var estaDisponible: Bool { self == .disponible }
}

/// Requisito de una pantalla o acción (`PortalAccessRequirement`).
struct RequisitoArchivosPortal: Equatable {
    /// Módulo comercial del plan; nil = no depende del plan.
    var modulo: String?
    var modulosAdicionales: [String] = []
    /// Con cualquiera alcanza; vacío = basta la sesión.
    var alguno: [String] = []
    /// Hacen falta todos.
    var todos: [String] = []

    // PORTAL_FEATURES
    static let documentos = RequisitoArchivosPortal(modulo: "documents", alguno: ["cloudstorage.file.view"])
    static let finanzas = RequisitoArchivosPortal(modulo: "financial_insights", modulosAdicionales: ["documents"],
                                                  alguno: ["financial.portal.import"], todos: ["cloudstorage.file.upload"])
    // PORTAL_ACTIONS
    static let subirDocumento = RequisitoArchivosPortal(modulo: "documents", alguno: ["cloudstorage.file.upload"])
    static let descargarDocumento = RequisitoArchivosPortal(modulo: "documents", alguno: ["cloudstorage.file.download"])
}

/// Permisos efectivos y módulos del plan. nil = todavía no se sabe: en ese caso no se esconde nada
/// (quien autoriza de verdad es el servidor).
struct ReglasArchivosPortal: Equatable {
    var permisos: Set<String>?
    var modulos: Set<String>?
    var nombreOficina: String?

    func puede(_ permiso: String) -> Bool { permisos?.contains(permiso) ?? true }

    private func moduloActivo(_ modulo: String?) -> Bool {
        guard let modulo, let modulos else { return true }
        return modulos.contains(modulo)
    }

    /// `stateOf`: el plan se mira primero porque es la explicación más honesta.
    func estado(_ requisito: RequisitoArchivosPortal) -> DisponibilidadArchivosPortal {
        if !moduloActivo(requisito.modulo) || requisito.modulosAdicionales.contains(where: { !moduloActivo($0) }) {
            return .noDisponible(.plan)
        }
        guard let permisos else { return .disponible }
        let alguno = requisito.alguno.isEmpty || requisito.alguno.contains(where: permisos.contains)
        let todos = requisito.todos.allSatisfy(permisos.contains)
        return alguno && todos ? .disponible : .noDisponible(.permiso)
    }

    func permite(_ requisito: RequisitoArchivosPortal) -> Bool { estado(requisito).estaDisponible }
}

/// Lee `GET /auth/me/access` (permisos con las denegaciones ya aplicadas y módulos del plan). Si falla,
/// cae a los permisos y el plan de `GET /auth/me`, como hace el portal web con el perfil de sesión.
@MainActor
final class AccesoArchivosPortal {
    private struct Arranque: Decodable {
        var effectivePermissions: [String]?
        var modules: [String]?
    }
    private struct Perfil: Decodable {
        struct Plan: Decodable { var enabledModules: [String]? }
        struct Oficina: Decodable { var name: String? }
        var permissions: [String]?
        var plan: Plan?
        var tenant: Oficina?
    }

    private let api: ClienteAPI
    private var nombreOficina: String?
    private(set) var reglas = ReglasArchivosPortal()

    init(api: ClienteAPI) {
        self.api = api
    }

    @discardableResult
    func cargar() async -> ReglasArchivosPortal {
        var nuevas = reglas
        var perfil: Perfil?
        if nombreOficina == nil {
            perfil = try? await api.pedir(.get, Entorno.Rutas.perfil)
            let nombre = perfil?.tenant?.name?.trimmingCharacters(in: .whitespaces) ?? ""
            if !nombre.isEmpty { nombreOficina = nombre }
        }
        nuevas.nombreOficina = nombreOficina
        if let arranque: Arranque = try? await api.pedir(.get, "/auth/me/access"), let permisos = arranque.effectivePermissions {
            nuevas.permisos = Set(permisos)
            nuevas.modulos = arranque.modules.map(Set.init)
        } else if nuevas.permisos == nil {
            if perfil == nil { perfil = try? await api.pedir(.get, Entorno.Rutas.perfil) }
            if let perfil {
                nuevas.permisos = perfil.permissions.map(Set.init)
                nuevas.modulos = perfil.plan?.enabledModules.map(Set.init)
            }
        }
        reglas = nuevas
        return nuevas
    }
}

// MARK: - Subida

/// Cadena de subida del cliente, la misma del portal web:
///  1. `POST /storage/files/uploads` (carpeta Documents + año actual)
///  2. POST firmado al almacenamiento (campos del formulario y, al final, el archivo; sin token)
///  3. `POST /storage/files/{id}/complete` (dispara el antivirus)
@MainActor
final class SubidorArchivosPortal {
    /// Espera del antivirus: 1.5 s × 20, igual que el portal.
    private static let intentosEscaneo = 20
    private static let esperaEscaneo: Duration = .milliseconds(1500)

    private let api: ClienteAPI
    private let sesion: SesionCliente

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
    }

    /// Pasos 1–3. Devuelve el `fileId` ya completado (el escaneo sigue en curso).
    /// `tipoContenido` solo lo fija el flujo de estados de cuenta; el resto usa el tipo del archivo.
    func subir(_ archivo: ArchivoLocalPortal, tipoContenido: String? = nil,
               progreso: (@MainActor (ProgresoSubidaPortal) -> Void)? = nil) async throws -> String {
        guard let idCliente = sesion.idCliente, !idCliente.isEmpty else { throw ErrorApp.sinSesionDeCliente }
        progreso?(ProgresoSubidaPortal(fase: .subiendo, porcentaje: 0))
        let tipo = [tipoContenido, archivo.tipo].compactMap { $0 }.first { !$0.isEmpty } ?? "application/octet-stream"
        let datos: Data
        do {
            datos = try Data(contentsOf: archivo.url, options: .mappedIfSafe)
        } catch {
            throw ErrorApp.mensaje("No pudimos leer \(archivo.nombre). Elígelo de nuevo.")
        }
        let iniciada: SubidaIniciadaDocumentos = try await api.pedir(
            .post, Entorno.Rutas.archivos + "/uploads",
            cuerpo: SolicitudInicioSubidaDocumentos(
                originalName: archivo.nombre, contentType: tipo, sizeBytes: datos.count, ownerId: idCliente,
                // La carpeta Documents exige año fiscal: el actual, como el portal.
                taxYear: Calendar.current.component(.year, from: .now)))
        guard let destino = URL(string: iniciada.uploadUrl) else { throw ErrorApp.mensaje(MensajesDocumentos.envioFallido) }

        try await subirFirmado(a: destino, campos: iniciada.formData ?? [:], archivo: archivo, tipo: tipo, datos: datos) { fraccion in
            progreso?(ProgresoSubidaPortal(fase: .subiendo, porcentaje: min(99, Int((fraccion * 100).rounded()))))
        }
        try await api.enviar(.post, Entorno.Rutas.archivos + "/\(iniciada.fileId)/complete", cuerpo: Vacio())
        progreso?(ProgresoSubidaPortal(fase: .escaneando, porcentaje: 100))
        return iniciada.fileId
    }

    func archivo(id: String) async throws -> ArchivoDocumentos {
        try await api.pedir(.get, Entorno.Rutas.archivos + "/\(id)")
    }

    /// Espera a que el antivirus termine (o se agoten los intentos) y devuelve el archivo como quedó.
    func esperarEscaneo(idArchivo: String) async throws -> ArchivoDocumentos {
        var resultado = try await archivo(id: idArchivo)
        var intento = 0
        while resultado.estaPendiente, intento < Self.intentosEscaneo {
            try await Task.sleep(for: Self.esperaEscaneo)
            resultado = try await archivo(id: idArchivo)
            intento += 1
        }
        return resultado
    }

    // MARK: POST firmado con progreso

    private func subirFirmado(a url: URL, campos: [String: String], archivo: ArchivoLocalPortal, tipo: String, datos: Data,
                              avance: @escaping @MainActor (Double) -> Void) async throws {
        let limite = "Limite-\(UUID().uuidString)"
        var cuerpo = Data()
        func agregar(_ texto: String) { cuerpo.append(Data(texto.utf8)) }
        for (clave, valor) in campos.sorted(by: { $0.key < $1.key }) {
            agregar("--\(limite)\r\nContent-Disposition: form-data; name=\"\(clave)\"\r\n\r\n\(valor)\r\n")
        }
        let nombre = archivo.nombre.replacingOccurrences(of: "\"", with: "'")
        agregar("--\(limite)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(nombre)\"\r\nContent-Type: \(tipo)\r\n\r\n")
        cuerpo.append(datos)
        agregar("\r\n--\(limite)--\r\n")

        var solicitud = URLRequest(url: url)
        solicitud.httpMethod = "POST"
        solicitud.timeoutInterval = 300
        solicitud.setValue("multipart/form-data; boundary=\(limite)", forHTTPHeaderField: "Content-Type")

        let delegado = DelegadoProgresoSubida { fraccion in
            Task { @MainActor in avance(fraccion) }
        }
        let respuesta: URLResponse
        do {
            (_, respuesta) = try await URLSession.shared.upload(for: solicitud, from: cuerpo, delegate: delegado)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ErrorAPI.sinRespuesta
        }
        guard let http = respuesta as? HTTPURLResponse else { throw ErrorAPI.sinRespuesta }
        guard (200..<300).contains(http.statusCode) else { throw ErrorAPI(estado: http.statusCode) }
    }
}

/// Avance real del cuerpo enviado.
private final class DelegadoProgresoSubida: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let alAvanzar: @Sendable (Double) -> Void

    init(_ alAvanzar: @escaping @Sendable (Double) -> Void) {
        self.alAvanzar = alAvanzar
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        alAvanzar(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

// MARK: - Descarga

/// Descarga un enlace firmado a una carpeta temporal con el nombre original (para Vista rápida y compartir).
enum DescargadorArchivosPortal {
    static func carpeta() -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("documentos-portal", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Nombre de archivo seguro para el disco.
    static func nombreSeguro(_ nombre: String) -> String {
        let limpio = nombre.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return limpio.isEmpty ? "archivo" : limpio
    }

    static func descargar(_ url: URL, nombre: String, clave: String) async throws -> URL {
        let carpeta = carpeta().appendingPathComponent(clave, isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let destino = carpeta.appendingPathComponent(nombreSeguro(nombre))
        let temporal: URL, respuesta: URLResponse
        do {
            (temporal, respuesta) = try await URLSession.shared.download(from: url)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ErrorAPI.sinRespuesta
        }
        guard let http = respuesta as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ErrorAPI(estado: (respuesta as? HTTPURLResponse)?.statusCode ?? 0)
        }
        try? FileManager.default.removeItem(at: destino)
        try FileManager.default.moveItem(at: temporal, to: destino)
        return destino
    }
}
