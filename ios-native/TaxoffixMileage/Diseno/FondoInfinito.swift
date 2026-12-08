import SwiftUI

// MARK: - Fondo de las pantallas de llamada

/// Color de base del fondo de llamada.
enum TonoFondoInfinito {
    /// Degradado azul (#12B8FF → #1466FF): llamada en curso.
    case azul
    /// Casi negro (#111318): llamada o videollamada entrante.
    case oscuro
}

/// Fondo decorativo de las pantallas de llamada: el infinito 3D (recurso `infinity-3d`) enorme,
/// recortado y medio fuera de la pantalla arriba a la derecha, y un segundo, tenue y desenfocado,
/// abajo a la izquierda.
///
/// ```swift
/// VStack { ... }
///     .frame(maxWidth: .infinity, maxHeight: .infinity)
///     .background { FondoInfinito(.azul) }
/// ```
/// El texto encima debe ir en blanco. Con vídeo en pantalla, usa `decorado: false`.
struct FondoInfinito: View {
    private let tono: TonoFondoInfinito
    private let decorado: Bool

    /// - Parameters:
    ///   - tono: `.azul` o `.oscuro`.
    ///   - decorado: con `false` solo se pinta el color de base, sin los infinitos.
    init(_ tono: TonoFondoInfinito = .azul, decorado: Bool = true) {
        self.tono = tono
        self.decorado = decorado
    }

    private var opacidadPrincipal: Double { tono == .azul ? 0.5 : 0.6 }
    private var opacidadTenue: Double { tono == .azul ? 0.18 : 0.22 }

    var body: some View {
        GeometryReader { geo in
            let ancho = geo.size.width * 2.3
            ZStack {
                base
                if decorado {
                    // El recurso es más ancho que alto; se coloca por su centro.
                    Image("infinity-3d")
                        .resizable()
                        .scaledToFit()
                        .frame(width: ancho)
                        .rotationEffect(.degrees(-10))
                        .opacity(opacidadPrincipal)
                        .position(x: geo.size.width * 1.21, y: geo.size.height * 0.12)
                    Image("infinity-3d")
                        .resizable()
                        .scaledToFit()
                        .frame(width: ancho)
                        .rotationEffect(.degrees(14))
                        .blur(radius: 14)
                        .opacity(opacidadTenue)
                        .position(x: -geo.size.width * 0.33, y: geo.size.height * 0.72)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var base: some View {
        switch tono {
        case .azul:
            LinearGradient(colors: [Paleta.llamadaAzulArriba, Paleta.primario], startPoint: .top, endPoint: .bottom)
        case .oscuro:
            Paleta.llamadaOscuro
        }
    }
}

#Preview("Fondo infinito azul") {
    VStack(spacing: 10) {
        Text("Marta Peña").font(.inter(32, .seminegrita, relativa: .largeTitle)).foregroundStyle(.white)
        Text("Preparadora · Peña Tax Services").font(.detalleFuerte).foregroundStyle(.white.opacity(0.85))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { FondoInfinito(.azul) }
}

#Preview("Fondo infinito oscuro") {
    VStack(spacing: 10) {
        Text("VIDEOLLAMADA ENTRANTE").font(.etiqueta).foregroundStyle(.white.opacity(0.7))
        Text("Marta Peña").font(.inter(32, .seminegrita, relativa: .largeTitle)).foregroundStyle(.white)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { FondoInfinito(.oscuro) }
}
