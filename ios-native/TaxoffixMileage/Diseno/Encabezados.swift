import SwiftUI

// MARK: - Encabezado de página

/// Título grande y fino de la pantalla, con subtítulo y un hueco a la derecha para un botón de vidrio.
///
/// ```swift
/// EncabezadoPagina("Historial", subtitulo: "4 viajes en los últimos 7 días") {
///     BotonVidrio(simbolo: "slider.horizontal.3", etiqueta: "Filtros") { abrirFiltros() }
/// }
/// EncabezadoPagina("Bienvenido, Enger", subtitulo: "Tu resumen de hoy", subtituloArriba: true)
/// ```
/// No lleva margen lateral: va dentro del contenedor de la pantalla, que ya aplica `Medidas.margen`.
struct EncabezadoPagina<Final: View>: View {
    private let titulo: String
    private let subtitulo: String?
    private let subtituloArriba: Bool
    private let final: Final

    /// - Parameters:
    ///   - titulo: título de la pantalla (30 medium, tracking −1).
    ///   - subtitulo: línea de apoyo (14 medium, color `sub`).
    ///   - subtituloArriba: coloca el subtítulo encima del título (saludo del inicio).
    ///   - final: vista a la derecha, normalmente un `BotonVidrio`.
    init(
        _ titulo: String,
        subtitulo: String? = nil,
        subtituloArriba: Bool = false,
        @ViewBuilder final: () -> Final
    ) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.subtituloArriba = subtituloArriba
        self.final = final()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: subtituloArriba ? 2 : 4) {
                if subtituloArriba, let subtitulo { Text(subtitulo).estiloSubtitulo() }
                Text(titulo).estiloTituloPagina()
                if !subtituloArriba, let subtitulo { Text(subtitulo).estiloSubtitulo() }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            final
        }
        .padding(.horizontal, Medidas.sangriaTitulo)
    }
}

extension EncabezadoPagina where Final == EmptyView {
    /// Encabezado sin nada a la derecha.
    init(_ titulo: String, subtitulo: String? = nil, subtituloArriba: Bool = false) {
        self.init(titulo, subtitulo: subtitulo, subtituloArriba: subtituloArriba) { EmptyView() }
    }
}

// MARK: - Encabezado de sección

/// Título de sección (20 semibold) con una acción de texto opcional a la derecha.
///
/// ```swift
/// EncabezadoSeccion("Esta semana")
/// EncabezadoSeccion("Vehículos", tituloAccion: "Agregar", simboloAccion: "plus") { agregarVehiculo() }
/// ```
struct EncabezadoSeccion: View {
    private let titulo: String
    private let tituloAccion: String?
    private let simboloAccion: String?
    private let accion: (() -> Void)?

    /// - Parameters:
    ///   - titulo: título de la sección.
    ///   - tituloAccion: texto del enlace de la derecha ("Ver todo", "Agregar").
    ///   - simboloAccion: SF Symbol delante del texto del enlace.
    ///   - accion: qué hacer al tocar el enlace. Sin `tituloAccion` no se muestra nada.
    init(
        _ titulo: String,
        tituloAccion: String? = nil,
        simboloAccion: String? = nil,
        accion: (() -> Void)? = nil
    ) {
        self.titulo = titulo
        self.tituloAccion = tituloAccion
        self.simboloAccion = simboloAccion
        self.accion = accion
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(titulo)
                .estiloTituloSeccion()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let tituloAccion, let accion {
                Button(action: accion) {
                    HStack(spacing: 4) {
                        if let simboloAccion {
                            Image(systemName: simboloAccion)
                                .font(.system(size: 12, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        Text(tituloAccion)
                    }
                    .font(.pildora)
                    .foregroundStyle(Paleta.apagado)
                    .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                // El área táctil de 44 pt no debe separar el título de su contenido.
                .padding(.vertical, -10)
            }
        }
        .padding(.horizontal, Medidas.sangriaTitulo)
    }
}

#Preview("Encabezados") {
    ScrollView {
        VStack(alignment: .leading, spacing: Medidas.separacion) {
            EncabezadoPagina("Historial", subtitulo: "4 viajes en los últimos 7 días") {
                BotonVidrio(simbolo: "slider.horizontal.3", etiqueta: "Filtros") {}
            }
            EncabezadoPagina("Bienvenido, Enger", subtitulo: "Tu resumen de hoy", subtituloArriba: true)
            VStack(spacing: Medidas.separacionSeccion) {
                EncabezadoSeccion("Vehículos", tituloAccion: "Agregar", simboloAccion: "plus") {}
                Tarjeta { Text("KLM-4821").font(.cuerpoFuerte).foregroundStyle(Paleta.tinta) }
            }
            EncabezadoSeccion("Esta semana")
        }
        .padding(Medidas.margen)
    }
    .fondoCielo()
}
