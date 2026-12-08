import SwiftUI

/// Armazón de las pantallas de acceso: el lema animado arriba, sobre blanco, y el contenido abajo, sobre azul.
///
/// Todo se desplaza junto, también el degradado (como en la app híbrida): así el contenido queda siempre
/// sobre azul aunque el teclado o una pantalla pequeña obliguen a desplazar.
struct LienzoAcceso<Contenido: View>: View {
    private let contenido: Contenido
    /// Alto disponible sin teclado: evita que el contenido salte cuando el teclado encoge la pantalla.
    @State private var altoEstable: CGFloat = 0

    init(@ViewBuilder contenido: () -> Contenido) {
        self.contenido = contenido()
    }

    var body: some View {
        GeometryReader { geo in
            let alto = max(altoEstable, geo.size.height)
            let lema = MedidasLema(altoPantalla: alto + geo.safeAreaInsets.top)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    LemaAnimado(tamano: lema.tamano, separacion: lema.separacion)
                        .padding(.leading, 40)
                        .padding(.trailing, 24)
                        .padding(.top, lema.margenSuperior)
                    // Franja de transición libre antes del bloque sobre azul
                    Spacer(minLength: 2.2 * lema.tamano)
                    VStack(alignment: .leading, spacing: 16) {
                        contenido
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, minHeight: alto, alignment: .top)
                .background { DegradadoAcceso(inicioAzul: lema.inicioAzul, tamanoLema: lema.tamano) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: geo.size.height, initial: true) { _, nuevo in
                if nuevo > altoEstable { altoEstable = nuevo }
            }
        }
        .background {
            // Detrás del contenido: empalma con los extremos del degradado bajo la barra de estado,
            // bajo el indicador de inicio y en el rebote
            VStack(spacing: 0) {
                Color.white
                Paleta.accesoFondo
            }
            .ignoresSafeArea()
        }
    }
}

/// Tamaños del lema según el alto de la pantalla (los mismos `clamp` de `login.page.scss`).
private struct MedidasLema {
    let tamano: CGFloat
    let separacion: CGFloat
    let margenSuperior: CGFloat

    init(altoPantalla: CGFloat) {
        tamano = min(max(0.05 * altoPantalla, 28), 42).rounded()
        separacion = min(max(0.018 * altoPantalla, 4), 15).rounded()
        margenSuperior = min(max(0.055 * altoPantalla, 16), 48).rounded()
    }

    /// Donde el blanco empieza a teñirse: justo encima de la tercera fila del lema.
    var inicioAzul: CGFloat { margenSuperior + 2.1 * tamano + 2 * separacion }
}

/// El degradado de `FondoAcceso` como fondo del contenido desplazable. `FondoAcceso` está pensado para ir fijo
/// a pantalla completa (ignora las áreas seguras); aquí las paradas se miden desde el borde del contenido.
private struct DegradadoAcceso: View {
    let inicioAzul: CGFloat
    let tamanoLema: CGFloat

    var body: some View {
        GeometryReader { geo in
            let alto = max(geo.size.height, 1)
            LinearGradient(
                stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: min(inicioAzul / alto, 0.97)),
                    .init(color: Paleta.accesoClaro, location: min((inicioAzul + 1.8 * tamanoLema) / alto, 0.98)),
                    .init(color: Paleta.accesoMedio, location: min((inicioAzul + 4.4 * tamanoLema) / alto, 0.99)),
                    .init(color: Paleta.accesoFondo, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Piezas compartidas

/// Logo blanco de Taxoffix, sin placa.
struct LogoAcceso: View {
    var body: some View {
        Image("taxoffix-logo-reversed")
            .resizable()
            .scaledToFit()
            .frame(width: 150)
            .accessibilityLabel("Taxoffix")
    }
}

/// Título y subtítulo sobre azul.
struct TitularAcceso: View {
    let titulo: String
    let subtitulo: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo)
                .font(.inter(28, .seminegrita, relativa: .title))
                .tracking(-0.6)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(subtitulo)
                .font(.detalleFuerte)
                .foregroundStyle(.white.opacity(0.9))
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Versión de la app, al pie.
struct TextoVersion: View {
    private var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    var body: some View {
        Text("v\(version)")
            .font(.etiqueta)
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .accessibilityLabel("Versión \(version)")
    }
}
