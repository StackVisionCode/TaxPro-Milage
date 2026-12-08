import Foundation

// Acceso de la oficina a la app móvil: periodo de gracia, oficina sin acceso, motivo de un cierre de sesión y
// exportación de lo que quedó en el iPhone. Equivale a `application-access.ts`, `session-end.ts` y `trip-export.service.ts`.

/// `applicationAccess` de `/auth/me`.
struct AccesoAplicacion: Decodable, Equatable {
    /// `Allowed`, `Grace` o `NotIncluded`.
    var state: String
    var graceEndsAtUtc: Date?

    var enGracia: Bool { state == "Grace" }

    /// Aviso mientras dura la gracia.
    var avisoGracia: String? {
        guard enGracia, let graceEndsAtUtc else { return nil }
        return "Tu oficina dejará de ofrecer la app móvil el \(TextosAccesoApp.fecha(graceEndsAtUtc)). Todavía puedes sincronizar los viajes que ya registraste."
    }

    /// Por qué no se puede iniciar un viaje nuevo; nil si se puede.
    var bloqueoDeViajes: String? {
        switch state {
        case "NotIncluded": return TextosAccesoApp.terminado
        case "Grace":
            guard let graceEndsAtUtc else { return TextosAccesoApp.terminado }
            return "Ya no puedes iniciar viajes nuevos en la app. Los viajes que ya registraste se sincronizarán hasta el \(TextosAccesoApp.fecha(graceEndsAtUtc))."
        default: return nil
        }
    }
}

/// Rechazo comercial de Mobile a una operación de la cola. Se guarda con el viaje (`held`), con el mismo JSON que la app híbrida.
struct RechazoAcceso: Codable, Equatable {
    var state: String
    var graceEndsAtUtc: String?
    var atUtc: String?

    init?(_ error: Error) {
        guard let api = error as? ErrorAPI, api.codigo == "Mobile.ApplicationAccessNotIncluded" else { return nil }
        state = api.parametros["state"] == "Grace" ? "Grace" : "NotIncluded"
        graceEndsAtUtc = api.parametros["graceEndsAtUtc"]
        atUtc = FechasAPI.texto(.now)
    }

    var mensaje: String {
        AccesoAplicacion(state: state, graceEndsAtUtc: graceEndsAtUtc.flatMap { FechasAPI.fecha($0) }).bloqueoDeViajes
            ?? TextosAccesoApp.terminado
    }
}

/// La oficina quitó el acceso a la app: la cola de esa cuenta sigue en el iPhone y se puede exportar.
struct AccesoTerminado: Equatable {
    var ambito: String?
    /// La oficina ofrece el portal web como alternativa.
    var portal: Bool
}

enum TextosAccesoApp {
    static let terminado = "Tu oficina dejó de ofrecer la app móvil. Los viajes guardados en este teléfono se conservan."
    static let pausada = "Los servicios de tu oficina están en pausa en este momento. Comunícate con tu oficina."
    static let abrirPortal = "Abrir el portal del cliente"
    static let exportar = "Exportar viajes"
    static let nadaQueExportar = "No hay viajes pendientes para exportar."
    static let errorExportar = "No pudimos exportar tus viajes. Inténtalo de nuevo."

    static func noIncluida(portal: Bool) -> String {
        "Tu oficina no ofrece la app móvil en este momento. "
            + (portal ? "Puedes seguir usando el portal web del cliente." : "Comunícate con tu oficina si necesitas ayuda.")
    }

    static func pendientes(_ viajes: Int) -> String {
        viajes == 1 ? "1 viaje está guardado en este teléfono y no se ha sincronizado."
            : "\(viajes) viajes están guardados en este teléfono y no se han sincronizado."
    }

    /// Aviso en los 7 días anteriores al límite de 90 días de la sesión móvil.
    static func venceSesion(_ vence: Date?, ahora: Date = .now) -> String? {
        guard let vence else { return nil }
        let falta = vence.timeIntervalSince(ahora)
        guard falta > 0, falta <= 7 * 86_400 else { return nil }
        return "Por tu seguridad, tendrás que iniciar sesión de nuevo el \(fecha(vence))."
    }

    /// "30 de diciembre de 2026"
    static func fecha(_ fecha: Date) -> String {
        fecha.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "es_US")))
    }

    /// Por qué el servidor cerró la sesión (`reason` del error o, si no viene, su código).
    static func cierre(_ error: ErrorAPI?) -> String {
        switch motivo(error) {
        case "password_change": return "Se cambió tu contraseña. Inicia sesión con tu nueva contraseña."
        case "mfa_reset_by_office": return "Se restableció tu verificación en dos pasos. Inicia sesión de nuevo para continuar."
        case "application_access_removed": return terminado
        case "office_paused": return pausada
        case "absolute_lifetime": return "Por tu seguridad, la sesión en la app dura hasta 90 días. Inicia sesión de nuevo para continuar."
        default: return "Se cerró tu sesión. Inicia sesión de nuevo para continuar."
        }
    }

    static func accesoTerminado(_ error: ErrorAPI?, ambito: String?) -> AccesoTerminado? {
        guard let error, motivo(error) == "application_access_removed" else { return nil }
        return AccesoTerminado(ambito: ambito, portal: error.ofrecePortal)
    }

    private static let motivos: Set<String> = ["password_change", "admin_revoke", "mfa_reset_by_office",
                                               "application_access_removed", "office_paused", "absolute_lifetime"]

    private static func motivo(_ error: ErrorAPI?) -> String? {
        if let motivo = error?.motivo, motivos.contains(motivo) { return motivo }
        switch error?.codigo {
        case ErrorAPI.appNoIncluida: return "application_access_removed"
        case ErrorAPI.oficinaEnPausa: return "office_paused"
        case "Auth.SessionExpired": return "absolute_lifetime"
        default: return nil
        }
    }
}

extension ErrorAPI {
    static let appNoIncluida = "Auth.ApplicationAccessNotIncluded"
    static let oficinaEnPausa = "Auth.SubscriptionInactive"

    var ofrecePortal: Bool { parametros["alternativeApplication"] == "client_portal" }
    /// Sin respuesta o servidor caído: al renovar, la sesión sigue siendo válida.
    var transitorio: Bool { estado == 0 || estado == 408 || estado == 429 || estado >= 500 }
}

extension OficinaCliente {
    /// Se puede entrar: disponible o en gracia. Un backend anterior no manda el dato y cuenta como disponible.
    var seleccionable: Bool { availability == nil || availability == "Available" || availability == "Grace" }

    /// Motivo corto bajo el nombre.
    var estadoVisible: String? {
        switch availability {
        case "Grace": return graceEndsAtUtc.map { "El acceso a la app termina el \(TextosAccesoApp.fecha($0))" }
        case "ApplicationNotIncluded": return "No disponible en la app"
        case "OfficePaused": return "Servicios en pausa"
        default: return nil
        }
    }

    var ofrecePortal: Bool { availability != "OfficePaused" && alternativeApplication == "client_portal" }
    /// Explicación al tocar una oficina sin acceso.
    var motivoSinAcceso: String {
        availability == "OfficePaused" ? TextosAccesoApp.pausada : TextosAccesoApp.noIncluida(portal: ofrecePortal)
    }
}

/// Portal web de la oficina.
enum PortalCliente {
    /// Login del portal de la oficina; sin oficina, el acceso central de clientes.
    static func login(subdominio: String?, api: URL = Entorno.urlAPI) -> URL? {
        let host = (api.host ?? "").lowercased()
        let etiquetas = host.split(separator: ".")
        let esIP = etiquetas.allSatisfy { $0.allSatisfy(\.isNumber) }
        let dominio = etiquetas.count < 3 || esIP ? host : etiquetas.dropFirst().joined(separator: ".")
        let oficina = (subdominio ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        guard oficina.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else {
            return URL(string: "https://app.\(dominio)/client")
        }
        return URL(string: "https://\(oficina).\(dominio)/portal/client/auth/login")
    }
}

/// Viaje que sigue en el iPhone sin sincronizar.
struct ViajePorExportar: Equatable {
    var inicio: Date
    var vehiculo: String
    var proposito: String
    var millas: Double?
    var notas: String
}

/// CSV de los viajes sin sincronizar. Solo lee la cola; nunca borra nada.
enum ExportadorViajes {
    static func csv(_ viajes: [ViajePorExportar]) -> String {
        let filas = viajes.map { v in
            [dia(v.inicio), v.vehiculo, v.proposito, v.millas.map { String(format: "%.2f", $0) } ?? "", v.notas]
        }
        return ([["Fecha", "Vehículo", "Propósito", "Millas", "Notas"]] + filas)
            .map { $0.map(celda).joined(separator: ",") }.joined(separator: "\r\n")
    }

    /// Archivo temporal para la hoja de compartir; nil si no hay nada pendiente.
    static func archivo(_ viajes: [ViajePorExportar]) throws -> URL? {
        guard !viajes.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("taxoffix-viajes-\(dia(.now)).csv")
        // BOM: Excel reconoce así los acentos
        try Data(("\u{FEFF}" + csv(viajes)).utf8).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    private static func dia(_ fecha: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: fecha)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Comillas RFC 4180 y sin fórmulas de hoja de cálculo.
    private static func celda(_ valor: String) -> String {
        let seguro = valor.first.map { "=+-@\t\r".contains($0) } == true ? "'" + valor : valor
        guard seguro.unicodeScalars.contains(where: { "\",\r\n".unicodeScalars.contains($0) }) else { return seguro }
        return "\"" + seguro.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
