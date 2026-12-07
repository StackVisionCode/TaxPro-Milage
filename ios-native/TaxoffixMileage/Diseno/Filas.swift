import SwiftUI

// MARK: - Mosaico

/// Forma del mosaico de una fila.
enum FormaMosaico {
    /// Cuadrado de esquinas redondeadas (radio 14).
    case redondeado
    /// Círculo (avatares).
    case circular
}

/// Cuadro pastel que abre una fila: un SF Symbol o unas iniciales.
///
/// ```swift
/// Mosaico(simbolo: "briefcase", tono: .cielo)
/// Mosaico(iniciales: "MP", tono: .lila, forma: .circular)
/// ```
/// Es decorativo: VoiceOver lo ignora (el título de la fila ya lo dice todo).
struct Mosaico: View {
    private enum Contenido {
        case simbolo(String)
        case iniciales(String)
    }

    private let contenido: Contenido
    private let tono: TonoPastel
    private let forma: FormaMosaico
    private let lado: CGFloat

    /// Mosaico con un SF Symbol.
    init(simbolo: String, tono: TonoPastel = .cielo, forma: FormaMosaico = .redondeado, lado: CGFloat = Medidas.ladoMosaico) {
        self.contenido = .simbolo(simbolo)
        self.tono = tono
        self.forma = forma
        self.lado = lado
    }

    /// Mosaico con iniciales (se muestran en mayúsculas, máximo 2 letras).
    init(iniciales: String, tono: TonoPastel = .cielo, forma: FormaMosaico = .redondeado, lado: CGFloat = Medidas.ladoMosaico) {
        self.contenido = .iniciales(String(iniciales.uppercased().prefix(2)))
        self.tono = tono
        self.forma = forma
        self.lado = lado
    }

    /// Saca las iniciales de un nombre: "Marta Peña" → "MP".
    static func iniciales(de nombre: String) -> String {
        nombre.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    var body: some View {
        Group {
            switch contenido {
            case .simbolo(let nombre):
                Image(systemName: nombre)
                    .font(.system(size: lado * 0.42, weight: .medium))
            case .iniciales(let letras):
                Text(letras)
                    .font(.custom("Inter-Bold", fixedSize: lado * 0.34))
            }
        }
        .foregroundStyle(tono.tintaMosaico)
        .frame(width: lado, height: lado)
        .background(
            tono.fondo,
            in: RoundedRectangle(cornerRadius: forma == .circular ? lado / 2 : lado * Medidas.radioMosaico / Medidas.ladoMosaico, style: .continuous)
        )
        .accessibilityHidden(true)
    }
}

// MARK: - Fila de lista

/// Color de la nota que va bajo el valor de una fila.
enum TonoNota {
    case verde, primario, peligro, apagado

    var color: Color {
        switch self {
        case .verde: return Paleta.verde
        case .primario: return Paleta.primario
        case .peligro: return Paleta.rojo
        case .apagado: return Paleta.apagado
        }
    }
}

/// La fila estándar de las listas: mosaico, título, subtítulo y, a la derecha, valor + nota y flecha.
///
/// ```swift
/// ListaTarjeta {
///     FilaLista(
///         "Negocios", subtitulo: "Hoy, 8:15 AM · 24 min",
///         mosaico: Mosaico(simbolo: "briefcase"),
///         valor: "12.48 mi", nota: "$8.36"
///     ) { abrirViaje() }
///     FilaLista("W-2 de 2025", subtitulo: "Solicitud · vence 28 nov",
///               mosaico: Mosaico(simbolo: "doc.text", tono: .neutro),
///               valor: "Subir", nota: "Pendiente", tonoNota: .primario, flecha: true)
/// }
/// ```
/// Con `accion` la fila entera es un botón; sin ella es solo informativa.
struct FilaLista: View {
    private let titulo: String
    private let subtitulo: String?
    private let mosaico: Mosaico?
    private let valor: String?
    private let nota: String?
    private let tonoNota: TonoNota
    private let flecha: Bool
    private let accion: (() -> Void)?

    /// - Parameters:
    ///   - titulo: línea principal.
    ///   - subtitulo: línea secundaria en color apagado.
    ///   - mosaico: cuadro inicial (símbolo o iniciales).
    ///   - valor: texto a la derecha (millas, importe).
    ///   - nota: texto pequeño bajo el valor.
    ///   - tonoNota: color de la nota (verde por defecto).
    ///   - flecha: muestra la flecha de navegación al final.
    ///   - accion: qué hacer al tocar la fila.
    init(
        _ titulo: String,
        subtitulo: String? = nil,
        mosaico: Mosaico? = nil,
        valor: String? = nil,
        nota: String? = nil,
        tonoNota: TonoNota = .verde,
        flecha: Bool = false,
        accion: (() -> Void)? = nil
    ) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.mosaico = mosaico
        self.valor = valor
        self.nota = nota
        self.tonoNota = tonoNota
        self.flecha = flecha
        self.accion = accion
    }

    var body: some View {
        Group {
            if let accion {
                Button(action: accion) { cuerpo.contentShape(Rectangle()) }
                    .buttonStyle(EstiloPresionable())
            } else {
                cuerpo.accessibilityElement(children: .combine)
            }
        }
        .separadorDeFila()
    }

    private var cuerpo: some View {
        HStack(spacing: 12) {
            if let mosaico { mosaico }
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                if let subtitulo {
                    Text(subtitulo)
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if valor != nil || nota != nil {
                VStack(alignment: .trailing, spacing: 2) {
                    if let valor {
                        Text(valor)
                            .font(.cuerpoFuerte)
                            .monospacedDigit()
                            .foregroundStyle(Paleta.tinta)
                    }
                    if let nota {
                        Text(nota)
                            .font(.inter(13, .seminegrita, relativa: .footnote))
                            .monospacedDigit()
                            .foregroundStyle(tonoNota.color)
                    }
                }
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
            }
            if flecha { FlechaFila() }
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
    }
}

/// Flecha gris de navegación al final de una fila.
struct FlechaFila: View {
    init() {}

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Paleta.flecha)
            .accessibilityHidden(true)
    }
}

// MARK: - Fila de ajuste

/// Valor de texto al final de una `FilaAjuste`, con flecha opcional ("5 min ›").
struct ValorAjuste: View {
    private let texto: String
    private let flecha: Bool

    init(_ texto: String, flecha: Bool = true) {
        self.texto = texto
        self.flecha = flecha
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(texto)
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.apagado)
                .multilineTextAlignment(.trailing)
            if flecha { FlechaFila() }
        }
    }
}

/// Interruptor con el azul de marca para el final de una `FilaAjuste`.
struct InterruptorAjuste: View {
    @Binding private var activo: Bool
    private let etiqueta: String

    /// - Parameters:
    ///   - activo: estado del interruptor.
    ///   - etiqueta: texto que lee VoiceOver.
    init(_ activo: Binding<Bool>, etiqueta: String) {
        self._activo = activo
        self.etiqueta = etiqueta
    }

    var body: some View {
        Toggle(etiqueta, isOn: $activo)
            .labelsHidden()
            .tint(Paleta.primario)
    }
}

/// Fila de ajustes: mosaico neutro de 40 pt, título, descripción opcional y un hueco al final
/// para un valor, un `Toggle`, un `Menu` o lo que haga falta.
///
/// ```swift
/// ListaTarjeta {
///     FilaAjuste("Auto-stop", simbolo: "timer", valor: "5 min") { elegirAutoStop() }
///     FilaAjuste("Detectar conducción", simbolo: "car", activo: $detectar)
///     FilaAjuste("Propósito por defecto", descripcion: "Se usa al iniciar", simbolo: "briefcase") {
///         Menu("Negocios") { ... }
///     }
///     FilaAjuste("Versión", simbolo: "info.circle", valor: "1.0.0", flecha: false)
/// }
/// ```
struct FilaAjuste<Final: View>: View {
    private let titulo: String
    private let descripcion: String?
    private let simbolo: String
    private let tono: TonoPastel
    private let accion: (() -> Void)?
    private let combinar: Bool
    private let final: Final

    /// Fila con contenido propio al final.
    /// - Parameters:
    ///   - titulo: nombre del ajuste.
    ///   - descripcion: aclaración en una segunda línea.
    ///   - simbolo: SF Symbol del mosaico.
    ///   - tono: color del mosaico (neutro por defecto).
    ///   - final: vista del extremo derecho (valor, `Toggle`, `Menu`…).
    init(
        _ titulo: String,
        descripcion: String? = nil,
        simbolo: String,
        tono: TonoPastel = .neutro,
        @ViewBuilder final: () -> Final
    ) {
        self.titulo = titulo
        self.descripcion = descripcion
        self.simbolo = simbolo
        self.tono = tono
        self.accion = nil
        self.combinar = false
        self.final = final()
    }

    private init(
        titulo: String,
        descripcion: String?,
        simbolo: String,
        tono: TonoPastel,
        accion: (() -> Void)?,
        combinar: Bool,
        final: Final
    ) {
        self.titulo = titulo
        self.descripcion = descripcion
        self.simbolo = simbolo
        self.tono = tono
        self.accion = accion
        self.combinar = combinar
        self.final = final
    }

    var body: some View {
        Group {
            if let accion {
                Button(action: accion) { cuerpo.contentShape(Rectangle()) }
                    .buttonStyle(EstiloPresionable())
            } else if combinar {
                cuerpo.accessibilityElement(children: .combine)
            } else {
                cuerpo
            }
        }
        .separadorDeFila()
    }

    private var cuerpo: some View {
        HStack(spacing: 12) {
            Mosaico(simbolo: simbolo, tono: tono, lado: Medidas.ladoMosaicoAjuste)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.inter(15, .seminegrita, relativa: .body))
                    .foregroundStyle(Paleta.tinta)
                if let descripcion {
                    Text(descripcion)
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            final
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
    }
}

extension FilaAjuste where Final == EmptyView {
    /// Fila sin nada al final. Con `accion` es un botón.
    init(
        _ titulo: String,
        descripcion: String? = nil,
        simbolo: String,
        tono: TonoPastel = .neutro,
        accion: (() -> Void)? = nil
    ) {
        self.init(titulo: titulo, descripcion: descripcion, simbolo: simbolo, tono: tono,
                  accion: accion, combinar: accion == nil, final: EmptyView())
    }
}

extension FilaAjuste where Final == ValorAjuste {
    /// Fila con un valor de texto al final. Con `accion` la fila entera es un botón.
    /// - Parameter flecha: muestra la flecha tras el valor (por defecto solo si hay `accion`).
    init(
        _ titulo: String,
        descripcion: String? = nil,
        simbolo: String,
        tono: TonoPastel = .neutro,
        valor: String,
        flecha: Bool? = nil,
        accion: (() -> Void)? = nil
    ) {
        self.init(titulo: titulo, descripcion: descripcion, simbolo: simbolo, tono: tono,
                  accion: accion, combinar: accion == nil,
                  final: ValorAjuste(valor, flecha: flecha ?? (accion != nil)))
    }
}

extension FilaAjuste where Final == InterruptorAjuste {
    /// Fila con un interruptor al final.
    init(
        _ titulo: String,
        descripcion: String? = nil,
        simbolo: String,
        tono: TonoPastel = .neutro,
        activo: Binding<Bool>
    ) {
        self.init(titulo: titulo, descripcion: descripcion, simbolo: simbolo, tono: tono,
                  accion: nil, combinar: false,
                  final: InterruptorAjuste(activo, etiqueta: titulo))
    }
}

// MARK: - Lista en tarjeta

private struct ClaveDentroDeLista: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// `true` dentro de una `ListaTarjeta`: las filas dibujan su línea separadora.
    var dentroDeListaTarjeta: Bool {
        get { self[ClaveDentroDeLista.self] }
        set { self[ClaveDentroDeLista.self] = newValue }
    }
}

private struct SeparadorDeFila: ViewModifier {
    @Environment(\.dentroDeListaTarjeta) private var dentroDeLista

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if dentroDeLista {
                Rectangle()
                    .fill(Paleta.linea)
                    .frame(height: 1)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Hace que una fila hecha a medida dibuje la línea separadora cuando va dentro de una `ListaTarjeta`.
    /// `FilaLista` y `FilaAjuste` ya lo llevan puesto.
    func separadorDeFila() -> some View {
        modifier(SeparadorDeFila())
    }
}

/// Tarjeta blanca que apila filas y pone una línea fina entre ellas (nunca antes de la primera ni tras la última).
///
/// ```swift
/// ListaTarjeta {
///     ForEach(viajes) { viaje in
///         FilaLista(viaje.titulo, subtitulo: viaje.detalle, valor: viaje.millas)
///     }
/// }
/// ```
/// Las filas propias deben llevar `.separadorDeFila()` y su propio relleno vertical (12 pt).
struct ListaTarjeta<Contenido: View>: View {
    private let enTarjeta: Bool
    private let contenido: Contenido

    /// - Parameter enTarjeta: con `false` no pinta el fondo blanco ni el relleno (para listas dentro de una `HojaBlanca`).
    init(enTarjeta: Bool = true, @ViewBuilder contenido: () -> Contenido) {
        self.enTarjeta = enTarjeta
        self.contenido = contenido()
    }

    var body: some View {
        VStack(spacing: 0) {
            contenido
        }
        .environment(\.dentroDeListaTarjeta, true)
        // Oculta la línea de la primera fila: cada fila dibuja la suya en su borde superior.
        .mask { Rectangle().padding(.top, 1) }
        .frame(maxWidth: .infinity)
        .padding(.vertical, enTarjeta ? 6 : 0)
        .padding(.horizontal, enTarjeta ? Medidas.rellenoTarjeta : 0)
        .background {
            if enTarjeta {
                RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous).fill(Paleta.tarjeta)
            }
        }
    }
}

#Preview("Filas") {
    struct Muestra: View {
        @State private var detectar = true
        @State private var faceID = false
        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: Medidas.separacion) {
                    ListaTarjeta {
                        FilaLista("Negocios", subtitulo: "Hoy, 8:15 AM · 24 min",
                                  mosaico: Mosaico(simbolo: "briefcase"), valor: "12.48 mi", nota: "$8.36") {}
                        FilaLista("Médico", subtitulo: "Ayer, 3:40 PM · 11 min",
                                  mosaico: Mosaico(simbolo: "cross.case", tono: .mantequilla), valor: "5.20 mi", nota: "$1.09")
                        FilaLista("Mudanza", subtitulo: "16 nov, 11:20 AM · Pendiente",
                                  mosaico: Mosaico(simbolo: "house", tono: .lila), valor: "11.30 mi", nota: "Pendiente", tonoNota: .apagado)
                        FilaLista("W-2 de 2025", subtitulo: "Solicitud · vence 28 nov",
                                  mosaico: Mosaico(simbolo: "doc.text", tono: .neutro), valor: "Subir", nota: "Pendiente",
                                  tonoNota: .primario, flecha: true) {}
                        FilaLista("Marta Peña", subtitulo: "Preparadora",
                                  mosaico: Mosaico(iniciales: "MP", tono: .rosa, forma: .circular), nota: "Sin conexión",
                                  tonoNota: .peligro)
                    }
                    ListaTarjeta {
                        FilaAjuste("Auto-stop", simbolo: "timer", valor: "5 min") {}
                        FilaAjuste("Detectar conducción", simbolo: "car", activo: $detectar)
                        FilaAjuste("Login con Face ID", descripcion: "Entra sin escribir la contraseña", simbolo: "faceid", activo: $faceID)
                        FilaAjuste("Propósito por defecto", simbolo: "briefcase") {
                            Menu("Negocios") {
                                Button("Negocios") {}
                                Button("Médico") {}
                            }
                            .font(.detalleFuerte)
                        }
                        FilaAjuste("Versión", simbolo: "info.circle", valor: "1.0.0")
                    }
                }
                .padding(Medidas.margen)
            }
            .fondoCielo()
        }
    }
    return Muestra()
}
