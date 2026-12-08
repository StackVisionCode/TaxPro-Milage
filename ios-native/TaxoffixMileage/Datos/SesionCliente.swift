import Foundation
import Observation

/// Claims del JWT de TaxVision, con los derivados que calcula `customer-token.service.ts`.
struct ClaimsToken: Equatable {
    var sub: String
    var email: String?
    var jti: String?
    var sid: String?
    var tenantId: String?
    var actorType: String?
    var customerId: String?
    var roles: [String]
    var zoneinfo: String?
    /// Vencimiento, en segundos desde 1970.
    var exp: Double

    /// `customer_id` o, si falta, `sub`.
    var nameid: String { customerId ?? sub }
    var companyId: String? { tenantId }
    var esPortalCliente: Bool { actorType == "CustomerPortal" }
    var portal: [String] { esPortalCliente ? ["customer"] : [] }
    var vence: Date { Date(timeIntervalSince1970: exp) }
}

/// Tokens de la sesión del cliente. Equivale a `customer-token.service.ts`, pero en el llavero y no en localStorage.
/// Observable: `tokenAcceso` cambia al entrar, renovar, salir o cuando el servidor cierra la sesión.
@MainActor @Observable
final class SesionCliente {
    private static let cuentaAcceso = "customer_auth_token"
    private static let cuentaRenovacion = "customer_refresh_token"
    private static let cuentaVence = "customer_session_expires_at"

    @ObservationIgnored private let secretos: AlmacenSecretos
    @ObservationIgnored private var observadores: [(String?) -> Void] = []

    private(set) var tokenAcceso: String?
    private(set) var tokenRenovacion: String?
    /// Fin absoluto de la sesión móvil (90 días), en ISO 8601; nil si Auth no lo informó.
    private(set) var vence: String?

    init(secretos: AlmacenSecretos = Llavero()) {
        self.secretos = secretos
        tokenAcceso = secretos.leer(Self.cuentaAcceso)
        tokenRenovacion = secretos.leer(Self.cuentaRenovacion)
        vence = secretos.leer(Self.cuentaVence)
    }

    // MARK: Tokens

    func guardar(acceso: String, renovacion: String, vence: String? = nil) {
        secretos.guardar(vence, cuenta: Self.cuentaVence)
        self.vence = vence
        secretos.guardar(acceso, cuenta: Self.cuentaAcceso)
        secretos.guardar(renovacion, cuenta: Self.cuentaRenovacion)
        tokenAcceso = acceso
        tokenRenovacion = renovacion
        avisar()
    }

    /// Un push de llamada pudo arrancar la app con el iPhone recién reiniciado, cuando el llavero aún no se podía leer.
    func releerSiFalta() {
        guard tokenAcceso == nil, let acceso = secretos.leer(Self.cuentaAcceso) else { return }
        tokenRenovacion = secretos.leer(Self.cuentaRenovacion)
        vence = secretos.leer(Self.cuentaVence)
        tokenAcceso = acceso
        avisar()
    }

    func borrar() {
        secretos.guardar(nil, cuenta: Self.cuentaVence)
        vence = nil
        secretos.guardar(nil, cuenta: Self.cuentaAcceso)
        secretos.guardar(nil, cuenta: Self.cuentaRenovacion)
        tokenAcceso = nil
        tokenRenovacion = nil
        avisar()
    }

    /// Avisa cada vez que cambia el token (equivale a suscribirse a `token$`). No emite el valor inicial.
    func alCambiar(_ bloque: @escaping (String?) -> Void) { observadores.append(bloque) }
    private func avisar() { for o in observadores { o(tokenAcceso) } }

    // MARK: Claims

    var claims: ClaimsToken? { tokenAcceso.flatMap(Self.decodificar) }
    var idCliente: String? { claims?.customerId }
    var idUsuario: String? { claims?.sub }
    var correo: String? { claims?.email }
    var idOficina: String? { claims?.tenantId }
    var roles: [String] { claims?.roles ?? [] }
    var esPortalCliente: Bool { claims?.esPortalCliente ?? false }

    /// El token existe y no ha vencido. Es la comprobación del `authGuard`.
    var tokenVigente: Bool {
        guard let claims else { return false }
        return claims.exp > Date.now.timeIntervalSince1970.rounded(.down)
    }

    /// Identidad de la cuenta activa: oficina, cliente y usuario. El interceptor la usa para descartar
    /// respuestas tardías de otra cuenta.
    var identidad: String? {
        guard let c = claims else { return nil }
        return "\(c.tenantId ?? ""):\(c.customerId ?? ""):\(c.sub)"
    }

    /// Ámbito de la cola de recorridos (`MobileTripSyncService.scope()`): exige una sesión de cliente completa.
    func ambito() throws -> String {
        guard let c = claims, let oficina = c.tenantId, !oficina.isEmpty, let cliente = c.customerId, !cliente.isEmpty,
              !c.sub.isEmpty, c.esPortalCliente else { throw ErrorApp.sinSesionDeCliente }
        return "\(oficina):\(cliente):\(c.sub)"
    }
    var ambitoActual: String? { try? ambito() }

    /// Zona horaria para las estadísticas: la del token o la del iPhone.
    var zonaHoraria: String { claims?.zoneinfo ?? TimeZone.current.identifier }

    // MARK: JWT

    nonisolated static func decodificar(_ token: String) -> ClaimsToken? {
        let partes = token.split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count >= 2 else { return nil }
        var base64 = partes[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let datos = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any],
              let exp = (json["exp"] as? NSNumber)?.doubleValue else { return nil }
        let texto: (String) -> String? = { json[$0] as? String }
        let roles: [String]
        if let varios = json["role"] as? [String] { roles = varios }
        else if let uno = json["role"] as? String { roles = [uno] }
        else { roles = [] }
        return ClaimsToken(sub: texto("sub") ?? "", email: texto("email"), jti: texto("jti"), sid: texto("sid"),
                           tenantId: texto("tenant_id"), actorType: texto("actor_type"), customerId: texto("customer_id"),
                           roles: roles, zoneinfo: texto("zoneinfo"), exp: exp)
    }

    /// ¿Venció (o le queda menos del margen)? Un token ilegible cuenta como vencido.
    nonisolated static func vencido(_ token: String, margen: TimeInterval = 0) -> Bool {
        guard let claims = decodificar(token) else { return true }
        return claims.exp < Date.now.timeIntervalSince1970.rounded(.down) + margen
    }
}
