import SwiftUI

// MARK: - Colores
// Salen de src/theme/v2.scss (sistema "glass / cielo"). La app es solo de modo claro.

extension Color {
    /// Crea un color a partir de un hexadecimal RGB, por ejemplo `Color(hex: 0x1466FF)`.
    init(hex: UInt32, opacidad: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacidad
        )
    }
}

/// Paleta de Taxoffix Mileage. Usa siempre estos nombres, nunca hexadecimales sueltos en las pantallas.
enum Paleta {
    // Superficies
    /// Gris del lienzo (#F4F5F7).
    static let fondo = Color(hex: 0xF4F5F7)
    /// Blanco de tarjetas, hojas y campos.
    static let tarjeta = Color.white
    /// Línea fina entre filas (#ECEEF2).
    static let linea = Color(hex: 0xECEEF2)

    // Texto
    /// Texto principal (#111318).
    static let tinta = Color(hex: 0x111318)
    /// Texto secundario y marcadores (#6B7280).
    static let apagado = Color(hex: 0x6B7280)
    /// Subtítulos sobre el cielo (#3B4A5A).
    static let sub = Color(hex: 0x3B4A5A)

    // Marca y estados
    /// Azul de marca (#1466FF): todo lo que se toca.
    static let primario = Color(hex: 0x1466FF)
    /// Azul de marca al 12 %, para fondos suaves.
    /// Azul casi blanco de iconos e insignias neutras (en lugar de gris).
    static let azulNeutro = Color(hex: 0xEDF3FF)
    static let primarioSuave = Color(hex: 0x1466FF, opacidad: 0.12)
    /// Azul claro del degradado de mosaicos (#4AA9FF).
    static let primarioClaro = Color(hex: 0x4AA9FF)
    static let verde = Color(hex: 0x15803D)
    static let rojo = Color(hex: 0xDC2626)
    /// Verde vivo del punto "GPS activo" (#22C55E).
    static let verdeVivo = Color(hex: 0x22C55E)

    // Cielo
    static let cieloArriba = Color(hex: 0xB9D6EE)
    static let cieloMedio = Color(hex: 0xDDEAF4)

    // Pasteles (fondo / tinta)
    static let menta = Color(hex: 0xD9F2EC)
    static let mentaTinta = Color(hex: 0x0B4F3C)
    static let lila = Color(hex: 0xEBDDF9)
    static let lilaTinta = Color(hex: 0x4A2578)
    static let cielo = Color(hex: 0xDCEBFF)
    static let cieloTinta = Color(hex: 0x143A8A)
    static let mantequilla = Color(hex: 0xFBF0C9)
    static let mantequillaTinta = Color(hex: 0x8A6A00)
    static let rosa = Color(hex: 0xFDE2E2)
    static let rosaTinta = Color(hex: 0xB42318)

    // Detalles
    /// Pestaña inactiva (#7C828E).
    static let pestanaInactiva = Color(hex: 0x7C828E)
    /// Flecha de las filas y símbolo de los estados vacíos (#C9CDD6).
    static let flecha = Color(hex: 0xC9CDD6)
    /// Agarre de la hoja y pista del interruptor (#DFE2E8).
    static let agarre = Color(hex: 0xDFE2E8)
    /// Bloque de carga (#E9EBEF).
    static let esqueleto = Color(hex: 0xE9EBEF)
    /// Sombra azulada de las tarjetas de vidrio.
    static let sombra = Color(hex: 0x1E3A5F, opacidad: 0.12)

    // Cargador infinito
    static let cargadorTrazo = Color(hex: 0x057BC1)
    static let cargadorCabeza = Color(hex: 0x4DD8FF)

    // Pantalla de acceso (blanco que se funde en azul)
    static let accesoClaro = Color(hex: 0x7CC8FF)
    static let accesoMedio = Color(hex: 0x2494F5)
    static let accesoFondo = Color(hex: 0x1257E6)

    // Pantallas de llamada
    static let llamadaAzulArriba = Color(hex: 0x12B8FF)
    static let llamadaOscuro = Color(hex: 0x111318)
}

/// Parejas pastel (fondo + tinta) para insignias, mosaicos y tarjetas de cifras.
enum TonoPastel: String, CaseIterable, Hashable {
    case cielo, menta, lila, mantequilla, rosa, neutro

    /// Color de fondo del tono.
    var fondo: Color {
        switch self {
        case .cielo: return Paleta.cielo
        case .menta: return Paleta.menta
        case .lila: return Paleta.lila
        case .mantequilla: return Paleta.mantequilla
        case .rosa: return Paleta.rosa
        case .neutro: return Paleta.azulNeutro
        }
    }

    /// Color del texto sobre `fondo` (contraste AA).
    var tinta: Color {
        switch self {
        case .cielo: return Paleta.cieloTinta
        case .menta: return Paleta.mentaTinta
        case .lila: return Paleta.lilaTinta
        case .mantequilla: return Paleta.mantequillaTinta
        case .rosa: return Paleta.rosaTinta
        case .neutro: return Paleta.tinta
        }
    }

    /// Color del símbolo o las iniciales dentro de un mosaico: algo más vivo que `tinta`.
    var tintaMosaico: Color {
        switch self {
        case .cielo: return Color(hex: 0x1D4FB8)
        case .menta: return Color(hex: 0x0F7A5C)
        case .lila: return Color(hex: 0x6B3FA0)
        default: return tinta
        }
    }
}

#Preview("Paleta") {
    ScrollView {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(TonoPastel.allCases, id: \.self) { tono in
                Text(tono.rawValue.capitalized)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(tono.tinta)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(tono.fondo, in: RoundedRectangle(cornerRadius: 16))
            }
            HStack {
                ForEach([Paleta.tinta, Paleta.sub, Paleta.apagado, Paleta.primario, Paleta.verde, Paleta.rojo], id: \.self) { color in
                    Circle().fill(color).frame(width: 36, height: 36)
                }
            }
        }
        .padding(20)
    }
    .background(Color.white)
}
