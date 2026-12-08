import SwiftUI

// MARK: - Campo de texto

/// Aspecto del campo de texto.
enum EstiloCampo {
    /// Blanco, 56 pt, radio 20, texto en tinta. Para formularios sobre el lienzo.
    case blanco
    /// Translúcido "sobre azul": píldora de 54 pt, blanco al 20 % con filo blanco y texto blanco. Para el acceso.
    case sobreAzul
}

/// Campo de texto de una línea con símbolo inicial y, si es seguro, botón para ver u ocultar el contenido.
///
/// ```swift
/// CampoTexto("Correo electrónico", texto: $correo, simbolo: "envelope", estilo: .sobreAzul)
///     .keyboardType(.emailAddress)
///     .textContentType(.username)
///     .textInputAutocapitalization(.never)
///     .autocorrectionDisabled()
///
/// CampoTexto("Contraseña", texto: $clave, simbolo: "lock", seguro: true, estilo: .sobreAzul)
///     .textContentType(.password)
///     .submitLabel(.go)
///     .onSubmit { entrar() }
/// ```
/// Los modificadores de teclado, contenido y envío se aplican desde fuera, como en un `TextField`.
struct CampoTexto: View {
    private let marcador: String
    @Binding private var texto: String
    private let simbolo: String?
    private let seguro: Bool
    private let estilo: EstiloCampo

    private enum Entrada: Hashable { case oculta, visible }

    @State private var mostrando = false
    @FocusState private var foco: Entrada?

    /// - Parameters:
    ///   - marcador: texto de ayuda cuando está vacío; también es la etiqueta de VoiceOver.
    ///   - texto: contenido del campo.
    ///   - simbolo: SF Symbol inicial.
    ///   - seguro: oculta lo escrito y añade el botón del ojo.
    ///   - estilo: `.blanco` o `.sobreAzul`.
    init(
        _ marcador: String,
        texto: Binding<String>,
        simbolo: String? = nil,
        seguro: Bool = false,
        estilo: EstiloCampo = .blanco
    ) {
        self.marcador = marcador
        self._texto = texto
        self.simbolo = simbolo
        self.seguro = seguro
        self.estilo = estilo
    }

    private var sobreAzul: Bool { estilo == .sobreAzul }
    private var colorTexto: Color { sobreAzul ? .white : Paleta.tinta }
    private var colorSimbolo: Color { sobreAzul ? .white : Paleta.apagado }
    private var colorMarcador: Color { sobreAzul ? Color.white.opacity(0.85) : Paleta.apagado }
    private var altoMinimo: CGFloat { sobreAzul ? Medidas.altoCampoSobreAzul : Medidas.altoCampo }
    private var aviso: Text { Text(marcador).foregroundStyle(colorMarcador) }

    var body: some View {
        HStack(spacing: 12) {
            if let simbolo {
                Image(systemName: simbolo)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(colorSimbolo)
                    .frame(width: 22)
                    .accessibilityHidden(true)
            }
            Group {
                if seguro && !mostrando {
                    SecureField("", text: $texto, prompt: aviso)
                        .focused($foco, equals: .oculta)
                } else {
                    TextField("", text: $texto, prompt: aviso)
                        .focused($foco, equals: .visible)
                }
            }
            .font(.inter(16, .medio, relativa: .body))
            .foregroundStyle(colorTexto)
            .tint(sobreAzul ? Color.white : Paleta.primario)
            .accessibilityLabel(marcador)
            if seguro {
                Button {
                    let teniaFoco = foco != nil
                    mostrando.toggle()
                    // Cuando el otro campo ya existe; antes el foco se perdía y bajaba el teclado
                    if teniaFoco { DispatchQueue.main.async { foco = mostrando ? .visible : .oculta } }
                } label: {
                    Image(systemName: mostrando ? "eye.slash" : "eye")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(colorSimbolo)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel(mostrando ? "Ocultar contraseña" : "Mostrar contraseña")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, seguro ? 4 : 18)
        .padding(.vertical, 4)
        .frame(minHeight: altoMinimo)
        .background { fondo }
        .contentShape(Rectangle())
        .onTapGesture {
            if foco == nil { foco = (seguro && !mostrando) ? .oculta : .visible }
        }
        .animation(.easeOut(duration: 0.2), value: foco)
    }

    @ViewBuilder private var fondo: some View {
        if sobreAzul {
            Capsule()
                .fill(Color.white.opacity(foco == nil ? 0.2 : 0.28))
                .overlay { Capsule().strokeBorder(Color.white.opacity(foco == nil ? 0.3 : 0.9), lineWidth: 1) }
        } else {
            RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous)
                .fill(Paleta.tarjeta)
                .overlay {
                    RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous)
                        .strokeBorder(Paleta.primario.opacity(foco == nil ? 0 : 0.6), lineWidth: 1.5)
                }
        }
    }
}

// MARK: - Campo de búsqueda

/// Buscador en píldora blanca de 48 pt con lupa y botón para borrar.
///
/// ```swift
/// CampoBusqueda("Buscar viajes", texto: $busqueda)
/// ```
struct CampoBusqueda: View {
    private let marcador: String
    @Binding private var texto: String
    @FocusState private var enfocado: Bool

    init(_ marcador: String = "Buscar", texto: Binding<String>) {
        self.marcador = marcador
        self._texto = texto
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Paleta.apagado)
                .accessibilityHidden(true)
            TextField("", text: $texto, prompt: Text(marcador).foregroundStyle(Paleta.apagado))
                .font(.inter(16, .medio, relativa: .body))
                .foregroundStyle(Paleta.tinta)
                .tint(Paleta.primario)
                .focused($enfocado)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityLabel(marcador)
            if !texto.isEmpty {
                Button {
                    texto = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Paleta.flecha)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel("Borrar búsqueda")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, texto.isEmpty ? 16 : 2)
        .frame(minHeight: Medidas.altoBusqueda)
        .background(Paleta.tarjeta, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { enfocado = true }
    }
}

#Preview("Campos") {
    struct Muestra: View {
        @State private var correo = ""
        @State private var clave = "secreto"
        @State private var busqueda = ""
        var body: some View {
            ScrollView {
                VStack(spacing: 12) {
                    CampoBusqueda("Buscar viajes", texto: $busqueda)
                    CampoTexto("Nombre del vehículo", texto: $correo, simbolo: "car")
                    CampoTexto("Contraseña", texto: $clave, simbolo: "lock", seguro: true)
                    VStack(spacing: 12) {
                        CampoTexto("Correo electrónico", texto: $correo, simbolo: "envelope", estilo: .sobreAzul)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                        CampoTexto("Contraseña", texto: $clave, simbolo: "lock", seguro: true, estilo: .sobreAzul)
                    }
                    .padding(16)
                    .background(Paleta.accesoFondo, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta))
                }
                .padding(Medidas.margen)
            }
            .fondoCielo()
        }
    }
    return Muestra()
}
