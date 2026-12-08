import Foundation
import Observation
import SwiftUI

/// Estado y pasos del acceso. Es la lógica de `login.page.ts`: validación del formulario, login con correo y
/// contraseña, elección de oficina (con código MFA), toma de una sesión activa en otro equipo y acceso con biometría.
///
/// Las tareas viven en el modelo y no en la vista: cuando el login termina bien, la raíz cambia de pantalla y
/// la vista del acceso desaparece, pero el paso siguiente (ofrecer Face ID) tiene que seguir.
@MainActor @Observable
final class ModeloAcceso {
    /// Qué se está esperando; decide dónde se dibuja el cargador.
    enum Operacion: Equatable {
        case credenciales
        case oficina(String)
        case tomaSesion
        case biometria
    }

    /// Alerta de un solo botón ("Entendido").
    struct AlertaInformativa: Equatable {
        var titulo: String
        var mensaje: String
    }

    // Formulario
    var correo = ""
    var clave = ""
    /// El campo ya perdió el foco (o se intentó enviar): a partir de ahí se muestra su error.
    var correoTocado = false
    var claveTocada = false

    private(set) var operacion: Operacion?
    /// Error general, en la banda sobre el botón.
    private(set) var error: String?
    /// El error es por acceso y la oficina ofrece el portal web: se muestra "Abrir el portal del cliente".
    private(set) var ofrecerPortal = false

    // Elección de oficina
    private(set) var eligiendoOficina = false
    private(set) var oficinas: [OficinaCliente] = []
    private(set) var referencia: String?
    /// Oficina que espera el código de verificación en dos pasos.
    var oficinaConMFA: OficinaCliente?
    var codigoMFA = ""

    /// Ticket para cerrar la sesión del otro dispositivo, pendiente de confirmar.
    var ticketSesionActiva: String?
    var alerta: AlertaInformativa?

    init() {}

    /// Arranca en la lista de oficinas (vistas previas).
    init(oficinas: [OficinaCliente], referencia: String) {
        self.oficinas = oficinas
        self.referencia = referencia
        eligiendoOficina = true
    }

    var ocupado: Bool { operacion != nil }

    // MARK: Validación (las mismas reglas y textos que el formulario de la app híbrida)

    private var correoLimpio: String { correo.trimmingCharacters(in: .whitespacesAndNewlines) }

    var errorCorreo: String? {
        if correoLimpio.isEmpty { return "El correo es requerido" }
        return Self.esCorreoValido(correoLimpio) ? nil : "Ingresa un correo válido"
    }

    var errorClave: String? {
        if clave.isEmpty { return "La contraseña es requerida" }
        return clave.count < 6 ? "Mínimo 6 caracteres" : nil
    }

    var formularioValido: Bool { errorCorreo == nil && errorClave == nil }
    var errorCorreoVisible: String? { correoTocado ? errorCorreo : nil }
    var errorClaveVisible: String? { claveTocada ? errorClave : nil }

    /// La misma expresión que `Validators.email` de Angular.
    private static let patronCorreo = try? NSRegularExpression(
        pattern: #"^(?=.{1,254}$)(?=.{1,64}@)[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+)*@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$"#)

    static func esCorreoValido(_ texto: String) -> Bool {
        guard let patron = patronCorreo else { return texto.contains("@") }
        let rango = NSRange(texto.startIndex..., in: texto)
        return patron.firstMatch(in: texto, range: rango) != nil
    }

    // MARK: Correo y contraseña

    func iniciarSesion(_ auth: any ServicioAutenticacion) {
        guard !ocupado else { return }
        guard formularioValido else {
            correoTocado = true
            claveTocada = true
            return
        }
        let correo = correoLimpio.lowercased()
        let clave = clave
        ejecutar(.credenciales, auth, porDefecto: TextosAcceso.errorLogin) {
            try await auth.iniciarSesion(correo: correo, clave: clave)
        }
    }

    // MARK: Oficina

    /// Toque en una oficina: si exige verificación en dos pasos, primero se pide el código.
    func elegir(_ oficina: OficinaCliente, _ auth: any ServicioAutenticacion) {
        guard referencia != nil, !ocupado else { return }
        // Sin acceso: se explica el motivo sin pedir el código
        guard oficina.seleccionable else { return explicarSinAcceso(oficina, auth) }
        if oficina.mfaRequired {
            codigoMFA = ""
            oficinaConMFA = oficina
            return
        }
        completar(oficina, codigo: nil, auth)
    }

    private func explicarSinAcceso(_ oficina: OficinaCliente, _ auth: any ServicioAutenticacion) {
        auth.subdominioOficina = oficina.subdomain
        ofrecerPortal = oficina.ofrecePortal
        mostrarError(oficina.motivoSinAcceso)
    }

    var codigoMFAListo: Bool { !codigoMFA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func confirmarMFA(_ oficina: OficinaCliente, _ auth: any ServicioAutenticacion) {
        let codigo = codigoMFA.trimmingCharacters(in: .whitespacesAndNewlines)
        codigoMFA = ""
        guard !codigo.isEmpty else { return }
        completar(oficina, codigo: codigo, auth)
    }

    private func completar(_ oficina: OficinaCliente, codigo: String?, _ auth: any ServicioAutenticacion) {
        guard let referencia else { return }
        ejecutar(.oficina(oficina.tenantId), auth, porDefecto: TextosAcceso.errorOficina) {
            try await auth.elegirOficina(oficina, referencia: referencia, codigoMFA: codigo)
        }
    }

    func volverAlFormulario() {
        guard !ocupado else { return }
        eligiendoOficina = false
        oficinas = []
        referencia = nil
        error = nil
        ofrecerPortal = false
    }

    // MARK: Sesión activa en otro dispositivo

    func tomarSesion(_ ticket: String, _ auth: any ServicioAutenticacion) {
        ejecutar(.tomaSesion, auth, porDefecto: TextosAcceso.errorTomaSesion) {
            try await auth.tomarSesion(ticket: ticket)
            return .sesionIniciada
        }
    }

    // MARK: Biometría

    func entrarConBiometria(_ auth: any ServicioAutenticacion) {
        guard !ocupado else { return }
        guard auth.loginBiometricoActivo else {
            let nombre = (auth.biometriaDisponible() ?? .faceID).nombre
            alerta = AlertaInformativa(
                titulo: "Activar acceso biométrico",
                mensaje: "Inicia sesión con tu correo y contraseña. Después podrás activar \(nombre) para los próximos accesos en este dispositivo.")
            return
        }
        operacion = .biometria
        error = nil
        ofrecerPortal = false
        Task {
            do {
                // Si entra, la raíz cambia sola de pantalla
                if try await auth.iniciarSesionConBiometria() == false { avisarCredencialesVencidas() }
            } catch is CancellationError {
                // El usuario canceló Face ID / Touch ID: no se muestra nada
            } catch let fallo {
                if let api = fallo as? ErrorAPI, api.estado == 401 {
                    avisarCredencialesVencidas()
                } else {
                    alerta = AlertaInformativa(titulo: "Error de autenticación",
                                               mensaje: MensajesError.general(fallo, porDefecto: TextosAcceso.biometriaFallida))
                }
            }
            operacion = nil
        }
    }

    private func avisarCredencialesVencidas() {
        alerta = AlertaInformativa(
            titulo: "Sesión terminada",
            mensaje: "El inicio rápido se desactivó porque tu sesión terminó. Inicia sesión con tu contraseña para volver a activarlo.")
    }

    // MARK: Pasos comunes

    private func ejecutar(_ nueva: Operacion, _ auth: any ServicioAutenticacion, porDefecto: String,
                          _ paso: @escaping @MainActor () async throws -> ResultadoLogin) {
        guard !ocupado else { return }
        operacion = nueva
        error = nil
        ofrecerPortal = false
        auth.descartarAvisoDeCierre()
        Task {
            do {
                let resultado = try await paso()
                if resultado == .sesionIniciada {
                    sesionIniciada(auth)
                    // El cargador sigue mientras la raíz funde hacia la app
                    try? await Task.sleep(for: .seconds(0.6))
                    clave = ""
                    operacion = nil
                } else {
                    operacion = nil
                    aplicar(resultado, auth)
                }
            } catch let fallo {
                operacion = nil
                ofrecerPortal = (fallo as? ErrorAPI).map { $0.codigo == ErrorAPI.appNoIncluida && $0.ofrecePortal } ?? false
                mostrarError(Self.mensaje(fallo, porDefecto: porDefecto, auth))
            }
        }
    }

    private func aplicar(_ resultado: ResultadoLogin, _ auth: any ServicioAutenticacion) {
        switch resultado {
        case .sesionIniciada:
            break
        case .elegirOficina(let nuevaReferencia, let lista):
            // Una sola oficina sin acceso: el motivo directo, sin selector
            if lista.count == 1, let unica = lista.first, !unica.seleccionable { return explicarSinAcceso(unica, auth) }
            referencia = nuevaReferencia
            oficinas = lista
            eligiendoOficina = true
        case .sesionActivaEnOtroDispositivo(let ticket):
            // Como en la app híbrida: la confirmación se muestra sobre el formulario
            eligiendoOficina = false
            ticketSesionActiva = ticket
        }
    }

    /// Tras entrar con contraseña: si el iPhone tiene biometría y aún no está activada, se ofrece.
    private func sesionIniciada(_ auth: any ServicioAutenticacion) {
        guard auth.estado == .conSesion, !auth.loginBiometricoActivo, let tipo = auth.biometriaDisponible() else { return }
        OfertaBiometria.presentar(tipo: tipo, auth: auth)
    }

    private static func mensaje(_ fallo: Error, porDefecto: String, _ auth: any ServicioAutenticacion) -> String {
        // La app híbrida muestra este texto tal cual; `mensajeDeError` lo cambiaría por el de reserva
        if let propio = fallo as? ErrorApp, propio == .mensaje(TextosAcceso.sesionInvalida) { return TextosAcceso.sesionInvalida }
        return auth.mensajeDeError(fallo, porDefecto: porDefecto)
    }

    private func mostrarError(_ mensaje: String) {
        error = mensaje
        AccessibilityNotification.Announcement(mensaje).post()
    }
}
