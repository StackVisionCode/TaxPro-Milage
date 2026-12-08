import SwiftUI

// MARK: - Medidas
// Espaciados, radios y altos del sistema v2. Los altos son mínimos: el texto puede crecer con Dynamic Type.

enum Medidas {
    // Espaciado
    /// Margen lateral de las pantallas.
    static let margen: CGFloat = 20
    /// Separación entre secciones de una pantalla.
    static let separacion: CGFloat = 20
    /// Separación entre el título de una sección y su contenido.
    static let separacionSeccion: CGFloat = 10
    /// Separación entre tarjetas o botones hermanos.
    static let separacionCorta: CGFloat = 8
    /// Relleno interior de las tarjetas blancas.
    static let rellenoTarjeta: CGFloat = 16
    /// Relleno interior de las tarjetas de vidrio.
    static let rellenoVidrio: CGFloat = 20
    /// Sangría de títulos respecto al borde de las tarjetas.
    static let sangriaTitulo: CGFloat = 4

    // Radios
    static let radioTarjeta: CGFloat = 24
    static let radioVidrio: CGFloat = 28
    static let radioHoja: CGFloat = 32
    static let radioCampo: CGFloat = 20
    static let radioMosaico: CGFloat = 14
    static let radioAviso: CGFloat = 16
    static let radioInsignia: CGFloat = 12

    // Altos y tamaños
    /// Mínimo de Apple para un área táctil.
    static let tactil: CGFloat = 44
    static let altoBoton: CGFloat = 56
    static let altoBotonPequeno: CGFloat = 50
    static let altoChip: CGFloat = 40
    static let altoCampo: CGFloat = 56
    static let altoCampoSobreAzul: CGFloat = 54
    static let altoBusqueda: CGFloat = 48
    static let altoBarraPestanas: CGFloat = 62
    static let ladoMosaico: CGFloat = 44
    static let ladoMosaicoAjuste: CGFloat = 40

    /// Tamaño del infinito 3D en la esquina de una tarjeta de vidrio.
    static let infinitoTarjeta = CGSize(width: 48, height: 24)
}
