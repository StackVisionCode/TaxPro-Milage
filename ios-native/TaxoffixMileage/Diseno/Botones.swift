import SwiftUI

// MARK: - Botón primario

/// Aspecto del botón grande en forma de píldora.
enum VarianteBoton {
    /// Azul de marca con texto blanco. La acción principal de la pantalla.
    case primario
    /// Blanco con texto en tinta.
    case fantasma
    /// Gris del lienzo con texto en tinta (para usar sobre blanco).
    case suave
    /// Blanco con texto rojo (cerrar sesión, eliminar).
    case peligro
    /// Translúcido con texto blanco, para fondos azules u oscuros (acceso, llamadas).
    case sobreAzul

    var fondo: Color {
        switch self {
        case .primario: return Paleta.primario
        case .fantasma, .peligro: return Paleta.tarjeta
        case .suave: return Paleta.primarioSuave
        case .sobreAzul: return Color.white.opacity(0.2)
        }
    }

    var texto: Color {
        switch self {
        case .primario, .sobreAzul: return .white
        case .fantasma: return Paleta.tinta
        case .suave: return Paleta.cieloTinta
        case .peligro: return Paleta.rojo
        }
    }

    /// Indica si el cargador debe ir en blanco sobre este fondo.
    var cargadorClaro: Bool { self == .primario || self == .sobreAzul }
}

/// Alto del botón grande.
enum TamanoBoton {
    /// 56 pt.
    case normal
    /// 50 pt, texto de 15.
    case pequeno

    var alto: CGFloat { self == .normal ? Medidas.altoBoton : Medidas.altoBotonPequeno }
    var fuente: Font { self == .normal ? .boton : .inter(15, .seminegrita, relativa: .body) }
}

/// Estilo de píldora grande para cualquier `Button`.
///
/// ```swift
/// Button("Guardar") { }.buttonStyle(EstiloBotonPrimario())
/// Button("Cancelar") { }.buttonStyle(EstiloBotonPrimario(.suave, tamano: .pequeno))
/// ```
/// Deshabilitado baja al 45 % de opacidad.
struct EstiloBotonPrimario: ButtonStyle {
    private let variante: VarianteBoton
    private let tamano: TamanoBoton
    private let anchoCompleto: Bool

    /// - Parameters:
    ///   - variante: colores del botón.
    ///   - tamano: `.normal` (56 pt) o `.pequeno` (50 pt).
    ///   - anchoCompleto: ocupa todo el ancho disponible; con `false` se ajusta al contenido.
    init(_ variante: VarianteBoton = .primario, tamano: TamanoBoton = .normal, anchoCompleto: Bool = true) {
        self.variante = variante
        self.tamano = tamano
        self.anchoCompleto = anchoCompleto
    }

    func makeBody(configuration: Configuration) -> some View {
        Cuerpo(configuracion: configuration, variante: variante, tamano: tamano, anchoCompleto: anchoCompleto)
    }

    private struct Cuerpo: View {
        let configuracion: ButtonStyleConfiguration
        let variante: VarianteBoton
        let tamano: TamanoBoton
        let anchoCompleto: Bool
        @Environment(\.isEnabled) private var habilitado

        var body: some View {
            configuracion.label
                .font(tamano.fuente)
                .foregroundStyle(variante.texto)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: anchoCompleto ? .infinity : nil, minHeight: tamano.alto)
                .background(variante.fondo, in: Capsule())
                .overlay {
                    if variante == .sobreAzul {
                        Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
                .brightness(configuracion.isPressed ? -0.06 : 0)
                .opacity(habilitado ? 1 : 0.45)
                .animation(.easeOut(duration: 0.15), value: configuracion.isPressed)
        }
    }
}

/// Botón grande en forma de píldora con título, símbolo opcional y estado de carga.
///
/// ```swift
/// BotonPrimario("Iniciar recorrido", simbolo: "play") { iniciar() }
/// BotonPrimario("Iniciar sesión", variante: .fantasma, cargando: entrando) { entrar() }
/// BotonPrimario("Cerrar sesión", simbolo: "rectangle.portrait.and.arrow.right", variante: .peligro) { salir() }
/// ```
/// Mientras `cargando` es `true` el infinito sustituye al símbolo y el botón no responde, pero sigue lleno.
/// Para deshabilitarlo usa `.disabled(true)`.
struct BotonPrimario: View {
    private let titulo: String
    private let simbolo: String?
    private let variante: VarianteBoton
    private let tamano: TamanoBoton
    private let cargando: Bool
    private let anchoCompleto: Bool
    private let accion: () -> Void

    /// - Parameters:
    ///   - titulo: texto del botón.
    ///   - simbolo: SF Symbol a la izquierda del texto.
    ///   - variante: colores del botón.
    ///   - tamano: `.normal` (56 pt) o `.pequeno` (50 pt).
    ///   - cargando: muestra el cargador infinito y bloquea los toques.
    ///   - anchoCompleto: ocupa todo el ancho disponible.
    init(
        _ titulo: String,
        simbolo: String? = nil,
        variante: VarianteBoton = .primario,
        tamano: TamanoBoton = .normal,
        cargando: Bool = false,
        anchoCompleto: Bool = true,
        accion: @escaping () -> Void
    ) {
        self.titulo = titulo
        self.simbolo = simbolo
        self.variante = variante
        self.tamano = tamano
        self.cargando = cargando
        self.anchoCompleto = anchoCompleto
        self.accion = accion
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 10) {
                if cargando {
                    CargadorInfinito(tamano: 32, claro: variante.cargadorClaro)
                        .accessibilityHidden(true)
                } else if let simbolo {
                    Image(systemName: simbolo)
                        .font(.system(size: 18, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(titulo)
            }
        }
        .buttonStyle(EstiloBotonPrimario(variante, tamano: tamano, anchoCompleto: anchoCompleto))
        .allowsHitTesting(!cargando)
        .accessibilityValue(cargando ? "Cargando" : "")
    }
}

// MARK: - Botón de vidrio

/// Estilo de vidrio para cualquier `Button`: círculo de 44 pt o píldora con texto.
///
/// ```swift
/// Button { } label: { Image(systemName: "bell") }
///     .buttonStyle(EstiloBotonVidrio())
///     .accessibilityLabel("Notificaciones")
/// ```
struct EstiloBotonVidrio: ButtonStyle {
    private let conTexto: Bool
    private let sobreAzul: Bool

    /// - Parameters:
    ///   - conTexto: píldora con relleno lateral en vez de círculo.
    ///   - sobreAzul: variante con contenido blanco para fondos azules u oscuros.
    init(conTexto: Bool = false, sobreAzul: Bool = false) {
        self.conTexto = conTexto
        self.sobreAzul = sobreAzul
    }

    func makeBody(configuration: Configuration) -> some View {
        Cuerpo(configuracion: configuration, conTexto: conTexto, sobreAzul: sobreAzul)
    }

    private struct Cuerpo: View {
        let configuracion: ButtonStyleConfiguration
        let conTexto: Bool
        let sobreAzul: Bool
        @Environment(\.isEnabled) private var habilitado

        var body: some View {
            let etiqueta = configuracion.label
                .font(.pildora)
                .imageScale(.large)
                .foregroundStyle(sobreAzul ? Color.white : Paleta.tinta)
                .padding(.horizontal, conTexto ? 16 : 0)
                .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
            Group {
                if sobreAzul {
                    etiqueta.vidrioSobreAzul(Capsule(), relleno: configuracion.isPressed ? 0.35 : 0.2, filo: 0.6)
                } else {
                    etiqueta.vidrio(Capsule(), relleno: configuracion.isPressed ? 0.9 : 0.72)
                }
            }
            .contentShape(Capsule())
            .opacity(habilitado ? 1 : 0.45)
            .animation(.easeOut(duration: 0.15), value: configuracion.isPressed)
        }
    }
}

/// Botón de vidrio: círculo de 44 pt con un SF Symbol, o píldora con texto.
///
/// ```swift
/// BotonVidrio(simbolo: "bell", etiqueta: "Notificaciones") { abrirAvisos() }
/// BotonVidrio("Recorrido", simbolo: "arrow.up.right") { irATracking() }
/// ```
struct BotonVidrio: View {
    private let titulo: String?
    private let simbolo: String?
    private let etiqueta: String
    private let simboloAlFinal: Bool
    private let sobreAzul: Bool
    private let accion: () -> Void

    /// Círculo de 44 pt solo con símbolo.
    /// - Parameters:
    ///   - simbolo: SF Symbol.
    ///   - etiqueta: texto que lee VoiceOver (obligatorio: el botón no tiene texto visible).
    ///   - sobreAzul: variante blanca para fondos azules u oscuros.
    init(simbolo: String, etiqueta: String, sobreAzul: Bool = false, accion: @escaping () -> Void) {
        self.titulo = nil
        self.simbolo = simbolo
        self.etiqueta = etiqueta
        self.simboloAlFinal = false
        self.sobreAzul = sobreAzul
        self.accion = accion
    }

    /// Píldora de 44 pt con texto y símbolo opcional.
    /// - Parameters:
    ///   - titulo: texto visible.
    ///   - simbolo: SF Symbol opcional.
    ///   - simboloAlFinal: coloca el símbolo después del texto (como "Recorrido ↗").
    ///   - sobreAzul: variante blanca para fondos azules u oscuros.
    init(
        _ titulo: String,
        simbolo: String? = nil,
        simboloAlFinal: Bool = true,
        sobreAzul: Bool = false,
        accion: @escaping () -> Void
    ) {
        self.titulo = titulo
        self.simbolo = simbolo
        self.etiqueta = titulo
        self.simboloAlFinal = simboloAlFinal
        self.sobreAzul = sobreAzul
        self.accion = accion
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 8) {
                if let simbolo, !simboloAlFinal || titulo == nil { icono(simbolo) }
                if let titulo { Text(titulo).lineLimit(1) }
                if let simbolo, simboloAlFinal, titulo != nil { icono(simbolo) }
            }
        }
        .buttonStyle(EstiloBotonVidrio(conTexto: titulo != nil, sobreAzul: sobreAzul))
        .accessibilityLabel(etiqueta)
    }

    private func icono(_ nombre: String) -> some View {
        Image(systemName: nombre)
            .font(.system(size: titulo == nil ? 18 : 13, weight: .semibold))
            .accessibilityHidden(true)
    }
}

/// Botón redondo de 44 pt relleno de azul de marca (el "+" del inicio).
///
/// ```swift
/// BotonRedondo(simbolo: "plus", etiqueta: "Iniciar recorrido") { iniciar() }
/// ```
struct BotonRedondo: View {
    private let simbolo: String
    private let etiqueta: String
    private let lado: CGFloat
    private let fondo: Color
    private let color: Color
    private let accion: () -> Void

    /// - Parameters:
    ///   - simbolo: SF Symbol.
    ///   - etiqueta: texto que lee VoiceOver.
    ///   - lado: diámetro (mínimo 44).
    ///   - fondo: color de relleno.
    ///   - color: color del símbolo.
    init(
        simbolo: String,
        etiqueta: String,
        lado: CGFloat = Medidas.tactil,
        fondo: Color = Paleta.primario,
        color: Color = .white,
        accion: @escaping () -> Void
    ) {
        self.simbolo = simbolo
        self.etiqueta = etiqueta
        self.lado = max(lado, Medidas.tactil)
        self.fondo = fondo
        self.color = color
        self.accion = accion
    }

    var body: some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: lado * 0.45, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: lado, height: lado)
                .background(fondo, in: Circle())
                .shadow(color: fondo.opacity(0.28), radius: 9, x: 0, y: 8)
                .contentShape(Circle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiqueta)
    }
}

/// Estilo mínimo para elementos tocables hechos a medida: atenúa al presionar y al deshabilitar.
struct EstiloPresionable: ButtonStyle {
    init() {}

    func makeBody(configuration: Configuration) -> some View {
        Cuerpo(configuracion: configuration)
    }

    private struct Cuerpo: View {
        let configuracion: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var habilitado

        var body: some View {
            configuracion.label
                .opacity(!habilitado ? 0.45 : configuracion.isPressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.15), value: configuracion.isPressed)
        }
    }
}

#Preview("Botones") {
    ScrollView {
        VStack(spacing: 12) {
            BotonPrimario("Iniciar recorrido", simbolo: "play") {}
            BotonPrimario("Guardando", cargando: true) {}
            BotonPrimario("Deshabilitado") {}.disabled(true)
            BotonPrimario("Fantasma", simbolo: "square.and.arrow.up", variante: .fantasma) {}
            BotonPrimario("Iniciando sesión…", variante: .fantasma, cargando: true) {}
            BotonPrimario("Cerrar sesión", simbolo: "rectangle.portrait.and.arrow.right", variante: .peligro) {}
            HStack(spacing: Medidas.separacionCorta) {
                BotonPrimario("Cancelar", variante: .suave, tamano: .pequeno) {}
                BotonPrimario("Aceptar", tamano: .pequeno) {}
            }
            .padding(12)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta))
            HStack(spacing: Medidas.separacionCorta) {
                BotonVidrio("Recorrido", simbolo: "arrow.up.right") {}
                BotonVidrio("Historial", simbolo: "arrow.up.right") {}
                BotonVidrio(simbolo: "bell", etiqueta: "Notificaciones") {}
                Spacer()
                BotonRedondo(simbolo: "plus", etiqueta: "Iniciar recorrido") {}
            }
            VStack(spacing: 12) {
                BotonPrimario("Usar Face ID", simbolo: "faceid", variante: .sobreAzul) {}
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver", sobreAzul: true) {}
            }
            .padding(16)
            .background(Paleta.accesoFondo, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta))
        }
        .padding(Medidas.margen)
    }
    .fondoCielo()
}
