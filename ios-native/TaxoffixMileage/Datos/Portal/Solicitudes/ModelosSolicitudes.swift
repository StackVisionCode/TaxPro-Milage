import Foundation

// DTOs de `PortalClientRequestsController` (`/tasks/portal/client-requests`), de `/tasks/portal/forms`
// y de lo que Solicitudes usa de `/storage` y `/auth/me/access`. Las propiedades llevan el nombre del JSON.
// El backend serializa los enums como TEXTO; un valor que la app no conoce cae en `desconocido`.

// MARK: - Solicitudes de documentos

/// `ClientRequestStatus`.
enum EstadoSolicitudDocumento: String, Codable, Equatable {
    case pending = "Pending", submitted = "Submitted", accepted = "Accepted", rejected = "Rejected", cancelled = "Cancelled"
    case desconocido

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .desconocido
    }
}

/// `AttachmentStatus` / `FormAttachmentStatus`: estado de escaneo y revisión de un archivo adjunto.
enum EstadoAdjuntoSolicitud: String, Codable, Equatable {
    case pending = "Pending", available = "Available", rejected = "Rejected", detached = "Detached", underReview = "UnderReview"
    case desconocido

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .desconocido
    }
}

/// `ClientRequestDocumentResponse`.
struct DocumentoSolicitud: Codable, Identifiable, Equatable {
    var id: String
    var fileId: String
    var displayName: String
    var contentType: String?
    var sizeBytes: Int
    var status: EstadoAdjuntoSolicitud
    var uploadedAtUtc: String?
}

/// `PortalClientRequestResponse` — GET /tasks/portal/client-requests?onlyOpen=
struct SolicitudDocumento: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var details: String?
    var status: EstadoSolicitudDocumento
    var dueAtUtc: String?
    var dueOn: String?
    var createdAtUtc: String?
    var resolutionNote: String?
    var documents: [DocumentoSolicitud]

    init(id: String, title: String, details: String? = nil, status: EstadoSolicitudDocumento, dueAtUtc: String? = nil,
         dueOn: String? = nil, createdAtUtc: String? = nil, resolutionNote: String? = nil, documents: [DocumentoSolicitud] = []) {
        self.id = id; self.title = title; self.details = details; self.status = status; self.dueAtUtc = dueAtUtc
        self.dueOn = dueOn; self.createdAtUtc = createdAtUtc; self.resolutionNote = resolutionNote; self.documents = documents
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        details = try c.decodeIfPresent(String.self, forKey: .details)
        status = try c.decode(EstadoSolicitudDocumento.self, forKey: .status)
        dueAtUtc = try c.decodeIfPresent(String.self, forKey: .dueAtUtc)
        dueOn = try c.decodeIfPresent(String.self, forKey: .dueOn)
        createdAtUtc = try c.decodeIfPresent(String.self, forKey: .createdAtUtc)
        resolutionNote = try c.decodeIfPresent(String.self, forKey: .resolutionNote)
        documents = try c.decodeIfPresent([DocumentoSolicitud].self, forKey: .documents) ?? []
    }
}

// MARK: - Formularios

/// `FormRequestStatus`.
enum EstadoFormulario: String, Codable, Equatable {
    case pending = "Pending", submitted = "Submitted", returned = "Returned", completed = "Completed", cancelled = "Cancelled"
    case desconocido

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .desconocido
    }
}

/// `PortalFormRequestSummary` — GET /tasks/portal/forms?onlyOpen=
struct ResumenFormulario: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var status: EstadoFormulario
    var dueAtUtc: String?
    var dueOn: String?
    var isOverdue: Bool
    var progressPercent: Int
    var lastSubmittedAtUtc: String?
    var hasReviewMessage: Bool

    init(id: String, title: String, status: EstadoFormulario, dueAtUtc: String? = nil, dueOn: String? = nil, isOverdue: Bool = false,
         progressPercent: Int = 0, lastSubmittedAtUtc: String? = nil, hasReviewMessage: Bool = false) {
        self.id = id; self.title = title; self.status = status; self.dueAtUtc = dueAtUtc; self.dueOn = dueOn
        self.isOverdue = isOverdue; self.progressPercent = progressPercent
        self.lastSubmittedAtUtc = lastSubmittedAtUtc; self.hasReviewMessage = hasReviewMessage
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try c.decode(EstadoFormulario.self, forKey: .status)
        dueAtUtc = try c.decodeIfPresent(String.self, forKey: .dueAtUtc)
        dueOn = try c.decodeIfPresent(String.self, forKey: .dueOn)
        isOverdue = try c.decodeIfPresent(Bool.self, forKey: .isOverdue) ?? false
        progressPercent = Int((try c.decodeIfPresent(Double.self, forKey: .progressPercent) ?? 0).rounded())
        lastSubmittedAtUtc = try c.decodeIfPresent(String.self, forKey: .lastSubmittedAtUtc)
        hasReviewMessage = try c.decodeIfPresent(Bool.self, forKey: .hasReviewMessage) ?? false
    }
}

/// `PortalFormAttachment`.
struct AdjuntoFormulario: Codable, Identifiable, Equatable {
    var id: String
    var fileId: String
    var componentId: String
    var rowId: String?
    var displayName: String
    var status: EstadoAdjuntoSolicitud
    var rejectionCode: String?
}

/// `RegisteredFormAttachment`: el adjunto recién registrado más el RowVersion nuevo de la solicitud.
struct AdjuntoFormularioRegistrado: Codable {
    var id: String
    var fileId: String
    var componentId: String
    var rowId: String?
    var displayName: String
    var status: EstadoAdjuntoSolicitud
    var rejectionCode: String?
    var rowVersion: String

    var adjunto: AdjuntoFormulario {
        AdjuntoFormulario(id: id, fileId: fileId, componentId: componentId, rowId: rowId, displayName: displayName,
                          status: status, rejectionCode: rejectionCode)
    }
}

/// `PortalFormFieldComment`: comentario de la oficina sobre un campo al devolver el formulario.
struct ComentarioCampoFormulario: Codable, Equatable {
    var componentId: String
    var rowId: String?
    var comment: String
}

/// `PortalFormConsent`.
struct ConsentimientoFormulario: Codable, Identifiable {
    struct Evidencia: Codable {
        /// `Presented`, `Accepted` o `Declined`.
        var outcome: String
        var recordedAtUtc: String
    }

    var componentId: String
    var noticeKey: String
    var noticeVersionNumber: Int
    /// `noticeOnly` o `acceptance`.
    var mode: String
    /// `beforeCollection`, `beforeSubmit` o nil.
    var timing: String?
    var acceptanceText: String?
    var blocking: Bool
    var language: String?
    var body: TextoEnriquecido
    var contentHash: String?
    var evidence: Evidencia?

    var id: String { componentId }
    var esAceptacion: Bool { mode == "acceptance" }
    var aceptado: Bool { evidence?.outcome == "Accepted" }
}

/// `PortalFormRequestDetail` — GET /tasks/portal/forms/{id}
struct DetalleFormulario: Codable, Identifiable {
    struct Revision: Codable {
        var message: String?
        var fieldComments: [ComentarioCampoFormulario]
    }
    /// Copia del formulario enviado (Submission Summary).
    struct Resumen: Codable {
        /// `None`, `Requested`, `Ready` o `Failed`.
        var pdfStatus: String
        var pdfFileId: String?
    }

    var id: String
    var title: String
    var messageToClient: String?
    var status: EstadoFormulario
    var readOnly: Bool
    var dueAtUtc: String?
    var dueOn: String?
    var taxYear: Int?
    var definition: DefinicionFormulario
    var answers: RespuestasFormulario
    var rowVersion: String
    var attachments: [AdjuntoFormulario]
    var consents: [ConsentimientoFormulario]
    var review: Revision?
    var summary: Resumen?
    var prefilledComponentIds: [String]?
    /// Zona de la oficina: el "hoy" del formulario es su día.
    var officeTimeZoneId: String?
}

/// `ValidationIssue`.
struct IncidenciaFormulario: Codable, Equatable, Identifiable {
    var code: String
    var path: String
    var componentId: String?
    var rowId: String?
    var message: String

    var id: String { "\(path)|\(rowId ?? "")|\(code)" }

    init(code: String, path: String, componentId: String? = nil, rowId: String? = nil, message: String? = nil) {
        self.code = code; self.path = path; self.componentId = componentId; self.rowId = rowId
        self.message = message ?? MotorFormulario.mensaje(codigo: code)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        componentId = try c.decodeIfPresent(String.self, forKey: .componentId)
        rowId = try c.decodeIfPresent(String.self, forKey: .rowId)
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
    }

    /// La misma incidencia con el texto en español (el servidor lo manda en inglés).
    var traducida: IncidenciaFormulario {
        IncidenciaFormulario(code: code, path: path, componentId: componentId, rowId: rowId)
    }
}

/// `FormDraftSaveOutcome` — PUT /tasks/portal/forms/{id}/draft
struct ResultadoGuardadoBorrador: Codable {
    var saved: Bool
    var rowVersion: String?
    var savedAtUtc: String?
    var progress: Double?
    var issues: [IncidenciaFormulario]?
}

/// `FormSubmitOutcome` — POST /tasks/portal/forms/{id}/submit
struct ResultadoEnvioFormulario: Codable {
    var submitted: Bool
    var status: EstadoFormulario?
    var revisionNumber: Int?
    var rowVersion: String?
    var issues: [IncidenciaFormulario]?
}

/// `CapturedSensitiveAnswer` — POST /tasks/portal/forms/{id}/sensitive-answers
struct IdentificadorAsegurado: Codable {
    var sensitiveRef: String
    var last4: String
    /// `Ssn`, `Itin` o `Ein`.
    var kind: String
    var rowVersion: String
}

/// Respuesta de POST /tasks/portal/forms/{id}/consents
struct ConsentimientoRegistrado: Codable {
    var recordId: String?
    var acceptedAtUtc: String
}

/// Respuesta de `open` y de `detach`: solo el RowVersion nuevo.
struct VersionFormulario: Codable {
    var rowVersion: String
}

// MARK: - Almacenamiento y acceso

/// `UploadPolicy` — GET /storage/upload-policy?folderType=
struct PoliticaSubidaSolicitudes: Codable, Equatable {
    var folderType: String?
    var maxFileSizeBytes: Int
    var allowedExtensions: [String]
    var allowedContentTypes: [String]
    var accept: String?
}

/// `InitiatedUploadResponse` — POST /storage/files/uploads
struct SubidaIniciadaSolicitudes: Codable {
    var fileId: String
    var uploadUrl: String
    var formData: [String: String]?
}

/// Lo que Solicitudes lee de `FileResponse` (GET /storage/files/{id}): el estado del escaneo.
struct ArchivoAlmacenSolicitudes: Codable {
    var id: String
    /// `PendingUpload`, `PendingScan`, `Scanning`, `Available`, `Infected`, `ScanFailed`, `SoftDeleted`,
    /// `BlockedByPolicy` o `PendingReview`.
    var status: String

    var pendiente: Bool { ["PendingUpload", "PendingScan", "Scanning"].contains(status) }
    var bloqueado: Bool { ["Infected", "ScanFailed", "BlockedByPolicy"].contains(status) }
}

/// `DownloadUrlResponse` — POST /storage/files/{id}/download-url
struct EnlaceDescargaSolicitudes: Codable {
    var downloadUrl: String
}

/// `PortalAccessBootstrap` — GET /auth/me/access. Solo lo que decide la disponibilidad del módulo.
struct AccesoPortalSolicitudes: Codable {
    var effectivePermissions: [String]
    var modules: [String]?
}
