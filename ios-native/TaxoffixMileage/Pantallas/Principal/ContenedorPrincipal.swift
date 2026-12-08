import SwiftUI
import UIKit

/// Contenedor principal: las cinco pestañas del diseño (Inicio, Historial, Tracking, Chat, Más) con la
/// `BarraPestanas` del sistema de diseño abajo. La pestaña activa es `EstadoApp.pestana`.
///
/// - Cada pestaña se crea la primera vez que se visita y luego se conserva (su estado y su pila no se pierden).
/// - La barra se oculta con el teclado y cuando la pestaña activa tiene un detalle empujado
///   (las pantallas empujadas llevan `.cubreBarraPestanas()`).
struct ContenedorPrincipal: View {
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(Dependencias.self) private var dependencias
    @State private var control = ControlBarraPestanas()
    @State private var visitadas: Set<Pestana> = []
    @State private var tecladoVisible = false
    /// Alto medido de la barra de pestañas: las listas dejan ese hueco al final para poder llegar hasta abajo.
    @State private var altoBarra: CGFloat = 0

    init() {}

    private var barraVisible: Bool {
        !tecladoVisible && !control.estaCubierta(estadoApp.pestana)
    }

    var body: some View {
        ZStack {
            // La barra tiene las esquinas superiores redondeadas: detrás siempre hay lienzo, nunca negro
            Paleta.fondo.ignoresSafeArea()
            ForEach(Pestana.allCases) { pestana in
                if pestana == estadoApp.pestana || visitadas.contains(pestana) {
                    let activa = pestana == estadoApp.pestana
                    contenido(pestana)
                        // El hueco de `safeAreaInset` no llega al contenido de un `NavigationStack`: sin este
                        // margen el final de cada lista queda debajo de la barra
                        // (fijo: cambiarlo al empujar un detalle recalculaba todas las pestañas en plena transición;
                        // `cubreBarraPestanas` lo quita en las pantallas empujadas)
                        .contentMargins(.bottom, altoBarra, for: .scrollContent)
                        .environment(\.pestanaAnfitriona, pestana)
                        .modifier(CambioDePestana(activa: activa))
                        .allowsHitTesting(activa)
                        .accessibilityHidden(!activa)
                        .zIndex(activa ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Velo bajo la hora y la batería: lo que se desplaza se difumina al llegar a la barra de estado
        .overlay(alignment: .top) { VeloBarraEstado() }
        // Encima, no en el área segura: al ocultarse solo se desliza, sin cambiar el tamaño de ninguna pantalla
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                BarraPestanas(seleccion: seleccionEnBarra, insignias: insignias) { control.repetir(Pestana($0)) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altoBarra = $0 }
                    .offset(y: barraVisible ? 0 : altoBarra + 60)
                    .opacity(barraVisible ? 1 : 0)
                    .animation(.smooth(duration: 0.28), value: barraVisible)
                    .allowsHitTesting(barraVisible)
                    .accessibilityHidden(!barraVisible)
            }
            .ignoresSafeArea(.keyboard)
        }
        .environment(control)
        // "Abrir" de una notificación lleva a su pantalla (antes solo decía en qué sección estaba)
        .alAbrirDestinoNotificacion { estadoApp.abrir($0) }
        .onChange(of: estadoApp.pestana, initial: true) { _, nueva in visitadas.insert(nueva) }
        // Insignias de Chat y Más: tiempo real + contadores al entrar con sesión
        .presentaLlamadasEntrantes()
        // Un aviso tocado (también el que abrió la app) se atiende cuando las pestañas ya están en pantalla
        .onAppear { dependencias.avisos.contenedorVisible(true) }
        .onDisappear { dependencias.avisos.contenedorVisible(false) }
        .task { await ResumenPortal(dependencias).iniciar() }
        .task {
            // Las demás pestañas se preparan con la app ya quieta, así el primer toque no espera a construirlas.
            // Tracking no: al aparecer pide la ubicación y carga el mapa.
            for pestana in [Pestana.historial, .chat, .mas, .inicio] {
                try? await Task.sleep(for: .seconds(visitadas.count > 1 ? 0.6 : 1.5))
                if Task.isCancelled { return }
                visitadas.insert(pestana)
            }
        }
        .task {
            // La detección de conducción arranca con la app si el usuario la tiene activada en su perfil
            if dependencias.perfil.preferencias.deteccionConduccion {
                await dependencias.tracking.iniciarDeteccionConduccion()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            tecladoVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            tecladoVisible = false
        }
    }

    /// `EstadoApp.pestana` visto como la pestaña del sistema de diseño.
    private var seleccionEnBarra: Binding<PestanaPrincipal> {
        Binding(
            get: { estadoApp.pestana.enBarra },
            set: { estadoApp.pestana = Pestana($0) }
        )
    }

    @ViewBuilder
    private func contenido(_ pestana: Pestana) -> some View {
        switch pestana {
        case .inicio: PantallaInicio()
        case .historial: PantallaHistorial()
        case .tracking:
            // Su panel va pegado encima de la barra
            let hueco = control.estaCubierta(.tracking) ? 0 : altoBarra
            PantallaTracking()
                .safeAreaPadding(.bottom, hueco)
                .animation(.smooth(duration: 0.28), value: hueco)
        case .chat: PantallaMensajes()
        case .mas: PantallaMas()
        }
    }

    /// Contadores rojos de la barra: mensajes sin leer en Chat; avisos nuevos y solicitudes por hacer en Más.
    private var insignias: [PestanaPrincipal: Int] {
        let resumen = ResumenPortal(dependencias)
        return [.chat: resumen.mensajesSinLeer, .mas: resumen.pendientesEnMas]
    }
}

/// Cambio de pestaña: un fundido corto de la nueva sobre la anterior, que se retira cuando ya está tapada.
/// Nada se desplaza: mover y fundir dos pantallas completas a la vez se sentía pesado.
private struct CambioDePestana: ViewModifier {
    let activa: Bool

    func body(content: Content) -> some View {
        content
            .animation(activa ? .easeOut(duration: 0.18) : .linear(duration: 0.01).delay(0.2)) {
                $0.opacity(activa ? 1 : 0)
            }
    }
}

#Preview("Contenedor principal") {
    ContenedorPrincipal().conDatosDeMuestra()
}

#Preview("Con recorrido en curso") {
    ContenedorPrincipal().conDatosDeMuestra(tracking: DatosMuestra.trackingEnCurso)
}

/// Difuminado que cubre la zona de la barra de estado para que el contenido desplazado no se lea bajo la hora.
private struct VeloBarraEstado: View {
    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .black, location: 0.7),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: geo.safeAreaInsets.top + 10)
                .ignoresSafeArea(edges: .top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
