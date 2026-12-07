import SwiftUI

// MARK: - Tipografía
// Inter en cuatro pesos (Inter-Regular / Medium / SemiBold / Bold van en el paquete de la app
// y deben estar declarados en Info.plist › UIAppFonts). Todas crecen con el tamaño de texto del sistema.

/// Pesos de Inter incluidos en la app.
enum PesoInter: String {
    case regular = "Regular", medio = "Medium", seminegrita = "SemiBold", negrita = "Bold"
}

extension Font {
    /// Inter a un tamaño libre que escala con Dynamic Type. Úsalo solo si ningún estilo semántico sirve.
    static func inter(_ tamano: CGFloat, _ peso: PesoInter = .regular, relativa: Font.TextStyle = .body) -> Font {
        .custom("Inter-\(peso.rawValue)", size: tamano, relativeTo: relativa)
    }

    /// Título de pantalla: 30 medium. Va con tracking −1 (usa `.estiloTituloPagina()`).
    static let tituloPagina = inter(30, .medio, relativa: .largeTitle)
    /// Título de sección: 20 semibold, tracking −0.4 (`.estiloTituloSeccion()`).
    static let tituloSeccion = inter(20, .seminegrita, relativa: .title3)
    /// Título dentro de una hoja blanca: 18 medium, tracking −0.3 (`.estiloTituloHoja()`).
    static let tituloHoja = inter(18, .medio, relativa: .headline)
    /// Cifra protagonista: 32 medium, tracking −1 (`.estiloCifraGrande()`).
    static let cifraGrande = inter(32, .medio, relativa: .largeTitle)
    /// Cifra de tarjeta: 22 semibold, tracking −0.5 (`.estiloCifra()`).
    static let cifra = inter(22, .seminegrita, relativa: .title2)
    /// Texto normal: 16 regular.
    static let cuerpo = inter(16, .regular, relativa: .body)
    /// Título de fila y texto destacado: 16 semibold.
    static let cuerpoFuerte = inter(16, .seminegrita, relativa: .body)
    /// Texto secundario de las filas: 13 regular.
    static let detalle = inter(13, .regular, relativa: .footnote)
    /// Subtítulos, enlaces y notas con peso: 14 medium.
    static let detalleFuerte = inter(14, .medio, relativa: .subheadline)
    /// Etiquetas pequeñas: 12 medium.
    static let etiqueta = inter(12, .medio, relativa: .caption)
    /// Texto de los botones: 16 semibold.
    static let boton = inter(16, .seminegrita, relativa: .body)
    /// Texto de píldoras y botones pequeños: 14 semibold.
    static let pildora = inter(14, .seminegrita, relativa: .subheadline)
    /// Etiqueta de la barra de pestañas: 11 semibold.
    static let pestana = inter(11, .seminegrita, relativa: .caption2)
}

// MARK: - Estilos de texto completos (fuente + tracking + color)

extension View {
    /// Título de pantalla: 30 medium, tracking −1, tinta. Marca el texto como encabezado para VoiceOver.
    func estiloTituloPagina(color: Color = Paleta.tinta) -> some View {
        font(.tituloPagina).tracking(-1).foregroundStyle(color).accessibilityAddTraits(.isHeader)
    }

    /// Título de sección: 20 semibold, tracking −0.4, tinta. Marca el texto como encabezado.
    func estiloTituloSeccion(color: Color = Paleta.tinta) -> some View {
        font(.tituloSeccion).tracking(-0.4).foregroundStyle(color).accessibilityAddTraits(.isHeader)
    }

    /// Título de hoja: 18 medium, tracking −0.3, tinta.
    func estiloTituloHoja(color: Color = Paleta.tinta) -> some View {
        font(.tituloHoja).tracking(-0.3).foregroundStyle(color)
    }

    /// Cifra protagonista: 32 medium, tracking −1, dígitos de ancho fijo.
    func estiloCifraGrande(color: Color = Paleta.tinta) -> some View {
        font(.cifraGrande).tracking(-1).monospacedDigit().foregroundStyle(color)
    }

    /// Cifra de tarjeta: 22 semibold, tracking −0.5, dígitos de ancho fijo.
    func estiloCifra(color: Color = Paleta.tinta) -> some View {
        font(.cifra).tracking(-0.5).monospacedDigit().foregroundStyle(color)
    }

    /// Subtítulo de pantalla: 14 medium en color `sub`.
    func estiloSubtitulo(color: Color = Paleta.sub) -> some View {
        font(.detalleFuerte).foregroundStyle(color)
    }

    /// Texto secundario: 13 regular en color apagado.
    func estiloDetalle(color: Color = Paleta.apagado) -> some View {
        font(.detalle).foregroundStyle(color)
    }
}

#Preview("Tipografía") {
    ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bienvenido, Enger").estiloTituloPagina()
            Text("Tu resumen de hoy").estiloSubtitulo()
            Text("Esta semana").estiloTituloSeccion()
            Text("Propósito del viaje").estiloTituloHoja()
            Text("$1,248.50").estiloCifraGrande()
            Text("49.4 mi").estiloCifra()
            Text("Texto de cuerpo").font(.cuerpo)
            Text("Cuerpo fuerte").font(.cuerpoFuerte)
            Text("Hoy, 8:15 AM · 24 min").estiloDetalle()
            Text("Etiqueta").font(.etiqueta)
            Text("Iniciar recorrido").font(.boton)
            Text("Historial").font(.pestana)
        }
        .foregroundStyle(Paleta.tinta)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }
    .background(Paleta.fondo)
}
