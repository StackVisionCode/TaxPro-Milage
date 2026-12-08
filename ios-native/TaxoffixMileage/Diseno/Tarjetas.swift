import SwiftUI

// MARK: - Tarjeta blanca

/// Contenedor blanco de radio 24. El contenido se alinea a la izquierda y ocupa todo el ancho.
///
/// ```swift
/// Tarjeta {
///     Text("Vehículo").font(.cuerpoFuerte)
/// }
/// ```
struct Tarjeta<Contenido: View>: View {
    private let relleno: CGFloat
    private let contenido: Contenido

    /// - Parameter relleno: relleno interior (16 por defecto; usa 0 para contenido a sangre).
    init(relleno: CGFloat = Medidas.rellenoTarjeta, @ViewBuilder contenido: () -> Contenido) {
        self.relleno = relleno
        self.contenido = contenido()
    }

    var body: some View {
        contenido
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(relleno)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
    }
}

// MARK: - Tarjeta de vidrio

/// El infinito de marca, estático y discreto: el mismo trazo del cargador (`FormaInfinito`) en azul
/// de marca al 22 %, como marca de agua en la esquina de la tarjeta. Decorativo: VoiceOver lo ignora.
struct InfinitoDecorativo: View {
    private let tamano: CGSize

    init(tamano: CGSize = Medidas.infinitoTarjeta) {
        self.tamano = tamano
    }

    var body: some View {
        FormaInfinito()
            .stroke(Color(red: 5 / 255, green: 123 / 255, blue: 193 / 255),
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .opacity(0.22)
            .frame(width: tamano.width, height: tamano.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Tarjeta translúcida de radio 28 con filo blanco y sombra suave. Va sobre el cielo.
///
/// ```swift
/// // Simple
/// TarjetaVidrio { Text("Recorridos").font(.cuerpoFuerte) }
///
/// // Con el infinito de marca en la esquina superior derecha
/// TarjetaVidrio(infinito: true) {
///     Label("Millas 2026", systemImage: "speedometer")      // encabezado: a la izquierda del infinito
/// } contenido: {
///     Text("$1,248.50").estiloCifraGrande()                  // contenido: siempre por debajo del infinito
/// }
/// ```
/// Con `infinito: true` el `encabezado` se limita al ancho libre a la izquierda del dibujo (48×24 pt),
/// así nada queda tapado.
struct TarjetaVidrio<Encabezado: View, Contenido: View>: View {
    private let infinito: Bool
    private let relleno: CGFloat
    private let encabezado: Encabezado
    private let contenido: Contenido

    /// El dibujo va dentro del relleno de la tarjeta, 4 pt más abajo para centrarse con el encabezado.
    private let bajadaInfinito: CGFloat = 4

    /// - Parameters:
    ///   - infinito: dibuja el infinito de marca (48×24 pt) en la esquina superior derecha.
    ///   - relleno: relleno interior (20 por defecto).
    ///   - encabezado: fila superior (etiqueta, icono). Comparte franja con el infinito.
    ///   - contenido: resto de la tarjeta.
    init(
        infinito: Bool = false,
        relleno: CGFloat = Medidas.rellenoVidrio,
        @ViewBuilder encabezado: () -> Encabezado,
        @ViewBuilder contenido: () -> Contenido
    ) {
        self.infinito = infinito
        self.relleno = relleno
        self.encabezado = encabezado()
        self.contenido = contenido()
    }

    private var forma: RoundedRectangle {
        RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous)
    }

    /// Alto de la franja que comparten encabezado e infinito, medido desde el borde interior.
    private var altoFranja: CGFloat {
        bajadaInfinito + Medidas.infinitoTarjeta.height
    }

    /// Ancho que ocupa el infinito dentro del área de contenido.
    private var anchoReservado: CGFloat {
        Medidas.infinitoTarjeta.width + 8
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if infinito {
                encabezado
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, anchoReservado)
                    .frame(minHeight: altoFranja, alignment: .topLeading)
            } else if Encabezado.self != EmptyView.self {
                encabezado
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            contenido
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(relleno)
        .background(alignment: .topTrailing) {
            if infinito {
                InfinitoDecorativo()
                    .padding(.trailing, relleno)
                    .padding(.top, relleno + bajadaInfinito)
            }
        }
        .clipShape(forma)
        .vidrio(forma, filo: 0.75, sombra: true)
    }
}

extension TarjetaVidrio where Encabezado == EmptyView {
    /// Tarjeta de vidrio sin encabezado. Con `infinito: true` el contenido empieza debajo del dibujo.
    init(
        infinito: Bool = false,
        relleno: CGFloat = Medidas.rellenoVidrio,
        @ViewBuilder contenido: () -> Contenido
    ) {
        self.init(infinito: infinito, relleno: relleno, encabezado: { EmptyView() }, contenido: contenido)
    }
}

// MARK: - Tarjeta de cifra

/// Tarjeta pastel con una etiqueta y una cifra (las tres de "Millas / Viajes / Deducción").
///
/// ```swift
/// HStack(spacing: Medidas.separacionCorta) {
///     TarjetaCifra("Millas", valor: "49.4", tono: .cielo)
///     TarjetaCifra("Viajes", valor: "4", tono: .lila)
///     TarjetaCifra("Deducción", valor: "$33.10", tono: .menta, simbolo: "dollarsign.circle")
/// }
/// ```
/// Ocupa todo el ancho que le den, así que en un `HStack` se reparten a partes iguales.
struct TarjetaCifra: View {
    private let etiqueta: String
    private let valor: String
    private let tono: TonoPastel
    private let simbolo: String?

    /// - Parameters:
    ///   - etiqueta: texto pequeño de arriba.
    ///   - valor: cifra ya formateada.
    ///   - tono: pareja pastel; `.neutro` da una tarjeta blanca con tinta.
    ///   - simbolo: SF Symbol opcional en la esquina superior derecha.
    init(_ etiqueta: String, valor: String, tono: TonoPastel = .neutro, simbolo: String? = nil) {
        self.etiqueta = etiqueta
        self.valor = valor
        self.tono = tono
        self.simbolo = simbolo
    }

    private var fondo: Color { tono == .neutro ? Paleta.tarjeta : tono.fondo }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 6) {
                Text(etiqueta)
                    .font(.inter(12, .seminegrita, relativa: .caption))
                    .opacity(0.75)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let simbolo {
                    Image(systemName: simbolo)
                        .font(.system(size: 18, weight: .medium))
                        .accessibilityHidden(true)
                }
            }
            Text(valor)
                .font(.cifra)
                .tracking(-0.5)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(tono.tinta)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(fondo, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etiqueta)
        .accessibilityValue(valor)
    }
}

// MARK: - Hoja blanca

/// Hoja blanca con las esquinas superiores de radio 32 y un agarre. Sube sobre el cielo o sobre el mapa.
///
/// ```swift
/// HojaBlanca {
///     Text("Actividad").estiloTituloHoja()
///     ListaTarjeta { ... }
/// }
/// ```
/// El blanco se extiende por debajo del área segura inferior. El contenido lleva el margen lateral de pantalla.
struct HojaBlanca<Contenido: View>: View {
    private let agarre: Bool
    private let separacion: CGFloat
    private let sombra: Bool
    private let contenido: Contenido

    /// - Parameters:
    ///   - agarre: muestra la barrita gris de 40×4 arriba.
    ///   - separacion: espacio vertical entre los elementos del contenido.
    ///   - sombra: sombra hacia arriba, para cuando flota sobre un mapa.
    init(
        agarre: Bool = true,
        separacion: CGFloat = 16,
        sombra: Bool = false,
        @ViewBuilder contenido: () -> Contenido
    ) {
        self.agarre = agarre
        self.separacion = separacion
        self.sombra = sombra
        self.contenido = contenido()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: separacion) {
            if agarre {
                Capsule()
                    .fill(Paleta.agarre)
                    .frame(width: 40, height: 4)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            contenido
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, agarre ? 10 : 20)
        .padding(.horizontal, Medidas.margen)
        .padding(.bottom, 24)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: Medidas.radioHoja,
                topTrailingRadius: Medidas.radioHoja,
                style: .continuous
            )
            .fill(Paleta.tarjeta)
            .shadow(color: sombra ? Color(hex: 0x1E3A5F, opacidad: 0.1) : .clear, radius: 20, x: 0, y: -12)
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

#Preview("Tarjetas") {
    ScrollView {
        VStack(spacing: Medidas.separacion) {
            TarjetaVidrio(infinito: true) {
                HStack(spacing: 8) {
                    Image(systemName: "speedometer")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Paleta.primario, in: Circle())
                    Text("Millas 2026").font(.pildora).foregroundStyle(Paleta.tinta)
                }
            } contenido: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tu deducción estimada").font(.inter(13, .medio, relativa: .footnote)).foregroundStyle(Paleta.sub)
                    Text("$1,248.50").estiloCifraGrande()
                }
            }
            TarjetaVidrio {
                Text("Tarjeta de vidrio simple").font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
            }
            HStack(spacing: Medidas.separacionCorta) {
                TarjetaCifra("Millas", valor: "49.4", tono: .cielo)
                TarjetaCifra("Viajes", valor: "4", tono: .lila)
                TarjetaCifra("Deducción", valor: "$33.10", tono: .menta)
            }
            HStack(spacing: Medidas.separacionCorta) {
                TarjetaCifra("Tarifa IRS", valor: "$0.67", tono: .mantequilla, simbolo: "dollarsign.circle")
                TarjetaCifra("Neutra", valor: "12")
            }
            Tarjeta {
                Text("Tarjeta blanca").font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
            }
        }
        .padding(Medidas.margen)
    }
    .fondoCielo()
}

#Preview("Hoja blanca") {
    VStack(spacing: 0) {
        Spacer()
        HojaBlanca(sombra: true) {
            Text("Propósito del viaje").estiloTituloHoja()
            Text("Elige uno para empezar").estiloDetalle()
            BotonPrimario("Iniciar recorrido", simbolo: "play") {}
        }
    }
    .fondoCielo()
}
