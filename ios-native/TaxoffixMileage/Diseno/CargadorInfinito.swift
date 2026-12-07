import SwiftUI

// MARK: - Cargador infinito
// El mismo trazo y los mismos tiempos que src/app/shared/infinity-loader.component.ts:
// lienzo 64×32, grosor 3, tres capas (base 18 %, estela 26 % del trazo, cabeza brillante 8 %),
// una vuelta cada 1.6 s con la curva (0.45, 0, 0.35, 1).

/// El símbolo de infinito de Taxoffix como `Shape`. Se ajusta al rectángulo manteniendo la proporción 2:1.
struct FormaInfinito: Shape {
    func path(in rect: CGRect) -> Path {
        let escala = min(rect.width / 64, rect.height / 32)
        let dx = rect.midX - 32 * escala
        let dy = rect.midY - 16 * escala
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: dx + x * escala, y: dy + y * escala)
        }
        var trazo = Path()
        trazo.move(to: p(32, 16))
        trazo.addCurve(to: p(10, 4), control1: p(24, 4), control2: p(14, 4))
        trazo.addCurve(to: p(2, 16), control1: p(5, 4), control2: p(2, 9))
        trazo.addCurve(to: p(10, 28), control1: p(2, 23), control2: p(5, 28))
        trazo.addCurve(to: p(32, 16), control1: p(14, 28), control2: p(24, 28))
        trazo.addCurve(to: p(54, 4), control1: p(40, 4), control2: p(50, 4))
        trazo.addCurve(to: p(62, 16), control1: p(59, 4), control2: p(62, 9))
        trazo.addCurve(to: p(54, 28), control1: p(62, 23), control2: p(59, 28))
        trazo.addCurve(to: p(32, 16), control1: p(50, 28), control2: p(40, 28))
        trazo.closeSubpath()
        return trazo
    }
}

/// Un tramo del infinito que avanza por el trazo. `avance` va de 0 a 1 y da la vuelta sin cortes.
private struct TramoInfinito: Shape {
    /// Posición del inicio del tramo, en fracción del trazo.
    var avance: Double
    /// Largo del tramo, en fracción del trazo.
    var largo: Double

    var animatableData: Double {
        get { avance }
        set { avance = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let completo = FormaInfinito().path(in: rect)
        let inicio = avance - avance.rounded(.down)
        let fin = inicio + largo
        if fin <= 1 {
            return completo.trimmedPath(from: inicio, to: fin)
        }
        var tramo = completo.trimmedPath(from: inicio, to: 1)
        tramo.addPath(completo.trimmedPath(from: 0, to: fin - 1))
        return tramo
    }
}

/// Indicador de carga de Taxoffix: un infinito con una estela que lo recorre.
///
/// ```swift
/// CargadorInfinito()                         // 72 pt, a color
/// CargadorInfinito(tamano: 32)               // para botones y filas
/// CargadorInfinito(tamano: 32, claro: true)  // blanco, sobre azul u oscuro
/// ```
/// Con "Reducir movimiento" activado se muestra quieto.
struct CargadorInfinito: View {
    private let tamano: CGFloat
    private let claro: Bool
    private let etiqueta: String

    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    @State private var avance: Double = 0

    /// - Parameters:
    ///   - tamano: ancho en puntos; el alto es la mitad.
    ///   - claro: variante blanca para fondos azules u oscuros.
    ///   - etiqueta: texto que lee VoiceOver.
    init(tamano: CGFloat = 72, claro: Bool = false, etiqueta: String = "Cargando") {
        self.tamano = tamano
        self.claro = claro
        self.etiqueta = etiqueta
    }

    private var escala: CGFloat { tamano / 64 }
    private var trazo: StrokeStyle {
        StrokeStyle(lineWidth: 3 * escala, lineCap: .round, lineJoin: .round)
    }
    private var colorBase: Color { claro ? .white : Paleta.cargadorTrazo }
    private var colorCabeza: Color { claro ? .white : Paleta.cargadorCabeza }

    var body: some View {
        ZStack {
            FormaInfinito()
                .stroke(colorBase, style: trazo)
                .opacity(claro ? 0.28 : 0.18)
            if reducirMovimiento {
                FormaInfinito()
                    .stroke(colorCabeza, style: trazo)
                    .opacity(0.7)
            } else {
                TramoInfinito(avance: avance, largo: 0.26)
                    .stroke(colorBase, style: trazo)
                    .opacity(claro ? 0.6 : 0.55)
                TramoInfinito(avance: avance, largo: 0.08)
                    .stroke(colorCabeza, style: trazo)
                    .shadow(color: colorCabeza.opacity(claro ? 0.8 : 0.95), radius: 3 * escala)
            }
        }
        .frame(width: tamano, height: tamano / 2)
        .onAppear(perform: arrancar)
        .onChange(of: reducirMovimiento) { _, _ in arrancar() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etiqueta)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func arrancar() {
        // Reinicia sin animación y lanza la vuelta continua.
        var sinAnimacion = Transaction()
        sinAnimacion.disablesAnimations = true
        withTransaction(sinAnimacion) { avance = 0 }
        guard !reducirMovimiento else { return }
        withAnimation(.timingCurve(0.45, 0, 0.35, 1, duration: 1.6).repeatForever(autoreverses: false)) {
            avance = 1
        }
    }
}

/// Pantalla de espera a toda página: el cargador centrado con un texto debajo (como el splash).
struct PantallaCarga: View {
    private let mensaje: String

    init(_ mensaje: String = "Cargando…") {
        self.mensaje = mensaje
    }

    var body: some View {
        VStack(spacing: 14) {
            CargadorInfinito(etiqueta: mensaje)
            Text(mensaje)
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.tarjeta.ignoresSafeArea())
    }
}

#Preview("Cargador infinito") {
    VStack(spacing: 28) {
        CargadorInfinito()
        CargadorInfinito(tamano: 32)
        CargadorInfinito(tamano: 120)
        VStack(spacing: 20) {
            CargadorInfinito(claro: true)
            CargadorInfinito(tamano: 32, claro: true)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Paleta.primario, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta))
    }
    .padding(20)
}

#Preview("Pantalla de carga") {
    PantallaCarga()
}
