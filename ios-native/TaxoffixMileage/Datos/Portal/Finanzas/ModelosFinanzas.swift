import Foundation

// DTOs de `/financial/portal/import-batches` (`core/financial/portal-financial.model.ts`).
// Las propiedades llevan el nombre del JSON.

/// Estado de un estado de cuenta. El servidor lo manda como texto; versiones previas, como índice.
enum EstadoImportacionFinanzas: String, CaseIterable, Equatable, Hashable {
    case awaitingScan = "AwaitingScan"
    case ready = "Ready"
    case processing = "Processing"
    case completed = "Completed"
    case needsReview = "NeedsReview"
    case rejected = "Rejected"
    case failed = "Failed"

    /// Etiqueta para el cliente, sin jerga interna.
    var etiqueta: String {
        switch self {
        case .awaitingScan: return "Revisión de seguridad"
        case .ready: return "En cola"
        case .processing: return "Procesando"
        case .completed: return "Recibido"
        case .needsReview: return "Con tu oficina"
        case .rejected: return "No aceptado"
        case .failed: return "No se pudo leer"
        }
    }
    var tono: TonoFinanzas {
        switch self {
        case .awaitingScan: return .neutro
        case .ready, .processing: return .info
        case .completed, .needsReview: return .exito
        case .rejected, .failed: return .peligro
        }
    }
    /// Todavía en curso: la pantalla se actualiza sola.
    var estaPendiente: Bool { self == .awaitingScan || self == .ready || self == .processing }
}

extension EstadoImportacionFinanzas: Codable {
    /// `toImportStatus`: texto (sin distinguir mayúsculas) o índice; lo desconocido cuenta como fallido.
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let indice = try? c.decode(Int.self) {
            self = Self.allCases.indices.contains(indice) ? Self.allCases[indice] : .failed
        } else {
            let texto = ((try? c.decode(String.self)) ?? "").lowercased()
            self = Self.allCases.first { $0.rawValue.lowercased() == texto } ?? .failed
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

enum TonoFinanzas: Equatable { case neutro, info, exito, aviso, peligro }

/// Un estado de cuenta dentro de un envío (`PortalImportDocument`).
struct DocumentoImportacionFinanzas: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var fileId: String? = nil
    var status: EstadoImportacionFinanzas
    /// Código interno del fallo; nunca se muestra tal cual (ver `motivo`).
    var failureReason: String? = nil
    var updatedAtUtc: Date? = nil

    /// Motivo del fallo en palabras del cliente; nil si no falló.
    var motivo: String? { MensajesFinanzas.motivoDeFallo(failureReason) }
}

/// Detalle de un envío (`PortalImportBatch`).
struct EnvioFinanzas: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var customerId: String? = nil
    var createdAtUtc: Date
    var documents: [DocumentoImportacionFinanzas] = []

    var hayPendientes: Bool { documents.contains { $0.status.estaPendiente } }
}

extension EnvioFinanzas {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        customerId = try? c.decodeIfPresent(String.self, forKey: .customerId)
        createdAtUtc = (try? c.decodeIfPresent(Date.self, forKey: .createdAtUtc)) ?? Date(timeIntervalSince1970: 0)
        documents = (try? c.decodeIfPresent([DocumentoImportacionFinanzas].self, forKey: .documents)) ?? []
    }
}

/// Conteo de estados de cuenta por estado (`PortalImportDocumentCounts`).
struct ConteosEnvioFinanzas: Codable, Equatable, Hashable {
    var total = 0
    var awaitingScan = 0
    var ready = 0
    var processing = 0
    var completed = 0
    var needsReview = 0
    var rejected = 0
    var failed = 0

    var hayPendientes: Bool { awaitingScan + ready + processing > 0 }

    /// `batchOverallStatus`: estado general del envío para la lista.
    var estadoGeneral: EstadoGeneralEnvioFinanzas {
        if hayPendientes { return .procesando }
        if failed + rejected > 0 { return .requiereAtencion }
        return .recibido
    }
}

extension ConteosEnvioFinanzas {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func entero(_ clave: CodingKeys) -> Int { (try? c.decodeIfPresent(Int.self, forKey: clave)) ?? 0 }
        total = entero(.total)
        awaitingScan = entero(.awaitingScan)
        ready = entero(.ready)
        processing = entero(.processing)
        completed = entero(.completed)
        needsReview = entero(.needsReview)
        rejected = entero(.rejected)
        failed = entero(.failed)
    }
}

enum EstadoGeneralEnvioFinanzas: Equatable {
    case procesando, requiereAtencion, recibido

    var etiqueta: String {
        switch self {
        case .procesando: return "Procesando"
        case .requiereAtencion: return "Requiere atención"
        case .recibido: return "Recibido"
        }
    }
    var tono: TonoFinanzas {
        switch self {
        case .procesando: return .info
        case .requiereAtencion: return .peligro
        case .recibido: return .exito
        }
    }
}

/// Fila de la lista de envíos (`PortalImportBatchSummary`).
struct ResumenEnvioFinanzas: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var customerId: String? = nil
    var customerDisplayName: String? = nil
    var createdBy: String? = nil
    var createdAtUtc: Date
    var documentCounts = ConteosEnvioFinanzas()
}

extension ResumenEnvioFinanzas {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        customerId = try? c.decodeIfPresent(String.self, forKey: .customerId)
        customerDisplayName = try? c.decodeIfPresent(String.self, forKey: .customerDisplayName)
        createdBy = try? c.decodeIfPresent(String.self, forKey: .createdBy)
        createdAtUtc = (try? c.decodeIfPresent(Date.self, forKey: .createdAtUtc)) ?? Date(timeIntervalSince1970: 0)
        documentCounts = (try? c.decodeIfPresent(ConteosEnvioFinanzas.self, forKey: .documentCounts)) ?? ConteosEnvioFinanzas()
    }
}

/// `GET /financial/portal/import-batches?page=&pageSize=` (`PortalImportBatchPage`).
struct PaginaEnviosFinanzas: Codable, Equatable {
    var items: [ResumenEnvioFinanzas] = []
    var page: Int? = nil
    var size: Int? = nil
    var totalCount: Int? = nil
    var totalPages: Int? = nil
    var hasMore: Bool? = nil
    var hasPrevious: Bool? = nil
}

extension PaginaEnviosFinanzas {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decodeIfPresent([ResumenEnvioFinanzas].self, forKey: .items)) ?? []
        page = try? c.decodeIfPresent(Int.self, forKey: .page)
        size = try? c.decodeIfPresent(Int.self, forKey: .size)
        totalCount = try? c.decodeIfPresent(Int.self, forKey: .totalCount)
        totalPages = try? c.decodeIfPresent(Int.self, forKey: .totalPages)
        hasMore = try? c.decodeIfPresent(Bool.self, forKey: .hasMore)
        hasPrevious = try? c.decodeIfPresent(Bool.self, forKey: .hasPrevious)
    }
}

/// Cuerpo de `POST /financial/portal/import-batches`.
struct NuevoEnvioFinanzas: Encodable, Equatable {
    var fileIds: [String]
}

// MARK: - Estados de cuenta elegidos

/// Estado local de un archivo elegido para enviar.
enum EstadoArchivoFinanzas: Equatable {
    case listo, subiendo, subido

    var etiqueta: String {
        switch self {
        case .listo: return "Listo para enviar"
        case .subiendo: return "Subiendo…"
        case .subido: return "Subido"
        }
    }
}

/// Estado de cuenta elegido. Conserva el `fileId` si ya subió, para no repetir la subida al reintentar.
struct EstadoDeCuentaElegido: Identifiable, Equatable {
    var archivo: ArchivoLocalPortal
    var idArchivo: String? = nil
    var estado: EstadoArchivoFinanzas = .listo
    var id: UUID { archivo.id }
}

// MARK: - Reglas y textos

enum ReglasFinanzas {
    /// `ACCEPTED_STATEMENT_TYPES`.
    static let extensiones = ["pdf", "png", "jpg", "jpeg", "csv", "xlsx"]
    /// `MAX_STATEMENT_BYTES`: 25 MB.
    static let maximoBytes = 25 * 1024 * 1024
    /// `MAX_STATEMENTS_PER_SUBMISSION`.
    static let maximoPorEnvio = 20
    /// Envíos por página.
    static let tamanoPagina = 10
    /// Refresco automático mientras hay estados de cuenta en curso.
    static let sondeoLista: Duration = .seconds(15)
    static let sondeoDetalle: Duration = .seconds(10)

    /// `statementFileValid`.
    static func esValido(_ archivo: ArchivoLocalPortal) -> Bool {
        archivo.tamano > 0 && archivo.tamano <= maximoBytes && extensiones.contains(LogicaDocumentos.extensionDe(archivo.nombre))
    }

    /// `statementContentType`: MIME por extensión, solo para este flujo.
    static func tipoContenido(_ nombre: String) -> String? {
        switch LogicaDocumentos.extensionDe(nombre) {
        case "pdf": return "application/pdf"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "csv": return "text/csv"
        case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        default: return nil
        }
    }

    /// Qué impide añadir estos archivos a los ya elegidos; nil si se pueden añadir. Mismos mensajes que el portal.
    static func rechazo(nuevos: [ArchivoLocalPortal], yaElegidos: Int) -> String? {
        if yaElegidos + nuevos.count > maximoPorEnvio { return MensajesFinanzas.demasiados }
        if nuevos.contains(where: { !esValido($0) }) { return MensajesFinanzas.tipoOTamano }
        return nil
    }
}

enum MensajesFinanzas {
    static let demasiados = "Elige como máximo \(ReglasFinanzas.maximoPorEnvio) archivos."
    static let tipoOTamano = "Usa archivos PDF, PNG, JPG, CSV o XLSX de hasta 25 MB cada uno."
    static let tipos = "PDF, PNG, JPG, CSV o XLSX · hasta \(ReglasFinanzas.maximoPorEnvio) archivos de 25 MB"
    static let aviso = "Finanzas encuentra posibles transacciones para que tu oficina las revise. No es un resultado fiscal final."
    static let enviado = "Tus estados de cuenta se enviaron. Tu oficina revisará las transacciones que encontremos."
    static let procesando = "Estamos procesando tus estados de cuenta. Esta pantalla se actualiza sola."
    static let revision = "Tu oficina revisa las transacciones que encontramos. No es un resultado fiscal final."
    static let bloqueado = "Tu oficina no ha habilitado el envío de estados de cuenta para ti."
    static let sinPlan = "Finanzas no está disponible para tu cuenta. Contacta a tu oficina si lo necesitas."
    static let cargaLista = "No pudimos cargar tus envíos."
    static let cargaDetalle = "No pudimos cargar este envío."
    private static let generico = "No pudimos completar la acción. Inténtalo de nuevo."

    private static let porCodigo: [String: String] = [
        "Import.InvalidBatch": "Elige entre 1 y 20 estados de cuenta e inténtalo de nuevo.",
        "Tenant.Inactive": "La cuenta de tu oficina no está activa en este momento. Contacta a tu oficina.",
        "Financial.ModuleUnavailable": sinPlan,
        "Financial.PermissionDenied": bloqueado + " Contacta a tu oficina.",
        "Import.BatchNotFound": "No encontramos ese envío.",
        "Import.DocumentNotFound": "No encontramos ese estado de cuenta.",
        "Import.CustomerNotFound": "No encontramos tu perfil de cliente. Contacta a tu oficina.",
        "Import.FileAlreadyRegistered": "Uno de estos archivos ya se envió para su análisis.",
        "Import.NotRetryable": "Este estado de cuenta no se puede volver a enviar por ahora.",
        "Import.InferenceAlreadyAttempted": "Este estado de cuenta ya fue analizado.",
        "Import.FileNotEligible": "Uno de los archivos no se puede analizar. Usa archivos PDF, PNG, JPG, CSV o XLSX de hasta 25 MB que hayan pasado la revisión de seguridad.",
        "Import.FileStatusUnavailable": "No pudimos confirmar la revisión de seguridad de tus archivos. Están a salvo en Documentos; inténtalo de nuevo en un momento.",
        "Import.EntitlementsUnavailable": "Este servicio no está disponible temporalmente. Inténtalo de nuevo en un momento.",
    ]

    /// `financialErrorMessage`: mensaje amable; nunca el texto técnico del servidor.
    static func deError(_ error: Error) -> String {
        if let rechazo = MensajesDocumentos.rechazoDefinitivo(error, nombre: "El archivo") { return rechazo }
        guard let api = error as? ErrorAPI else { return (error as? ErrorApp)?.errorDescription ?? generico }
        if let codigo = api.codigo, let mensaje = porCodigo[codigo] { return mensaje }
        if api.estado == 403 {
            return api.codigo == "Authz.ModuleUnavailable" ? sinPlan : bloqueado + " Contacta a tu oficina."
        }
        if api.estado == 500 { return "Algo falló de nuestro lado. Inténtalo de nuevo." }
        if [502, 503, 504].contains(api.estado), api.codigo == nil || api.codigo == "LoadShedding.Active" {
            return "Este servicio no está disponible temporalmente. Inténtalo de nuevo en un momento."
        }
        return MensajesDocumentos.limiteO(error, porDefecto: generico)
    }

    private static let oficinaPuedeReintentar = "No pudimos analizar este estado de cuenta por ahora. Tu oficina puede intentarlo de nuevo."
    private static let demasiadoLargo = "Este estado de cuenta es demasiado largo. Divídelo en archivos más pequeños y envíalos de nuevo."
    private static let tipoNoAdmitido = "Este tipo de archivo no es compatible. Usa PDF, PNG, JPG, CSV o XLSX."

    /// `documentFailureMessage`: el servidor guarda un código del procesamiento; aquí va su explicación.
    static func motivoDeFallo(_ codigo: String?) -> String? {
        guard let codigo, !codigo.isEmpty else { return nil }
        switch codigo {
        case "LocalOcrUnavailable", "LocalOcrTimeout", "StorageAuth", "StorageMetadata", "StorageDownloadUrl", "StorageDownload",
             "OpenAiKeyMissing", "OpenAiModelMissing", "OpenAiRequestFailed", "OpenAiEmpty", "OpenAiInvalid":
            return oficinaPuedeReintentar
        case "OpenAiIncomplete", "DocumentLimit": return demasiadoLargo
        case "TenantAiLimit": return "Tu oficina revisará este estado de cuenta."
        case "LocalOcrFailed":
            return "No pudimos abrir este archivo. Comprueba que no esté dañado ni protegido con contraseña y envíalo de nuevo."
        case "InvalidPdf":
            return "No pudimos abrir este PDF. Comprueba que no esté dañado ni protegido con contraseña y envíalo de nuevo."
        case "InvalidSpreadsheet": return "No pudimos abrir esta hoja de cálculo. Guárdala otra vez como .xlsx y envíala de nuevo."
        case "FileType", "VisionMediaType": return tipoNoAdmitido
        case "FileSize": return "Este archivo pesa más de 25 MB."
        case "VisionPageLimit":
            return "Demasiadas páginas son fotos o escaneos. Si puedes, envía el estado de cuenta digital de tu banco."
        case "NoReadableContent": return "No encontramos texto legible en este archivo. Envía una copia más clara."
        case "StorageEligibility": return "Este archivo ya no está disponible. Súbelo de nuevo."
        default: return "No pudimos analizar este estado de cuenta. Tu oficina puede ayudarte."
        }
    }
}

enum FormatoFinanzas {
    private static func formateador(_ plantilla: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_US")
        f.setLocalizedDateFormatFromTemplate(plantilla)
        return f
    }
    private static let dia = formateador("d MMM")
    private static let diaAnio = formateador("d MMM y")
    private static let completo = formateador("d MMM y h:mm a")

    /// "17 nov" (con año si no es el actual).
    static func dia(_ fecha: Date) -> String {
        let mismoAnio = Calendar.current.component(.year, from: fecha) == Calendar.current.component(.year, from: .now)
        return (mismoAnio ? dia : diaAnio).string(from: fecha).replacingOccurrences(of: ".", with: "")
    }
    static func completa(_ fecha: Date) -> String { completo.string(from: fecha) }
    static func estados(_ n: Int) -> String { "\(n) \(n == 1 ? "estado de cuenta" : "estados de cuenta")" }
}
