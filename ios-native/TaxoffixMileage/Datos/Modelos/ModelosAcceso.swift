import Foundation

// Modelos de acceso. Reflejan `customer-login.interface.ts` y `customer-force-logout.interface.ts`;
// las propiedades llevan el mismo nombre que el JSON de la API.

/// POST /auth/mobile/login (primer paso: correo y contraseña).
struct SolicitudLogin: Codable, Equatable {
    var email: String
    var password: String
    var tenantId: String? = nil
}

/// Oficina (tenant) donde la persona es cliente.
struct OficinaCliente: Codable, Equatable, Identifiable, Hashable {
    var tenantId: String
    var name: String
    var subdomain: String
    var mfaRequired: Bool
    /// `Available`, `Grace`, `ApplicationNotIncluded` u `OfficePaused`; nil con un backend anterior.
    var availability: String? = nil
    var alternativeApplication: String? = nil
    var graceEndsAtUtc: Date? = nil
    var id: String { tenantId }

    init(tenantId: String, name: String, subdomain: String = "", mfaRequired: Bool = false,
         availability: String? = nil, alternativeApplication: String? = nil, graceEndsAtUtc: Date? = nil) {
        self.availability = availability; self.alternativeApplication = alternativeApplication; self.graceEndsAtUtc = graceEndsAtUtc
        self.tenantId = tenantId; self.name = name; self.subdomain = subdomain; self.mfaRequired = mfaRequired
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tenantId = try c.decode(String.self, forKey: .tenantId)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        subdomain = try c.decodeIfPresent(String.self, forKey: .subdomain) ?? ""
        mfaRequired = try c.decodeIfPresent(Bool.self, forKey: .mfaRequired) ?? false
        availability = try c.decodeIfPresent(String.self, forKey: .availability)
        alternativeApplication = try c.decodeIfPresent(String.self, forKey: .alternativeApplication)
        graceEndsAtUtc = try c.decodeIfPresent(Date.self, forKey: .graceEndsAtUtc)
    }
}

/// POST /auth/mobile/login (segundo paso: oficina elegida y, si la oficina lo exige, código MFA).
struct SolicitudLoginOficina: Codable, Equatable {
    var discoverySessionRef: String
    var tenantId: String
    var mfaCode: String? = nil
    var rememberDevice: Bool? = nil
}

/// Respuesta de POST /auth/mobile/login.
struct RespuestaLogin: Codable, Equatable {
    var requiresTenantSelection = false
    var discoverySessionRef: String? = nil
    var offices: [OficinaCliente] = []
    var accessToken: String? = nil
    var refreshToken: String? = nil
    var expiresInSeconds: Int? = nil
    var mfaSetupRequired = false
    var takeoverRequired = false
    var takeoverTicket: String? = nil
    var takeoverTicketExpiresInSeconds: Int? = nil
    var deviceToken: String? = nil
    var sessionExpiresAtUtc: String? = nil

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requiresTenantSelection = try c.decodeIfPresent(Bool.self, forKey: .requiresTenantSelection) ?? false
        discoverySessionRef = try c.decodeIfPresent(String.self, forKey: .discoverySessionRef)
        offices = try c.decodeIfPresent([OficinaCliente].self, forKey: .offices) ?? []
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        expiresInSeconds = try c.decodeIfPresent(Int.self, forKey: .expiresInSeconds)
        mfaSetupRequired = try c.decodeIfPresent(Bool.self, forKey: .mfaSetupRequired) ?? false
        takeoverRequired = try c.decodeIfPresent(Bool.self, forKey: .takeoverRequired) ?? false
        takeoverTicket = try c.decodeIfPresent(String.self, forKey: .takeoverTicket)
        takeoverTicketExpiresInSeconds = try c.decodeIfPresent(Int.self, forKey: .takeoverTicketExpiresInSeconds)
        deviceToken = try c.decodeIfPresent(String.self, forKey: .deviceToken)
        sessionExpiresAtUtc = try c.decodeIfPresent(String.self, forKey: .sessionExpiresAtUtc)
    }
}

/// Qué hacer con la respuesta del login. Equivale a `interpretLoginResponse` (`customer-login-outcome.ts`).
enum DesenlaceLogin: Equatable {
    case elegirOficina(referencia: String, oficinas: [OficinaCliente])
    case mfaSinConfigurar
    case tomarSesion(ticket: String)
    case sesion(acceso: String, renovacion: String)
    case invalido

    /// Con MFA pendiente, Auth solo emite un token para configurarlo, que la API de la app rechaza. Por eso
    /// se corta antes de la toma de sesión: no tiene sentido cerrar la otra sesión para entrar con un token inútil.
    init(_ r: RespuestaLogin) {
        if r.requiresTenantSelection, let referencia = r.discoverySessionRef, !r.offices.isEmpty {
            self = .elegirOficina(referencia: referencia, oficinas: r.offices)
        } else if r.mfaSetupRequired {
            self = .mfaSinConfigurar
        } else if r.takeoverRequired, let ticket = r.takeoverTicket, !ticket.isEmpty {
            self = .tomarSesion(ticket: ticket)
        } else if let acceso = r.accessToken, let renovacion = r.refreshToken, !acceso.isEmpty, !renovacion.isEmpty {
            self = .sesion(acceso: acceso, renovacion: renovacion)
        } else {
            self = .invalido
        }
    }
}

/// Lo que la pantalla de acceso debe hacer después de cada paso del login.
enum ResultadoLogin: Equatable {
    /// Ya hay sesión y perfil: la raíz de la app pasa sola al contenedor principal.
    case sesionIniciada
    /// La persona es cliente de varias oficinas (o la única exige MFA): mostrar la lista y llamar a `elegirOficina`.
    case elegirOficina(referencia: String, oficinas: [OficinaCliente])
    /// La cuenta tiene una sesión activa en otro dispositivo: confirmar y llamar a `tomarSesion(ticket:)`.
    case sesionActivaEnOtroDispositivo(ticket: String)
}

struct TokensSesion: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresInSeconds: Int? = nil
    var deviceToken: String? = nil
    var sessionExpiresAtUtc: String? = nil
}

/// Respuesta de POST /auth/mobile/session/takeover.
struct RespuestaTomaSesion: Codable, Equatable {
    var takeoverRequired: Bool? = nil
    var mfaSetupRequired: Bool? = nil
    var tokens: TokensSesion? = nil
}

/// Oficina del perfil (`ICustomerTenantProfile`).
struct OficinaPerfil: Codable, Equatable, Hashable {
    var id: String
    var name: String = ""
    var subDomain: String = ""
    var defaultTimeZoneId: String = ""

    init(id: String, name: String = "", subDomain: String = "", defaultTimeZoneId: String = "") {
        self.id = id; self.name = name; self.subDomain = subDomain; self.defaultTimeZoneId = defaultTimeZoneId
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        subDomain = try c.decodeIfPresent(String.self, forKey: .subDomain) ?? ""
        defaultTimeZoneId = try c.decodeIfPresent(String.self, forKey: .defaultTimeZoneId) ?? ""
    }
}

/// Respuesta de GET /auth/me (`IMeResponse`).
struct RespuestaYo: Decodable, Equatable {
    var id: String
    var name: String?
    var lastName: String?
    var email: String?
    var actorType: String
    var customerId: String?
    var tenant: OficinaPerfil
    var roles: [String]?
    var permissions: [String]?
    var timeZoneId: String?
    var phoneNumber: String?
    var applicationAccess: AccesoAplicacion?
}

/// Cliente con sesión (`ICustomerProfile`).
struct PerfilCliente: Codable, Equatable, Hashable {
    var customerId: String
    var userId: String
    var firstName: String
    var lastName: String
    var email: String
    var phoneNumber: String
    var companyId: String
    var actorType: String
    var tenant: OficinaPerfil
    var roles: [String]
    var permissions: [String]
    var timeZoneId: String

    var nombreCompleto: String { "\(firstName) \(lastName)".trimmingCharacters(in: .whitespaces) }
    var iniciales: String {
        let partes = [firstName, lastName].compactMap { $0.trimmingCharacters(in: .whitespaces).first }
        return String(partes).uppercased()
    }
}

/// Respuesta de GET /customers/me/contact.
struct ContactoCliente: Codable, Equatable {
    var primaryPhone: String? = nil
    var primaryEmail: String? = nil
    var avatarFileId: String? = nil
    var pendingAvatarFileId: String? = nil
    var avatarUploadStatus: String? = nil
    var avatarModerationStatus: String? = nil
    var avatarModerationFileId: String? = nil
}

/// Respuesta de PUT /customers/me/avatar.
struct RespuestaSubidaAvatar: Codable, Equatable {
    var fileId: String
    var status: String? = nil
}

/// `ICustomerForceLogoutRequest` (la app híbrida lo define pero ningún servicio lo usa todavía).
struct SolicitudCierreForzado: Codable, Equatable {
    var email: String
    var password: String
    var verificationCode: String? = nil
    var reason: String? = nil
}

struct RespuestaCierreForzado: Codable, Equatable {
    var success: Bool
    var message: String
    var revokedSessionsCount: Int
    var requiresAdditionalVerification: Bool
}

/// Tipo de biometría del iPhone.
enum TipoBiometria: Equatable {
    case faceID, touchID, opticID
    var nombre: String {
        switch self {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        }
    }
    /// Símbolo SF para el botón.
    var simbolo: String {
        switch self {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        }
    }
}
