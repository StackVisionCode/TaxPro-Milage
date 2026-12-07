import SwiftUI

// MARK: - Lema animado del acceso
// Misma mecánica que src/app/pages/login: las palabras recorren las filas
// entra (bajo la vista) → abajo → centro → arriba → sale (sobre la vista), una fila por segundo.

/// Pila animada de palabras del acceso ("Registra", "Deduce", "Ahorra").
///
/// Se ven tres filas: la de arriba en tinta al 10 %, la del centro en tinta junto a un mosaico azul
/// con la flecha de ubicación, y la de abajo en blanco al 60 %. Cada segundo todas suben una fila
/// con una transición de 0.7 s; las palabras entran desde abajo apareciendo y salen por arriba
/// desvaneciéndose. Con "Reducir movimiento" queda quieta.
///
/// ```swift
/// LemaAnimado()
///     .padding(.leading, 40)
///     .padding(.top, 48)
/// ```
/// Es decorativa (VoiceOver la ignora) y su tamaño no sigue a Dynamic Type. Va sobre `FondoAcceso`:
/// la fila de abajo necesita el azul detrás para leerse.
struct LemaAnimado: View {
    private let palabras: [String]
    private let tamano: CGFloat
    private let separacion: CGFloat
    private let intervalo: Double

    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    @State private var paso = 0

    /// - Parameters:
    ///   - palabras: palabras del lema, en orden de arriba abajo.
    ///   - tamano: tamaño de la letra (42 en pantallas normales, 28–36 en pequeñas).
    ///   - separacion: espacio entre filas.
    ///   - intervalo: segundos entre un paso y el siguiente.
    init(
        palabras: [String] = ["Registra", "Deduce", "Ahorra"],
        tamano: CGFloat = 42,
        separacion: CGFloat = 15,
        intervalo: Double = 1
    ) {
        self.palabras = palabras
        self.tamano = tamano
        self.separacion = separacion
        self.intervalo = intervalo
    }

    /// Alto de una fila: interlineado 1.2 + separación.
    private var fila: CGFloat { 1.2 * tamano + separacion }
    /// Alto total del lema (tres filas). Útil para calcular dónde empieza el azul de `FondoAcceso`.
    var alto: CGFloat { 3 * fila }
    /// Sangría de la palabra central: mosaico de 40 + 12 de separación.
    private let sangria: CGFloat = 52

    /// Las palabras repetidas hasta tener al menos seis elementos, para que siempre haya
    /// uno esperando fuera de la vista y ninguna palabra salte.
    private var elementos: [String] {
        guard !palabras.isEmpty else { return [] }
        var lista = palabras
        while lista.count < 6 { lista += palabras }
        return lista
    }

    private enum Puesto {
        case arriba, centro, abajo, entra, sale
    }

    private func puesto(_ indice: Int, de total: Int) -> Puesto {
        let hueco = ((indice - paso) % total + total) % total
        switch hueco {
        case 0: return .arriba
        case 1: return .centro
        case 2: return .abajo
        case total - 1: return .sale
        default: return .entra
        }
    }

    var body: some View {
        let lista = elementos
        ZStack(alignment: .topLeading) {
            mosaico(simbolo: lista.isEmpty ? "location.fill" : Self.simbolo(de: lista[(paso + 1) % lista.count]))
                .offset(y: fila + (1.2 * tamano - 40) / 2)
            ForEach(Array(lista.enumerated()), id: \.offset) { indice, palabra in
                let lugar = puesto(indice, de: lista.count)
                Text(palabra)
                    .font(.custom("Inter-SemiBold", fixedSize: tamano))
                    .tracking(-1)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: 1.2 * tamano)
                    .foregroundStyle(color(lugar))
                    .opacity(lugar == .entra || lugar == .sale ? 0 : 1)
                    .offset(x: lugar == .centro ? sangria : 0, y: desplazamiento(lugar))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: alto, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: reducirMovimiento) {
            guard !reducirMovimiento, intervalo > 0, !lista.isEmpty else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(intervalo * 1_000_000_000))
                if Task.isCancelled { break }
                withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.7)) {
                    paso += 1
                }
            }
        }
    }

    private func desplazamiento(_ lugar: Puesto) -> CGFloat {
        switch lugar {
        case .sale: return -0.9 * fila
        case .arriba: return 0
        case .centro: return fila
        case .abajo: return 2 * fila
        case .entra: return 2.9 * fila
        }
    }

    private func color(_ lugar: Puesto) -> Color {
        switch lugar {
        case .sale, .arriba: return Paleta.tinta.opacity(0.1)
        case .centro: return Paleta.tinta
        case .abajo, .entra: return Color.white.opacity(0.6)
        }
    }

    /// Icono del mosaico según la palabra que está en el centro: cambia con ella.
    private static func simbolo(de palabra: String) -> String {
        switch palabra {
        case "Registra": return "location.fill"
        case "Deduce": return "percent"
        case "Ahorra": return "dollarsign"
        default: return "location.fill"
        }
    }

    private func mosaico(simbolo: String) -> some View {
        Image(systemName: simbolo)
            .font(.system(size: 18, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(
                LinearGradient(colors: [Paleta.primarioClaro, Paleta.primario], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .shadow(color: Paleta.primario.opacity(0.28), radius: 9, x: 0, y: 8)
    }
}

// MARK: - Fondo del acceso

/// Fondo de la pantalla de acceso: blanco arriba que se funde en azul (#7CC8FF → #2494F5 → #1257E6).
///
/// ```swift
/// ZStack(alignment: .top) {
///     FondoAcceso(inicioAzul: 160)
///     VStack(alignment: .leading) { LemaAnimado().padding(.leading, 40); ... }
/// }
/// ```
struct FondoAcceso: View {
    private let inicioAzul: CGFloat
    private let tamanoLema: CGFloat

    /// - Parameters:
    ///   - inicioAzul: distancia en puntos desde el borde superior de la pantalla hasta donde el blanco
    ///     empieza a teñirse; debe caer justo encima de la tercera fila del lema.
    ///   - tamanoLema: tamaño de letra del `LemaAnimado`; marca lo rápido que llega el azul.
    init(inicioAzul: CGFloat = 190, tamanoLema: CGFloat = 42) {
        self.inicioAzul = inicioAzul
        self.tamanoLema = tamanoLema
    }

    var body: some View {
        GeometryReader { geo in
            let alto = max(geo.size.height, 1)
            let p1 = min(inicioAzul / alto, 0.97)
            let p2 = min((inicioAzul + 1.8 * tamanoLema) / alto, 0.98)
            let p3 = min((inicioAzul + 4.4 * tamanoLema) / alto, 0.99)
            LinearGradient(
                stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: p1),
                    .init(color: Paleta.accesoClaro, location: p2),
                    .init(color: Paleta.accesoMedio, location: p3),
                    .init(color: Paleta.accesoFondo, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#Preview("Lema animado") {
    ZStack(alignment: .top) {
        FondoAcceso(inicioAzul: 215)
        VStack(alignment: .leading, spacing: 0) {
            LemaAnimado()
                .padding(.leading, 40)
                .padding(.top, 48)
            Spacer()
            VStack(spacing: 12) {
                BotonPrimario("Iniciar sesión", simbolo: "arrow.right.to.line", variante: .fantasma) {}
                BotonPrimario("Usar Face ID", simbolo: "faceid", variante: .sobreAzul) {}
            }
            .padding(24)
        }
    }
}
