import Foundation
import UniformTypeIdentifiers

/// Lógica pura de la bóveda de documentos (`vault.logic.ts`): todo se calcula en el iPhone con los
/// datos de `GET /storage/files`, `GET /storage/folders` y los `documents[].fileId` de las solicitudes.
enum LogicaDocumentos {
    /// "Agregados recientemente" = últimos 30 días.
    static let diasRecientes = 30
    /// Tamaño de página de la lista global: coincide con el tope real del servidor (100).
    static let paginaGlobal = 100
    /// Filas visibles por tanda ("Cargar más").
    static let paginaVisible = 25
    /// Auto-refresco mientras hay archivos en revisión: cada 4 s, hasta 8 veces.
    static let intervaloSondeo: Duration = .seconds(4)
    static let maximoSondeos = 8

    // MARK: Años

    static func coincide(_ archivo: ArchivoDocumentos, anio: AnioDocumentos) -> Bool {
        switch anio {
        case .todos: return true
        case .sinAnio: return archivo.taxYear == nil
        case .anio(let a): return archivo.taxYear == a
        }
    }

    /// Todos los años, cada año de mayor a menor y "Sin año fiscal" al final (solo si hay alguno).
    static func pestanasAnio(_ archivos: [ArchivoDocumentos]) -> [PestanaAnioDocumentos] {
        let total = Double(max(archivos.count, 1))
        var pestanas = [PestanaAnioDocumentos(anio: .todos, cuenta: archivos.count, proporcion: 1)]
        for anio in Set(archivos.compactMap(\.taxYear)).sorted(by: >) {
            let cuenta = archivos.filter { $0.taxYear == anio }.count
            pestanas.append(PestanaAnioDocumentos(anio: .anio(anio), cuenta: cuenta, proporcion: Double(cuenta) / total))
        }
        let sin = archivos.filter { $0.taxYear == nil }.count
        if sin > 0 { pestanas.append(PestanaAnioDocumentos(anio: .sinAnio, cuenta: sin, proporcion: Double(sin) / total)) }
        return pestanas
    }

    static func resumen(_ archivos: [ArchivoDocumentos], anio: AnioDocumentos, totalParcial: Bool) -> ResumenAnioDocumentos {
        let delAnio = archivos.filter { coincide($0, anio: anio) }
        return ResumenAnioDocumentos(anio: anio, cuenta: delAnio.count, total: archivos.count, totalParcial: totalParcial,
                                     ultimoAgregado: delAnio.map(\.createdAtUtc).max(),
                                     necesitanAtencion: delAnio.filter { !$0.estaDisponible }.count)
    }

    // MARK: Solicitudes

    /// `fileId` enviado a una solicitud → la solicitud (para "Para: …"). Los adjuntos desvinculados no cuentan.
    static func vinculos(_ solicitudes: [SolicitudVinculadaDocumentos]) -> [String: SolicitudVinculadaDocumentos] {
        var mapa: [String: SolicitudVinculadaDocumentos] = [:]
        for solicitud in solicitudes {
            for documento in solicitud.documents {
                if let id = documento.fileId, !id.isEmpty, documento.status != "Detached" { mapa[id] = solicitud }
            }
        }
        return mapa
    }

    // MARK: Colecciones

    static func enColeccion(_ archivo: ArchivoDocumentos, _ coleccion: ColeccionDocumentos,
                            vinculos: [String: SolicitudVinculadaDocumentos], ahora: Date = .now) -> Bool {
        switch coleccion {
        case .todos: return true
        case .recientes: return ahora.timeIntervalSince(archivo.createdAtUtc) <= Double(diasRecientes) * 86_400
        case .firmados: return archivo.folderType == "Signatures"
        case .solicitudes: return vinculos[archivo.id] != nil
        case .formularios: return archivo.folderType == "ClientForms"
        case .correo: return archivo.folderType == "EmailIncoming" || archivo.folderType == "EmailOutgoing"
        case .atencion: return archivo.status != "Available"
        }
    }

    static func conteos(_ archivos: [ArchivoDocumentos], anio: AnioDocumentos,
                        vinculos: [String: SolicitudVinculadaDocumentos], ahora: Date = .now) -> [ColeccionDocumentos: Int] {
        let delAnio = archivos.filter { coincide($0, anio: anio) }
        var conteos: [ColeccionDocumentos: Int] = [:]
        for coleccion in ColeccionDocumentos.allCases {
            conteos[coleccion] = delAnio.filter { enColeccion($0, coleccion, vinculos: vinculos, ahora: ahora) }.count
        }
        return conteos
    }

    // MARK: Tipo, orden y grupos

    static func extensionDe(_ nombre: String) -> String {
        guard let punto = nombre.lastIndex(of: "."), punto != nombre.startIndex else { return "" }
        return String(nombre[nombre.index(after: punto)...]).lowercased()
    }

    static func categoria(_ nombre: String) -> TipoArchivoDocumentos {
        let ext = extensionDe(nombre)
        if ["pdf", "doc", "docx", "txt", "rtf", "odt"].contains(ext) { return .documento }
        if ["xls", "xlsx", "csv"].contains(ext) { return .hojaCalculo }
        if ["ppt", "pptx"].contains(ext) { return .presentacion }
        if ["jpg", "jpeg", "png", "gif", "bmp", "svg", "webp", "heic"].contains(ext) { return .imagen }
        if ["zip", "rar", "7z"].contains(ext) { return .comprimido }
        return .otro
    }

    static func ordenar(_ archivos: [ArchivoDocumentos], por orden: OrdenDocumentos) -> [ArchivoDocumentos] {
        switch orden {
        case .nombre:
            return archivos.sorted { $0.originalName.localizedCaseInsensitiveCompare($1.originalName) == .orderedAscending }
        case .tamano: return archivos.sorted { $0.sizeBytes > $1.sizeBytes }
        case .recientes: return archivos.sorted { $0.createdAtUtc > $1.createdAtUtc }
        }
    }

    /// Filtro de la lista: texto en el nombre y categoría (nil = todas).
    static func filtrar(_ archivos: [ArchivoDocumentos], busqueda: String, tipo: TipoArchivoDocumentos?) -> [ArchivoDocumentos] {
        let termino = busqueda.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return archivos.filter {
            (termino.isEmpty || $0.originalName.lowercased().contains(termino)) && (tipo == nil || categoria($0.originalName) == tipo)
        }
    }

    /// Grupos por mes conservando el orden (solo tiene sentido con "Más recientes").
    static func gruposPorMes(_ archivos: [ArchivoDocumentos]) -> [GrupoMesDocumentos] {
        var grupos: [GrupoMesDocumentos] = []
        for archivo in archivos {
            let titulo = FormatoDocumentos.mes(archivo.createdAtUtc)
            if let ultimo = grupos.indices.last, grupos[ultimo].titulo == titulo {
                grupos[ultimo].archivos.append(archivo)
            } else {
                grupos.append(GrupoMesDocumentos(titulo: titulo, archivos: [archivo]))
            }
        }
        return grupos
    }

    // MARK: Estado y ubicación

    static func estadoVisible(_ archivo: ArchivoDocumentos) -> EstadoVisibleDocumentos? {
        if archivo.estaPendiente {
            return EstadoVisibleDocumentos(tono: .info, texto: "Buscando virus", corto: "Analizando…", simbolo: "arrow.triangle.2.circlepath")
        }
        if archivo.status == "PendingReview" {
            return EstadoVisibleDocumentos(tono: .aviso, texto: "En revisión", corto: "En revisión", simbolo: "hourglass")
        }
        if archivo.status == "BlockedByPolicy" {
            return EstadoVisibleDocumentos(tono: .peligro, texto: "Bloqueado: va contra nuestra política de contenido",
                                           corto: "Bloqueado", simbolo: "xmark.circle")
        }
        if archivo.estaBloqueado {
            return EstadoVisibleDocumentos(tono: .peligro, texto: "Bloqueado por el análisis de seguridad",
                                           corto: "Bloqueado", simbolo: "xmark.circle")
        }
        if archivo.folderType == "Signatures" {
            return EstadoVisibleDocumentos(tono: .exito, texto: "Firmado", corto: "Firmado", simbolo: "checkmark.circle")
        }
        return nil
    }

    /// Nombre de la ubicación a partir del `folderType` (la lista global no trae la carpeta).
    static func ubicacion(_ archivo: ArchivoDocumentos) -> String {
        switch archivo.folderType {
        case "Receipts": return "Recibos"
        case "Invoices": return "Facturas"
        case "EmailIncoming", "EmailOutgoing": return "Correo"
        case "Tasks": return "Solicitudes"
        case "Signatures": return "Documentos firmados"
        case "Recordings": return "Grabaciones"
        case "Transcripts": return "Transcripciones"
        case "ClientForms": return "Adjuntos de formularios"
        default: return "Documentos"
        }
    }

    // MARK: Fusión del sondeo

    /// Mezcla una página recién traída sobre lo que ya se tiene: actualiza los conocidos y pone delante los nuevos.
    /// Reemplazar la lista borraría lo traído con "Cargar más".
    static func fusionar(_ actuales: [ArchivoDocumentos], con pagina: [ArchivoDocumentos]) -> [ArchivoDocumentos] {
        let frescos = Dictionary(pagina.map { ($0.id, $0) }, uniquingKeysWith: { primero, _ in primero })
        let conocidos = Set(actuales.map(\.id))
        return pagina.filter { !conocidos.contains($0.id) } + actuales.map { frescos[$0.id] ?? $0 }
    }

    // MARK: Formato

    /// `formatBytes` del portal: B, KB (redondeado) o MB con un decimal.
    static func formatoBytes(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(Int((Double(bytes) / 1024).rounded())) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }

    /// Tipo MIME de un archivo local por su extensión.
    static func tipoMIME(nombre: String) -> String {
        UTType(filenameExtension: extensionDe(nombre))?.preferredMIMEType ?? "application/octet-stream"
    }
}

/// Fechas y textos de la bóveda, en español y con la zona del iPhone.
enum FormatoDocumentos {
    private static let local = Locale(identifier: "es_US")

    private static func formateador(_ plantilla: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = local
        f.setLocalizedDateFormatFromTemplate(plantilla)
        return f
    }
    private static let diaMes = formateador("d MMM")
    private static let diaMesAnio = formateador("d MMM y")
    private static let mesAnio = formateador("MMMM y")
    private static let largo = formateador("d MMM y h:mm a")

    /// "14 nov", o "14 nov 2025" si es de otro año.
    static func corta(_ fecha: Date) -> String {
        let mismoAnio = Calendar.current.component(.year, from: fecha) == Calendar.current.component(.year, from: .now)
        return (mismoAnio ? diaMes : diaMesAnio).string(from: fecha).replacingOccurrences(of: ".", with: "")
    }

    /// "hoy", "ayer" o la fecha corta.
    static func relativa(_ fecha: Date) -> String {
        if Calendar.current.isDateInToday(fecha) { return "hoy" }
        if Calendar.current.isDateInYesterday(fecha) { return "ayer" }
        return corta(fecha)
    }

    /// "NOVIEMBRE DE 2026".
    static func mes(_ fecha: Date) -> String { mesAnio.string(from: fecha).uppercased() }

    /// "14 nov 2026, 3:20 p. m.".
    static func larga(_ fecha: Date) -> String { largo.string(from: fecha) }

    /// "1 archivo" / "3 archivos".
    static func archivos(_ n: Int) -> String { "\(n) \(n == 1 ? "archivo" : "archivos")" }

    /// "PDF" para la fila: la extensión en mayúsculas o el nombre de la categoría.
    static func tipo(_ nombre: String) -> String {
        let ext = LogicaDocumentos.extensionDe(nombre)
        return ext.isEmpty || ext.count > 5 ? LogicaDocumentos.categoria(nombre).titulo : ext.uppercased()
    }
}

/// Textos de error y rechazo de la subida (`upload-policy.service.ts`, `throttling.ts`).
enum MensajesDocumentos {
    static let cargaArchivos = "No pudimos cargar tus documentos."
    static let cargaCarpetas = "No pudimos cargar tus carpetas."
    static let cargaCarpeta = "No pudimos cargar esta carpeta."
    static let cargarMas = "No pudimos cargar más archivos. Inténtalo de nuevo."
    static let envioFallido = "No pudimos enviar este archivo. Inténtalo de nuevo."
    static let descargaFallida = "No pudimos descargar este archivo. Inténtalo de nuevo."
    static let vistaPreviaFallida = "No pudimos cargar la vista previa."
    static let noListo = "Este archivo todavía no está listo."
    static let bloqueadoPorSeguridad = "Este archivo fue bloqueado por el análisis de seguridad."
    static let descargaDesactivada = "Tu oficina desactivó la descarga"
    static let vistaPreviaDesactivada = "Tu oficina desactivó la vista previa"
    static let demasiadasSolicitudes = "Estás haciendo solicitudes demasiado rápido. Espera un momento e inténtalo de nuevo."
    static let sobrecarga = "Estamos recibiendo más solicitudes de lo normal. Inténtalo de nuevo en un momento."

    static func archivoVacio(_ nombre: String) -> String { "\(nombre) está vacío. Elige un archivo con contenido." }
    static func tipoNoAdmitido(_ nombre: String) -> String { "\(nombre) no es un tipo de archivo que tu oficina acepte." }

    /// `definitiveUploadRejection`: rechazo del servidor que no se arregla reintentando; nil = fallo pasajero.
    static func rechazoDefinitivo(_ error: Error, nombre: String) -> String? {
        switch (error as? ErrorAPI)?.codigo {
        case "File.UnsupportedType": return tipoNoAdmitido(nombre)
        case "File.TooLarge": return "\(nombre) pesa más de lo que tu oficina permite."
        case "File.InvalidSize": return archivoVacio(nombre)
        case "StorageQuota.Exceeded":
            return "El almacenamiento de tu oficina está lleno, así que este archivo no se puede enviar. Contacta a tu oficina."
        default: return nil
        }
    }

    /// `throttleMessageOr`: el texto de "espera y reintenta" si el error es de límite de peticiones; si no, el de reserva.
    static func limiteO(_ error: Error, porDefecto: String) -> String {
        guard let api = error as? ErrorAPI else {
            return (error as? ErrorApp)?.errorDescription ?? porDefecto
        }
        if api.sinConexion { return ErrorAPI.mensajeSinConexion }
        if api.estado == 429, api.codigo == nil || api.codigo == "RateLimit.Exceeded" { return demasiadasSolicitudes }
        if api.estado == 503, api.codigo == nil || api.codigo == "LoadShedding.Active" { return sobrecarga }
        return porDefecto
    }
}
