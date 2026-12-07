import SwiftUI

// MARK: - Fondo de cielo
// Degradado #B9D6EE → #DDEAF4 → #F4F5F7 en la parte alta de la pantalla, con una foto de nubes
// muy tenue (recurso `sky`) que se desvanece hacia el gris.

/// Fondo de pantalla completa: cielo arriba que se funde con el gris del lienzo.
///
/// Normalmente no se usa directamente: aplica `.fondoCielo()` a la pantalla.
struct FondoCielo: View {
    private let nubes: Bool

    /// - Parameter nubes: muestra la foto de nubes (`sky`) al 22 % sobre el degradado.
    init(nubes: Bool = true) {
        self.nubes = nubes
    }

    var body: some View {
        ZStack(alignment: .top) {
            Paleta.fondo
            LinearGradient(
                stops: [
                    .init(color: Paleta.cieloArriba, location: 0),
                    .init(color: Paleta.cieloMedio, location: 190.0 / 360.0),
                    .init(color: Paleta.fondo, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 360)
            if nubes {
                NubesTenues(alto: 320)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Franja de cielo de alto fijo que se desvanece hasta transparente. Para ponerla encima de un mapa
/// o de una imagen (pantalla de tracking) y que el encabezado se lea bien.
struct CieloHeroe: View {
    private let alto: CGFloat
    private let nubes: Bool

    /// - Parameters:
    ///   - alto: alto de la franja, sin contar el área segura superior.
    ///   - nubes: añade la foto de nubes tenue.
    init(alto: CGFloat = 240, nubes: Bool = false) {
        self.alto = alto
        self.nubes = nubes
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: Paleta.cieloArriba, location: 0),
                    .init(color: Paleta.cieloArriba.opacity(0.85), location: 0.3),
                    .init(color: Paleta.cieloArriba.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            if nubes {
                NubesTenues(alto: alto)
            }
        }
        .frame(height: alto)
        .frame(maxWidth: .infinity)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Foto de nubes al 22 %, recortada y fundida hacia abajo.
private struct NubesTenues: View {
    let alto: CGFloat

    var body: some View {
        Color.clear
            .frame(height: alto)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                Image("sky")
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .opacity(0.22)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.55),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
    }
}

extension View {
    /// Pone el cielo de Taxoffix detrás de la pantalla (ignora las áreas seguras).
    /// - Parameter nubes: muestra la foto de nubes tenue.
    func fondoCielo(nubes: Bool = true) -> some View {
        background { FondoCielo(nubes: nubes) }
    }

    /// Fondo gris liso del lienzo, para pantallas sin cielo.
    func fondoLienzo() -> some View {
        background { Paleta.fondo.ignoresSafeArea() }
    }
}

#Preview("Fondo de cielo") {
    ScrollView {
        VStack(alignment: .leading, spacing: Medidas.separacion) {
            Text("Historial").estiloTituloPagina()
            Text("4 viajes en los últimos 7 días").estiloSubtitulo()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Medidas.margen)
    }
    .fondoCielo()
}

#Preview("Cielo héroe sobre un mapa") {
    ZStack(alignment: .top) {
        Color(hex: 0xE8EEF2).ignoresSafeArea()
        CieloHeroe()
        Text("¿A dónde vas hoy?")
            .estiloTituloPagina()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Medidas.margen)
    }
}
