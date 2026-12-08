import Foundation

enum MetodoHTTP: String { case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE" }

/// Parte de un formulario multipart.
struct ParteFormulario {
    var nombre: String
    var archivo: String? = nil
    var tipo: String? = nil
    var datos: Data

    static func campo(_ nombre: String, _ valor: String) -> ParteFormulario { ParteFormulario(nombre: nombre, datos: Data(valor.utf8)) }
    static func archivo(_ nombre: String, archivo: String, tipo: String, datos: Data) -> ParteFormulario {
        ParteFormulario(nombre: nombre, archivo: archivo, tipo: tipo, datos: datos)
    }
}

/// Cliente HTTP de la API. Reúne lo que en la app híbrida hacen `auth.interceptor.ts`
/// y `customer-session-refresh.service.ts`:
/// - pone `Authorization: Bearer` en todo menos login y renovación;
/// - ante un 401 renueva la sesión una sola vez (las peticiones simultáneas comparten la renovación) y repite la petición;
/// - si la renovación es rechazada o la repetición vuelve a dar 401, borra los tokens (cierre forzado);
/// - si la cuenta activa cambió mientras tanto, no toca la sesión nueva.
@MainActor
final class ClienteAPI {
    let base: URL
    let sesion: SesionCliente
    private let red: URLSession
    private var renovacion: (token: String, tarea: Task<String, Error>)?
    /// Último cierre forzado: el error con el motivo y la cola de la cuenta. Se llena antes de borrar los tokens.
    private(set) var cierreForzado: (error: ErrorAPI, ambito: String?)?

    init(base: URL = Entorno.urlAPI, sesion: SesionCliente, red: URLSession = .shared) {
        self.base = base
        self.sesion = sesion
        self.red = red
    }

    // MARK: Peticiones

    /// Petición JSON que devuelve un DTO.
    func pedir<T: Decodable>(_ metodo: MetodoHTTP, _ ruta: String, consulta: [String: String] = [:],
                             cuerpo: (any Encodable)? = nil) async throws -> T {
        let datos = try await ejecutar(solicitud(metodo, ruta, consulta: consulta, cuerpo: cuerpo), ruta: ruta)
        return try decodificar(datos)
    }

    /// Petición JSON sin respuesta que leer.
    func enviar(_ metodo: MetodoHTTP, _ ruta: String, consulta: [String: String] = [:],
                cuerpo: (any Encodable)? = nil) async throws {
        _ = try await ejecutar(solicitud(metodo, ruta, consulta: consulta, cuerpo: cuerpo), ruta: ruta)
    }

    /// GET binario con el token (fotos de perfil). El host general de la API no identifica la oficina
    /// por sí solo, así que una descarga anónima —un `AsyncImage` con la URL— no encuentra la foto.
    func descargar(_ ruta: String) async throws -> Data {
        var s = try solicitud(.get, ruta, consulta: [:], cuerpo: nil)
        s.setValue("*/*", forHTTPHeaderField: "Accept")
        return try await ejecutar(s, ruta: ruta)
    }

    /// Formulario multipart contra la API (foto de perfil y de vehículo).
    func subir<T: Decodable>(_ metodo: MetodoHTTP, _ ruta: String, partes: [ParteFormulario]) async throws -> T {
        var s = try solicitud(metodo, ruta, consulta: [:], cuerpo: nil)
        let (cuerpo, tipo) = Self.multipart(partes)
        s.httpBody = cuerpo
        s.setValue(tipo, forHTTPHeaderField: "Content-Type")
        s.timeoutInterval = 120
        return try decodificar(try await ejecutar(s, ruta: ruta))
    }

    /// Formulario multipart contra una URL externa (subida firmada del almacenamiento). No lleva el token.
    func subirExterno(a url: URL, partes: [ParteFormulario]) async throws {
        var s = URLRequest(url: url)
        s.httpMethod = "POST"
        s.timeoutInterval = 120
        let (cuerpo, tipo) = Self.multipart(partes)
        s.httpBody = cuerpo
        s.setValue(tipo, forHTTPHeaderField: "Content-Type")
        let (_, respuesta) = try await transportar(s)
        guard (200..<300).contains(respuesta.statusCode) else { throw ErrorApp.mensaje("No se pudo subir la foto.") }
    }

    // MARK: Renovación de sesión

    /// Renueva el token de acceso con el de renovación. Una sola renovación en vuelo por token:
    /// las llamadas simultáneas esperan la misma. Equivale a `refreshAccessToken()`.
    @discardableResult
    func renovarAcceso() async throws -> String {
        let actual = sesion.tokenRenovacion
        if let enVuelo = renovacion, enVuelo.token == actual { return try await enVuelo.tarea.value }
        guard let token = actual, !token.isEmpty else { throw ErrorApp.sinTokenDeRenovacion }
        let tarea = Task { @MainActor [weak self] () throws -> String in
            guard let self else { throw CancellationError() }
            defer { if self.renovacion?.token == token { self.renovacion = nil } }
            let tokens = try await self.renovar(con: token)
            // Una respuesta tardía no cambia la cuenta activa
            guard self.sesion.tokenRenovacion == token else { throw ErrorApp.cuentaCambio("la renovación de sesión") }
            self.sesion.guardar(acceso: tokens.accessToken, renovacion: tokens.refreshToken, vence: tokens.sessionExpiresAtUtc)
            return tokens.accessToken
        }
        renovacion = (token, tarea)
        return try await tarea.value
    }

    /// POST /auth/mobile/refresh sin tocar la sesión guardada (también lo usa el acceso con biometría).
    func renovar(con tokenRenovacion: String) async throws -> TokensSesion {
        var s = try solicitud(.post, Entorno.Rutas.renovar, consulta: [:], cuerpo: ["refreshToken": tokenRenovacion])
        s.setValue(nil, forHTTPHeaderField: "Authorization")
        let (datos, respuesta) = try await transportar(s)
        guard (200..<300).contains(respuesta.statusCode) else { throw Self.error(respuesta, datos) }
        return try decodificar(datos)
    }

    // MARK: Interior

    private func esLogin(_ ruta: String) -> Bool { ruta.contains(Entorno.Rutas.login) }
    private func esRenovacion(_ ruta: String) -> Bool { ruta.contains(Entorno.Rutas.renovar) }

    private func solicitud(_ metodo: MetodoHTTP, _ ruta: String, consulta: [String: String],
                           cuerpo: (any Encodable)?) throws -> URLRequest {
        guard var partes = URLComponents(string: base.absoluteString + ruta) else { throw ErrorApp.mensaje("Ruta inválida.") }
        if !consulta.isEmpty {
            // Se codifican también "+" y ":" para que las fechas ISO con zona lleguen intactas
            var permitidos = CharacterSet.urlQueryAllowed
            permitidos.remove(charactersIn: "+&=?:/")
            partes.percentEncodedQuery = consulta.sorted { $0.key < $1.key }.map { clave, valor in
                let c = clave.addingPercentEncoding(withAllowedCharacters: permitidos) ?? clave
                let v = valor.addingPercentEncoding(withAllowedCharacters: permitidos) ?? valor
                return "\(c)=\(v)"
            }.joined(separator: "&")
        }
        guard let url = partes.url else { throw ErrorApp.mensaje("Ruta inválida.") }
        var s = URLRequest(url: url)
        s.httpMethod = metodo.rawValue
        s.timeoutInterval = 30
        s.setValue("application/json", forHTTPHeaderField: "Accept")
        if let cuerpo {
            s.httpBody = try JSONEncoder.api.encode(cuerpo)
            s.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return s
    }

    private func conToken(_ solicitud: URLRequest, _ token: String?) -> URLRequest {
        var s = solicitud
        if let token { s.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return s
    }

    private func ejecutar(_ solicitud: URLRequest, ruta: String) async throws -> Data {
        let login = esLogin(ruta), renovacion = esRenovacion(ruta)
        let duenio = sesion.identidad
        let token = (login || renovacion) ? nil : sesion.tokenAcceso

        let datos: Data, respuesta: HTTPURLResponse
        do {
            (datos, respuesta) = try await transportar(conToken(solicitud, token))
        } catch {
            throw error
        }
        if (200..<300).contains(respuesta.statusCode) { return datos }
        let fallo = Self.error(respuesta, datos)
        // La cuenta cambió mientras la petición estaba en vuelo: el error no afecta a la sesión nueva
        guard sesion.identidad == duenio else { throw fallo }

        if fallo.estado == 401, !login, !renovacion, sesion.tokenRenovacion?.isEmpty == false {
            let nuevo: String
            do {
                nuevo = try await renovarAcceso()
            } catch {
                // Solo un rechazo del servidor cierra la sesión; sin red o con el servidor caído se conserva
                if sesion.identidad == duenio, let api = error as? ErrorAPI, !api.transitorio { cerrarSesionForzada(api) }
                throw error
            }
            guard sesion.identidad == duenio else { throw ErrorApp.cuentaCambio("la solicitud") }
            let (datos2, respuesta2) = try await transportar(conToken(solicitud, nuevo))
            if (200..<300).contains(respuesta2.statusCode) { return datos2 }
            let fallo2 = Self.error(respuesta2, datos2)
            if fallo2.estado == 401, sesion.identidad == duenio { cerrarSesionForzada(fallo2) }
            throw fallo2
        }

        if fallo.estado == 401, !login { cerrarSesionForzada(fallo) }
        throw fallo
    }

    func cerrarSesionForzada(_ error: ErrorAPI) {
        cierreForzado = (error, sesion.ambitoActual)
        sesion.borrar()
    }

    private func transportar(_ solicitud: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (datos, respuesta) = try await red.data(for: solicitud)
            guard let http = respuesta as? HTTPURLResponse else { throw ErrorAPI.sinRespuesta }
            return (datos, http)
        } catch let error as ErrorAPI {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            // Equivale a `HttpErrorResponse.status === 0`
            throw ErrorAPI.sinRespuesta
        }
    }

    private func decodificar<T: Decodable>(_ datos: Data) throws -> T {
        if T.self == Vacio.self { return Vacio() as! T }
        do {
            return try JSONDecoder.api.decode(T.self, from: datos)
        } catch {
            #if DEBUG
            print("ClienteAPI: respuesta que no coincide con \(T.self): \(error)")
            #endif
            throw ErrorApp.mensaje("La respuesta del servidor no se pudo leer.")
        }
    }

    private struct CuerpoError: Decodable {
        var message: String?
        var detail: String?
        var title: String?
        var retryAfterSeconds: Double?
    }

    private static func error(_ respuesta: HTTPURLResponse, _ datos: Data) -> ErrorAPI {
        let cuerpo = try? JSONDecoder().decode(CuerpoError.self, from: datos)
        // `code`, `reason` y `params` pueden venir arriba o dentro de `extensions`
        let json = try? JSONDecoder().decode(ValorJSON.self, from: datos)
        func dato(_ clave: String) -> ValorJSON? {
            if let valor = json?[clave], valor != .nulo { return valor }
            return json?["extensions"]?[clave]
        }
        var parametros: [String: String] = [:]
        if case .objeto(let valores)? = dato("params") { parametros = valores.compactMapValues(\.comoTexto) }
        return ErrorAPI(estado: respuesta.statusCode, codigo: dato("code")?.comoTexto,
                        mensajeServidor: cuerpo?.message ?? cuerpo?.detail ?? cuerpo?.title,
                        reintentarEnSegundos: cuerpo?.retryAfterSeconds.map { Int($0) }
                            ?? respuesta.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) },
                        motivo: dato("reason")?.comoTexto?.trimmingCharacters(in: .whitespaces).lowercased(),
                        parametros: parametros)
    }

    private static func multipart(_ partes: [ParteFormulario]) -> (Data, String) {
        let limite = "Limite-\(UUID().uuidString)"
        var cuerpo = Data()
        for parte in partes {
            cuerpo.append(Data("--\(limite)\r\n".utf8))
            var disposicion = "Content-Disposition: form-data; name=\"\(parte.nombre)\""
            if let archivo = parte.archivo { disposicion += "; filename=\"\(archivo)\"" }
            cuerpo.append(Data("\(disposicion)\r\n".utf8))
            if let tipo = parte.tipo { cuerpo.append(Data("Content-Type: \(tipo)\r\n".utf8)) }
            cuerpo.append(Data("\r\n".utf8))
            cuerpo.append(parte.datos)
            cuerpo.append(Data("\r\n".utf8))
        }
        cuerpo.append(Data("--\(limite)--\r\n".utf8))
        return (cuerpo, "multipart/form-data; boundary=\(limite)")
    }
}
