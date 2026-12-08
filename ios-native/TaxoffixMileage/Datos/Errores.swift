import Foundation

/// Respuesta de error de la API (o falta de conexión, con `estado == 0`).
struct ErrorAPI: LocalizedError, Equatable {
    /// Código HTTP; 0 cuando no hubo respuesta (sin internet, tiempo agotado).
    let estado: Int
    /// Código de negocio del servidor, por ejemplo `Auth.Invalid`.
    var codigo: String? = nil
    /// Texto que mandó el servidor. Es técnico: no se muestra tal cual en el login.
    var mensajeServidor: String? = nil
    var reintentarEnSegundos: Int? = nil
    /// `reason` del error, por ejemplo `password_change`.
    var motivo: String? = nil
    /// `params` del error (solo textos y números).
    var parametros: [String: String] = [:]

    var sinConexion: Bool { estado == 0 }
    var errorDescription: String? {
        if sinConexion { return ErrorAPI.mensajeSinConexion }
        return mensajeServidor ?? "No se pudo completar la solicitud."
    }
    static let mensajeSinConexion = "No hay conexión con el servidor. Revisa tu internet."
    static let sinRespuesta = ErrorAPI(estado: 0)
}

/// Errores propios de la app, con el mismo texto que muestra la app híbrida.
enum ErrorApp: LocalizedError, Equatable {
    /// La oficina exige verificación en dos pasos y el cliente aún no la configuró (se activa en el portal web).
    case mfaSinConfigurar
    /// La sesión no es de un cliente de oficina (`actorType != CustomerPortal`).
    case sesionNoEsDeCliente
    /// No hay sesión de cliente para sincronizar recorridos.
    case sinSesionDeCliente
    /// La cuenta activa cambió mientras la operación estaba en curso.
    case cuentaCambio(String)
    case sinTokenDeRenovacion
    case mensaje(String)

    var errorDescription: String? {
        switch self {
        case .mfaSinConfigurar:
            return "Tu oficina exige verificación en dos pasos. Actívala desde el portal web y vuelve a iniciar sesión aquí."
        case .sesionNoEsDeCliente: return "La sesión no pertenece a un cliente de oficina."
        case .sinSesionDeCliente: return "Inicia sesión con una cuenta de cliente para sincronizar recorridos."
        case .cuentaCambio(let cuando): return "La cuenta cambió durante \(cuando)."
        case .sinTokenDeRenovacion: return "Tu sesión venció. Vuelve a iniciar sesión."
        case .mensaje(let texto): return texto
        }
    }
}

/// Mensajes para la persona según el error. Equivale a `loginErrorMessage` de `customer-login-outcome.ts`.
enum MensajesError {
    /// Mensaje de login según el código de Auth; nunca el texto técnico del servidor.
    static func login(_ error: Error, porDefecto: String) -> String {
        if let propio = error as? ErrorApp {
            if case .mfaSinConfigurar = propio { return propio.errorDescription ?? porDefecto }
            return porDefecto
        }
        guard let api = error as? ErrorAPI else { return porDefecto }
        if api.sinConexion { return ErrorAPI.mensajeSinConexion }
        switch api.codigo {
        case "Auth.LockedOut":
            let minutos = max(1, Int((Double(api.reintentarEnSegundos ?? 60) / 60).rounded(.up)))
            return "Demasiados intentos. Intenta de nuevo en \(minutos) \(minutos == 1 ? "minuto" : "minutos")."
        case ErrorAPI.appNoIncluida: return TextosAccesoApp.noIncluida(portal: api.ofrecePortal)
        case ErrorAPI.oficinaEnPausa: return TextosAccesoApp.pausada
        case "Auth.Invalid": return "Correo o contraseña incorrectos."
        case "Auth.MfaInvalid": return "El código es incorrecto o venció."
        case "Auth.HandoffInvalid": return "El inicio de sesión venció. Vuelve a ingresar tu correo y contraseña."
        case "Auth.TakeoverInvalid": return "La confirmación venció. Vuelve a iniciar sesión."
        default: return porDefecto
        }
    }

    /// Mensaje general: el propio del error si lo tiene, o el de reserva de la pantalla.
    static func general(_ error: Error, porDefecto: String) -> String {
        if let api = error as? ErrorAPI { return api.sinConexion ? ErrorAPI.mensajeSinConexion : porDefecto }
        if let propio = error as? ErrorApp { return propio.errorDescription ?? porDefecto }
        return porDefecto
    }
}
