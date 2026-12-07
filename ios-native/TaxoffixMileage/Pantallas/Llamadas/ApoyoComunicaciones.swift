import SwiftUI
import UIKit

// Piezas compartidas por las pantallas de Llamadas, Reuniones y Soporte: formato de fechas, enlaces al
// portal web, barra superior con botón de vidrio, estado "módulo no disponible", la hoja que explica que
// algo de audio/video en vivo no se puede hacer desde el iPhone y el gesto de volver con la barra del sistema oculta.

// MARK: - Fechas

enum FormatoComunicaciones {
    private static let espanol = Locale(identifier: "es")
    private static let ingles = Locale(identifier: "en_US")

    private static func formato(_ patron: String, _ region: Locale) -> DateFormatter {
        let f = DateFormatter()
        f.locale = region
        f.dateFormat = patron
        return f
    }

    private static let horaFormato = formato("h:mm a", ingles)
    private static let diaCortoFormato = formato("EEE d MMM", espanol)
    private static let diaCortoConAnioFormato = formato("EEE d MMM yyyy", espanol)
    private static let mesDiaFormato = formato("d MMM", espanol)
    private static let mesDiaAnioFormato = formato("d MMM yyyy", espanol)
    private static let mesFormato = formato("MMM", espanol)

    private static func limpio(_ texto: String) -> String {
        let sinPuntos = texto.replacingOccurrences(of: ".", with: "")
        return sinPuntos.prefix(1).uppercased() + sinPuntos.dropFirst()
    }

    /// "11:02 AM".
    static func hora(_ fecha: Date?) -> String { fecha.map { horaFormato.string(from: $0) } ?? "" }

    /// Días de diferencia con hoy (0 = hoy, -1 = ayer, 1 = mañana).
    static func diasDesdeHoy(_ fecha: Date, ahora: Date = .now) -> Int {
        let calendario = Calendar.current
        return calendario.dateComponents([.day], from: calendario.startOfDay(for: ahora), to: calendario.startOfDay(for: fecha)).day ?? 0
    }

    /// "Vie 20 nov" (con año si no es el actual).
    static func diaCorto(_ fecha: Date, ahora: Date = .now) -> String {
        let calendario = Calendar.current
        let mismoAnio = calendario.component(.year, from: fecha) == calendario.component(.year, from: ahora)
        return limpio((mismoAnio ? diaCortoFormato : diaCortoConAnioFormato).string(from: fecha))
    }

    /// Título de un grupo de llamadas: "Hoy", "Ayer" o "Mié 18 nov".
    static func tituloDia(_ fecha: Date) -> String {
        switch diasDesdeHoy(fecha) {
        case 0: return "Hoy"
        case -1: return "Ayer"
        default: return diaCorto(fecha)
        }
    }

    /// "Hoy", "Mañana", "Ayer" o "Vie 20 nov".
    static func diaRelativo(_ fecha: Date) -> String {
        switch diasDesdeHoy(fecha) {
        case 0: return "Hoy"
        case 1: return "Mañana"
        case -1: return "Ayer"
        default: return diaCorto(fecha)
        }
    }

    /// "Vie 20 nov · 10:00 AM" (`formatDate` del dashboard de reuniones).
    static func diaYHora(_ fecha: Date?) -> String {
        guard let fecha else { return "Sin fecha" }
        return "\(diaRelativo(fecha)) · \(hora(fecha))"
    }

    /// Mosaico de fecha: ("NOV", "20").
    static func mosaico(_ fecha: Date) -> (mes: String, dia: String) {
        (limpio(mesFormato.string(from: fecha)).uppercased(), String(Calendar.current.component(.day, from: fecha)))
    }

    /// Hora si es de hoy; si no, el día ("15 nov"). Para la última actividad de un ticket.
    static func horaODia(_ fecha: Date, ahora: Date = .now) -> String {
        let calendario = Calendar.current
        if calendario.isDate(fecha, inSameDayAs: ahora) { return hora(fecha) }
        let mismoAnio = calendario.component(.year, from: fecha) == calendario.component(.year, from: ahora)
        return (mismoAnio ? mesDiaFormato : mesDiaAnioFormato).string(from: fecha).replacingOccurrences(of: ".", with: "")
    }

    /// "Vie 20 nov 2026".
    static func fechaConAnio(_ fecha: Date) -> String { limpio(diaCortoConAnioFormato.string(from: fecha)) }
}

// MARK: - Enlaces al portal web

/// URL del portal web de la oficina para las funciones que aún no están en iPhone.
///
/// El portal se sirve en `https://<subdominio de la oficina>.<dominio>/portal` (`api-config.service.ts`), y el
/// dominio es el del API sin su etiqueta `api.` (`platform-domain.ts`). Solo se arma el enlace cuando el perfil
/// trae el subdominio y el API está en un host `api.<dominio>`; si no, no se ofrece botón.
enum EnlacesPortalWeb {
    static func base(_ cliente: PerfilCliente?) -> URL? {
        guard let subdominio = cliente?.tenant.subDomain.trimmingCharacters(in: .whitespaces).lowercased(), !subdominio.isEmpty,
              subdominio.range(of: #"^[a-z0-9][a-z0-9-]*$"#, options: .regularExpression) != nil,
              let anfitrion = Entorno.urlAPI.host?.lowercased(), anfitrion.hasPrefix("api."), Entorno.urlAPI.scheme == "https" else { return nil }
        let dominio = String(anfitrion.dropFirst(4))
        guard dominio.contains(".") else { return nil }
        return URL(string: "https://\(subdominio).\(dominio)/portal")
    }

    private static func ruta(_ cliente: PerfilCliente?, _ partes: [String], consulta: [URLQueryItem] = []) -> URL? {
        guard var url = base(cliente) else { return nil }
        for parte in partes { url.appendPathComponent(parte) }
        guard !consulta.isEmpty, var componentes = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        componentes.queryItems = consulta
        return componentes.url
    }

    /// Antesala de una reunión en el portal (`/client/meetings/join/:id`, `/by-code/:code`, `/accept/:id?token=`).
    static func reunion(_ destino: DestinoReunion, cliente: PerfilCliente?) -> URL? {
        switch destino {
        case .id(let id): return ruta(cliente, ["client", "meetings", "join", id])
        case .codigo(let codigo): return ruta(cliente, ["client", "meetings", "by-code", codigo])
        case .invitacion(let id, let token):
            return ruta(cliente, ["client", "meetings", "accept", id], consulta: [URLQueryItem(name: "token", value: token)])
        }
    }

    /// Mensajes del portal: desde ahí se llama a la oficina y ahí suena una llamada entrante (`/client/chat`).
    static func llamadas(cliente: PerfilCliente?) -> URL? { ruta(cliente, ["client", "chat"]) }
}

// MARK: - Barra superior

/// Fila superior de una pantalla empujada: botón de vidrio para volver y, a la derecha, lo que haga falta.
struct BarraSuperiorComunicacion<Final: View>: View {
    @Environment(\.dismiss) private var cerrar
    private let sobreOscuro: Bool
    private let final: Final

    init(sobreOscuro: Bool = false, @ViewBuilder final: () -> Final) {
        self.sobreOscuro = sobreOscuro
        self.final = final()
    }

    var body: some View {
        HStack(spacing: 12) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver", sobreAzul: sobreOscuro) { cerrar() }
            Spacer(minLength: 0)
            final
        }
    }
}

extension BarraSuperiorComunicacion where Final == EmptyView {
    init(sobreOscuro: Bool = false) { self.init(sobreOscuro: sobreOscuro) { EmptyView() } }
}

// MARK: - Módulo no disponible

/// Estado de primera clase cuando el plan de la oficina o los permisos del cliente no incluyen el módulo.
struct ModuloComunicacionNoDisponible: View {
    let modulo: String
    let acceso: AccesoModuloComunicacion
    let simbolo: String

    var body: some View {
        Tarjeta {
            EstadoVacio(simbolo: simbolo,
                        titulo: acceso == .sinPlan ? "\(modulo) no está disponible" : "No tienes acceso a \(modulo.lowercased())",
                        mensaje: acceso.mensaje(modulo: modulo))
        }
    }
}

// MARK: - Próximamente

/// Hoja que explica, sin fingir nada, que algo de audio/video en vivo no se puede hacer desde el iPhone
/// (una reunión para grupo grande, o los datos de muestra) y ofrece el portal web.
/// El botón del portal solo aparece si el enlace se pudo armar con certeza.
struct HojaMediosProximamente: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(\.openURL) private var abrirURL

    let titulo: String
    var mensaje = "Esto todavía no se puede hacer desde el iPhone. Mientras tanto, hazlo desde el portal web."
    /// Enlace del portal; nil = no se pudo derivar y no hay botón.
    let enlace: URL?
    var tituloEnlace = "Abrir el portal web"
    /// Acción adicional (p. ej. "Rechazar llamada").
    var tituloExtra: String?
    var accionExtra: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Mosaico(simbolo: "video.badge.ellipsis", tono: .cielo, lado: 52)
            Text(titulo).estiloTituloSeccion()
            Text(mensaje)
                .font(.cuerpo)
                .foregroundStyle(Paleta.sub)
                .fixedSize(horizontal: false, vertical: true)
            if enlace == nil {
                Aviso("Abre el portal web de tu oficina desde el navegador con el enlace que te dio tu oficina.", tipo: .info)
            }
            Spacer(minLength: 0)
            if let enlace {
                BotonPrimario(tituloEnlace, simbolo: "safari") {
                    abrirURL(enlace)
                    cerrar()
                }
            }
            if let tituloExtra, let accionExtra {
                Button {
                    cerrar()
                    accionExtra()
                } label: {
                    Text(tituloExtra)
                        .font(.inter(15, .seminegrita, relativa: .body))
                        .foregroundStyle(Paleta.rosaTinta)
                        .frame(maxWidth: .infinity, minHeight: Medidas.altoBotonPequeno)
                        .background(Paleta.rosa, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(EstiloPresionable())
            }
            BotonPrimario("Entendido", variante: .suave, tamano: .pequeno) { cerrar() }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Paleta.tarjeta.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Medidas.radioHoja)
    }
}

// MARK: - Gesto de volver

/// Con la barra de navegación oculta UIKit desactiva el gesto de volver desde el borde; esto lo recupera.
/// SwiftUI no ofrece cómo hacerlo, por eso es UIKit.
struct GestoAtrasComunicacion: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controlador { Controlador() }
    func updateUIViewController(_ controlador: Controlador, context: Context) {}

    final class Controlador: UIViewController, UIGestureRecognizerDelegate {
        private weak var gesto: UIGestureRecognizer?
        private weak var delegadoOriginal: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesto = navigationController?.interactivePopGestureRecognizer, gesto.delegate !== self else { return }
            self.gesto = gesto
            delegadoOriginal = gesto.delegate
            gesto.delegate = self
            gesto.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesto, gesto.delegate === self { gesto.delegate = delegadoOriginal }
            gesto = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

extension View {
    /// Lo común de una pantalla empujada de estos módulos: sin barra del sistema y con gesto de volver.
    func pantallaEmpujadaComunicacion() -> some View {
        self
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .background { GestoAtrasComunicacion() }
    }
}
