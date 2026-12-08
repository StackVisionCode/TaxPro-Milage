import SwiftUI

// MARK: - Vidrio
// Superficie translúcida del sistema v2: relleno blanco translúcido + filo blanco.

extension View {
    /// Pone detrás de la vista una superficie de vidrio con la forma dada.
    ///
    /// ```swift
    /// Text("GPS activo").padding(.horizontal, 16).frame(minHeight: 40).vidrio(Capsule())
    /// ```
    /// - Parameters:
    ///   - forma: forma de la superficie (`Capsule()`, `Circle()`, `RoundedRectangle(...)`).
    ///   - relleno: cuánto blanco lleva la superficie (0.72 por defecto: blanco, no gris, sobre el cielo).
    ///   - filo: opacidad de la línea blanca de 1 pt del borde.
    ///   - sombra: añade la sombra suave azulada de las tarjetas de vidrio.
    func vidrio<Forma: InsettableShape>(
        _ forma: Forma,
        relleno: Double = 0.72,
        filo: Double = 0.8,
        sombra: Bool = false
    ) -> some View {
        background {
            // Sin desenfoque en vivo: con este blanco casi no se notaba y frenaba las transiciones
            forma.fill(Color.white.opacity(relleno + (1 - relleno) * 0.45))
            .shadow(color: sombra ? Paleta.sombra : .clear, radius: 20, x: 0, y: 16)
        }
        .overlay {
            forma.strokeBorder(Color.white.opacity(filo), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    /// Vidrio para fondos azules u oscuros (acceso, llamadas): blanco al 20 % con filo blanco al 30 %, sin desenfoque.
    func vidrioSobreAzul<Forma: InsettableShape>(
        _ forma: Forma,
        relleno: Double = 0.2,
        filo: Double = 0.3
    ) -> some View {
        background { forma.fill(Color.white.opacity(relleno)) }
            .overlay {
                forma.strokeBorder(Color.white.opacity(filo), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

#Preview("Vidrio") {
    VStack(spacing: 16) {
        Text("GPS activo")
            .font(.pildora)
            .foregroundStyle(Paleta.tinta)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .vidrio(Capsule())
        Text("Tarjeta con sombra")
            .font(.cuerpoFuerte)
            .foregroundStyle(Paleta.tinta)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .vidrio(RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous), filo: 0.75, sombra: true)
        Text("Sobre azul")
            .font(.boton)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .vidrioSobreAzul(Capsule())
            .padding(16)
            .background(Paleta.accesoFondo, in: RoundedRectangle(cornerRadius: 24))
    }
    .padding(20)
    .frame(maxHeight: .infinity)
    .fondoCielo()
}
