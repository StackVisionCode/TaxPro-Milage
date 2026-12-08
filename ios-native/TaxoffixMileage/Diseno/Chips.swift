import SwiftUI

// MARK: - Chips de filtro

/// Píldora de filtro de 40 pt. Seleccionada: azul de marca con texto blanco; si no, blanca con texto apagado.
///
/// ```swift
/// Chip("7 días", seleccionado: periodo == .semana) { periodo = .semana }
/// ```
struct Chip: View {
    private let titulo: String
    private let simbolo: String?
    private let seleccionado: Bool
    private let accion: () -> Void

    /// - Parameters:
    ///   - titulo: texto del chip.
    ///   - simbolo: SF Symbol opcional delante del texto.
    ///   - seleccionado: pinta el chip como activo.
    init(_ titulo: String, simbolo: String? = nil, seleccionado: Bool, accion: @escaping () -> Void) {
        self.titulo = titulo
        self.simbolo = simbolo
        self.seleccionado = seleccionado
        self.accion = accion
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                if let simbolo {
                    Image(systemName: simbolo)
                        .font(.system(size: 14, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(titulo).lineLimit(1)
            }
            .font(.pildora)
            .foregroundStyle(seleccionado ? Color.white : Paleta.apagado)
            .padding(.horizontal, 16)
            .frame(minHeight: Medidas.altoChip)
            .background(seleccionado ? Paleta.primario : Paleta.tarjeta, in: Capsule())
            // Área táctil de 44 pt sin cambiar el alto visual.
            .padding(.vertical, (Medidas.tactil - Medidas.altoChip) / 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityAddTraits(seleccionado ? .isSelected : [])
    }
}

/// Fila de chips con desplazamiento horizontal, ligada a una selección.
///
/// ```swift
/// enum Periodo: String, CaseIterable { case hoy = "Hoy", semana = "7 días", mes = "Este mes", todo = "Todo" }
/// @State private var periodo = Periodo.semana
///
/// FilaDeChips(Periodo.allCases, seleccion: $periodo) { $0.rawValue }
/// ```
/// La fila sangra hasta los bordes de la pantalla: colócala sin relleno lateral y ella aplica `margen`.
struct FilaDeChips<Valor: Hashable>: View {
    private let opciones: [Valor]
    @Binding private var seleccion: Valor
    private let margen: CGFloat
    private let titulo: (Valor) -> String
    private let simbolo: (Valor) -> String?

    /// - Parameters:
    ///   - opciones: valores en el orden en que se muestran.
    ///   - seleccion: valor activo.
    ///   - margen: relleno lateral dentro del desplazamiento (por defecto el margen de pantalla).
    ///   - simbolo: SF Symbol opcional para cada valor.
    ///   - titulo: texto de cada valor.
    init(
        _ opciones: [Valor],
        seleccion: Binding<Valor>,
        margen: CGFloat = Medidas.margen,
        simbolo: @escaping (Valor) -> String? = { _ in nil },
        titulo: @escaping (Valor) -> String
    ) {
        self.opciones = opciones
        self._seleccion = seleccion
        self.margen = margen
        self.simbolo = simbolo
        self.titulo = titulo
    }

    var body: some View {
        ScrollViewReader { lector in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Medidas.separacionCorta) {
                    ForEach(opciones, id: \.self) { opcion in
                        Chip(titulo(opcion), simbolo: simbolo(opcion), seleccionado: opcion == seleccion) {
                            withAnimation(.easeOut(duration: 0.2)) { seleccion = opcion }
                        }
                        .id(opcion)
                    }
                }
                .padding(.horizontal, margen)
            }
            .onChange(of: seleccion) { _, nueva in
                withAnimation(.easeOut(duration: 0.2)) { lector.scrollTo(nueva, anchor: .center) }
            }
        }
    }
}

// MARK: - Insignia

/// Etiqueta pastel pequeña (estado de un viaje, "Activo", "Pendiente").
///
/// ```swift
/// Insignia("Activo", tono: .menta)
/// Insignia("En curso", tono: .cielo, simbolo: "circle.fill")
/// ```
struct Insignia: View {
    private let texto: String
    private let tono: TonoPastel
    private let simbolo: String?

    /// - Parameters:
    ///   - texto: texto de la insignia.
    ///   - tono: pareja pastel de fondo y tinta.
    ///   - simbolo: SF Symbol opcional delante del texto.
    init(_ texto: String, tono: TonoPastel = .cielo, simbolo: String? = nil) {
        self.texto = texto
        self.tono = tono
        self.simbolo = simbolo
    }

    var body: some View {
        HStack(spacing: 5) {
            if let simbolo {
                Image(systemName: simbolo)
                    .font(.system(size: 8, weight: .bold))
                    .accessibilityHidden(true)
            }
            Text(texto)
        }
        .font(.inter(11, .negrita, relativa: .caption2))
        .foregroundStyle(tono.tinta)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tono.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
    }
}

private enum PeriodoDeMuestra: String, CaseIterable {
    case hoy = "Hoy", semana = "7 días", mes = "Este mes", todo = "Todo", anio = "Este año"
}

#Preview("Chips e insignias") {
    struct Muestra: View {
        @State private var periodo = PeriodoDeMuestra.semana
        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                FilaDeChips(PeriodoDeMuestra.allCases, seleccion: $periodo) { $0.rawValue }
                HStack {
                    ForEach(TonoPastel.allCases, id: \.self) { tono in
                        Insignia(tono.rawValue.capitalized, tono: tono)
                    }
                }
                .padding(.horizontal, Medidas.margen)
                Insignia("En curso", tono: .menta, simbolo: "circle.fill")
                    .padding(.horizontal, Medidas.margen)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 20)
            .fondoCielo()
        }
    }
    return Muestra()
}
