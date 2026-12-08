import Observation
import SwiftUI

// MARK: - Adaptador Pestana ↔ PestanaPrincipal

extension Pestana {
    /// La misma pestaña en el tipo que pinta la `BarraPestanas` del sistema de diseño (iconos de contorno `tab-*`).
    var enBarra: PestanaPrincipal { PestanaPrincipal(rawValue: rawValue) ?? .inicio }

    init(_ pestana: PestanaPrincipal) { self = Pestana(rawValue: pestana.rawValue) ?? .inicio }
}

// MARK: - Control de la barra

/// Coordina la barra de pestañas con las pantallas: cuáles tienen un detalle empujado (la barra se oculta)
/// y cuándo se tocó de nuevo la pestaña activa (la pantalla vuelve a la raíz de su pila).
/// Lo inyecta `ContenedorPrincipal`; fuera de él (vistas previas) no existe y todo es opcional.
@MainActor @Observable
final class ControlBarraPestanas {
    private var cubiertas: [Pestana: Int] = [:]
    private var toques: [Pestana: Int] = [:]

    /// Una pantalla empujada en la pila de `pestana` apareció.
    func cubrir(_ pestana: Pestana) { cubiertas[pestana, default: 0] += 1 }

    /// Esa pantalla desapareció.
    func descubrir(_ pestana: Pestana) { cubiertas[pestana] = max(0, (cubiertas[pestana] ?? 0) - 1) }

    /// Hay al menos un detalle empujado en la pila de `pestana`.
    func estaCubierta(_ pestana: Pestana) -> Bool { (cubiertas[pestana] ?? 0) > 0 }

    /// Se tocó la pestaña que ya estaba activa.
    func repetir(_ pestana: Pestana) { toques[pestana, default: 0] += 1 }

    /// Cuenta de toques repetidos; obsérvala con `onChange` para volver a la raíz.
    func repeticiones(de pestana: Pestana) -> Int { toques[pestana] ?? 0 }
}

private struct ClavePestanaAnfitriona: EnvironmentKey {
    static let defaultValue: Pestana? = nil
}

extension EnvironmentValues {
    /// Pestaña del contenedor principal dentro de la que vive la vista (nil fuera del contenedor).
    var pestanaAnfitriona: Pestana? {
        get { self[ClavePestanaAnfitriona.self] }
        set { self[ClavePestanaAnfitriona.self] = newValue }
    }
}

private struct CubreBarraPestanas: ViewModifier {
    @Environment(ControlBarraPestanas.self) private var control: ControlBarraPestanas?
    @Environment(\.pestanaAnfitriona) private var pestana
    @State private var cubriendo = false

    func body(content: Content) -> some View {
        content
            // Sin barra no hace falta el hueco que el contenedor deja al final de las listas
            .contentMargins(.bottom, 0, for: .scrollContent)
            // Gesto de volver, y la barra regresa a la vez que la pantalla sale, no después
            .background { GestoAtras { cambiar($0) } }
            .onAppear { cambiar(true) }
            .onDisappear { cambiar(false) }
    }

    private func cambiar(_ cubre: Bool) {
        guard let pestana, cubre != cubriendo else { return }
        cubriendo = cubre
        if cubre { control?.cubrir(pestana) } else { control?.descubrir(pestana) }
    }
}

extension EstadoApp {
    /// Refresco al volver a una pestaña: espera a que termine el fundido, para no repintar listas a mitad de camino.
    func trasElCambio(a destino: Pestana, _ accion: @escaping @MainActor () async -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            if pestana == destino { await accion() }
        }
    }
}

extension View {
    /// Para pantallas empujadas en un `NavigationStack` (detalle de viaje, ajustes): mientras están en pantalla
    /// la barra de pestañas se oculta y la pantalla ocupa todo el alto. No hace nada fuera del contenedor principal.
    ///
    /// ```swift
    /// .navigationDestination(for: String.self) { PantallaDetalleViaje(idViaje: $0).cubreBarraPestanas() }
    /// ```
    func cubreBarraPestanas() -> some View { modifier(CubreBarraPestanas()) }
}
