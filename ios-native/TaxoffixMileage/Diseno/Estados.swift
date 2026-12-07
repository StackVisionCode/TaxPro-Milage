import SwiftUI

// MARK: - Estado vacío

/// Bloque centrado para listas sin datos: símbolo, título, mensaje y una acción opcional.
///
/// ```swift
/// EstadoVacio(simbolo: "car", titulo: "Sin viajes todavía",
///             mensaje: "Inicia tu primer recorrido para verlo aquí.",
///             tituloAccion: "Iniciar recorrido") { iniciar() }
/// ```
struct EstadoVacio: View {
    private let simbolo: String
    private let titulo: String
    private let mensaje: String?
    private let tituloAccion: String?
    private let accion: (() -> Void)?

    /// - Parameters:
    ///   - simbolo: SF Symbol grande y gris.
    ///   - titulo: qué pasa.
    ///   - mensaje: qué puede hacer la persona.
    ///   - tituloAccion: texto del botón. Sin él (o sin `accion`) no hay botón.
    init(
        simbolo: String,
        titulo: String,
        mensaje: String? = nil,
        tituloAccion: String? = nil,
        accion: (() -> Void)? = nil
    ) {
        self.simbolo = simbolo
        self.titulo = titulo
        self.mensaje = mensaje
        self.tituloAccion = tituloAccion
        self.accion = accion
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: simbolo)
                .font(.system(size: 38, weight: .regular))
                .foregroundStyle(Paleta.flecha)
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            Text(titulo)
                .font(.inter(17, .seminegrita, relativa: .headline))
                .foregroundStyle(Paleta.tinta)
            if let mensaje {
                Text(mensaje)
                    .font(.inter(14, .regular, relativa: .subheadline))
                    .foregroundStyle(Paleta.apagado)
            }
            if let tituloAccion, let accion {
                BotonPrimario(tituloAccion, tamano: .pequeno, anchoCompleto: false, accion: accion)
                    .padding(.top, 10)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
    }
}

// MARK: - Aviso

/// Tipo de aviso en línea.
enum TipoAviso {
    /// Rosa: algo falló.
    case error
    /// Cielo: información.
    case info

    var tono: TonoPastel { self == .error ? .rosa : .cielo }
    var simbolo: String { self == .error ? "exclamationmark.circle" : "info.circle" }
}

/// Banda de aviso dentro de la pantalla (no flota): error en rosa o información en cielo.
///
/// ```swift
/// Aviso("No pudimos sincronizar tus viajes.")
/// Aviso("Tus recorridos se guardan sin conexión.", tipo: .info)
/// ```
struct Aviso: View {
    private let mensaje: String
    private let tipo: TipoAviso
    private let simbolo: String?

    /// - Parameters:
    ///   - mensaje: texto del aviso.
    ///   - tipo: `.error` (por defecto) o `.info`.
    ///   - simbolo: SF Symbol propio; si no, el del tipo.
    init(_ mensaje: String, tipo: TipoAviso = .error, simbolo: String? = nil) {
        self.mensaje = mensaje
        self.tipo = tipo
        self.simbolo = simbolo
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: simbolo ?? tipo.simbolo)
                .font(.system(size: 16, weight: .medium))
                .accessibilityHidden(true)
            Text(mensaje)
                .font(.inter(13, .medio, relativa: .footnote))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(tipo.tono.tinta)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(tipo.tono.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel((tipo == .error ? "Error: " : "") + mensaje)
    }
}

// MARK: - Esqueleto

/// Bloque gris que ocupa el sitio del contenido mientras carga. Late suavemente (quieto con "Reducir movimiento").
///
/// ```swift
/// Esqueleto()                                  // una tarjeta de 72 pt a todo el ancho
/// Esqueleto(alto: 20, ancho: 120, radio: 8)    // una línea de texto
/// ```
struct Esqueleto: View {
    private let alto: CGFloat
    private let ancho: CGFloat?
    private let radio: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    @State private var tenue = false

    /// - Parameters:
    ///   - alto: alto del bloque.
    ///   - ancho: ancho fijo; `nil` ocupa todo el disponible.
    ///   - radio: radio de las esquinas.
    init(alto: CGFloat = 72, ancho: CGFloat? = nil, radio: CGFloat = Medidas.radioTarjeta) {
        self.alto = alto
        self.ancho = ancho
        self.radio = radio
    }

    var body: some View {
        RoundedRectangle(cornerRadius: min(radio, alto / 2), style: .continuous)
            .fill(Paleta.esqueleto)
            .frame(width: ancho, height: alto)
            .frame(maxWidth: ancho == nil ? .infinity : nil)
            .opacity(tenue ? 0.5 : 1)
            .onAppear {
                guard !reducirMovimiento else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { tenue = true }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cargando")
    }
}

#Preview("Estados") {
    ScrollView {
        VStack(spacing: Medidas.separacion) {
            Aviso("No pudimos sincronizar tus viajes. Revisa tu conexión e inténtalo de nuevo.")
            Aviso("Tus recorridos se guardan aunque no tengas conexión.", tipo: .info)
            Esqueleto()
            HStack {
                Esqueleto(alto: 20, ancho: 120, radio: 8)
                Spacer()
            }
            Tarjeta {
                EstadoVacio(simbolo: "car", titulo: "Sin viajes todavía",
                            mensaje: "Inicia tu primer recorrido para verlo aquí.",
                            tituloAccion: "Iniciar recorrido") {}
            }
        }
        .padding(Medidas.margen)
    }
    .fondoCielo()
}
