import SwiftUI
import UniformTypeIdentifiers
import WebKit

// Sala de reunión para las reuniones grandes (`strategy == "Sfu"`, mediasoup).
//
// El iPhone no tiene un cliente mediasoup nativo, así que estas reuniones corren dentro de la app en un
// `WKWebView` con la MISMA sala de la app de Android (el build web de `src/`, copiado a la carpeta `web`
// del bundle por `copiar-web.sh`). La página es `/embedded-meeting` (`src/app/communication/embedded-meeting.page.ts`).
//
// - El contenido se sirve desde el bundle con el esquema `capacitor://localhost`, el mismo origen que usa
//   Capacitor en iOS: es un contexto seguro (cámara y micrófono) y la API ya lo admite en CORS.
// - La sesión es la de la app nativa: se entrega el token de acceso antes de cargar y cada vez que cambia;
//   la web nunca recibe el token de renovación.
// - La web avisa por `webkit.messageHandlers.taxoffix`: `ended` (salió o no pudo entrar) y `needToken`.

/// Lo mínimo de la sesión que necesita la sala web.
struct SesionParaWeb {
    /// Token de acceso vigente.
    var token: @MainActor () -> String?
    /// Renueva la sesión y devuelve el token nuevo (nil si no se pudo).
    var renovar: @MainActor () async -> String?
    /// Registra un observador de cambios del token (entrar, renovar, salir).
    var alCambiar: @MainActor (@escaping (String?) -> Void) -> Void
}

/// Con qué se entra a la reunión.
struct EntradaReunionWeb: Identifiable, Equatable {
    let destino: DestinoReunion
    var codigoAcceso: String?
    var microfono = true
    var camara = true

    var id: String { destino.id }

    /// Ruta de la sala dentro del build web.
    var url: URL? {
        var partes = URLComponents()
        partes.scheme = ManejadorRecursosWeb.esquema
        partes.host = "localhost"
        partes.path = "/embedded-meeting"
        var consulta = [URLQueryItem(name: "video", value: camara ? "1" : "0"),
                        URLQueryItem(name: "mic", value: microfono ? "1" : "0")]
        switch destino {
        case .id(let id): consulta.append(URLQueryItem(name: "meetingId", value: id))
        case .codigo(let codigo): consulta.append(URLQueryItem(name: "code", value: codigo))
        case .invitacion(let id, let token):
            consulta.append(URLQueryItem(name: "meetingId", value: id))
            consulta.append(URLQueryItem(name: "token", value: token))
        }
        if let codigoAcceso, !codigoAcceso.isEmpty { consulta.append(URLQueryItem(name: "passcode", value: codigoAcceso)) }
        partes.queryItems = consulta
        return partes.url
    }
}

/// Sala de reunión a pantalla completa. `alTerminar` recibe el mensaje de error si no se pudo entrar.
struct SalaReunionWeb: View {
    @Environment(Dependencias.self) private var dependencias
    let entrada: EntradaReunionWeb
    let alTerminar: (String?) -> Void

    var body: some View {
        ZStack {
            Paleta.llamadaOscuro.ignoresSafeArea()
            if let sesion = dependencias.sesionWeb, let url = entrada.url, ManejadorRecursosWeb.disponible {
                VistaWebReunion(url: url, sesion: sesion, alTerminar: alTerminar)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 16) {
                    Text("Esta reunión no se puede abrir en este iPhone.")
                        .font(.cuerpo)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                    BotonPrimario("Volver", variante: .sobreAzul) { alTerminar(nil) }
                }
                .padding(Medidas.margen)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
    }
}

/// Sirve el build web desde la carpeta `web` del bundle. Rutas sin archivo (las de Angular) devuelven `index.html`.
final class ManejadorRecursosWeb: NSObject, WKURLSchemeHandler {
    static let esquema = "capacitor"

    static var raiz: URL? { Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true) }

    /// true si el build web viene dentro de la app.
    static var disponible: Bool {
        guard let raiz else { return false }
        return FileManager.default.fileExists(atPath: raiz.appendingPathComponent("index.html").path)
    }

    func webView(_ webView: WKWebView, start tarea: any WKURLSchemeTask) {
        guard let raiz = Self.raiz, let url = tarea.request.url else {
            tarea.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        // Nunca se sale de la carpeta `web`
        let relativa = url.path.split(separator: "/").filter { $0 != ".." && $0 != "." }.joined(separator: "/")
        var archivo = raiz.appendingPathComponent(relativa)
        var esDirectorio: ObjCBool = false
        if relativa.isEmpty || !FileManager.default.fileExists(atPath: archivo.path, isDirectory: &esDirectorio) || esDirectorio.boolValue {
            archivo = raiz.appendingPathComponent("index.html")
        }
        guard let datos = try? Data(contentsOf: archivo) else {
            tarea.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let tipo = Self.tipo(de: archivo)
        let respuesta = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": tipo,
            "Content-Length": String(datos.count),
            "Cache-Control": "no-cache",
        ])!
        tarea.didReceive(respuesta)
        tarea.didReceive(datos)
        tarea.didFinish()
    }

    func webView(_ webView: WKWebView, stop tarea: any WKURLSchemeTask) {}

    private static func tipo(de archivo: URL) -> String {
        switch archivo.pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "map": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "wasm": return "application/wasm"
        default: return UTType(filenameExtension: archivo.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}

private struct VistaWebReunion: UIViewRepresentable {
    let url: URL
    let sesion: SesionParaWeb
    let alTerminar: (String?) -> Void

    func makeCoordinator() -> Coordinador { Coordinador(sesion: sesion, alTerminar: alTerminar) }

    func makeUIView(context: Context) -> WKWebView {
        let configuracion = WKWebViewConfiguration()
        configuracion.setURLSchemeHandler(ManejadorRecursosWeb(), forURLScheme: ManejadorRecursosWeb.esquema)
        configuracion.allowsInlineMediaPlayback = true
        configuracion.mediaTypesRequiringUserActionForPlayback = []
        configuracion.userContentController.add(context.coordinator, name: "taxoffix")
        configuracion.userContentController.addUserScript(
            WKUserScript(source: Coordinador.guionInicial(token: sesion.token()), injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: configuracion)
        web.uiDelegate = context.coordinator
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = UIColor(Paleta.llamadaOscuro)
        web.scrollView.backgroundColor = UIColor(Paleta.llamadaOscuro)
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        #if DEBUG
        web.isInspectable = true
        #endif
        context.coordinator.web = web
        context.coordinator.observarSesion()
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinador) {
        coordinator.cerrado = true
        web.configuration.userContentController.removeScriptMessageHandler(forName: "taxoffix")
        // Suelta cámara, micrófono y el socket de la sala
        web.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Coordinador: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
        weak var web: WKWebView?
        var cerrado = false
        private let sesion: SesionParaWeb
        private let alTerminar: (String?) -> Void
        private var terminado = false
        private var renovando = false

        init(sesion: SesionParaWeb, alTerminar: @escaping (String?) -> Void) {
            self.sesion = sesion
            self.alTerminar = alTerminar
        }

        /// Antes de que arranque la web: modo incrustado y el token de acceso (sin token de renovación).
        static func guionInicial(token: String?) -> String {
            let valor = token.map(Self.literal) ?? "null"
            return """
            window.__taxoffixEmbedded = true;
            (function () {
              var t = \(valor);
              try {
                if (t) { localStorage.setItem('customer_auth_token', t); } else { localStorage.removeItem('customer_auth_token'); }
                localStorage.setItem('customer_refresh_token', '');
              } catch (e) {}
            })();
            """
        }

        private static func literal(_ texto: String) -> String {
            let datos = (try? JSONSerialization.data(withJSONObject: [texto])) ?? Data("[null]".utf8)
            let json = String(decoding: datos, as: UTF8.self)
            return String(json.dropFirst().dropLast())
        }

        /// Cada vez que la app nativa renueva la sesión, la sala recibe el token nuevo.
        func observarSesion() {
            sesion.alCambiar { [weak self] token in
                guard let self, !self.cerrado else { return }
                if let token { self.entregar(token) } else { self.terminar(nil) }
            }
        }

        private func entregar(_ token: String) {
            web?.evaluateJavaScript("window.__taxoffixSetToken && window.__taxoffixSetToken(\(Self.literal(token)))")
        }

        private func terminar(_ error: String?) {
            guard !terminado else { return }
            terminado = true
            alTerminar(error)
        }

        // MARK: Mensajes de la web

        func userContentController(_ controlador: WKUserContentController, didReceive mensaje: WKScriptMessage) {
            guard let cuerpo = mensaje.body as? [String: Any], let tipo = cuerpo["type"] as? String else { return }
            switch tipo {
            case "ended":
                terminar((cuerpo["error"] as? String).flatMap { $0.isEmpty ? nil : $0 })
            case "needToken":
                guard !renovando else { return }
                renovando = true
                Task {
                    defer { renovando = false }
                    if let token = await sesion.renovar() { entregar(token) }
                }
            default:
                break
            }
        }

        // MARK: Cámara y micrófono

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
            // Solo el contenido propio de la app; iOS ya pidió el permiso de cámara y micrófono a la app
            decisionHandler(origin.protocol == ManejadorRecursosWeb.esquema ? .grant : .deny)
        }

        // MARK: Navegación

        func webView(_ webView: WKWebView, decidePolicyFor accion: WKNavigationAction) async -> WKNavigationActionPolicy {
            // La sala no navega fuera del build web
            guard let url = accion.request.url else { return .cancel }
            return url.scheme == ManejadorRecursosWeb.esquema || url.scheme == "about" || url.scheme == "blob" ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            terminar("No se pudo abrir la sala de la reunión.")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            terminar("No se pudo abrir la sala de la reunión.")
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            terminar("La sala de la reunión se cerró de forma inesperada.")
        }
    }
}

#if DEBUG
/// Prueba en el simulador (`-uiSalaWeb <idReunion>`): abre la sala web con un token de mentira para
/// comprobar que el build web carga dentro del WKWebView. No llega a entrar a ninguna reunión.
struct PruebaSalaWeb: View {
    let idReunion: String
    @State private var resultado: String?

    static var idPedido: String? { UserDefaults.standard.string(forKey: "uiSalaWeb") }

    var body: some View {
        ZStack(alignment: .bottom) {
            Paleta.llamadaOscuro.ignoresSafeArea()
            if let url = EntradaReunionWeb(destino: .id(idReunion)).url, ManejadorRecursosWeb.disponible {
                VistaWebReunion(url: url, sesion: Self.sesionDePrueba) { resultado = $0 ?? "terminó sin error" }
                    .ignoresSafeArea()
            } else {
                Text("El build web no está en el bundle (falta copiar-web.sh).").foregroundStyle(.white)
            }
            if let resultado {
                Text("Sala cerrada: \(resultado)")
                    .font(.detalle).foregroundStyle(.white).padding(12)
                    .background(.black.opacity(0.7), in: Capsule()).padding(.bottom, 40)
            }
        }
    }

    private static var sesionDePrueba: SesionParaWeb {
        func b64(_ objeto: [String: Any]) -> String {
            let datos = (try? JSONSerialization.data(withJSONObject: objeto)) ?? Data()
            return datos.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let token = b64(["alg": "none"]) + "." + b64([
            "sub": "prueba", "email": "prueba@example.com", "jti": "j", "sid": "s", "tenant_id": "t",
            "actor_type": "CustomerPortal", "customer_id": "c", "exp": Int(Date.now.timeIntervalSince1970) + 3600,
        ]) + ".x"
        return SesionParaWeb(token: { token }, renovar: { token }, alCambiar: { _ in })
    }
}
#endif
