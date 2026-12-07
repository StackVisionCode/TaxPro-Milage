import Foundation
import Observation

/// Estado de una carga de la bóveda.
enum EstadoCargaDocumentos: Equatable {
    case cargando
    case listo
    case error(String)

    var mensajeError: String? {
        if case .error(let mensaje) = self { return mensaje }
        return nil
    }
}

/// Solicitudes abiertas de la oficina, lo único que Documentos necesita del módulo de Solicitudes:
/// para el chip "Para: …", la colección "Enviados para solicitudes" y el paso 2 de "Enviar documentos".
/// La implementación por defecto llama a `/tasks/portal` directamente; el agente de navegación puede
/// sustituirla por un adaptador sobre `ServicioSolicitudes` para no pedir la lista dos veces.
@MainActor
protocol FuenteSolicitudesDocumentos: AnyObject {
    /// `GET /tasks/portal/client-requests?onlyOpen=false`.
    func solicitudes() async throws -> [SolicitudVinculadaDocumentos]
    /// `POST /tasks/portal/client-requests/{id}/documents`.
    func adjuntar(_ adjunto: AdjuntoSolicitudDocumentos, aSolicitud id: String) async throws
}

@MainActor
final class FuenteSolicitudesDocumentosAPI: FuenteSolicitudesDocumentos {
    private let api: ClienteAPI

    init(api: ClienteAPI) {
        self.api = api
    }

    func solicitudes() async throws -> [SolicitudVinculadaDocumentos] {
        try await api.pedir(.get, "/tasks/portal/client-requests", consulta: ["onlyOpen": "false"])
    }

    func adjuntar(_ adjunto: AdjuntoSolicitudDocumentos, aSolicitud id: String) async throws {
        try await api.enviar(.post, "/tasks/portal/client-requests/\(id)/documents", cuerpo: adjunto)
    }
}

/// Documentos del cliente con su oficina (`customer-documents.component.ts` + `cloud-storage.service.ts`).
/// Las pantallas observan el estado; los filtros (año, colección, búsqueda, orden) son de cada pantalla
/// y se calculan con `LogicaDocumentos`.
@MainActor
protocol ServicioDocumentos: AnyObject, Observable {
    /// El módulo está disponible para esta oficina y este cliente (`documents` + `cloudstorage.file.view`).
    var disponibilidad: DisponibilidadArchivosPortal { get }
    /// Permiso del portal para subir (`cloudstorage.file.upload`).
    var puedeSubir: Bool { get }
    /// Permiso del portal para descargar y ver (`cloudstorage.file.download`).
    var puedeDescargar: Bool { get }
    /// La regla general de la oficina para este cliente niega la subida.
    var subidaDenegadaPorOficina: Bool { get }
    /// Nombre de la oficina para los textos ("tu oficina" si no se conoce).
    var nombreOficina: String { get }

    /// Lista global cargada hasta ahora (páginas de 100).
    var archivos: [ArchivoDocumentos] { get }
    var estadoArchivos: EstadoCargaDocumentos { get }
    /// El servidor tiene más archivos de los cargados: los totales llevan "+".
    var hayMasEnServidor: Bool { get }
    var cargandoMas: Bool { get }
    var carpetasRaiz: [CarpetaDocumentos] { get }
    var estadoCarpetas: EstadoCargaDocumentos { get }
    /// Solicitudes de la oficina (todas); vacío si no hay acceso.
    var solicitudes: [SolicitudVinculadaDocumentos] { get }
    /// false si el cliente no tiene acceso a las solicitudes: sin vínculos y solo subida general.
    var solicitudesDisponibles: Bool { get }

    /// Carga acceso, archivos, carpetas raíz y solicitudes. No lanza: los fallos quedan en los estados.
    func cargar() async
    func recargarArchivos() async
    func recargarCarpetas() async
    /// Siguiente página de la lista global.
    func cargarMasArchivos() async throws
    /// Contenido de una carpeta (nil = raíz), paginado.
    func contenidoCarpeta(id: String?, saltar: Int, tomar: Int) async throws -> ContenidoCarpetaDocumentos
    func archivo(id: String) async throws -> ArchivoDocumentos
    /// Baja el archivo a una carpeta temporal y devuelve su URL local.
    func descargar(_ archivo: ArchivoDocumentos, proposito: PropositoDescargaDocumentos) async throws -> URL
    /// Lo que la oficina deja subir a Documentos; nil si no se pudo consultar (entonces valida el servidor).
    func politicaSubida() async -> PoliticaSubidaDocumentos?
    /// Sube un archivo y espera el antivirus; con `.solicitud` además lo adjunta a esa solicitud.
    /// Devuelve el archivo como quedó tras el escaneo.
    func enviar(_ archivo: ArchivoLocalPortal, destino: DestinoEnvioDocumentos,
                progreso: @escaping @MainActor (ProgresoSubidaPortal) -> Void) async throws -> ArchivoDocumentos
}

extension ServicioDocumentos {
    /// Total de archivos para el contenedor principal (puede ser parcial: ver `hayMasEnServidor`).
    var totalArchivos: Int { archivos.count }
    /// "48" o "100+".
    var totalArchivosTexto: String { "\(archivos.count)\(hayMasEnServidor ? "+" : "")" }
    /// Se puede ofrecer "Enviar documentos".
    var puedeEnviarDocumentos: Bool { puedeSubir && !subidaDenegadaPorOficina }

    var vinculos: [String: SolicitudVinculadaDocumentos] {
        solicitudesDisponibles ? LogicaDocumentos.vinculos(solicitudes) : [:]
    }
    /// Solicitudes que aceptan archivos (pendientes o enviadas).
    var solicitudesAbiertas: [SolicitudVinculadaDocumentos] {
        solicitudesDisponibles ? solicitudes.filter(\.estaAbierta) : []
    }
    var pestanasAnio: [PestanaAnioDocumentos] { LogicaDocumentos.pestanasAnio(archivos) }

    func conteos(anio: AnioDocumentos) -> [ColeccionDocumentos: Int] {
        LogicaDocumentos.conteos(archivos, anio: anio, vinculos: vinculos)
    }
    func resumen(anio: AnioDocumentos) -> ResumenAnioDocumentos {
        LogicaDocumentos.resumen(archivos, anio: anio, totalParcial: hayMasEnServidor)
    }
    /// Archivos de un año y una colección, sin ordenar.
    func archivos(anio: AnioDocumentos, coleccion: ColeccionDocumentos) -> [ArchivoDocumentos] {
        let vinculos = vinculos
        return archivos.filter {
            LogicaDocumentos.coincide($0, anio: anio) && LogicaDocumentos.enColeccion($0, coleccion, vinculos: vinculos)
        }
    }

    /// Se puede abrir la vista previa de este archivo. Como en el portal, exige el permiso de descarga del portal.
    func puedeVer(_ archivo: ArchivoDocumentos) -> Bool {
        archivo.estaDisponible && puedeDescargar && !archivo.vistaPreviaDenegada
    }
    /// Se puede descargar o compartir este archivo.
    func puedeBajar(_ archivo: ArchivoDocumentos) -> Bool {
        archivo.estaDisponible && puedeDescargar && !archivo.descargaDenegada
    }
    /// Por qué la descarga está bloqueada (nota de la oficina o texto fijo); nil si no lo está.
    func motivoSinDescarga(_ archivo: ArchivoDocumentos) -> String? {
        if !archivo.estaDisponible { return MensajesDocumentos.noListo }
        if !puedeDescargar { return MensajesDocumentos.descargaDesactivada }
        if archivo.descargaDenegada { return archivo.notaDeLaOficina ?? MensajesDocumentos.descargaDesactivada }
        return nil
    }
    func motivoSinVistaPrevia(_ archivo: ArchivoDocumentos) -> String? {
        if !archivo.estaDisponible {
            return archivo.estaBloqueado ? MensajesDocumentos.bloqueadoPorSeguridad : MensajesDocumentos.noListo
        }
        if !puedeDescargar { return MensajesDocumentos.vistaPreviaDesactivada }
        if archivo.vistaPreviaDenegada { return archivo.notaDeLaOficina ?? MensajesDocumentos.vistaPreviaDesactivada }
        return nil
    }
}

// MARK: - API

@MainActor @Observable
final class ServicioDocumentosAPI: ServicioDocumentos {
    private(set) var disponibilidad: DisponibilidadArchivosPortal = .disponible
    private(set) var puedeSubir = true
    private(set) var puedeDescargar = true
    private(set) var subidaDenegadaPorOficina = false
    private(set) var nombreOficina = "tu oficina"
    private(set) var archivos: [ArchivoDocumentos] = []
    private(set) var estadoArchivos: EstadoCargaDocumentos = .cargando
    private(set) var hayMasEnServidor = false
    private(set) var cargandoMas = false
    private(set) var carpetasRaiz: [CarpetaDocumentos] = []
    private(set) var estadoCarpetas: EstadoCargaDocumentos = .cargando
    private(set) var solicitudes: [SolicitudVinculadaDocumentos] = []
    private(set) var solicitudesDisponibles = true

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let acceso: AccesoArchivosPortal
    @ObservationIgnored private let subidor: SubidorArchivosPortal
    @ObservationIgnored private let fuenteSolicitudes: any FuenteSolicitudesDocumentos
    @ObservationIgnored private var politica: PoliticaSubidaDocumentos?
    @ObservationIgnored private var sondeo: Task<Void, Never>?
    @ObservationIgnored private var cuenta: String?

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        acceso = AccesoArchivosPortal(api: api)
        subidor = SubidorArchivosPortal(api: api, sesion: sesion)
        fuenteSolicitudes = FuenteSolicitudesDocumentosAPI(api: api)
    }

    /// Con otra fuente de solicitudes (por ejemplo un adaptador sobre `ServicioSolicitudes`).
    init(api: ClienteAPI, sesion: SesionCliente, solicitudes fuente: any FuenteSolicitudesDocumentos) {
        self.api = api
        self.sesion = sesion
        acceso = AccesoArchivosPortal(api: api)
        subidor = SubidorArchivosPortal(api: api, sesion: sesion)
        fuenteSolicitudes = fuente
    }

    func cargar() async {
        // Otra cuenta en el mismo iPhone no hereda la lista de la anterior.
        if cuenta != sesion.identidad {
            cuenta = sesion.identidad
            sondeo?.cancel()
            archivos = []
            carpetasRaiz = []
            solicitudes = []
            politica = nil
            estadoArchivos = .cargando
            estadoCarpetas = .cargando
        }
        let reglas = await acceso.cargar()
        disponibilidad = reglas.estado(.documentos)
        puedeSubir = reglas.permite(.subirDocumento)
        puedeDescargar = reglas.permite(.descargarDocumento)
        if let nombre = reglas.nombreOficina { nombreOficina = nombre }
        guard disponibilidad.estaDisponible else { return }

        async let listaArchivos: Void = recargarArchivos()
        async let listaCarpetas: Void = recargarCarpetas()
        async let listaSolicitudes: Void = cargarSolicitudes(reglas)
        _ = await (listaArchivos, listaCarpetas, listaSolicitudes)
    }

    func recargarArchivos() async {
        if archivos.isEmpty { estadoArchivos = .cargando }
        do {
            let pagina = try await pagina(saltar: 0)
            // Refrescar no borra lo traído con "Cargar más".
            archivos = archivos.count > LogicaDocumentos.paginaGlobal ? LogicaDocumentos.fusionar(archivos, con: pagina) : pagina
            if archivos.count <= LogicaDocumentos.paginaGlobal { hayMasEnServidor = pagina.count >= LogicaDocumentos.paginaGlobal }
            estadoArchivos = .listo
            programarSondeo()
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            if archivos.isEmpty { estadoArchivos = .error(MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.cargaArchivos)) }
        }
    }

    func recargarCarpetas() async {
        if carpetasRaiz.isEmpty { estadoCarpetas = .cargando }
        do {
            let contenido = try await contenidoCarpeta(id: nil, saltar: 0, tomar: LogicaDocumentos.paginaGlobal)
            carpetasRaiz = contenido.subfolders
            estadoCarpetas = .listo
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            if carpetasRaiz.isEmpty { estadoCarpetas = .error(MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.cargaCarpetas)) }
        }
    }

    func cargarMasArchivos() async throws {
        guard hayMasEnServidor, !cargandoMas else { return }
        cargandoMas = true
        defer { cargandoMas = false }
        let pagina = try await pagina(saltar: archivos.count)
        let conocidos = Set(archivos.map(\.id))
        archivos += pagina.filter { !conocidos.contains($0.id) }
        hayMasEnServidor = pagina.count >= LogicaDocumentos.paginaGlobal
    }

    func contenidoCarpeta(id: String?, saltar: Int, tomar: Int) async throws -> ContenidoCarpetaDocumentos {
        guard let idCliente = sesion.idCliente, !idCliente.isEmpty else { throw ErrorApp.sinSesionDeCliente }
        var consulta = ["ownerType": "Customer", "ownerId": idCliente, "skip": String(saltar), "take": String(tomar)]
        if let id, !id.isEmpty { consulta["parentFolderId"] = id }
        let contenido: ContenidoCarpetaDocumentos = try await api.pedir(.get, "/storage/folders", consulta: consulta)
        // La regla general llega en cualquier carga de carpetas; sin ella no hay restricción.
        subidaDenegadaPorOficina = contenido.customerBaselineCapabilities.map { !$0.upload } ?? false
        return contenido
    }

    func archivo(id: String) async throws -> ArchivoDocumentos {
        try await subidor.archivo(id: id)
    }

    func descargar(_ archivo: ArchivoDocumentos, proposito: PropositoDescargaDocumentos) async throws -> URL {
        let consulta = proposito == .vistaPrevia ? ["purpose": "preview"] : [:]
        let enlace: UrlDescargaDocumentos = try await api.pedir(
            .post, Entorno.Rutas.archivos + "/\(archivo.id)/download-url", consulta: consulta, cuerpo: Vacio())
        guard let url = URL(string: enlace.downloadUrl) else { throw ErrorApp.mensaje(MensajesDocumentos.descargaFallida) }
        return try await DescargadorArchivosPortal.descargar(url, nombre: archivo.originalName, clave: archivo.id)
    }

    func politicaSubida() async -> PoliticaSubidaDocumentos? {
        if let politica { return politica }
        politica = try? await api.pedir(.get, "/storage/upload-policy", consulta: ["folderType": "Documents"])
        return politica
    }

    func enviar(_ archivo: ArchivoLocalPortal, destino: DestinoEnvioDocumentos,
                progreso: @escaping @MainActor (ProgresoSubidaPortal) -> Void) async throws -> ArchivoDocumentos {
        let idArchivo = try await subidor.subir(archivo, progreso: progreso)
        let escaneado = try await subidor.esperarEscaneo(idArchivo: idArchivo)
        if case .solicitud(let idSolicitud) = destino {
            // Se vincula igual que en el portal, aunque el antivirus lo haya bloqueado.
            try await fuenteSolicitudes.adjuntar(
                AdjuntoSolicitudDocumentos(fileId: idArchivo, displayName: archivo.nombre, contentType: archivo.tipo, sizeBytes: archivo.tamano),
                aSolicitud: idSolicitud)
            if let nuevas = try? await fuenteSolicitudes.solicitudes() { solicitudes = nuevas }
        }
        progreso(ProgresoSubidaPortal(fase: escaneado.estaBloqueado ? .bloqueado : .enviado, porcentaje: 100))
        archivos = LogicaDocumentos.fusionar(archivos, con: [escaneado])
        return escaneado
    }

    // MARK: Interior

    private func pagina(saltar: Int) async throws -> [ArchivoDocumentos] {
        try await api.pedir(.get, Entorno.Rutas.archivos,
                            consulta: ["skip": String(saltar), "take": String(LogicaDocumentos.paginaGlobal)])
    }

    private func cargarSolicitudes(_ reglas: ReglasArchivosPortal) async {
        // Como el portal: sin `tasks.portal.client_requests` no se pide la lista.
        guard reglas.puede("tasks.portal.client_requests") else {
            solicitudes = []
            solicitudesDisponibles = false
            return
        }
        do {
            solicitudes = try await fuenteSolicitudes.solicitudes()
            solicitudesDisponibles = true
        } catch {
            // Un 403 deja la bóveda sin vínculos; otro fallo conserva lo último conocido.
            if (error as? ErrorAPI)?.estado == 403 { solicitudesDisponibles = false }
        }
    }

    /// Mientras haya archivos en revisión se vuelve a consultar en segundo plano (4 s × 8), fusionando.
    private func programarSondeo() {
        sondeo?.cancel()
        guard archivos.contains(where: \.estaPendiente) else { return }
        sondeo = Task { [weak self] in
            for _ in 0..<LogicaDocumentos.maximoSondeos {
                try? await Task.sleep(for: LogicaDocumentos.intervaloSondeo)
                guard !Task.isCancelled, let self else { return }
                guard let pagina = try? await self.pagina(saltar: 0) else { continue }
                self.archivos = LogicaDocumentos.fusionar(self.archivos, con: pagina)
                if !self.archivos.contains(where: \.estaPendiente) { return }
            }
        }
    }
}

// MARK: - Muestra

/// Documentos de ejemplo en memoria (vistas previas y `-uiPreviewData`).
@MainActor @Observable
final class ServicioDocumentosMuestra: ServicioDocumentos {
    private(set) var disponibilidad: DisponibilidadArchivosPortal = .disponible
    private(set) var puedeSubir = true
    private(set) var puedeDescargar = true
    private(set) var subidaDenegadaPorOficina = false
    private(set) var nombreOficina = "Peña Tax Services"
    private(set) var archivos: [ArchivoDocumentos] = []
    private(set) var estadoArchivos: EstadoCargaDocumentos = .cargando
    private(set) var hayMasEnServidor = false
    private(set) var cargandoMas = false
    private(set) var carpetasRaiz: [CarpetaDocumentos] = []
    private(set) var estadoCarpetas: EstadoCargaDocumentos = .cargando
    private(set) var solicitudes: [SolicitudVinculadaDocumentos] = []
    private(set) var solicitudesDisponibles = true

    init() {}

    func cargar() async {
        guard archivos.isEmpty else { return }
        try? await Task.sleep(for: .seconds(0.35))
        archivos = MuestrasDocumentos.archivos
        carpetasRaiz = MuestrasDocumentos.carpetas
        solicitudes = MuestrasDocumentos.solicitudes
        estadoArchivos = .listo
        estadoCarpetas = .listo
    }

    func recargarArchivos() async { await cargar() }
    func recargarCarpetas() async { await cargar() }
    func cargarMasArchivos() async throws {}

    func contenidoCarpeta(id: String?, saltar: Int, tomar: Int) async throws -> ContenidoCarpetaDocumentos {
        try? await Task.sleep(for: .seconds(0.3))
        guard let id else {
            return ContenidoCarpetaDocumentos(subfolders: MuestrasDocumentos.carpetas, folderCount: MuestrasDocumentos.carpetas.count, fileCount: 0)
        }
        let delaCarpeta = MuestrasDocumentos.archivosDeCarpeta[id] ?? []
        let pagina = Array(delaCarpeta.dropFirst(saltar).prefix(tomar))
        let hijas = MuestrasDocumentos.subcarpetas.filter { $0.parentFolderId == id }
        return ContenidoCarpetaDocumentos(subfolders: hijas, files: pagina, folderCount: hijas.count, fileCount: delaCarpeta.count)
    }

    func archivo(id: String) async throws -> ArchivoDocumentos {
        guard let archivo = archivos.first(where: { $0.id == id }) else { throw ErrorApp.mensaje("No encontramos ese archivo.") }
        return archivo
    }

    func descargar(_ archivo: ArchivoDocumentos, proposito: PropositoDescargaDocumentos) async throws -> URL {
        try? await Task.sleep(for: .seconds(0.4))
        // Sin servidor no hay contenido real: se escribe un texto con los datos del archivo de muestra.
        let carpeta = DescargadorArchivosPortal.carpeta().appendingPathComponent("muestra-\(archivo.id)", isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let nombre = (DescargadorArchivosPortal.nombreSeguro(archivo.originalName) as NSString).deletingPathExtension + ".txt"
        let destino = carpeta.appendingPathComponent(nombre)
        let texto = "Archivo de muestra\n\n\(archivo.originalName)\n\(LogicaDocumentos.formatoBytes(archivo.sizeBytes))\n"
        try Data(texto.utf8).write(to: destino)
        return destino
    }

    func politicaSubida() async -> PoliticaSubidaDocumentos? {
        PoliticaSubidaDocumentos(
            folderType: "Documents", maxFileSizeBytes: 25 * 1024 * 1024,
            allowedExtensions: [".pdf", ".jpg", ".jpeg", ".png", ".heic", ".docx", ".xlsx", ".csv", ".txt", ".zip"],
            allowedContentTypes: ["application/pdf", "image/jpeg", "image/png", "image/heic",
                                  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                                  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                                  "text/csv", "text/comma-separated-values", "text/plain", "application/zip"])
    }

    func enviar(_ archivo: ArchivoLocalPortal, destino: DestinoEnvioDocumentos,
                progreso: @escaping @MainActor (ProgresoSubidaPortal) -> Void) async throws -> ArchivoDocumentos {
        for porcentaje in stride(from: 0, through: 90, by: 30) {
            progreso(ProgresoSubidaPortal(fase: .subiendo, porcentaje: porcentaje))
            try await Task.sleep(for: .seconds(0.3))
        }
        progreso(ProgresoSubidaPortal(fase: .escaneando, porcentaje: 100))
        try await Task.sleep(for: .seconds(0.6))
        let nuevo = ArchivoDocumentos(
            id: UUID().uuidString, taxYear: Calendar.current.component(.year, from: .now), originalName: archivo.nombre,
            declaredContentType: archivo.tipo, sizeBytes: archivo.tamano, status: "Available", createdAtUtc: .now, scannedAtUtc: .now)
        archivos.insert(nuevo, at: 0)
        if case .solicitud(let id) = destino, let indice = solicitudes.firstIndex(where: { $0.id == id }) {
            solicitudes[indice].documents.append(
                DocumentoSolicitudVinculada(id: UUID().uuidString, fileId: nuevo.id, displayName: nuevo.originalName, status: "Pending"))
            solicitudes[indice].status = "Submitted"
        }
        progreso(ProgresoSubidaPortal(fase: .enviado, porcentaje: 100))
        return nuevo
    }
}

/// Datos de ejemplo de la bóveda.
enum MuestrasDocumentos {
    private static func hace(dias: Double) -> Date { Date.now.addingTimeInterval(-dias * 86_400) }
    private static var anioActual: Int { Calendar.current.component(.year, from: .now) }

    private static func archivo(_ id: String, _ nombre: String, kb: Int, dias: Double, anio: Int?, carpeta: String = "Documents",
                                estado: String = "Available", capacidades: CapacidadesDocumentos? = nil,
                                nota: String? = nil) -> ArchivoDocumentos {
        ArchivoDocumentos(
            id: id, folderType: carpeta, taxYear: anio, originalName: nombre,
            declaredContentType: LogicaDocumentos.tipoMIME(nombre: nombre), sizeBytes: kb * 1024, status: estado,
            createdAtUtc: hace(dias: dias), scannedAtUtc: estado == "Available" ? hace(dias: dias) : nil,
            effectiveCapabilities: capacidades, denyReason: nota)
    }

    static var archivos: [ArchivoDocumentos] {
        let actual = anioActual, anterior = anioActual - 1
        return [
            archivo("doc-01", "W-2 Acme Logistics.pdf", kb: 412, dias: 0.2, anio: anterior, estado: "PendingReview"),
            archivo("doc-02", "1099-INT Chase.jpg", kb: 2150, dias: 0.4, anio: anterior, estado: "Scanning"),
            archivo("doc-03", "Carta de compromiso \(anterior).pdf", kb: 182, dias: 6, anio: anterior, carpeta: "Signatures"),
            archivo("doc-04", "Formulario 8879 firmado.pdf", kb: 240, dias: 9, anio: anterior, carpeta: "Signatures"),
            archivo("doc-05", "Recibos de gasolina marzo.zip", kb: 5320, dias: 12, anio: anterior, carpeta: "Receipts"),
            archivo("doc-06", "Estado de cuenta enero.pdf", kb: 890, dias: 15, anio: anterior, carpeta: "EmailIncoming"),
            archivo("doc-07", "Gastos del vehículo.xlsx", kb: 64, dias: 21, anio: anterior, carpeta: "ClientForms"),
            archivo("doc-08", "Licencia de conducir.png", kb: 1480, dias: 28, anio: nil),
            archivo("doc-09", "Declaración \(anterior - 1) completa.pdf", kb: 3260, dias: 40, anio: anterior - 1,
                    capacidades: CapacidadesDocumentos(download: false), nota: "Pide una copia en la oficina."),
            archivo("doc-10", "Factura de servicios.pdf", kb: 96, dias: 55, anio: actual, carpeta: "Invoices"),
            archivo("doc-11", "Archivo sospechoso.docx", kb: 35, dias: 60, anio: actual, estado: "Infected"),
            archivo("doc-12", "Póliza de seguro.pdf", kb: 720, dias: 75, anio: actual),
            archivo("doc-13", "1098 Hipoteca.pdf", kb: 310, dias: 90, anio: anterior),
            archivo("doc-14", "Resumen de millas.csv", kb: 18, dias: 120, anio: anterior, carpeta: "EmailOutgoing"),
        ]
    }

    static let carpetas: [CarpetaDocumentos] = [
        CarpetaDocumentos(id: "car-1", name: "Impuestos", relativePath: "Impuestos"),
        CarpetaDocumentos(id: "car-2", name: "Recibos", relativePath: "Recibos"),
        CarpetaDocumentos(id: "car-3", name: "Identificación", relativePath: "Identificación",
                          effectiveCapabilities: CapacidadesDocumentos(upload: false),
                          denyReason: "Los documentos de identidad se entregan en persona."),
        CarpetaDocumentos(id: "car-4", name: "Vacía", relativePath: "Vacía"),
    ]

    static let subcarpetas: [CarpetaDocumentos] = [
        CarpetaDocumentos(id: "car-1a", parentFolderId: "car-1", name: "Formularios W-2", relativePath: "Impuestos/Formularios W-2"),
    ]

    static var archivosDeCarpeta: [String: [ArchivoDocumentos]] {
        let todos = archivos
        func elegir(_ ids: [String]) -> [ArchivoDocumentos] { todos.filter { ids.contains($0.id) } }
        return [
            "car-1": elegir(["doc-03", "doc-04", "doc-09", "doc-13"]),
            "car-1a": elegir(["doc-01"]),
            "car-2": elegir(["doc-05", "doc-10"]),
            "car-3": elegir(["doc-08"]),
        ]
    }

    static var solicitudes: [SolicitudVinculadaDocumentos] {
        [
            SolicitudVinculadaDocumentos(
                id: "sol-1", title: "W-2", status: "Submitted", dueAtUtc: Date.now.addingTimeInterval(5 * 86_400),
                documents: [DocumentoSolicitudVinculada(id: "adj-1", fileId: "doc-01", displayName: "W-2 Acme Logistics.pdf", status: "UnderReview")]),
            SolicitudVinculadaDocumentos(id: "sol-2", title: "Formulario 1099-INT", status: "Pending",
                                         dueAtUtc: Date.now.addingTimeInterval(9 * 86_400)),
            SolicitudVinculadaDocumentos(id: "sol-3", title: "Comprobante de domicilio", status: "Accepted"),
        ]
    }
}
