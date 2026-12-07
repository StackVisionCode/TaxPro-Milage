import Foundation

// DTOs de CloudStorage.Api (`/storage`) tal como los usa el portal web
// (`core/storage/cloud-storage.model.ts`). Las propiedades llevan el nombre del JSON.

// MARK: - Capacidades por archivo o carpeta

/// Lo que la oficina permite sobre un archivo o carpeta. Si no viene en la respuesta, todo está permitido.
struct CapacidadesDocumentos: Codable, Equatable, Hashable {
    var preview = true
    var download = true
    var upload = true
    var delete = true
    var shareExternal = true

    /// Alguna acción está denegada.
    var algunaDenegada: Bool { !preview || !download || !upload || !delete || !shareExternal }
}

extension CapacidadesDocumentos {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preview = (try? c.decodeIfPresent(Bool.self, forKey: .preview)) ?? true
        download = (try? c.decodeIfPresent(Bool.self, forKey: .download)) ?? true
        upload = (try? c.decodeIfPresent(Bool.self, forKey: .upload)) ?? true
        delete = (try? c.decodeIfPresent(Bool.self, forKey: .delete)) ?? true
        shareExternal = (try? c.decodeIfPresent(Bool.self, forKey: .shareExternal)) ?? true
    }
}

// MARK: - Archivo

/// Fila de `GET /storage/files`, `GET /storage/files/{id}` y `GET /storage/folders` (`FileResponse`).
struct ArchivoDocumentos: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var ownerType: String = "Customer"
    var ownerId: String? = nil
    /// `Documents`, `Signatures`, `ClientForms`, `EmailIncoming`…
    var folderType: String = "Documents"
    var taxYear: Int? = nil
    var originalName: String
    var declaredContentType: String = ""
    var detectedContentType: String? = nil
    var sizeBytes: Int = 0
    var checksumSha256: String? = nil
    /// `PendingUpload`, `PendingScan`, `Scanning`, `Available`, `Infected`, `ScanFailed`, `SoftDeleted`,
    /// `BlockedByPolicy`, `PendingReview`.
    var status: String = "Available"
    var scanReport: String? = nil
    var createdAtUtc: Date
    var scannedAtUtc: Date? = nil
    var effectiveCapabilities: CapacidadesDocumentos? = nil
    var denyReason: String? = nil

    /// `isFilePending`: todavía lo revisa el antivirus.
    var estaPendiente: Bool { ["PendingUpload", "PendingScan", "Scanning"].contains(status) }
    /// `isFileBlocked`.
    var estaBloqueado: Bool { ["Infected", "ScanFailed", "BlockedByPolicy"].contains(status) }
    var estaDisponible: Bool { status == "Available" }

    /// La oficina desactivó la vista previa de este archivo.
    var vistaPreviaDenegada: Bool { effectiveCapabilities.map { !$0.preview } ?? false }
    /// La oficina desactivó la descarga de este archivo.
    var descargaDenegada: Bool { effectiveCapabilities.map { !$0.download } ?? false }
    /// Nota de la oficina, si escribió una.
    var notaDeLaOficina: String? {
        let nota = denyReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nota.isEmpty ? nil : nota
    }
    /// Tipo MIME más fiable.
    var tipoContenido: String { detectedContentType ?? declaredContentType }
    /// Extensión en minúsculas, sin punto.
    var extensionArchivo: String { LogicaDocumentos.extensionDe(originalName) }
}

extension ArchivoDocumentos {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ownerType = (try? c.decodeIfPresent(String.self, forKey: .ownerType)) ?? "Customer"
        ownerId = try? c.decodeIfPresent(String.self, forKey: .ownerId)
        folderType = (try? c.decodeIfPresent(String.self, forKey: .folderType)) ?? "Documents"
        taxYear = try? c.decodeIfPresent(Int.self, forKey: .taxYear)
        originalName = (try? c.decodeIfPresent(String.self, forKey: .originalName)) ?? "Archivo"
        declaredContentType = (try? c.decodeIfPresent(String.self, forKey: .declaredContentType)) ?? ""
        detectedContentType = try? c.decodeIfPresent(String.self, forKey: .detectedContentType)
        sizeBytes = (try? c.decodeIfPresent(Int.self, forKey: .sizeBytes)) ?? 0
        checksumSha256 = try? c.decodeIfPresent(String.self, forKey: .checksumSha256)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "Available"
        scanReport = try? c.decodeIfPresent(String.self, forKey: .scanReport)
        createdAtUtc = (try? c.decodeIfPresent(Date.self, forKey: .createdAtUtc)) ?? Date(timeIntervalSince1970: 0)
        scannedAtUtc = try? c.decodeIfPresent(Date.self, forKey: .scannedAtUtc)
        effectiveCapabilities = try? c.decodeIfPresent(CapacidadesDocumentos.self, forKey: .effectiveCapabilities)
        denyReason = try? c.decodeIfPresent(String.self, forKey: .denyReason)
    }
}

// MARK: - Carpeta

/// Subcarpeta de `GET /storage/folders` (`FolderResponse`).
struct CarpetaDocumentos: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var ownerType: String? = nil
    var ownerId: String? = nil
    var parentFolderId: String? = nil
    var name: String
    var relativePath: String? = nil
    var category: String? = nil
    var createdAtUtc: Date? = nil
    var effectiveCapabilities: CapacidadesDocumentos? = nil
    var denyReason: String? = nil

    /// La oficina no deja subir a esta carpeta.
    var subidaDenegada: Bool { effectiveCapabilities.map { !$0.upload } ?? false }
}

extension CarpetaDocumentos {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ownerType = try? c.decodeIfPresent(String.self, forKey: .ownerType)
        ownerId = try? c.decodeIfPresent(String.self, forKey: .ownerId)
        parentFolderId = try? c.decodeIfPresent(String.self, forKey: .parentFolderId)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Carpeta"
        relativePath = try? c.decodeIfPresent(String.self, forKey: .relativePath)
        category = try? c.decodeIfPresent(String.self, forKey: .category)
        createdAtUtc = try? c.decodeIfPresent(Date.self, forKey: .createdAtUtc)
        effectiveCapabilities = try? c.decodeIfPresent(CapacidadesDocumentos.self, forKey: .effectiveCapabilities)
        denyReason = try? c.decodeIfPresent(String.self, forKey: .denyReason)
    }
}

/// `GET /storage/folders?ownerType=Customer&ownerId=&parentFolderId=&skip=&take=` (`FolderContentsResponse`).
struct ContenidoCarpetaDocumentos: Codable, Equatable {
    var subfolders: [CarpetaDocumentos] = []
    var files: [ArchivoDocumentos] = []
    var folderCount: Int? = nil
    /// Total de archivos de la carpeta en el servidor (no solo los de esta página).
    var fileCount: Int? = nil
    var totalCount: Int? = nil
    var skip: Int? = nil
    var take: Int? = nil
    /// Regla general de la oficina para este cliente; nil = sin restricciones.
    var customerBaselineCapabilities: CapacidadesDocumentos? = nil
}

extension ContenidoCarpetaDocumentos {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subfolders = (try? c.decodeIfPresent([CarpetaDocumentos].self, forKey: .subfolders)) ?? []
        files = (try? c.decodeIfPresent([ArchivoDocumentos].self, forKey: .files)) ?? []
        folderCount = try? c.decodeIfPresent(Int.self, forKey: .folderCount)
        fileCount = try? c.decodeIfPresent(Int.self, forKey: .fileCount)
        totalCount = try? c.decodeIfPresent(Int.self, forKey: .totalCount)
        skip = try? c.decodeIfPresent(Int.self, forKey: .skip)
        take = try? c.decodeIfPresent(Int.self, forKey: .take)
        customerBaselineCapabilities = try? c.decodeIfPresent(CapacidadesDocumentos.self, forKey: .customerBaselineCapabilities)
    }
}

// MARK: - Subida y descarga

/// Cuerpo de `POST /storage/files/uploads` (`InitiateUploadRequest`).
struct SolicitudInicioSubidaDocumentos: Encodable, Equatable {
    var originalName: String
    var contentType: String
    var sizeBytes: Int
    var ownerType: String = "Customer"
    var ownerId: String?
    var folderType: String = "Documents"
    var taxYear: Int?
}

/// Respuesta de `POST /storage/files/uploads`: un POST firmado (no PUT) al almacenamiento.
struct SubidaIniciadaDocumentos: Decodable, Equatable {
    var fileId: String
    var uploadUrl: String
    var formData: [String: String]?
    var expiresAtUtc: String?
    var status: String?
}

/// Respuesta de `POST /storage/files/{id}/complete`.
struct SubidaCompletadaDocumentos: Decodable, Equatable {
    var fileId: String?
    var status: String?
}

/// Respuesta de `POST /storage/files/{id}/download-url`.
struct UrlDescargaDocumentos: Decodable, Equatable {
    var fileId: String?
    var downloadUrl: String
    var expiresAtUtc: String?
}

/// Para qué se pide el enlace: `preview` lo juzga el servidor con el permiso de vista previa.
enum PropositoDescargaDocumentos: String, Equatable {
    case descarga = "download"
    case vistaPrevia = "preview"
}

/// `GET /storage/upload-policy?folderType=`: lo que la oficina deja subir al cliente.
struct PoliticaSubidaDocumentos: Codable, Equatable {
    var folderType: String? = nil
    var maxFileSizeBytes: Int
    var allowedExtensions: [String] = []
    var allowedContentTypes: [String] = []
    var accept: String? = nil

    /// `uploadHint`: "PDF, DOCX, XLSX y 9 más · hasta 25.0 MB".
    var pista: String {
        let nombres = allowedExtensions.map { $0.replacingOccurrences(of: ".", with: "").uppercased() }
        let visibles = nombres.prefix(6).joined(separator: ", ")
        let mas = nombres.count > 6 ? " y \(nombres.count - 6) más" : ""
        return "\(visibles)\(mas) · hasta \(LogicaDocumentos.formatoBytes(maxFileSizeBytes))"
    }

    /// `uploadRejection`: por qué este archivo no se puede subir, o nil si se puede.
    func rechazo(de archivo: ArchivoLocalPortal) -> String? {
        let punto = archivo.nombre.lastIndex(of: ".")
        let ext = punto.map { String(archivo.nombre[$0...]).lowercased() } ?? ""
        let tipo = archivo.tipo.lowercased()
        if !allowedExtensions.contains(where: { $0.lowercased() == ext })
            || !allowedContentTypes.contains(where: { $0.lowercased() == tipo }) {
            return MensajesDocumentos.tipoNoAdmitido(archivo.nombre)
        }
        if archivo.tamano > maxFileSizeBytes {
            return "\(archivo.nombre) pesa más de \(LogicaDocumentos.formatoBytes(maxFileSizeBytes))."
        }
        return nil
    }
}

// MARK: - Solicitudes (lo mínimo que Documentos necesita de `/tasks/portal`)

/// Documento adjunto a una solicitud (`ClientRequestDocumentResponse`).
struct DocumentoSolicitudVinculada: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var fileId: String? = nil
    var displayName: String? = nil
    var contentType: String? = nil
    var sizeBytes: Int? = nil
    /// `Pending`, `Available`, `Rejected`, `Detached`, `UnderReview`.
    var status: String? = nil
}

/// Solicitud de documentación de la oficina (`PortalClientRequestResponse`), reducida a lo que usa Documentos.
struct SolicitudVinculadaDocumentos: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var title: String
    var details: String? = nil
    /// `Pending`, `Submitted`, `Accepted`, `Rejected`, `Cancelled`.
    var status: String
    var dueAtUtc: Date? = nil
    /// Fecha civil `YYYY-MM-DD`, si el servidor la manda.
    var dueOn: String? = nil
    var documents: [DocumentoSolicitudVinculada] = []

    /// Acepta archivos: pendiente o enviada.
    var estaAbierta: Bool { status == "Pending" || status == "Submitted" }
}

extension SolicitudVinculadaDocumentos {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Solicitud"
        details = try? c.decodeIfPresent(String.self, forKey: .details)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        dueAtUtc = try? c.decodeIfPresent(Date.self, forKey: .dueAtUtc)
        dueOn = try? c.decodeIfPresent(String.self, forKey: .dueOn)
        documents = (try? c.decodeIfPresent([DocumentoSolicitudVinculada].self, forKey: .documents)) ?? []
    }
}

/// Cuerpo de `POST /tasks/portal/client-requests/{id}/documents` (`SubmitClientDocumentRequest`).
struct AdjuntoSolicitudDocumentos: Encodable, Equatable {
    var fileId: String
    var displayName: String?
    var contentType: String?
    var sizeBytes: Int
}

// MARK: - Archivo local y envío

/// Archivo elegido en el iPhone (cámara, fotos o Archivos), ya copiado a una carpeta temporal de la app.
struct ArchivoLocalPortal: Identifiable, Equatable, Hashable {
    let id: UUID
    var nombre: String
    /// Tipo MIME (`application/octet-stream` si no se conoce).
    var tipo: String
    var tamano: Int
    var url: URL

    init(id: UUID = UUID(), nombre: String, tipo: String, tamano: Int, url: URL) {
        self.id = id
        self.nombre = nombre
        self.tipo = tipo
        self.tamano = tamano
        self.url = url
    }
}

/// Fases de la subida (`UploadPhase`).
enum FaseSubidaPortal: Equatable {
    case subiendo, escaneando, enviado, bloqueado, fallido
}

struct ProgresoSubidaPortal: Equatable {
    var fase: FaseSubidaPortal
    /// 0–100.
    var porcentaje: Int
}

/// A dónde van los archivos de "Enviar documentos".
enum DestinoEnvioDocumentos: Equatable, Hashable {
    /// "Otra cosa": Documentos › año actual.
    case general
    /// A una solicitud abierta.
    case solicitud(id: String)
}

// MARK: - Filtros de la bóveda (`vault.logic.ts`)

/// Año fiscal elegido.
enum AnioDocumentos: Hashable, Identifiable {
    case todos
    case sinAnio
    case anio(Int)

    var id: String {
        switch self {
        case .todos: return "todos"
        case .sinAnio: return "sin"
        case .anio(let a): return String(a)
        }
    }
    /// Texto corto de la píldora.
    var etiquetaCorta: String {
        switch self {
        case .todos: return "Todos"
        case .sinAnio: return "Sin año"
        case .anio(let a): return String(a)
        }
    }
    /// Texto largo.
    var etiqueta: String {
        switch self {
        case .todos: return "Todos los años"
        case .sinAnio: return "Sin año fiscal"
        case .anio(let a): return "Año fiscal \(a)"
        }
    }
}

/// Pestaña de año fiscal con su conteo y proporción.
struct PestanaAnioDocumentos: Identifiable, Equatable {
    var anio: AnioDocumentos
    var cuenta: Int
    /// 0–1 sobre el total cargado.
    var proporcion: Double
    var id: String { anio.id }
}

/// Colecciones inteligentes.
enum ColeccionDocumentos: String, CaseIterable, Identifiable, Hashable {
    case todos, recientes, firmados, solicitudes, formularios, correo, atencion

    var id: String { rawValue }
    /// Las que salen como mosaico (todas menos "Todos").
    static let mosaicos: [ColeccionDocumentos] = [.recientes, .firmados, .solicitudes, .formularios, .correo, .atencion]

    var titulo: String {
        switch self {
        case .todos: return "Todos los documentos"
        case .recientes: return "Agregados recientemente"
        case .firmados: return "Firmados"
        case .solicitudes: return "Enviados para solicitudes"
        case .formularios: return "Adjuntos de formularios"
        case .correo: return "Del correo"
        case .atencion: return "Necesitan atención"
        }
    }
    /// Nombre corto para el mosaico.
    var tituloCorto: String {
        switch self {
        case .todos: return "Todos"
        case .recientes: return "Recientes"
        case .firmados: return "Firmados"
        case .solicitudes: return "Solicitudes"
        case .formularios: return "Formularios"
        case .correo: return "Del correo"
        case .atencion: return "Atención"
        }
    }
    var simbolo: String {
        switch self {
        case .todos: return "doc.on.doc"
        case .recientes: return "clock"
        case .firmados: return "signature"
        case .solicitudes: return "list.clipboard"
        case .formularios: return "paperclip"
        case .correo: return "envelope"
        case .atencion: return "exclamationmark.triangle"
        }
    }
}

enum OrdenDocumentos: String, CaseIterable, Identifiable, Hashable {
    case recientes, nombre, tamano
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .recientes: return "Más recientes"
        case .nombre: return "Nombre"
        case .tamano: return "Tamaño"
        }
    }
}

/// Categoría de archivo por extensión (`fileCategory`).
enum TipoArchivoDocumentos: String, CaseIterable, Identifiable, Hashable {
    case documento, hojaCalculo, imagen, presentacion, comprimido, otro
    var id: String { rawValue }
    /// "PDF · …" usa la extensión; esto es el nombre de la categoría.
    var titulo: String {
        switch self {
        case .documento: return "Documento"
        case .hojaCalculo: return "Hoja de cálculo"
        case .imagen: return "Imagen"
        case .presentacion: return "Presentación"
        case .comprimido: return "Comprimido"
        case .otro: return "Archivo"
        }
    }
    var plural: String {
        switch self {
        case .documento: return "Documentos"
        case .hojaCalculo: return "Hojas de cálculo"
        case .imagen: return "Imágenes"
        case .presentacion: return "Presentaciones"
        case .comprimido: return "Comprimidos"
        case .otro: return "Otros archivos"
        }
    }
    var simbolo: String {
        switch self {
        case .documento: return "doc.text"
        case .hojaCalculo: return "tablecells"
        case .imagen: return "photo"
        case .presentacion: return "rectangle.on.rectangle"
        case .comprimido: return "doc.zipper"
        case .otro: return "doc"
        }
    }
}

/// Tono del estado visible de un archivo.
enum TonoEstadoDocumentos: Equatable { case info, aviso, peligro, exito }

/// Estado en palabras del cliente (`statusChip`); nunca el estado técnico.
struct EstadoVisibleDocumentos: Equatable {
    var tono: TonoEstadoDocumentos
    var texto: String
    /// Versión corta para la fila de la lista.
    var corto: String
    var simbolo: String
}

/// Grupo de archivos de un mes ("NOVIEMBRE 2026").
struct GrupoMesDocumentos: Identifiable, Equatable {
    var titulo: String
    var archivos: [ArchivoDocumentos]
    var id: String { titulo.isEmpty ? "todos" : titulo }
}

/// Resumen de un año fiscal para la tarjeta de vidrio.
struct ResumenAnioDocumentos: Equatable {
    var anio: AnioDocumentos
    /// Archivos de ese año.
    var cuenta: Int
    /// Archivos cargados en total.
    var total: Int
    /// Hay más en el servidor de los que se han traído: el total lleva "+".
    var totalParcial: Bool
    var ultimoAgregado: Date?
    var necesitanAtencion: Int
}
