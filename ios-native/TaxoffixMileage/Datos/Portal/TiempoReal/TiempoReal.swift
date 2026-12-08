import Foundation
import Observation
import UIKit

// ─────────────────────────────────────────────────────────────────────────────────────────────
// TIEMPO REAL — socket único de Communication (chat, llamadas, reuniones y notificaciones)
//
// Equivale a `communication-realtime.service.ts` (app híbrida) y `communication-socket.service.ts`
// (portal web). Es un cliente Socket.IO v4 mínimo sobre `URLSessionWebSocketTask`:
//   · wss://<api>/communication/socket.io/?EIO=4&transport=websocket
//   · el token va en el paquete CONNECT (`40{"token":"…"}` = `handshake.auth`), nunca en la URL
//   · ping/pong de Engine.IO, eventos con ack, reconexión con espera creciente
//   · rechazo de autenticación → renueva el token una vez y reconecta
//   · `session.expiring` → renueva y manda `auth.refresh` sin reconectar
//   · deduplicación por `eventId` del sobre (`SocketEnvelope`), últimos 500
//
// CÓMO SE USA (todo es @MainActor):
//
//   let tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)   // UNA instancia por sesión
//
//   // Estado observable (Observation):
//   tiempoReal.estado            // .desconectado | .conectando | .conectado
//   tiempoReal.conectado         // Bool
//   tiempoReal.error             // String? — texto para la persona si no se puede conectar
//   tiempoReal.desfaseServidorMs // reloj servidor − reloj del iPhone (para relojes de reunión)
//   tiempoReal.ahoraServidor     // Date corregida con ese desfase
//
//   // Eventos servidor → cliente (la carga ya viene SIN el sobre):
//   for await evento in tiempoReal.suscribir("call.incoming") {
//       if let llamada = evento.leer(LlamadaEntrante.self) { … }      // JSONDecoder.api
//   }
//   for await llamada in tiempoReal.suscribir("call.incoming", como: LlamadaEntrante.self) { … }
//   for await evento in tiempoReal.suscribirATodo() { evento.nombre … }
//
//   // Cada vez que el socket queda conectado (true = es una REconexión: recupera por REST):
//   for await esReconexion in tiempoReal.conexiones() { … }
//   // La cuenta activa cambió (otra oficina / otro usuario / cierre): limpia tu estado
//   for await _ in tiempoReal.cambiosDeCuenta() { … }
//
//   // Comandos cliente → servidor:
//   let r: Respuesta = try await tiempoReal.comando("call.start", carga)   // espera conexión (12 s) y ack (10 s)
//   try await tiempoReal.comando("call.hangup", carga)                     // igual, sin leer el valor
//   tiempoReal.emitir("chat.typing.start", carga)                          // sin ack; se descarta si no hay conexión
//   tiempoReal.nuevaClave()                                                // clientKey (uuid en minúsculas)
//
//   // Ciclo de vida (lo normal es no tocarlo: se conecta solo cuando hay token y al volver a primer plano):
//   tiempoReal.conectar(); tiempoReal.desconectar(); try await tiempoReal.listo()
//
// Los comandos fallan con `ErrorTiempoReal(codigo:mensaje:)`: `codigo` es el del servidor
// (`Chat.NotAllowed`, `Meeting.InvalidPasscode`…) o `Socket.NotConnected` / `Socket.Timeout`.
// Cada `AsyncStream` se da de baja sola al cancelar la tarea que la recorre.
// Los servicios de muestra NO usan este tipo.
// ─────────────────────────────────────────────────────────────────────────────────────────────

/// Estado de la conexión de tiempo real.
enum EstadoTiempoReal: Equatable {
    case desconectado, conectando, conectado
}

/// Evento servidor → cliente, ya sin el sobre (`SocketEnvelope.payload`).
struct EventoTiempoReal: Sendable {
    /// Nombre del evento (`chat.message.sent`, `call.incoming`…).
    let nombre: String
    /// La carga en JSON.
    let datos: Data
    /// `eventId` del sobre, si vino.
    let idEvento: String?
    /// `emittedAtUtc` del sobre, si vino.
    let emitido: Date?

    /// Decodifica la carga con `JSONDecoder.api`. Nil si no coincide.
    func leer<T: Decodable>(_ tipo: T.Type = T.self) -> T? {
        try? JSONDecoder.api.decode(T.self, from: datos)
    }

    /// La carga como valor JSON cualquiera.
    var valor: ValorJSON? { leer(ValorJSON.self) }
}

/// Fallo de un comando del socket (ack `{ ok: false, code, message }`, sin conexión o sin respuesta).
struct ErrorTiempoReal: LocalizedError, Equatable {
    var codigo: String
    var mensaje: String

    var errorDescription: String? { mensaje }

    static let sinConexion = ErrorTiempoReal(codigo: "Socket.NotConnected", mensaje: "Sin conexión con comunicación.")
    static let sinRespuesta = ErrorTiempoReal(codigo: "Socket.Timeout",
                                             mensaje: "Sin confirmación del servidor. Puedes reintentar.")
    var esDeConexion: Bool { codigo == "Socket.NotConnected" || codigo == "Socket.Timeout" }
}

@MainActor @Observable
final class TiempoReal {
    // MARK: Instancia compartida

    @ObservationIgnored private static var instancias: [ObjectIdentifier: TiempoReal] = [:]

    /// La instancia de esa sesión (se crea la primera vez). Todos los servicios del portal comparten el mismo socket.
    static func compartido(api: ClienteAPI, sesion: SesionCliente) -> TiempoReal {
        let clave = ObjectIdentifier(sesion)
        if let existente = instancias[clave] { return existente }
        let nuevo = TiempoReal(api: api, sesion: sesion)
        instancias[clave] = nuevo
        return nuevo
    }

    // MARK: Estado observable

    private(set) var estado: EstadoTiempoReal = .desconectado
    var conectado: Bool { estado == .conectado }
    /// Texto para la persona cuando no se puede conectar (nil al conectar).
    private(set) var error: String?
    /// Reloj del servidor − reloj del iPhone, en milisegundos (del `emittedAtUtc` de cada sobre).
    private(set) var desfaseServidorMs: Double = 0
    var ahoraServidor: Date { Date.now.addingTimeInterval(desfaseServidorMs / 1000) }

    // MARK: Interior

    /// Motivos de rechazo del handshake que un token nuevo puede arreglar.
    private static let fallosDeAutenticacion: Set<String> = ["Auth.MissingToken", "Auth.InvalidToken", "Auth.InvalidClaim"]
    /// Motivos que renovar no cambia: no se insiste.
    private static let fallosDefinitivos: Set<String> = ["Auth.SessionRevoked", "Auth.SurfaceNotAllowed"]
    private static let capacidadVistos = 500
    private static let esperaAck: TimeInterval = 10
    private static let esperaConexion: TimeInterval = 12

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let red: URLSession
    @ObservationIgnored private var tarea: URLSessionWebSocketTask?
    /// Cambia en cada conexión: las respuestas de una conexión vieja se descartan.
    @ObservationIgnored private var generacion = 0
    @ObservationIgnored private var duenio: String?
    @ObservationIgnored private var conectoAlgunaVez = false
    @ObservationIgnored private var renovacionIntentada = false
    @ObservationIgnored private var detenido = false
    /// Expulsiones seguidas del servidor sin una conexión estable entre medias (frena un bucle de renovaciones).
    @ObservationIgnored private var expulsiones = 0
    @ObservationIgnored private var conectadoDesde = Date.distantPast
    @ObservationIgnored private var intentos = 0
    @ObservationIgnored private var reintento: Task<Void, Never>?
    @ObservationIgnored private var vigilante: Task<Void, Never>?
    @ObservationIgnored private var ultimaSenal = Date.now
    @ObservationIgnored private var intervaloPing: TimeInterval = 25
    @ObservationIgnored private var esperaPing: TimeInterval = 20
    @ObservationIgnored private var vistos: [String] = []
    @ObservationIgnored private var vistosIndice: Set<String> = []
    @ObservationIgnored private var siguienteAck = 0
    @ObservationIgnored private var acks: [Int: CheckedContinuation<Data?, Never>] = [:]
    @ObservationIgnored private var oyentes: [UUID: (evento: String?, salida: AsyncStream<EventoTiempoReal>.Continuation)] = [:]
    @ObservationIgnored private var oyentesConexion: [UUID: AsyncStream<Bool>.Continuation] = [:]
    @ObservationIgnored private var oyentesCuenta: [UUID: AsyncStream<Void>.Continuation] = [:]
    @ObservationIgnored private var observadores: [NSObjectProtocol] = []

    init(api: ClienteAPI, sesion: SesionCliente, red: URLSession = .shared) {
        self.api = api
        self.sesion = sesion
        self.red = red
        duenio = sesion.identidad

        sesion.alCambiar { [weak self] token in self?.cambioToken(token) }
        let centro = NotificationCenter.default
        observadores.append(centro.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.alVolverAPrimerPlano() }
        })
        if sesion.tokenAcceso != nil { conectar() }
    }

    // MARK: Ciclo de vida

    /// Abre el socket si hay token y no está ya abierto o abriéndose. Se puede llamar las veces que haga falta.
    func conectar() {
        guard tarea == nil, sesion.tokenAcceso != nil else { return }
        detenido = false
        reintento?.cancel()
        reintento = nil
        abrir()
    }

    /// Cierra el socket y olvida los eventos vistos. No reconecta hasta el próximo `conectar()` o cambio de token.
    func desconectar() {
        detenido = true
        reintento?.cancel()
        reintento = nil
        soltar()
        vistos.removeAll()
        vistosIndice.removeAll()
        conectoAlgunaVez = false
        intentos = 0
        expulsiones = 0
        renovacionIntentada = false
    }

    /// Espera a que el socket esté conectado (hasta 12 s). Falla si no hay sesión, si la cuenta cambia o si no conecta.
    func listo() async throws {
        let ambito = try self.ambito()
        conectar()
        let limite = Date.now.addingTimeInterval(Self.esperaConexion)
        while !conectado, Date.now < limite {
            guard sesion.identidad == ambito else { throw ErrorApp.cuentaCambio("la conexión") }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard conectado else { throw ErrorTiempoReal.sinConexion }
    }

    /// Identidad de la cuenta activa (oficina:cliente:usuario). Falla sin sesión.
    func ambito() throws -> String {
        guard let identidad = sesion.identidad else { throw ErrorApp.mensaje("Inicia sesión.") }
        return identidad
    }

    func nuevaClave() -> String { UUID().uuidString.lowercased() }

    // MARK: Suscripciones

    /// Eventos del servidor con ese nombre, con la carga ya sin sobre.
    func suscribir(_ evento: String) -> AsyncStream<EventoTiempoReal> { flujo(evento) }

    /// Todos los eventos del servidor.
    func suscribirATodo() -> AsyncStream<EventoTiempoReal> { flujo(nil) }

    /// Eventos con ese nombre ya decodificados (los que no coinciden con `T` se descartan).
    func suscribir<T: Decodable & Sendable>(_ evento: String, como tipo: T.Type) -> AsyncStream<T> {
        let origen = flujo(evento)
        return AsyncStream { salida in
            let tarea = Task {
                for await e in origen {
                    if let valor = e.leer(T.self) { salida.yield(valor) }
                }
                salida.finish()
            }
            salida.onTermination = { _ in tarea.cancel() }
        }
    }

    /// Emite cada vez que el socket queda conectado: `false` la primera vez, `true` en las reconexiones
    /// (el servidor no reenvía lo perdido: toca recuperar por REST).
    func conexiones() -> AsyncStream<Bool> {
        let id = UUID()
        return AsyncStream { salida in
            oyentesConexion[id] = salida
            salida.onTermination = { [weak self] _ in Task { @MainActor in self?.oyentesConexion[id] = nil } }
        }
    }

    /// Emite cuando cambia la cuenta activa (otra identidad o cierre de sesión).
    func cambiosDeCuenta() -> AsyncStream<Void> {
        let id = UUID()
        return AsyncStream { salida in
            oyentesCuenta[id] = salida
            salida.onTermination = { [weak self] _ in Task { @MainActor in self?.oyentesCuenta[id] = nil } }
        }
    }

    private func flujo(_ evento: String?) -> AsyncStream<EventoTiempoReal> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(200)) { salida in
            oyentes[id] = (evento, salida)
            salida.onTermination = { [weak self] _ in Task { @MainActor in self?.oyentes[id] = nil } }
        }
    }

    // MARK: Comandos

    /// Comando con ack que devuelve `value`. Espera la conexión y la confirmación del servidor.
    func comando<T: Decodable>(_ evento: String, _ carga: some Encodable) async throws -> T {
        let datos = try await comandoCrudo(evento, carga)
        if T.self == Vacio.self { return Vacio() as! T }
        guard let datos, let valor = try? JSONDecoder.api.decode(T.self, from: datos) else {
            throw ErrorApp.mensaje("La respuesta del servidor no se pudo leer.")
        }
        return valor
    }

    /// Comando con ack cuyo valor no interesa.
    func comando(_ evento: String, _ carga: some Encodable) async throws {
        _ = try await comandoCrudo(evento, carga)
    }

    /// Comando sin ack (`chat.typing.start`, `call.media_status`). Si no hay conexión se descarta.
    func emitir(_ evento: String, _ carga: some Encodable) {
        guard conectado, let texto = Self.paquete(evento, carga, ack: nil) else { return }
        mandar(texto)
    }

    /// Renueva el principal del socket sin reconectar (`auth.refresh`).
    func refrescarAutenticacion(token: String) async -> Bool {
        (try? await ack("auth.refresh", ["token": token])) != nil
    }

    private func comandoCrudo(_ evento: String, _ carga: some Encodable) async throws -> Data? {
        try await listo()
        let ambito = try self.ambito()
        let valor = try await ack(evento, carga)
        guard sesion.identidad == ambito else { throw ErrorApp.cuentaCambio("la solicitud") }
        return valor
    }

    private struct SobreAck: Decodable {
        var ok: Bool?
        var code: String?
        var message: String?
    }

    /// Emite con ack y devuelve el JSON de `value` (nil si no trae). Sin esperar conexión.
    private func ack(_ evento: String, _ carga: some Encodable) async throws -> Data? {
        guard conectado else { throw ErrorTiempoReal.sinConexion }
        siguienteAck += 1
        let id = siguienteAck
        guard let texto = Self.paquete(evento, carga, ack: id) else { throw ErrorApp.mensaje("No se pudo preparar la solicitud.") }
        let respuesta: Data? = await withCheckedContinuation { continuacion in
            acks[id] = continuacion
            mandar(texto)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Self.esperaAck))
                self?.resolverAck(id, nil)
            }
        }
        guard let respuesta else { throw ErrorTiempoReal.sinRespuesta }
        // El ack llega como lista de argumentos: [ { ok, value | code, message } ]
        guard let lista = try? JSONSerialization.jsonObject(with: respuesta) as? [Any], let primero = lista.first,
              let objeto = primero as? [String: Any] else { return nil }
        if (objeto["ok"] as? Bool) == true {
            guard let valor = objeto["value"], !(valor is NSNull) else { return nil }
            return try? JSONSerialization.data(withJSONObject: valor, options: [.fragmentsAllowed])
        }
        let codigo = objeto["code"] as? String ?? "Socket.Error"
        throw ErrorTiempoReal(codigo: codigo, mensaje: objeto["message"] as? String ?? "No se pudo completar la solicitud.")
    }

    private func resolverAck(_ id: Int, _ datos: Data?) {
        acks.removeValue(forKey: id)?.resume(returning: datos)
    }

    private func fallarAcks() {
        let pendientes = acks
        acks.removeAll()
        for (_, continuacion) in pendientes { continuacion.resume(returning: nil) }
    }

    /// `42<id>["evento",{…}]`
    private static func paquete(_ evento: String, _ carga: some Encodable, ack: Int?) -> String? {
        guard let nombre = try? JSONEncoder.api.encode(evento), let cuerpo = try? JSONEncoder.api.encode(carga),
              let n = String(data: nombre, encoding: .utf8), let c = String(data: cuerpo, encoding: .utf8) else { return nil }
        return "42\(ack.map(String.init) ?? "")[\(n),\(c)]"
    }

    // MARK: Cambios de sesión y de la app

    private func cambioToken(_ token: String?) {
        let actual = sesion.identidad
        if actual != duenio {
            desconectar()
            duenio = actual
            for (_, o) in oyentesCuenta { o.yield(()) }
        }
        guard let token else {
            desconectar()
            return
        }
        if conectado {
            Task { [weak self] in
                guard let self else { return }
                if await !self.refrescarAutenticacion(token: token), self.sesion.tokenAcceso == token { self.reabrir() }
            }
        } else {
            conectar()
        }
    }

    /// Un push despertó la app: tras estar suspendida, el socket parece abierto pero ya no sirve.
    func despertar() {
        guard sesion.tokenAcceso != nil else { return }
        if UIApplication.shared.applicationState == .background { reabrir() } else { alVolverAPrimerPlano() }
    }

    private func alVolverAPrimerPlano() {
        guard sesion.tokenAcceso != nil, !detenido || tarea == nil else { return }
        // Tras estar suspendida la app el socket suele estar muerto sin haberse enterado
        if conectado, Date.now.timeIntervalSince(ultimaSenal) > intervaloPing + esperaPing { reabrir(); return }
        if tarea == nil { intentos = 0; conectar() }
    }

    private func reabrir() {
        soltar()
        detenido = false
        abrir()
    }

    // MARK: Conexión

    private func abrir() {
        guard tarea == nil, let token = sesion.tokenAcceso else { return }
        generacion += 1
        let generacion = self.generacion
        estado = .conectando

        // Un token vencido se renueva antes de presentarlo (ahorra un rechazo seguro)
        if SesionCliente.vencido(token, margen: 15), sesion.tokenRenovacion?.isEmpty == false {
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.api.renovarAcceso()
                    // `guardar` dispara `cambioToken`, que conecta; por si acaso:
                    if self.generacion == generacion, self.tarea == nil { self.abrirSocket() }
                } catch {
                    guard self.generacion == generacion else { return }
                    self.fallo("Renueva tu sesión para conectar.", reintentar: (error as? ErrorAPI)?.sinConexion == true)
                }
            }
            return
        }
        abrirSocket()
    }

    private func abrirSocket() {
        guard tarea == nil, sesion.tokenAcceso != nil else { return }
        generacion += 1
        let generacion = self.generacion
        estado = .conectando

        guard var partes = URLComponents(string: api.base.absoluteString + "/communication/socket.io/") else { return }
        partes.scheme = partes.scheme == "http" ? "ws" : "wss"
        partes.queryItems = [URLQueryItem(name: "EIO", value: "4"), URLQueryItem(name: "transport", value: "websocket")]
        guard let url = partes.url else { return }
        var solicitud = URLRequest(url: url)
        solicitud.timeoutInterval = 20
        let socket = red.webSocketTask(with: solicitud)
        socket.maximumMessageSize = 4 * 1024 * 1024
        tarea = socket
        ultimaSenal = .now
        socket.resume()

        Task { [weak self] in
            while true {
                do {
                    let mensaje = try await socket.receive()
                    guard let self, self.generacion == generacion else { return }
                    if case .string(let texto) = mensaje { self.recibir(texto, generacion: generacion) }
                } catch {
                    guard let self, self.generacion == generacion else { return }
                    self.caida()
                    return
                }
            }
        }
        vigilar(generacion)
    }

    /// Si el servidor deja de mandar pings, la conexión está muerta aunque el sistema no lo haya notado.
    private func vigilar(_ generacion: Int) {
        vigilante?.cancel()
        vigilante = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.generacion == generacion, !Task.isCancelled else { return }
                if Date.now.timeIntervalSince(self.ultimaSenal) > self.intervaloPing + self.esperaPing + 5 {
                    self.caida()
                    return
                }
            }
        }
    }

    private func mandar(_ texto: String) {
        tarea?.send(.string(texto)) { _ in }
    }

    private func soltar() {
        generacion += 1
        vigilante?.cancel()
        vigilante = nil
        tarea?.cancel(with: .goingAway, reason: nil)
        tarea = nil
        estado = .desconectado
        fallarAcks()
    }

    /// La conexión se cayó sola (red, servidor): reintenta con espera creciente.
    private func caida() {
        soltar()
        guard !detenido, sesion.tokenAcceso != nil else { return }
        programarReintento()
    }

    private func fallo(_ mensaje: String, reintentar: Bool) {
        soltar()
        error = mensaje
        if reintentar, !detenido { programarReintento() }
    }

    private func programarReintento() {
        reintento?.cancel()
        intentos += 1
        // 1 s, 2 s, 4 s… hasta 30 s, con algo de azar para no reconectar todos a la vez
        let base = min(30, pow(2, Double(min(intentos, 6) - 1)))
        let espera = base * Double.random(in: 0.75...1.25)
        if intentos >= 2 { error = "No se pudo conectar a comunicación." }
        reintento = Task { [weak self] in
            try? await Task.sleep(for: .seconds(espera))
            guard let self, !Task.isCancelled, !self.detenido, self.tarea == nil else { return }
            self.abrir()
        }
    }

    /// Renueva el token y reconecta (rechazo de autenticación o expulsión del servidor).
    private func renovarYReconectar(espera: Double = 0) {
        soltar()
        let ambito = sesion.identidad
        estado = .conectando
        Task { [weak self] in
            if espera > 0 { try? await Task.sleep(for: .seconds(espera)) }
            guard let self, self.sesion.identidad == ambito, !self.detenido, self.tarea == nil else { return }
            do {
                _ = try await self.api.renovarAcceso()
                guard self.sesion.identidad == ambito, !self.detenido else { return }
                if self.tarea == nil { self.abrirSocket() }
            } catch {
                guard self.sesion.identidad == ambito else { return }
                self.estado = .desconectado
                self.error = "Renueva tu sesión para conectar."
                // Sin internet se sigue intentando; un rechazo del servidor lo resuelve el flujo de sesión
                if (error as? ErrorAPI)?.sinConexion == true, !self.detenido { self.programarReintento() }
            }
        }
    }

    // MARK: Protocolo

    private func recibir(_ texto: String, generacion: Int) {
        ultimaSenal = .now
        guard let tipo = texto.first else { return }
        let resto = texto.dropFirst()
        switch tipo {
        case "0":   // Engine.IO OPEN → se pide el espacio de nombres con la autenticación
            if let datos = resto.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any] {
                if let ms = (json["pingInterval"] as? NSNumber)?.doubleValue { intervaloPing = ms / 1000 }
                if let ms = (json["pingTimeout"] as? NSNumber)?.doubleValue { esperaPing = ms / 1000 }
            }
            guard let token = sesion.tokenAcceso,
                  let auth = try? JSONEncoder.api.encode(["token": token]),
                  let cuerpo = String(data: auth, encoding: .utf8) else { caida(); return }
            mandar("40\(cuerpo)")
        case "1":   // Engine.IO CLOSE
            caida()
        case "2":   // PING → PONG
            mandar("3")
        case "4":   // Mensaje de Socket.IO
            recibirSocketIO(resto)
        default:
            break   // 3 pong, 5 upgrade, 6 noop
        }
    }

    private func recibirSocketIO(_ texto: Substring) {
        guard let tipo = texto.first else { return }
        var resto = texto.dropFirst()
        // Espacio de nombres distinto del raíz ("/algo,"): no se usa, pero se salta por si llega
        if resto.first == "/", let coma = resto.firstIndex(of: ",") { resto = resto[resto.index(after: coma)...] }
        switch tipo {
        case "0":   // CONNECT aceptado
            let reconexion = conectoAlgunaVez
            conectoAlgunaVez = true
            intentos = 0
            renovacionIntentada = false
            error = nil
            conectadoDesde = .now
            estado = .conectado
            for (_, o) in oyentesConexion { o.yield(reconexion) }
        case "1":   // DISCONNECT: nos echó el servidor (típicamente token vencido)
            if Date.now.timeIntervalSince(conectadoDesde) > 30 { expulsiones = 0 }
            expulsiones += 1
            renovarYReconectar(espera: expulsiones > 1 ? min(60, pow(2, Double(expulsiones - 1))) : 0)
        case "2":   // EVENT
            let (id, cuerpo) = Self.separarId(resto)
            // Si el servidor pidiera confirmación, se le confirma vacío
            if let id { mandar("43\(id)[]") }
            recibirEvento(cuerpo)
        case "3":   // ACK
            let (id, cuerpo) = Self.separarId(resto)
            if let id { resolverAck(id, cuerpo.data(using: .utf8)) }
        case "4":   // CONNECT_ERROR
            let motivo = (resto.data(using: .utf8)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                .flatMap { $0["message"] as? String } ?? ""
            if Self.fallosDeAutenticacion.contains(motivo), !renovacionIntentada {
                renovacionIntentada = true
                renovarYReconectar()
            } else if Self.fallosDefinitivos.contains(motivo) || Self.fallosDeAutenticacion.contains(motivo) {
                detenido = true
                fallo(motivo == "Auth.SurfaceNotAllowed" ? "Tu oficina no tiene activada la comunicación en la app."
                                                          : "Renueva tu sesión para conectar.", reintentar: false)
            } else {
                fallo("No se pudo conectar a comunicación.", reintentar: true)
            }
        default:
            break   // 5 y 6: eventos binarios, no se usan
        }
    }

    private static func separarId(_ texto: Substring) -> (Int?, Substring) {
        let digitos = texto.prefix { $0.isNumber }
        return (digitos.isEmpty ? nil : Int(digitos), texto.dropFirst(digitos.count))
    }

    private func recibirEvento(_ texto: Substring) {
        guard sesion.identidad == duenio,
              let datos = texto.data(using: .utf8),
              let lista = try? JSONSerialization.jsonObject(with: datos) as? [Any],
              let nombre = lista.first as? String else { return }
        let sobre = lista.count > 1 ? lista[1] : NSNull()
        var carga: Any = sobre
        var idEvento: String?
        var emitido: Date?
        if let objeto = sobre as? [String: Any] {
            if let id = objeto["eventId"] as? String, !id.isEmpty {
                guard !vistosIndice.contains(id) else { return }
                vistosIndice.insert(id)
                vistos.append(id)
                if vistos.count > Self.capacidadVistos { vistosIndice.remove(vistos.removeFirst()) }
                idEvento = id
            }
            if let texto = objeto["emittedAtUtc"] as? String, let fecha = FechasAPI.fecha(texto) {
                emitido = fecha
                desfaseServidorMs = (fecha.timeIntervalSince1970 - Date.now.timeIntervalSince1970) * 1000
            }
            if let interior = objeto["payload"], !(interior is NSNull) { carga = interior }
        }
        guard let json = try? JSONSerialization.data(withJSONObject: carga, options: [.fragmentsAllowed]) else { return }
        let evento = EventoTiempoReal(nombre: nombre, datos: json, idEvento: idEvento, emitido: emitido)

        // Eventos de sesión que atiende el propio socket
        switch nombre {
        case "session.expiring":
            Task { [weak self] in _ = try? await self?.api.renovarAcceso() }   // `guardar` → `auth.refresh`
        case "session.revoked":
            if let sid = (carga as? [String: Any])?["sessionId"] as? String, sid == sesion.claims?.sid { sesion.borrar() }
        default:
            break
        }
        for (_, oyente) in oyentes where oyente.evento == nil || oyente.evento == nombre { oyente.salida.yield(evento) }
    }
}
