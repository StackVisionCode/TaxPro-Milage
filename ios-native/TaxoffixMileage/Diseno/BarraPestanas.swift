import SwiftUI

// MARK: - Barra de pestañas

/// Lo que necesita un tipo (normalmente un `enum`) para pintarse en la `BarraPestanas`.
protocol ElementoPestana: Hashable {
    /// Texto bajo el icono.
    var titulo: String { get }
    /// Nombre de la imagen de plantilla en `Assets.xcassets` (icono de contorno de 24 pt).
    /// La pestaña activa usa el mismo icono en tinta: no hay variante rellena.
    var icono: String { get }
}

/// Las cinco pestañas de la app, como en el componente "V2/TabBar" del diseño.
enum PestanaPrincipal: String, CaseIterable, Identifiable, ElementoPestana {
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

    /// Iconos Lucide del diseño: `house`, `history`, `navigation`, `messages-square`, `layout-grid`.
    var icono: String {
        switch self {
        case .inicio: return "tab-inicio"
        case .historial: return "tab-historial"
        case .tracking: return "tab-tracking"
        case .chat: return "tab-chat"
        case .mas: return "tab-mas"
        }
    }
}

/// Barra inferior propia ("V2/TabBar"): blanca, esquinas superiores de 28 pt y una sombra tenue hacia arriba;
/// icono de contorno de 24 pt + etiqueta de 11 pt seminegrita. Inactiva en #7C828E, activa en tinta
/// (mismo icono, nunca relleno) sobre una píldora azul suave que se desliza al cambiar. Respeta el área segura inferior.
///
/// ```swift
/// @State private var pestana = PestanaPrincipal.inicio
///
/// contenido(de: pestana)
///     .frame(maxWidth: .infinity, maxHeight: .infinity)
///     .safeAreaInset(edge: .bottom, spacing: 0) {
///         BarraPestanas(seleccion: $pestana, insignias: [.chat: sinLeer])
///     }
/// ```
struct BarraPestanas<Pestana: ElementoPestana>: View {
    private let pestanas: [Pestana]
    @Binding private var seleccion: Pestana
    private let insignias: [Pestana: Int]
    private let alRepetir: ((Pestana) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    @Namespace private var espacio

    /// - Parameters:
    ///   - pestanas: pestañas en orden (máximo recomendado: 5).
    ///   - seleccion: pestaña activa.
    ///   - insignias: contador rojo sobre el icono (por ejemplo mensajes sin leer). 0 no se muestra.
    ///   - alRepetir: se llama al tocar la pestaña que ya está activa (para volver al inicio de su pila).
    init(
        _ pestanas: [Pestana],
        seleccion: Binding<Pestana>,
        insignias: [Pestana: Int] = [:],
        alRepetir: ((Pestana) -> Void)? = nil
    ) {
        self.pestanas = pestanas
        self._seleccion = seleccion
        self.insignias = insignias
        self.alRepetir = alRepetir
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(pestanas, id: \.self) { pestana in
                boton(pestana)
            }
        }
        // Medidas del diseño: relleno 14 arriba, 10 a los lados, 8 abajo (encima del indicador de inicio)
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Paleta.tarjeta)
                .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
        // Las etiquetas no crecen sin límite: la barra tiene un alto contenido.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(reducirMovimiento ? nil : .spring(duration: 0.38, bounce: 0.22), value: seleccion)
        .sensoryFeedback(.selection, trigger: seleccion)
        .accessibilityElement(children: .contain)
    }

    private func boton(_ pestana: Pestana) -> some View {
        let activa = pestana == seleccion
        let cuenta = insignias[pestana] ?? 0
        return Button {
            if activa {
                alRepetir?(pestana)
            } else {
                seleccion = pestana
            }
        } label: {
            VStack(spacing: 6) {
                Image(pestana.icono)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .scaleEffect(activa ? 1.08 : 1)
                    // Píldora suave que se desliza hasta la pestaña activa
                    .background {
                        if activa {
                            Capsule()
                                .fill(Paleta.primarioSuave)
                                .frame(width: 54, height: 32)
                                .matchedGeometryEffect(id: "activa", in: espacio)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if cuenta > 0 {
                            Text(cuenta > 99 ? "99+" : "\(cuenta)")
                                .font(.custom("Inter-Bold", fixedSize: 10))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 17, minHeight: 17)
                                .background(Paleta.rojo, in: Capsule())
                                .overlay(Capsule().strokeBorder(Paleta.tarjeta, lineWidth: 1.5))
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(pestana.titulo)
                    .font(.pestana)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(activa ? Paleta.tinta : Paleta.pestanaInactiva)
            // El área táctil cubre toda la columna, relleno de la barra incluido (≥ 44 pt)
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .contentShape(Rectangle())
            .padding(.top, -14)
            .padding(.bottom, -8)
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pestana.titulo)
        .accessibilityValue(cuenta > 0 ? "\(cuenta) sin leer" : "")
        .accessibilityAddTraits(activa ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(pestana.icono)
    }
}

extension BarraPestanas where Pestana: CaseIterable {
    /// Barra con todos los casos del `enum`, en su orden de declaración.
    init(
        seleccion: Binding<Pestana>,
        insignias: [Pestana: Int] = [:],
        alRepetir: ((Pestana) -> Void)? = nil
    ) {
        self.init(Array(Pestana.allCases), seleccion: seleccion, insignias: insignias, alRepetir: alRepetir)
    }
}

#Preview("Barra de pestañas") {
    struct Muestra: View {
        @State private var pestana = PestanaPrincipal.inicio
        var body: some View {
            VStack {
                Text(pestana.titulo).estiloTituloPagina()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fondoCielo()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BarraPestanas(seleccion: $pestana, insignias: [.chat: 3, .mas: 6])
            }
        }
    }
    return Muestra()
}
