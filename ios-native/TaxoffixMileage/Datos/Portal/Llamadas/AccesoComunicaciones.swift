import Foundation

// Acceso por módulo para Llamadas, Reuniones y Soporte. Equivale a `core/access/portal-features.ts`
// + `portal-access.store.ts` del portal web: `GET /auth/me/access` trae los permisos efectivos del
// cliente y los módulos del plan de la oficina; con eso se decide si un módulo se muestra y por qué no.
// El backend es quien autoriza de verdad: esto solo adapta la interfaz.

/// Si un módulo (o una acción) está disponible para este cliente y, si no, por qué.
enum AccesoModuloComunicacion: Equatable {
    case disponible
    /// La oficina no contrató el módulo. No se dice qué plan haría falta ni cuánto cuesta.
    case sinPlan
    /// La oficina le quitó ese acceso a este cliente.
    case sinPermiso

    var estaDisponible: Bool { self == .disponible }

    /// Texto para la persona cuando no está disponible.
    func mensaje(modulo: String) -> String? {
        switch self {
        case .disponible: return nil
        case .sinPlan: return "\(modulo) no está incluido en el plan de tu oficina. Habla con tu oficina si lo necesitas."
        case .sinPermiso: return "Tu oficina desactivó \(modulo.lowercased()) para tu cuenta. Habla con tu oficina si lo necesitas."
        }
    }
}

/// Requisito de una pantalla o de un botón (`PortalAccessRequirement`).
struct RequisitoComunicacion: Equatable {
    /// Módulo comercial del plan; nil = no depende del plan.
    var modulo: String?
    /// Con cualquiera de estos permisos alcanza. Vacío = basta la sesión.
    var algunoDe: [String]
    /// Además hacen falta todos estos.
    var todos: [String] = []

    /// `PORTAL_FEATURES.calls`: ver el historial exige poder llamar (audio o video).
    static let llamadas = RequisitoComunicacion(modulo: "comms", algunoDe: ["communication.call.start", "communication.videocall.start"])
    /// `PORTAL_FEATURES.meetings`: las reuniones se venden aparte (módulo `meetings`).
    static let reuniones = RequisitoComunicacion(modulo: "meetings", algunoDe: ["communication.meeting.join"])
    /// `PORTAL_FEATURES.support`: exento del plan a propósito.
    static let soporte = RequisitoComunicacion(modulo: nil, algunoDe: ["communication.support.open"])
    /// `PORTAL_ACTIONS.startAudioCall`: permiso de llamar + la palanca por cliente `portal.calls.use`.
    static let llamarAudio = RequisitoComunicacion(modulo: "comms", algunoDe: ["communication.call.start"], todos: ["portal.calls.use"])
    /// `PORTAL_ACTIONS.startVideoCall`.
    static let llamarVideo = RequisitoComunicacion(modulo: "comms", algunoDe: ["communication.videocall.start"], todos: ["portal.calls.use"])
}

/// Respuesta de `GET /auth/me/access` (`PortalAccessBootstrap`).
struct RespuestaAccesoComunicacion: Decodable, Equatable {
    var actorType: String?
    var effectivePermissions: [String]?
    var modules: [String]?
    var permissionsVersion: Int?
    var entitlementsRevision: Int?

    /// Igual que `PortalAccessStore.stateOf`: primero el plan (es la explicación más honesta), luego el permiso.
    /// Sin lista de módulos o de permisos no se esconde nada.
    func estado(_ requisito: RequisitoComunicacion) -> AccesoModuloComunicacion {
        if let modulo = requisito.modulo, let modules, !modules.contains(modulo) { return .sinPlan }
        guard let permisos = effectivePermissions else { return .disponible }
        let concedidos = Set(permisos)
        let alguno = requisito.algunoDe.isEmpty || requisito.algunoDe.contains { concedidos.contains($0) }
        let todos = requisito.todos.allSatisfy { concedidos.contains($0) }
        return alguno && todos ? .disponible : .sinPermiso
    }
}

/// Carga compartida del acceso: una sola petición por cuenta para los tres módulos (se guarda un minuto).
@MainActor
enum AccesoComunicaciones {
    private static var guardado: (identidad: String, fecha: Date, datos: RespuestaAccesoComunicacion)?
    private static var enVuelo: (identidad: String, tarea: Task<RespuestaAccesoComunicacion?, Never>)?
    private static let vigencia: TimeInterval = 60

    /// nil si no se pudo consultar: en ese caso no se esconde nada (el backend decide igual).
    static func cargar(api: ClienteAPI, forzar: Bool = false) async -> RespuestaAccesoComunicacion? {
        guard let identidad = api.sesion.identidad else { return nil }
        if !forzar, let g = guardado, g.identidad == identidad, Date.now.timeIntervalSince(g.fecha) < vigencia { return g.datos }
        if let v = enVuelo, v.identidad == identidad { return await v.tarea.value }
        let tarea = Task { @MainActor () -> RespuestaAccesoComunicacion? in
            let datos: RespuestaAccesoComunicacion? = try? await api.pedir(.get, "/auth/me/access")
            return datos
        }
        enVuelo = (identidad, tarea)
        let datos = await tarea.value
        if enVuelo?.identidad == identidad { enVuelo = nil }
        if let datos, api.sesion.identidad == identidad { guardado = (identidad, .now, datos) }
        return datos ?? (guardado?.identidad == identidad ? guardado?.datos : nil)
    }
}
