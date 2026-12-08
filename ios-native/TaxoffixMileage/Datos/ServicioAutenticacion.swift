import Foundation
import LocalAuthentication
import Observation

/// En qué punto está la sesión. La raíz de la app decide con esto qué mostrar.
enum EstadoSesion: Equatable {
    /// Arrancando: todavía se está comprobando la sesión guardada.
    case comprobando
    case sinSesion
    case conSesion
}

/// Acceso del cliente. Equivale a `customer-auth.service.ts` (más la lógica de `login.page.ts` que no es de interfaz).
/// Las pantallas leen `estado`, `cliente`, `avisoDeCierre` y `loginBiometricoActivo` (observables).
@MainActor
protocol ServicioAutenticacion: AnyObject, Observable {
    var estado: EstadoSesion { get }
    /// Perfil del cliente con sesión; puede tardar un momento en llegar al arrancar con sesión guardada.
    var cliente: PerfilCliente? { get }
    /// Motivo de un cierre que la persona no pidió ("Tu sesión venció…"); el login lo muestra una vez.
    var avisoDeCierre: String? { get }
    /// La oficina quitó el acceso a la app: el login ofrece exportar los viajes y abrir el portal.
    var accesoTerminado: AccesoTerminado? { get }
    /// Acceso de la oficina a la app (`/auth/me`); nil hasta cargar el perfil.
    var acceso: AccesoAplicacion? { get }
    /// Fin de la sesión de 90 días, si el servidor lo informó.
    var sesionVence: Date? { get }
    /// Subdominio de la última oficina usada o tocada, para abrir su portal.
    var subdominioOficina: String? { get set }
    /// El acceso con biometría está activado y hay credenciales guardadas.
    var loginBiometricoActivo: Bool { get }

    /// Comprueba la sesión guardada al abrir la app y deja `estado` en `.conSesion` o `.sinSesion`.
    func restaurarSesion() async
    /// Paso 1: correo y contraseña. Si la persona tiene una sola oficina sin MFA, entra directo.
    func iniciarSesion(correo: String, clave: String) async throws -> ResultadoLogin
    /// Paso 2: oficina elegida, con el código de 6 dígitos si `oficina.mfaRequired`.
    func elegirOficina(_ oficina: OficinaCliente, referencia: String, codigoMFA: String?) async throws -> ResultadoLogin
    /// Cierra la sesión del otro dispositivo y entra en este.
    func tomarSesion(ticket: String) async throws
    /// Vuelve a pedir el perfil (GET /auth/me).
    @discardableResult func cargarPerfil() async throws -> PerfilCliente?
    /// Cierre pedido por la persona: pausa y guarda el recorrido, avisa al servidor y limpia el iPhone
    /// (conserva los recorridos pendientes). Lanza si el recorrido no se pudo guardar, y entonces no cierra.
    func cerrarSesion() async throws
    func descartarAvisoDeCierre()

    /// Biometría del iPhone, o nil si no hay o no está configurada.
    func biometriaDisponible() -> TipoBiometria?
    /// Activa (pide Face ID/Touch ID y guarda las credenciales) o desactiva el acceso con biometría.
    func activarLoginBiometrico(_ activo: Bool) async throws
    /// Entra con biometría. Devuelve false si las credenciales guardadas ya no sirven (hay que usar la contraseña).
    func iniciarSesionConBiometria() async throws -> Bool
}

extension ServicioAutenticacion {
    func elegirOficina(_ oficina: OficinaCliente, referencia: String) async throws -> ResultadoLogin {
        try await elegirOficina(oficina, referencia: referencia, codigoMFA: nil)
    }
    /// Mensaje para mostrar en el login según el error.
    func mensajeDeError(_ error: Error, porDefecto: String = "Error al iniciar sesión") -> String {
        MensajesError.login(error, porDefecto: porDefecto)
    }
}

/// Textos del login de la app híbrida.
enum TextosAcceso {
    static let errorLogin = "Error al iniciar sesión"
    static let errorOficina = "Error al seleccionar la oficina"
    static let errorTomaSesion = "No se pudo transferir la sesión."
    static let sesionInvalida = "La API no devolvió una sesión válida."
    static let tituloSesionActiva = "Sesión activa"
    static let mensajeSesionActiva = "Esta cuenta ya tiene una sesión activa. ¿Deseas cerrarla e iniciar sesión en este dispositivo?"
    static let tituloMFA = "Verificación en dos pasos"
    static func mensajeMFA(_ oficina: String) -> String { "Ingresa el código de autenticación para \(oficina)." }
    static let biometriaFallida = "No se pudo verificar tu identidad"
}

/// Acceso contra la API.
@MainActor @Observable
final class ServicioAutenticacionAPI: ServicioAutenticacion {
    private(set) var estado: EstadoSesion = .comprobando
    private(set) var cliente: PerfilCliente?
    private(set) var avisoDeCierre: String?
    private(set) var accesoTerminado: AccesoTerminado?
    private(set) var acceso: AccesoAplicacion?
    var subdominioOficina: String?
    var sesionVence: Date? { sesion.vence.flatMap { FechasAPI.fecha($0) } }
    private(set) var loginBiometricoActivo = false

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let secretos: AlmacenSecretos
    @ObservationIgnored private let almacen: AlmacenLocal
    @ObservationIgnored private let preferencias: Preferencias
    @ObservationIgnored private let viajes: any ServicioViajes
    @ObservationIgnored private let tracking: any ServicioTracking
    /// Mientras se entra o se sale a propósito, los cambios de token no cuentan como cierre forzado.
    @ObservationIgnored private var enTransicion = false

    private static let cuentaBiometria = "biometric_credentials"
    private struct CredencialesBiometricas: Codable {
        var accessToken: String
        var refreshToken: String
        var username: String?
    }

    init(api: ClienteAPI, sesion: SesionCliente, secretos: AlmacenSecretos, almacen: AlmacenLocal, preferencias: Preferencias,
         viajes: any ServicioViajes, tracking: any ServicioTracking) {
        self.api = api
        self.sesion = sesion
        self.secretos = secretos
        self.almacen = almacen
        self.preferencias = preferencias
        self.viajes = viajes
        self.tracking = tracking
        loginBiometricoActivo = leerBiometriaActiva()
        sesion.alCambiar { [weak self] token in self?.cambioToken(token) }
    }

    private func cambioToken(_ token: String?) {
        if let token {
            // Tras cada renovación, la copia para biometría queda al día (los tokens de renovación rotan)
            if loginBiometricoActivo, let renovacion = sesion.tokenRenovacion {
                guardarCredenciales(acceso: token, renovacion: renovacion, usuario: cliente?.email ?? sesion.correo)
            }
            return
        }
        acceso = nil
        guard !enTransicion else { return }
        // El servidor dio por cerrada la sesión (401 sin renovación posible)
        cliente = nil
        if estado == .conSesion { explicarCierre() }
        estado = .sinSesion
    }

    /// Aviso para el login con el motivo que dio el servidor.
    private func explicarCierre() {
        let cierre = api.cierreForzado
        avisoDeCierre = TextosAccesoApp.cierre(cierre?.error)
        accesoTerminado = TextosAccesoApp.accesoTerminado(cierre?.error, ambito: cierre?.ambito)
    }

    func descartarAvisoDeCierre() {
        avisoDeCierre = nil
        accesoTerminado = nil
    }

    // MARK: Arranque

    func restaurarSesion() async {
        guard estado == .comprobando else { return }
        sesion.releerSiFalta()
        if sesion.tokenVigente {
            estado = .conSesion
            // El perfil llega en segundo plano; sin conexión la app igual abre con lo guardado
            Task { @MainActor [weak self] in _ = try? await self?.cargarPerfil() }
            return
        }
        // Token de acceso vencido: se intenta renovar antes de mandar a la persona al login
        if sesion.tokenRenovacion?.isEmpty == false {
            enTransicion = true
            defer { enTransicion = false }
            do {
                try await api.renovarAcceso()
                if sesion.tokenVigente {
                    estado = .conSesion
                    Task { @MainActor [weak self] in _ = try? await self?.cargarPerfil() }
                    return
                }
            } catch let error as ErrorAPI where error.transitorio {
                // Sin conexión (o con el servidor caído) no se puede renovar, pero la cuenta se conoce por el token guardado: la app abre
                // para poder registrar recorridos; la sesión se renueva sola en la primera petición con red.
                if sesion.ambitoActual != nil {
                    estado = .conSesion
                    return
                }
            } catch {
                // El servidor rechazó la renovación: la sesión guardada ya no sirve
                if let error = error as? ErrorAPI {
                    api.cerrarSesionForzada(error)
                    explicarCierre()
                }
            }
        }
        estado = .sinSesion
    }

    // MARK: Login

    func iniciarSesion(correo: String, clave: String) async throws -> ResultadoLogin {
        limpiarAntesDeEntrar()
        let solicitud = SolicitudLogin(email: correo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), password: clave)
        let respuesta: RespuestaLogin = try await api.pedir(.post, Entorno.Rutas.login, cuerpo: solicitud)
        let resultado = try await procesar(respuesta)
        // Una sola oficina sin MFA: se entra sin mostrar la lista
        if case .elegirOficina(let referencia, let oficinas) = resultado, oficinas.count == 1, let unica = oficinas.first,
           !unica.mfaRequired, unica.seleccionable {
            return try await elegirOficina(unica, referencia: referencia, codigoMFA: nil)
        }
        return resultado
    }

    func elegirOficina(_ oficina: OficinaCliente, referencia: String, codigoMFA: String?) async throws -> ResultadoLogin {
        subdominioOficina = oficina.subdomain
        let codigo = codigoMFA?.trimmingCharacters(in: .whitespaces)
        let solicitud = SolicitudLoginOficina(discoverySessionRef: referencia, tenantId: oficina.tenantId,
                                              mfaCode: (codigo?.isEmpty ?? true) ? nil : codigo)
        let respuesta: RespuestaLogin = try await api.pedir(.post, Entorno.Rutas.login, cuerpo: solicitud)
        return try await procesar(respuesta)
    }

    func tomarSesion(ticket: String) async throws {
        let respuesta: RespuestaTomaSesion = try await api.pedir(.post, Entorno.Rutas.tomarSesion, cuerpo: ["ticket": ticket])
        if respuesta.mfaSetupRequired == true { throw ErrorApp.mfaSinConfigurar }
        guard let tokens = respuesta.tokens, !tokens.accessToken.isEmpty, !tokens.refreshToken.isEmpty else {
            throw ErrorApp.mensaje("No se recibieron tokens de sesión.")
        }
        try await abrirSesion(acceso: tokens.accessToken, renovacion: tokens.refreshToken, vence: tokens.sessionExpiresAtUtc)
    }

    private func procesar(_ respuesta: RespuestaLogin) async throws -> ResultadoLogin {
        switch DesenlaceLogin(respuesta) {
        case .elegirOficina(let referencia, let oficinas):
            return .elegirOficina(referencia: referencia, oficinas: oficinas)
        case .mfaSinConfigurar:
            // Un token que solo sirve para configurar MFA no se guarda: la API de la app lo rechaza
            throw ErrorApp.mfaSinConfigurar
        case .tomarSesion(let ticket):
            return .sesionActivaEnOtroDispositivo(ticket: ticket)
        case .sesion(let acceso, let renovacion):
            try await abrirSesion(acceso: acceso, renovacion: renovacion, vence: respuesta.sessionExpiresAtUtc)
            return .sesionIniciada
        case .invalido:
            throw ErrorApp.mensaje(TextosAcceso.sesionInvalida)
        }
    }

    /// Guarda los tokens, carga el perfil y, solo entonces, da la sesión por iniciada.
    private func abrirSesion(acceso: String, renovacion: String, vence: String?) async throws {
        enTransicion = true
        defer { enTransicion = false }
        sesion.guardar(acceso: acceso, renovacion: renovacion, vence: vence)
        do {
            try await cargarPerfil()
        } catch {
            // Sin perfil de cliente no hay sesión utilizable
            sesion.borrar()
            cliente = nil
            throw error
        }
        descartarAvisoDeCierre()
        estado = .conSesion
    }

    @discardableResult
    func cargarPerfil() async throws -> PerfilCliente? {
        guard sesion.tokenAcceso != nil else { return nil }
        let cuenta = sesion.identidad
        let yo: RespuestaYo = try await api.pedir(.get, Entorno.Rutas.perfil)
        guard yo.actorType == "CustomerPortal", let idCliente = yo.customerId, !idCliente.isEmpty else {
            throw ErrorApp.sesionNoEsDeCliente
        }
        let perfil = PerfilCliente(customerId: idCliente, userId: yo.id, firstName: yo.name ?? "", lastName: yo.lastName ?? "",
                                   email: yo.email ?? "", phoneNumber: yo.phoneNumber ?? "", companyId: yo.tenant.id,
                                   actorType: yo.actorType, tenant: yo.tenant, roles: yo.roles ?? [],
                                   permissions: yo.permissions ?? [], timeZoneId: yo.timeZoneId ?? "")
        guard sesion.identidad == cuenta else { return nil }
        cliente = perfil
        acceso = yo.applicationAccess
        if !yo.tenant.subDomain.isEmpty { subdominioOficina = yo.tenant.subDomain }
        LlamadaDelSistema.guardarOficina(yo.tenant.name)
        return perfil
    }

    /// `clearStorageBeforeLogin`: quita la sesión anterior sin tocar el acceso con biometría.
    private func limpiarAntesDeEntrar() {
        enTransicion = true
        defer { enTransicion = false }
        if sesion.tokenAcceso != nil || sesion.tokenRenovacion != nil { sesion.borrar() }
        cliente = nil
    }

    // MARK: Cierre de sesión

    func cerrarSesion() async throws {
        // Si el recorrido no se puede guardar, no se cierra nada
        try await tracking.suspenderParaCerrarSesion()
        // Un fallo al avisar al servidor no impide cerrar la sesión local
        try? await api.enviar(.post, Entorno.Rutas.cerrarSesion, cuerpo: [String: String]())
        enTransicion = true
        defer { enTransicion = false }
        sesion.borrar()
        cliente = nil
        viajes.limpiarCache()
        // Se borra todo lo local menos los recorridos pendientes de confirmar
        for clave in almacen.claves() where !ClavesAlmacen.esPendienteDeTracking(clave) { almacen.eliminar(clave) }
        secretos.guardar(nil, cuenta: Self.cuentaBiometria)
        loginBiometricoActivo = false
        preferencias.recargar()
        descartarAvisoDeCierre()
        estado = .sinSesion
    }

    // MARK: Biometría

    func biometriaDisponible() -> TipoBiometria? {
        let contexto = LAContext()
        var error: NSError?
        guard contexto.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return nil }
        switch contexto.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return nil
        }
    }

    private func leerBiometriaActiva() -> Bool {
        almacen.leer(ClavesAlmacen.biometriaActiva) == "true" && secretos.leer(Self.cuentaBiometria) != nil
    }

    private func verificarIdentidad(_ motivo: String) async throws {
        let contexto = LAContext()
        contexto.localizedCancelTitle = "Cancelar"
        do {
            guard try await contexto.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: motivo) else {
                throw ErrorApp.mensaje(TextosAcceso.biometriaFallida)
            }
        } catch let error as ErrorApp {
            throw error
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            // Cancelar no es un fallo: la pantalla no debe mostrar ningún error
            throw CancellationError()
        } catch {
            throw ErrorApp.mensaje(TextosAcceso.biometriaFallida)
        }
    }

    private func guardarCredenciales(acceso: String, renovacion: String, usuario: String?) {
        let credenciales = CredencialesBiometricas(accessToken: acceso, refreshToken: renovacion, username: usuario)
        guard let datos = try? JSONEncoder().encode(credenciales) else { return }
        secretos.guardar(String(data: datos, encoding: .utf8), cuenta: Self.cuentaBiometria)
    }

    func activarLoginBiometrico(_ activo: Bool) async throws {
        guard activo else {
            olvidarBiometria()
            return
        }
        guard let tipo = biometriaDisponible() else { throw ErrorApp.mensaje("No hay biometría disponible en este dispositivo.") }
        guard let acceso = sesion.tokenAcceso else { throw ErrorApp.sinTokenDeRenovacion }
        try await verificarIdentidad("Activa el acceso con \(tipo.nombre) en TaxOffix")
        guardarCredenciales(acceso: acceso, renovacion: sesion.tokenRenovacion ?? acceso, usuario: cliente?.email ?? sesion.correo)
        almacen.escribir(ClavesAlmacen.biometriaActiva, "true")
        loginBiometricoActivo = true
    }

    private func olvidarBiometria() {
        secretos.guardar(nil, cuenta: Self.cuentaBiometria)
        almacen.eliminar(ClavesAlmacen.biometriaActiva)
        loginBiometricoActivo = false
    }

    func iniciarSesionConBiometria() async throws -> Bool {
        guard biometriaDisponible() != nil else { throw ErrorApp.mensaje("No hay biometría disponible en este dispositivo.") }
        try await verificarIdentidad("Inicia sesión en TaxOffix")
        guard let texto = secretos.leer(Self.cuentaBiometria),
              let guardadas = try? JSONDecoder().decode(CredencialesBiometricas.self, from: Data(texto.utf8)) else { return false }
        var acceso = guardadas.accessToken
        var renovacion = guardadas.refreshToken
        var vence: String?
        do {
            // Vencido o a menos de 60 s de vencer: se renueva con el token guardado
            if SesionCliente.vencido(acceso, margen: 60) {
                let nuevos = try await api.renovar(con: renovacion)
                acceso = nuevos.accessToken
                renovacion = nuevos.refreshToken
                vence = nuevos.sessionExpiresAtUtc
                guardarCredenciales(acceso: acceso, renovacion: renovacion, usuario: guardadas.username)
            }
            try await abrirSesion(acceso: acceso, renovacion: renovacion, vence: vence)
        } catch let error as ErrorAPI {
            // Sin red o con el servidor caído las credenciales siguen sirviendo
            if error.transitorio { throw ErrorAPI.sinRespuesta }
            // El servidor las rechazó: toca entrar con la contraseña
            olvidarBiometria()
            return false
        }
        return true
    }
}
