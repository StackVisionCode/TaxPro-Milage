import Foundation
import Observation

// MARK: - Tipos del servicio

/// Por qué el módulo (o una acción) no está disponible: decide qué se le dice a la persona.
enum MotivoNoDisponibleSolicitudes: Equatable {
    /// La oficina no contrató ese módulo. Nunca se menciona qué plan haría falta.
    case plan
    /// La oficina le quitó ese acceso a este cliente.
    case permiso
}

enum DisponibilidadSolicitudes: Equatable {
    case disponible
    case noDisponible(MotivoNoDisponibleSolicitudes)

    var estaDisponible: Bool { self == .disponible }
}

/// Estado de la bandeja (`state` de `customer-requests.component.ts`).
enum EstadoCargaSolicitudes: Equatable {
    case cargando
    case lista
    case error
    /// 403 o módulo no habilitado para esta cuenta.
    case sinAcceso
}

/// Archivo elegido en el iPhone (foto de la cámara, de la fototeca o de Archivos) listo para subir.
struct ArchivoSolicitud: Identifiable, Equatable {
    let id = UUID()
    var nombre: String
    /// Tipo MIME; `application/octet-stream` si no se conoce.
    var tipo: String
    var datos: Data

    var tamano: Int { datos.count }
    static func == (a: ArchivoSolicitud, b: ArchivoSolicitud) -> Bool { a.id == b.id }
}

/// Subida en curso hacia una solicitud de documento.
struct SubidaSolicitud: Equatable {
    enum Fase: Equatable {
        /// POST firmado en curso: `porcentaje` es el avance real.
        case subiendo
        /// Antivirus en curso ("Buscando virus…").
        case revisando
    }
    var nombreArchivo: String
    var fase: Fase
    var porcentaje: Int

    var etiqueta: String { fase == .subiendo ? "Subiendo \(porcentaje)%" : "Buscando virus…" }
    var fraccion: Double { fase == .subiendo ? Double(porcentaje) / 100 : 1 }
}

/// Cómo terminó una subida a una solicitud. `mensaje` es el texto listo para mostrar.
enum ResultadoSubidaSolicitud: Equatable {
    /// Enviado: la oficina lo revisará.
    case enviado(String)
    /// Queda retenido hasta que una persona lo revise contra la política de contenido; la solicitud ya cuenta como enviada.
    case enRevisionDeContenido(String)
    /// Bloqueado (política de contenido o escaneo de seguridad). Se vincula igual, como en el portal web.
    case bloqueado(String)
    /// No se envió: archivo no admitido, sin permiso o fallo pasajero.
    case fallo(String)

    var mensaje: String {
        switch self {
        case .enviado(let m), .enRevisionDeContenido(let m), .bloqueado(let m), .fallo(let m): return m
        }
    }
    /// La solicitud quedó con un archivo vinculado (pasa a "en revisión").
    var vinculado: Bool { if case .fallo = self { return false } else { return true } }
    var esError: Bool {
        switch self {
        case .bloqueado, .fallo: return true
        default: return false
        }
    }
}

/// Errores de formularios que la pantalla trata distinto de un fallo genérico.
enum ErrorSolicitudes: LocalizedError {
    /// 409 `FormRequest.ConcurrencyConflict`: otra sesión guardó antes; hay que releer y fusionar.
    case conflicto
    /// 409 `FormRequest.NotEditable`: el formulario ya no admite cambios.
    case noEditable
    /// Hay respuestas en conflicto sin resolver: nada se guarda hasta elegir.
    case conflictoPendiente
    /// La política de la oficina o el servidor no admiten ese archivo; el texto ya está listo para mostrar.
    case archivoRechazado(String)
    /// El servidor devolvió incidencias de validación.
    case validacion([IncidenciaFormulario])
    case sinSesion

    var errorDescription: String? {
        switch self {
        case .conflicto: return "Este formulario se actualizó en otro dispositivo."
        case .noEditable: return "Este formulario ya no se puede editar."
        case .conflictoPendiente: return "Elige qué versión conservar."
        case .archivoRechazado(let mensaje): return mensaje
        case .validacion: return "Revisa tus respuestas."
        case .sinSesion: return "Tu sesión de cliente no está disponible."
        }
    }
}

// MARK: - Protocolo

/// Solicitudes de la oficina: documentos que pide (`/tasks/portal/client-requests`) y formularios
/// (`/tasks/portal/forms`). Equivale a `TasksPortalService` + `ClientFormsPortalService` +
/// `DocumentUploadService` + `FormAttachmentUploadService` + `PendingRequestsBadgeService` del portal web.
///
/// Las pantallas observan `estado`, `solicitudes`, `formularios`, `subidas`…; el contenedor puede mostrar
/// `porHacer` (insignia), `progreso` y `siguientePaso` sin abrir la pantalla (tras llamar a `cargar`).
@MainActor
protocol ServicioSolicitudes: AnyObject, Observable {
    // Disponibilidad (portal-features.ts)
    /// `requests`: módulo `planner` y `tasks.portal.client_requests` o `tasks.portal.forms`.
    var disponibilidad: DisponibilidadSolicitudes { get }
    /// `PORTAL_ACTIONS.uploadDocument`: módulo `documents` y `cloudstorage.file.upload`.
    /// Sin él las solicitudes se ven, pero no el control de subida.
    var subidaDisponible: DisponibilidadSolicitudes { get }

    // Bandeja
    var estado: EstadoCargaSolicitudes { get }
    var solicitudes: [SolicitudDocumento] { get }
    var formularios: [ResumenFormulario] { get }
    /// Una de las dos fuentes falló pero la otra se muestra ("Algunas solicitudes no se pudieron cargar").
    var errorDocumentos: Bool { get }
    var errorFormularios: Bool { get }
    /// Subidas en curso por id de solicitud.
    var subidas: [String: SubidaSolicitud] { get }
    /// Solicitudes a las que se acaba de subir un archivo: se muestran "en revisión" hasta la próxima carga.
    var enviadasRecientes: Set<String> { get }
    /// Zona horaria de la oficina para los vencimientos.
    var zonaHoraria: String { get }
    /// Lo que la oficina deja subir a Documentos (tipos y tamaño); nil mientras no se conozca: valida el servidor.
    var politicaSubida: PoliticaSubidaSolicitudes? { get }

    // Números para el contenedor
    /// Pendientes de acción del cliente (mismo criterio que el filtro "Por hacer").
    var porHacer: Int { get }
    var progreso: ProgresoSolicitudes { get }
    /// Pasos que propone el inicio, por prioridad; `siguientePaso` es el primero.
    var pasosSiguientes: [PasoSiguienteSolicitudes] { get }
    var siguientePaso: PasoSiguienteSolicitudes? { get }

    /// Carga documentos y formularios. `silencioso`: recarga en segundo plano, sin esqueleto y conservando lo visible si falla.
    func cargar(silencioso: Bool) async
    /// Sube un archivo y lo vincula a la solicitud: política → subida firmada (con avance real) → antivirus → vínculo.
    @discardableResult func subir(_ archivo: ArchivoSolicitud, aSolicitud id: String) async -> ResultadoSubidaSolicitud
    /// Algo cambió fuera de la bandeja (se envió un formulario): recalcula conteos en segundo plano.
    func notificarCambio()

    // Formularios
    func detalleFormulario(id: String) async throws -> DetalleFormulario
    /// Marca el formulario como abierto por el cliente; devuelve el RowVersion vigente.
    func abrirFormulario(id: String) async throws -> String
    /// Guarda el borrador. Lanza `ErrorSolicitudes.conflicto` / `.noEditable` según el 409.
    func guardarBorrador(id: String, respuestas: RespuestasFormulario, rowVersion: String) async throws -> ResultadoGuardadoBorrador
    func aceptarConsentimiento(id: String, idComponente: String) async throws -> ConsentimientoRegistrado
    /// Paso 1 de un adjunto: política de la carpeta de formularios + subida firmada. Devuelve el `fileId`.
    /// Lanza `ErrorSolicitudes.archivoRechazado` si el archivo no se admite.
    func prepararAdjunto(_ archivo: ArchivoSolicitud, progreso: @escaping (Int) -> Void) async throws -> String
    /// Paso 2: Tasks conoce el archivo antes de que el almacenamiento publique el veredicto.
    func registrarAdjunto(id: String, idComponente: String, idFila: String?, idArchivo: String,
                          archivo: ArchivoSolicitud) async throws -> AdjuntoFormularioRegistrado
    /// Paso 3: dispara el antivirus.
    func completarAdjunto(idArchivo: String) async throws
    /// Quita un adjunto; devuelve el RowVersion nuevo.
    func quitarAdjunto(id: String, idAdjunto: String) async throws -> String
    /// Guarda un SSN/ITIN/EIN en la bóveda; el formulario solo conserva la referencia y los últimos 4.
    func asegurarIdentificador(id: String, idComponente: String, idFila: String?, tipo: String,
                               valor: String) async throws -> IdentificadorAsegurado
    /// Envía el formulario. Lanza `ErrorSolicitudes.conflicto` / `.noEditable` según el 409.
    func enviarFormulario(id: String, rowVersion: String) async throws -> ResultadoEnvioFormulario
    /// Enlace temporal a la copia en PDF del formulario completado.
    func enlaceDeCopia(idArchivo: String) async throws -> URL
}

extension ServicioSolicitudes {
    func cargar() async { await cargar(silencioso: false) }
}

// MARK: - Textos compartidos de subida (upload-policy.service.ts)

enum TextosSubidaSolicitudes {
    static func vacio(_ nombre: String) -> String { "\(nombre) está vacío. Elige un archivo con contenido." }
    static func tipoNoAdmitido(_ nombre: String) -> String { "\(nombre) no es un tipo de archivo que tu oficina acepte." }

    /// `uploadRejection`: por qué un archivo no se puede subir con esta política (nil = se puede).
    /// Sin política solo se mira que no esté vacío; el servidor valida de nuevo.
    static func rechazo(_ archivo: ArchivoSolicitud, politica: PoliticaSubidaSolicitudes?) -> String? {
        if archivo.tamano == 0 { return vacio(archivo.nombre) }
        guard let politica else { return nil }
        let nombre = archivo.nombre
        let punto = nombre.lastIndex(of: ".")
        let extensionArchivo = punto.map { String(nombre[$0...]).lowercased() } ?? ""
        let tipo = archivo.tipo.lowercased()
        if !politica.allowedExtensions.contains(extensionArchivo)
            || !politica.allowedContentTypes.contains(where: { $0.lowercased() == tipo }) {
            return tipoNoAdmitido(nombre)
        }
        if archivo.tamano > politica.maxFileSizeBytes {
            return "\(nombre) pesa más de \(LogicaSolicitudes.tamano(politica.maxFileSizeBytes))."
        }
        return nil
    }

    /// `definitiveUploadRejection`: rechazo del servidor que no se arregla reintentando.
    static func rechazoDefinitivo(_ error: Error, nombre: String) -> String? {
        switch (error as? ErrorAPI)?.codigo {
        case "File.UnsupportedType": return tipoNoAdmitido(nombre)
        case "File.TooLarge": return "\(nombre) pesa más de lo que tu oficina permite."
        case "File.InvalidSize": return vacio(nombre)
        case "StorageQuota.Exceeded":
            return "El almacenamiento de tu oficina está lleno, así que este archivo no se puede enviar. Comunícate con tu oficina."
        default: return nil
        }
    }

    /// `throttleMessageOr`: límite de peticiones (429) o sobrecarga (503), o el texto de reserva.
    static func fallo(_ error: Error, porDefecto: String) -> String {
        guard let api = error as? ErrorAPI else { return porDefecto }
        if api.sinConexion { return ErrorAPI.mensajeSinConexion }
        if api.estado == 429, api.codigo == nil || api.codigo == "RateLimit.Exceeded" {
            return "Estás haciendo solicitudes muy rápido. Espera un momento e inténtalo de nuevo."
        }
        if api.estado == 503, api.codigo == nil || api.codigo == "LoadShedding.Active" {
            return "Estamos recibiendo más solicitudes de lo normal. Inténtalo de nuevo en un momento."
        }
        return porDefecto
    }

    /// "PDF, JPG, PNG y 3 más · hasta 25.0 MB" (`uploadHint`).
    static func pista(_ politica: PoliticaSubidaSolicitudes?) -> String? {
        guard let politica, !politica.allowedExtensions.isEmpty else { return nil }
        let nombres = politica.allowedExtensions.map { $0.replacingOccurrences(of: ".", with: "").uppercased() }
        let mostrados = nombres.prefix(6).joined(separator: ", ")
        let resto = nombres.count > 6 ? " y \(nombres.count - 6) más" : ""
        return "\(mostrados)\(resto) · hasta \(LogicaSolicitudes.tamano(politica.maxFileSizeBytes))"
    }
}
