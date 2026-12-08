import SwiftUI

/// Acceso a la app: correo y contraseña, Face ID / Touch ID, elección de oficina con código MFA y
/// confirmación para tomar una sesión activa en otro dispositivo. Equivale a `src/app/pages/login`.
///
/// No navega: cuando el login termina, `ServicioAutenticacion.estado` cambia y la raíz muestra la app.
struct PantallaLogin: View {
    @Environment(Dependencias.self) private var dependencias
    @State private var modelo: ModeloAcceso
    @State private var biometria: TipoBiometria?
    @FocusState private var foco: Campo?

    private enum Campo: Hashable { case correo, clave }

    @MainActor
    init() {
        _modelo = State(initialValue: ModeloAcceso())
    }

    /// Con un modelo ya preparado (vistas previas).
    @MainActor
    init(modelo: ModeloAcceso) {
        _modelo = State(initialValue: modelo)
    }

    @Environment(\.openURL) private var abrirURL
    private var auth: any ServicioAutenticacion { dependencias.autenticacion }

    var body: some View {
        LienzoAcceso {
            if modelo.eligiendoOficina {
                SeleccionOficina(
                    oficinas: modelo.oficinas,
                    error: modelo.error,
                    alAbrirPortal: modelo.ofrecerPortal ? { abrirPortal() } : nil,
                    oficinaEnCurso: oficinaEnCurso,
                    ocupado: modelo.ocupado,
                    alVolver: { modelo.volverAlFormulario() },
                    alElegir: { modelo.elegir($0, auth) })
            } else {
                formulario
            }
        }
        .animation(.easeInOut(duration: 0.25), value: modelo.eligiendoOficina)
        .onAppear { biometria = auth.biometriaDisponible() }
        .onChange(of: foco) { anterior, _ in
            // Al salir de un campo empieza a mostrarse su error
            if anterior == .correo { modelo.correoTocado = true }
            if anterior == .clave { modelo.claveTocada = true }
        }
        .alert(TextosAcceso.tituloMFA, isPresented: pidiendoMFA, presenting: modelo.oficinaConMFA) { oficina in
            TextField("Código de 6 dígitos", text: $modelo.codigoMFA)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
            Button("Cancelar", role: .cancel) {}
            Button("Continuar") { modelo.confirmarMFA(oficina, auth) }
                .disabled(!modelo.codigoMFAListo)
        } message: { oficina in
            Text(TextosAcceso.mensajeMFA(oficina.name))
        }
        .alert(TextosAcceso.tituloSesionActiva, isPresented: confirmandoToma, presenting: modelo.ticketSesionActiva) { ticket in
            Button("Cancelar", role: .cancel) {}
            Button("Continuar") { modelo.tomarSesion(ticket, auth) }
        } message: { _ in
            Text(TextosAcceso.mensajeSesionActiva)
        }
        .alert(modelo.alerta?.titulo ?? "", isPresented: mostrandoAlerta, presenting: modelo.alerta) { _ in
            Button("Entendido", role: .cancel) {}
        } message: { alerta in
            Text(alerta.mensaje)
        }
    }

    // MARK: Formulario

    /// El botón principal carga con el login y con la toma de sesión (que se confirma sobre el formulario).
    private var entrando: Bool { modelo.operacion == .credenciales || modelo.operacion == .tomaSesion }
    private var verificando: Bool { modelo.operacion == .biometria }
    private var tipoBiometria: TipoBiometria { biometria ?? .faceID }

    private var oficinaEnCurso: String? {
        if case .oficina(let id) = modelo.operacion { return id }
        return nil
    }

    @ViewBuilder private var formulario: some View {
        LogoAcceso()

        TitularAcceso(titulo: "Tus millas,\nhechas deducción",
                      subtitulo: "Inicia sesión en Taxoffix para continuar.")

        VStack(alignment: .leading, spacing: 12) {
            CampoTexto("Correo electrónico", texto: $modelo.correo, simbolo: "envelope", estilo: .sobreAzul)
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($foco, equals: .correo)
                .onSubmit { foco = .clave }
                .accessibilityIdentifier("login.email")
            if let error = modelo.errorCorreoVisible { ErrorDeCampo(error) }

            CampoTexto("Contraseña", texto: $modelo.clave, simbolo: "lock", seguro: true, estilo: .sobreAzul)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($foco, equals: .clave)
                .onSubmit { enviar() }
                .accessibilityIdentifier("login.password")
            if let error = modelo.errorClaveVisible { ErrorDeCampo(error) }
        }
        .disabled(modelo.ocupado)
        .opacity(modelo.ocupado ? 0.6 : 1)
        .padding(.top, 4)

        if let error = modelo.error {
            Aviso(error)
                .accessibilityIdentifier("login.error")
            if modelo.ofrecerPortal { BotonPortalAcceso { abrirPortal() } }
        } else if let aviso = auth.avisoDeCierre {
            // Cierre que la persona no pidió ("Tu sesión venció…"); se quita al volver a entrar
            Aviso(aviso, tipo: .info)
                .accessibilityIdentifier("login.aviso")
            if let terminado = auth.accesoTerminado {
                BotonExportarViajes(ambito: terminado.ambito, variante: .sobreAzul)
                if terminado.portal { BotonPortalAcceso { abrirPortal() } }
            }
        }

        BotonPrimario(entrando ? "Iniciando sesión…" : "Iniciar sesión", simbolo: "arrow.right.to.line",
                      variante: .fantasma, cargando: entrando) { enviar() }
            .disabled(!entrando && (modelo.ocupado || !modelo.formularioValido))
            .shadow(color: Paleta.sombra, radius: 12, x: 0, y: 10)
            .accessibilityIdentifier("login.submit")

        VStack(spacing: 10) {
            BotonPrimario(verificando ? "Verificando…" : "Usar \(tipoBiometria.nombre)", simbolo: tipoBiometria.simbolo,
                          variante: .sobreAzul, cargando: verificando) {
                foco = nil
                modelo.entrarConBiometria(auth)
            }
            .disabled(!verificando && modelo.ocupado)
            .accessibilityIdentifier("login.biometria")
            if !auth.loginBiometricoActivo {
                Text("Actívala después de iniciar sesión por primera vez.")
                    .font(.etiqueta)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }

        TextoVersion()
    }

    private func abrirPortal() {
        if let url = PortalCliente.login(subdominio: auth.subdominioOficina) { abrirURL(url) }
    }

    private func enviar() {
        foco = nil
        modelo.iniciarSesion(auth)
    }

    // MARK: Alertas

    private var pidiendoMFA: Binding<Bool> {
        Binding(get: { modelo.oficinaConMFA != nil }, set: { if !$0 { modelo.oficinaConMFA = nil } })
    }

    private var confirmandoToma: Binding<Bool> {
        Binding(get: { modelo.ticketSesionActiva != nil }, set: { if !$0 { modelo.ticketSesionActiva = nil } })
    }

    private var mostrandoAlerta: Binding<Bool> {
        Binding(get: { modelo.alerta != nil }, set: { if !$0 { modelo.alerta = nil } })
    }
}

/// "Abrir el portal del cliente", bajo un aviso de acceso.
struct BotonPortalAcceso: View {
    let accion: () -> Void

    var body: some View {
        BotonPrimario(TextosAccesoApp.abrirPortal, simbolo: "safari", variante: .sobreAzul, tamano: .pequeno, accion: accion)
            .accessibilityIdentifier("login.portal")
    }
}

/// Mensaje de validación bajo un campo, en blanco sobre el azul.
private struct ErrorDeCampo: View {
    private let mensaje: String

    init(_ mensaje: String) { self.mensaje = mensaje }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
            Text(mensaje)
        }
        .font(.inter(13, .seminegrita, relativa: .footnote))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, -4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(mensaje)")
    }
}

#Preview("Acceso") {
    PantallaLogin().conDatosDeMuestra(conSesion: false)
}

#Preview("Selección de oficina") {
    PantallaLogin(modelo: ModeloAcceso(oficinas: DatosMuestra.oficinas, referencia: "ref-muestra"))
        .conDatosDeMuestra(conSesion: false)
}
