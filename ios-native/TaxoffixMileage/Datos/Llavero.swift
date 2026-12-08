import Foundation
import Security

/// Dónde se guardan los secretos de la sesión. La app real usa el llavero; las muestras, memoria.
protocol AlmacenSecretos: AnyObject {
    func leer(_ cuenta: String) -> String?
    func guardar(_ valor: String?, cuenta: String)
}

/// Llavero del iPhone: los tokens solo viven en este equipo y no van a respaldos.
final class Llavero: AlmacenSecretos {
    private let servicio: String
    init(servicio: String = "com.taxoffix.mileage") { self.servicio = servicio }

    private func consulta(_ cuenta: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio, kSecAttrAccount as String: cuenta]
    }
    func guardar(_ valor: String?, cuenta: String) {
        SecItemDelete(consulta(cuenta) as CFDictionary)
        guard let valor, let datos = valor.data(using: .utf8) else { return }
        var q = consulta(cuenta)
        q[kSecValueData as String] = datos
        // Disponible con el iPhone bloqueado: el recorrido en segundo plano necesita renovar la sesión
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
    func leer(_ cuenta: String) -> String? {
        var q = consulta(cuenta)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

/// Secretos en memoria, para las muestras y las vistas previas.
final class SecretosEnMemoria: AlmacenSecretos {
    private var valores: [String: String] = [:]
    func leer(_ cuenta: String) -> String? { valores[cuenta] }
    func guardar(_ valor: String?, cuenta: String) { valores[cuenta] = valor }
}
