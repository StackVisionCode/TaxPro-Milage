import Foundation
import Observation

/// Solicitudes contra la API de TaxOffix.
///
/// Rutas (todas del tenant, como `ApiConfigService.tenantUrl`):
/// - `GET /auth/me/access` — permisos efectivos y módulos del plan
/// - `GET /tasks/portal/client-requests?onlyOpen=false`, `POST /tasks/portal/client-requests/{id}/documents`
/// - `GET /tasks/portal/forms?onlyOpen=false`, `GET /tasks/portal/forms/{id}`, `POST …/open`, `PUT …/draft`,
///   `POST …/consents`, `POST …/attachments`, `DELETE …/attachments/{id}`, `POST …/sensitive-answers`, `POST …/submit`
/// - `GET /storage/upload-policy?folderType=`, `POST /storage/files/uploads`, `POST /storage/files/{id}/complete`,
///   `GET /storage/files/{id}`, `POST /storage/files/{id}/download-url`
@MainActor @Observable
final class ServicioSolicitudesAPI: ServicioSolicitudes {
    private enum Rutas {
        static let acceso = "/auth/me/access"
        static let solicitudes = "/tasks/portal/client-requests"
        static let formularios = "/tasks/portal/forms"
        static let politica = "/storage/upload-policy"
        static let archivos = "/storage/files"
    }
    private enum Permisos {
        static let documentos = "tasks.portal.client_requests"
        static let formularios = "tasks.portal.forms"
        static let subir = "cloudstorage.file.upload"
        static let moduloSolicitudes = "planner"
        static let moduloDocumentos = "documents"
    }
    /// Espera del antivirus antes de vincular a una solicitud: 1.5 s × 20, igual que el portal web.
    private static let intentosDeEscaneo = 20
    private static let pausaDeEscaneo: Duration = .milliseconds(1500)

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private var identidad: String?
    @ObservationIgnored private var politicas: [String: PoliticaSubidaSolicitudes] = [:]
    @ObservationIgnored private var recargaPendiente: Task<Void, Never>?

    /// nil mientras `/auth/me/access` no conteste: sin saberlo no se esconde nada (decide el servidor con su 403).
    private var acceso: AccesoPortalSolicitudes?
    private(set) var estado: EstadoCargaSolicitudes = .cargando
    private(set) var solicitudes: [SolicitudDocumento] = []
    private(set) var formularios: [ResumenFormulario] = []
    private(set) var errorDocumentos = false
    private(set) var errorFormularios = false
    private(set) var subidas: [String: SubidaSolicitud] = [:]
    private(set) var enviadasRecientes: Set<String> = []
    private(set) var politicaSubida: PoliticaSubidaSolicitudes?

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        identidad = sesion.identidad
        sesion.alCambiar { [weak self] _ in self?.alCambiarSesion() }
    }

    // MARK: Disponibilidad

    private func moduloActivo(_ modulo: String) -> Bool { acceso?.modules.map { $0.contains(modulo) } ?? true }
    private func permite(_ permiso: String) -> Bool { acceso.map { $0.effectivePermissions.contains(permiso) } ?? true }

    var disponibilidad: DisponibilidadSolicitudes {
        guard moduloActivo(Permisos.moduloSolicitudes) else { return .noDisponible(.plan) }
        return permite(Permisos.documentos) || permite(Permisos.formularios) ? .disponible : .noDisponible(.permiso)
    }

    var subidaDisponible: DisponibilidadSolicitudes {
        guard moduloActivo(Permisos.moduloDocumentos) else { return .noDisponible(.plan) }
        return permite(Permisos.subir) ? .disponible : .noDisponible(.permiso)
    }

    var zonaHoraria: String { sesion.zonaHoraria }

    // MARK: Números

    var porHacer: Int { LogicaSolicitudes.pendientes(solicitudes: solicitudes, formularios: formularios) }
    var progreso: ProgresoSolicitudes { LogicaSolicitudes.progreso(solicitudes: solicitudes, formularios: formularios) }
    var pasosSiguientes: [PasoSiguienteSolicitudes] {
        LogicaSolicitudes.pasosSiguientes(solicitudes: solicitudes.filter { !enviadasRecientes.contains($0.id) },
                                          formularios: formularios)
    }
    var siguientePaso: PasoSiguienteSolicitudes? { pasosSiguientes.first }

    // MARK: Bandeja

    private func alCambiarSesion() {
        guard sesion.identidad != identidad else { return }
        identidad = sesion.identidad
        recargaPendiente?.cancel()
        acceso = nil
        politicas = [:]
        politicaSubida = nil
        solicitudes = []
        formularios = []
        subidas = [:]
        enviadasRecientes = []
        errorDocumentos = false
        errorFormularios = false
        estado = .cargando
    }

    private func cargarAcceso() async {
        // Un fallo conserva lo último conocido: no se deja al cliente sin nada por un bootstrap caído
        if let nuevo: AccesoPortalSolicitudes = try? await api.pedir(.get, Rutas.acceso) { acceso = nuevo }
    }

    func cargar(silencioso: Bool) async {
        let duenio = sesion.identidad
        if !silencioso { estado = .cargando }
        if acceso == nil || !silencioso { await cargarAcceso() }
        guard sesion.identidad == duenio else { return }
        errorDocumentos = false
        errorFormularios = false

        let moduloHabilitado = moduloActivo(Permisos.moduloSolicitudes)
        let conDocumentos = moduloHabilitado && permite(Permisos.documentos)
        let conFormularios = moduloHabilitado && permite(Permisos.formularios)
        if !conDocumentos { solicitudes = [] }
        if !conFormularios { formularios = [] }
        guard conDocumentos || conFormularios else {
            estado = .sinAcceso
            return
        }

        var fallo: EstadoCargaSolicitudes?
        if conFormularios {
            do {
                let lista: [ResumenFormulario] = try await api.pedir(.get, Rutas.formularios, consulta: ["onlyOpen": "false"])
                guard sesion.identidad == duenio else { return }
                formularios = lista
            } catch is CancellationError {
                return
            } catch {
                guard sesion.identidad == duenio else { return }
                errorFormularios = true
                if !conDocumentos { fallo = (error as? ErrorAPI)?.estado == 403 ? .sinAcceso : .error }
            }
        }
        if conDocumentos {
            do {
                let lista: [SolicitudDocumento] = try await api.pedir(.get, Rutas.solicitudes, consulta: ["onlyOpen": "false"])
                guard sesion.identidad == duenio else { return }
                solicitudes = lista
                enviadasRecientes = []
            } catch is CancellationError {
                return
            } catch {
                guard sesion.identidad == duenio else { return }
                // En segundo plano se conserva lo que ya se ve
                if !(silencioso && estado == .lista) {
                    errorDocumentos = true
                    if !conFormularios { fallo = (error as? ErrorAPI)?.estado == 403 ? .sinAcceso : .error }
                }
            }
        }
        if let fallo {
            // Una recarga silenciosa fallida no tumba una bandeja que ya se veía
            if !(silencioso && estado == .lista) { estado = fallo }
        } else if errorDocumentos && errorFormularios && !(silencioso && estado == .lista) {
            estado = .error
        } else {
            estado = .lista
        }
        if subidaDisponible.estaDisponible, politicaSubida == nil { politicaSubida = await politica("Documents") }
    }

    func notificarCambio() {
        recargaPendiente?.cancel()
        recargaPendiente = Task { [weak self] in
            // Mismo respiro que el badge del portal web (debounce de 600 ms)
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.cargar(silencioso: true)
        }
    }

    // MARK: Subida a una solicitud

    private func politica(_ carpeta: String) async -> PoliticaSubidaSolicitudes? {
        if let guardada = politicas[carpeta] { return guardada }
        let nueva: PoliticaSubidaSolicitudes? = try? await api.pedir(.get, Rutas.politica, consulta: ["folderType": carpeta])
        if let nueva { politicas[carpeta] = nueva }
        return nueva
    }

    /// Pasos 1 y 2: `POST /storage/files/uploads` + POST firmado. Devuelve el `fileId` (aún sin completar).
    private func subirAlAlmacen(_ archivo: ArchivoSolicitud, carpeta: String, anio: Int?,
                                progreso: @escaping @MainActor (Int) -> Void) async throws -> String {
        guard let cliente = sesion.idCliente, !cliente.isEmpty else { throw ErrorSolicitudes.sinSesion }
        let cuerpo: [String: ValorJSON] = [
            "originalName": .texto(archivo.nombre),
            "contentType": .texto(archivo.tipo),
            "sizeBytes": .entero(archivo.tamano),
            "ownerType": .texto("Customer"),
            "ownerId": .texto(cliente),
            "folderType": .texto(carpeta),
            "taxYear": anio.map { ValorJSON.entero($0) } ?? .nulo,
        ]
        let iniciada: SubidaIniciadaSolicitudes = try await api.pedir(.post, "\(Rutas.archivos)/uploads", cuerpo: cuerpo)
        try await SubidaFirmadaSolicitudes.enviar(a: iniciada.uploadUrl, campos: iniciada.formData ?? [:], archivo: archivo,
                                                  progreso: progreso)
        return iniciada.fileId
    }

    private func completar(_ idArchivo: String) async throws {
        try await api.enviar(.post, "\(Rutas.archivos)/\(idArchivo)/complete", cuerpo: [String: String]())
    }

    private func esperarEscaneo(_ idArchivo: String) async throws -> ArchivoAlmacenSolicitudes {
        var archivo: ArchivoAlmacenSolicitudes = try await api.pedir(.get, "\(Rutas.archivos)/\(idArchivo)")
        var intento = 0
        while archivo.pendiente, intento < Self.intentosDeEscaneo {
            try await Task.sleep(for: Self.pausaDeEscaneo)
            archivo = try await api.pedir(.get, "\(Rutas.archivos)/\(idArchivo)")
            intento += 1
        }
        return archivo
    }

    @discardableResult
    func subir(_ archivo: ArchivoSolicitud, aSolicitud id: String) async -> ResultadoSubidaSolicitud {
        let nombre = archivo.nombre
        guard subidas[id] == nil else { return .fallo("Ya hay una subida en curso para esta solicitud.") }
        guard subidaDisponible.estaDisponible else {
            return .fallo("Tu oficina no ha habilitado las subidas para ti. Comunícate con ella para enviar esto.")
        }
        // Lo que la oficina deja subir (tipo y tamaño); el servidor vuelve a validar
        let vigente = await politica("Documents")
        if politicaSubida == nil { politicaSubida = vigente }
        if let rechazo = TextosSubidaSolicitudes.rechazo(archivo, politica: vigente) { return .fallo(rechazo) }

        subidas[id] = SubidaSolicitud(nombreArchivo: nombre, fase: .subiendo, porcentaje: 0)
        defer { subidas[id] = nil }
        do {
            // El bucket Documents exige año fiscal: el año en curso, igual que el portal web
            let anio = Calendar.current.component(.year, from: .now)
            let idArchivo = try await subirAlAlmacen(archivo, carpeta: "Documents", anio: anio) { [weak self] porcentaje in
                guard let self, self.subidas[id]?.fase == .subiendo else { return }
                self.subidas[id]?.porcentaje = porcentaje
            }
            try await completar(idArchivo)
            subidas[id] = SubidaSolicitud(nombreArchivo: nombre, fase: .revisando, porcentaje: 100)
            let escaneado = try await esperarEscaneo(idArchivo)
            let vinculo: [String: ValorJSON] = [
                "fileId": .texto(idArchivo),
                "displayName": .texto(nombre),
                "contentType": .texto(archivo.tipo),
                "sizeBytes": .entero(archivo.tamano),
            ]
            try await api.enviar(.post, "\(Rutas.solicitudes)/\(id)/documents", cuerpo: vinculo)
            enviadasRecientes.insert(id)
            Task { [weak self] in await self?.cargar(silencioso: true) }

            if escaneado.status == "BlockedByPolicy" {
                return .bloqueado("\(nombre) se bloqueó porque va contra nuestra política de contenido. Envía otro archivo.")
            }
            if escaneado.bloqueado {
                return .bloqueado("\(nombre) fue bloqueado por nuestro escaneo de seguridad. Envía otro archivo.")
            }
            if escaneado.status == "PendingReview" {
                return .enRevisionDeContenido(
                    "\(nombre) está en revisión según nuestra política de contenido. Tu oficina lo recibirá cuando se apruebe.")
            }
            return .enviado("\(nombre) enviado. Tu oficina lo revisará.")
        } catch {
            return .fallo(TextosSubidaSolicitudes.rechazoDefinitivo(error, nombre: nombre)
                ?? TextosSubidaSolicitudes.fallo(error, porDefecto: "No pudimos enviar \(nombre). Inténtalo de nuevo."))
        }
    }

    // MARK: Formularios

    private struct CuerpoBorrador: Encodable {
        var answers: RespuestasFormulario
        var rowVersion: String
    }

    /// Solo el 409 de concurrencia es un conflicto de versión; `NotEditable` no se fusiona.
    private func traducir(_ error: Error) -> Error {
        guard let api = error as? ErrorAPI, api.estado == 409 else { return error }
        if api.codigo == "FormRequest.NotEditable" { return ErrorSolicitudes.noEditable }
        if api.codigo == nil || api.codigo == "FormRequest.ConcurrencyConflict" { return ErrorSolicitudes.conflicto }
        return error
    }

    func detalleFormulario(id: String) async throws -> DetalleFormulario {
        try await api.pedir(.get, "\(Rutas.formularios)/\(id)")
    }

    func abrirFormulario(id: String) async throws -> String {
        let version: VersionFormulario = try await api.pedir(.post, "\(Rutas.formularios)/\(id)/open", cuerpo: [String: String]())
        return version.rowVersion
    }

    func guardarBorrador(id: String, respuestas: RespuestasFormulario, rowVersion: String) async throws -> ResultadoGuardadoBorrador {
        do {
            return try await api.pedir(.put, "\(Rutas.formularios)/\(id)/draft",
                                       cuerpo: CuerpoBorrador(answers: respuestas, rowVersion: rowVersion))
        } catch {
            throw traducir(error)
        }
    }

    func aceptarConsentimiento(id: String, idComponente: String) async throws -> ConsentimientoRegistrado {
        try await api.pedir(.post, "\(Rutas.formularios)/\(id)/consents", cuerpo: ["componentId": idComponente])
    }

    func prepararAdjunto(_ archivo: ArchivoSolicitud, progreso: @escaping (Int) -> Void) async throws -> String {
        // Además del tope del campo, lo que la oficina admite en la carpeta de formularios
        if let rechazo = TextosSubidaSolicitudes.rechazo(archivo, politica: await politica("ClientForms")) {
            throw ErrorSolicitudes.archivoRechazado(rechazo)
        }
        do {
            return try await subirAlAlmacen(archivo, carpeta: "ClientForms", anio: nil) { progreso($0) }
        } catch {
            if let definitivo = TextosSubidaSolicitudes.rechazoDefinitivo(error, nombre: archivo.nombre) {
                throw ErrorSolicitudes.archivoRechazado(definitivo)
            }
            throw error
        }
    }

    func registrarAdjunto(id: String, idComponente: String, idFila: String?, idArchivo: String,
                          archivo: ArchivoSolicitud) async throws -> AdjuntoFormularioRegistrado {
        let cuerpo: [String: ValorJSON] = [
            "componentId": .texto(idComponente),
            "rowId": idFila.map { ValorJSON.texto($0) } ?? .nulo,
            "fileId": .texto(idArchivo),
            "displayName": .texto(archivo.nombre),
            "contentType": .texto(archivo.tipo),
            "sizeBytes": .entero(archivo.tamano),
        ]
        do {
            return try await api.pedir(.post, "\(Rutas.formularios)/\(id)/attachments", cuerpo: cuerpo)
        } catch {
            if let definitivo = TextosSubidaSolicitudes.rechazoDefinitivo(error, nombre: archivo.nombre) {
                throw ErrorSolicitudes.archivoRechazado(definitivo)
            }
            throw traducir(error)
        }
    }

    func completarAdjunto(idArchivo: String) async throws {
        try await completar(idArchivo)
    }

    func quitarAdjunto(id: String, idAdjunto: String) async throws -> String {
        let version: VersionFormulario = try await api.pedir(.delete, "\(Rutas.formularios)/\(id)/attachments/\(idAdjunto)")
        return version.rowVersion
    }

    func asegurarIdentificador(id: String, idComponente: String, idFila: String?, tipo: String,
                               valor: String) async throws -> IdentificadorAsegurado {
        let cuerpo: [String: ValorJSON] = [
            "componentId": .texto(idComponente),
            "rowId": idFila.map { ValorJSON.texto($0) } ?? .nulo,
            "kind": .texto(tipo),
            "value": .texto(valor),
        ]
        return try await api.pedir(.post, "\(Rutas.formularios)/\(id)/sensitive-answers", cuerpo: cuerpo)
    }

    func enviarFormulario(id: String, rowVersion: String) async throws -> ResultadoEnvioFormulario {
        do {
            return try await api.pedir(.post, "\(Rutas.formularios)/\(id)/submit", cuerpo: ["rowVersion": rowVersion])
        } catch {
            throw traducir(error)
        }
    }

    func enlaceDeCopia(idArchivo: String) async throws -> URL {
        let enlace: EnlaceDescargaSolicitudes = try await api.pedir(.post, "\(Rutas.archivos)/\(idArchivo)/download-url",
                                                                    cuerpo: [String: String]())
        guard let url = URL(string: enlace.downloadUrl) else { throw ErrorApp.mensaje("El enlace de descarga no es válido.") }
        return url
    }
}
