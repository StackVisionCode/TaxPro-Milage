import Observation
import SwiftUI

/// Pestañas del contenedor principal (componente "V2/TabBar" del diseño).
enum Pestana: String, CaseIterable, Identifiable {
    case inicio, historial, tracking, chat, mas

    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .inicio: return "Inicio"
        case .historial: return "Historial"
        case .tracking: return "Tracking"
        case .chat: return "Chat"
        case .mas: return "Más"
        }
    }
}

/// Secciones que se empujan sobre la pila de la pestaña "Más".
enum DestinoMas: String, CaseIterable, Hashable, Identifiable {
    case solicitudes, documentos, finanzas
    case calendario, reuniones, llamadas, soporte
    case notificaciones, perfil, ajustes

    var id: String { rawValue }
}

/// Lo que una notificación pide abrir dentro de Solicitudes.
enum SolicitudPorAbrir: Hashable {
    case documento(String), formulario(String)
}

/// Estado global de la interfaz: qué se muestra (acceso o app), la pestaña activa y la navegación hacia "Más".
/// En una vista: `@Environment(EstadoApp.self) private var estadoApp`.
@MainActor @Observable
final class EstadoApp {
    let dependencias: Dependencias
    /// Pestaña activa; las pantallas pueden cambiarla (`estadoApp.pestana = .tracking`).
    var pestana: Pestana = .inicio
    /// Sección pedida a la pestaña "Más". `PantallaMas` la empuja y la deja otra vez en nil.
    /// No la asignes a mano: usa `abrirEnMas(_:)`.
    private(set) var destinoMas: DestinoMas?
    /// true si la petición salió de una pantalla que ya está dentro de "Más": el destino se apila encima
    /// de lo que haya; si no, sustituye a la pila entera.
    private(set) var destinoMasApilado = false
    /// Reunión que pidió abrir una notificación: `PantallaReuniones` abre su ficha o su antesala.
    var idReunionPorAbrir: String?
    /// Solicitud o formulario que pidió abrir una notificación: `PantallaSolicitudes` lo abre y lo deja en nil.
    var solicitudPorAbrir: SolicitudPorAbrir?

    /// Lleva a la pantalla de una notificación ("Abrir"): la conversación, la reunión o la sección del portal.
    func abrir(_ destino: DestinoNotificacion) {
        switch destino {
        case .conversacion(let id):
            if let id { dependencias.mensajes.conversacionPorAbrir = id }
            pestana = .chat
        case .reunion(let id):
            idReunionPorAbrir = id
            abrirEnMas(.reuniones)
        case .formulario(let id):
            solicitudPorAbrir = .formulario(id)
            abrirEnMas(.solicitudes)
        case .solicitud(let id):
            solicitudPorAbrir = id.map { .documento($0) }
            abrirEnMas(.solicitudes)
        case .tarea: abrirEnMas(.solicitudes)
        case .cita: abrirEnMas(.calendario)
        case .llamada: abrirEnMas(.llamadas)
        case .documento: abrirEnMas(.documentos)
        case .finanzas: abrirEnMas(.finanzas)
        case .soporte: abrirEnMas(.soporte)
        }
    }

    init(dependencias: Dependencias) {
        self.dependencias = dependencias
        // Para pruebas de interfaz y capturas: `-uiPestana historial` abre la app en esa pestaña
        // y `-uiDestinoMas documentos` abre esa sección de "Más". `-uiPestana perfil` sigue funcionando.
        let argumentos = UserDefaults.standard
        if let nombre = argumentos.string(forKey: "uiPestana") {
            if let inicial = Pestana(rawValue: nombre) {
                pestana = inicial
            } else if let destino = DestinoMas(rawValue: nombre) {
                abrirEnMas(destino)
            }
        }
        if let nombre = argumentos.string(forKey: "uiDestinoMas"), let destino = DestinoMas(rawValue: nombre) {
            abrirEnMas(destino)
        }
    }

    /// Sigue a `ServicioAutenticacion.estado`: login, cierre de sesión y cierre forzado por el servidor.
    var fase: EstadoSesion { dependencias.autenticacion.estado }

    /// Comprueba la sesión guardada al abrir la app.
    func arrancar() async { await dependencias.autenticacion.restaurarSesion() }

    /// Cambia a la pestaña "Más" y abre una de sus secciones (perfil, ajustes, notificaciones…).
    ///
    /// ```swift
    /// estadoApp.abrirEnMas(.perfil)
    /// ```
    /// Desde otra pestaña la sección queda justo encima del menú; desde una pantalla de "Más" se apila
    /// sobre la actual (o se vuelve a ella si ya estaba en la pila).
    func abrirEnMas(_ destino: DestinoMas) {
        destinoMasApilado = pestana == .mas
        pestana = .mas
        destinoMas = destino
    }

    /// Lo llama `PantallaMas` cuando ya atendió la petición.
    func destinoMasAtendido() { destinoMas = nil }

    /// Vuelve al estado de una sesión nueva: pestaña Inicio y sin peticiones pendientes.
    func reiniciarNavegacion() {
        pestana = .inicio
        destinoMas = nil
        destinoMasApilado = false
        idReunionPorAbrir = nil
        solicitudPorAbrir = nil
    }
}

/// Raíz: splash mientras se comprueba la sesión, acceso cuando no hay sesión válida y contenedor principal cuando sí.
struct RaizApp: View {
    @Environment(EstadoApp.self) private var estadoApp

    var body: some View {
        #if DEBUG
        if let id = PruebaSalaWeb.idPedido {
            PruebaSalaWeb(idReunion: id)
        } else {
            contenido
        }
        #else
        contenido
        #endif
    }

    private var contenido: some View {
        ZStack {
            switch estadoApp.fase {
            case .comprobando:
                PantallaArranque().transition(.opacity)
            case .sinSesion:
                PantallaLogin().transition(.opacity.combined(with: .scale(scale: 1.04)))
            case .conSesion:
                ContenedorPrincipal().transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.smooth(duration: 0.4), value: estadoApp.fase)
        .onChange(of: estadoApp.fase) { _, fase in
            // Cada sesión nueva empieza en Inicio (los servicios del portal sueltan solos los datos de la cuenta anterior)
            if fase != .conSesion { estadoApp.reiniciarNavegacion() }
        }
        .task { await estadoApp.arrancar() }
    }
}

/// Splash del diseño ("V2 · 00 Splash — Cargando"): blanco, cargador centrado, "Cargando…" y la firma abajo.
struct PantallaArranque: View {
    init() {}

    var body: some View {
        VStack(spacing: 16) {
            CargadorInfinito(etiqueta: "Cargando")
            Text("Cargando…")
                .font(.inter(14, .medio, relativa: .subheadline))
                .foregroundStyle(Paleta.apagado)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text("Taxoffix")
                .font(.inter(12, .medio, relativa: .caption))
                .foregroundStyle(Paleta.apagado)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 40)
        }
        .background(Paleta.tarjeta.ignoresSafeArea())
    }
}

#Preview("Splash") {
    PantallaArranque()
}
