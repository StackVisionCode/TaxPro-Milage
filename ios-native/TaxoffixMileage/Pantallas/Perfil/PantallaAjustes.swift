import SwiftUI

/// Ajustes y soporte (`settings.page.ts`). Se empuja sobre cualquier `NavigationStack`: no crea el suyo.
struct PantallaAjustes: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var volver
    @Environment(\.pestanaAnfitriona) private var pestanaAnfitriona
    @Environment(\.openURL) private var abrirURL

    @State private var aviso: AvisoFlotantePerfil?
    @State private var mensajeCarga: String?
    @State private var mostrarFinanciero = false
    @State private var mostrarPersonalizacion = false
    @State private var mostrarEnlaces = false
    @State private var mostrarNotificaciones = false
    @State private var mostrarCambioCuenta = false
    @State private var mostrarSoporte = false

    init() {}

    // MARK: Contenido (mismo orden que `sections` en la app híbrida)

    private enum Accion: String {
        case cuenta, financiero, personalizacion, enlaces, notificaciones, cambiarCuenta, faq, soporte, actualizaciones
    }

    private struct Elemento: Identifiable {
        let simbolo: String
        let titulo: String
        let accion: Accion
        var id: String { accion.rawValue }
    }

    private struct Seccion: Identifiable {
        let titulo: String
        var insignia: String? = nil
        let elementos: [Elemento]
        var id: String { titulo }
    }

    private static let secciones: [Seccion] = [
        Seccion(titulo: "Configuración", elementos: [
            Elemento(simbolo: "person", titulo: "Cuenta", accion: .cuenta),
            Elemento(simbolo: "creditcard", titulo: "Financiero", accion: .financiero),
            Elemento(simbolo: "paintpalette", titulo: "Personalización", accion: .personalizacion),
            Elemento(simbolo: "link", titulo: "Enlaces", accion: .enlaces),
            Elemento(simbolo: "bell", titulo: "Notificaciones", accion: .notificaciones),
        ]),
        Seccion(titulo: "Gestión de Cuenta", insignia: "Nuevo", elementos: [
            Elemento(simbolo: "person.2", titulo: "Cambiar Cuenta", accion: .cambiarCuenta),
        ]),
        Seccion(titulo: "Soporte y FAQ", elementos: [
            Elemento(simbolo: "questionmark.circle", titulo: "Buscar FAQ", accion: .faq),
            Elemento(simbolo: "bubble.left", titulo: "Contactar Soporte", accion: .soporte),
        ]),
        Seccion(titulo: "App", elementos: [
            Elemento(simbolo: "arrow.triangle.2.circlepath", titulo: "Actualizaciones", accion: .actualizaciones),
        ]),
    ]

    /// Datos de soporte y enlaces, los mismos de la app híbrida.
    private enum Soporte {
        static let correo = "soporte@taxoffix.io"
        static let telefono = "+15551234567"
        static let whatsApp = "+15551234567"
        static let faq = "https://taxoffix.io/faq"
        static let sitio = "https://taxoffix.io"
        static let terminos = "https://taxoffix.io/terms"
        static let privacidad = "https://taxoffix.io/privacy"
    }

    // MARK: Vista

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                    .accessibilityIdentifier("ajustes.volver")

                EncabezadoPagina("Ajustes y soporte", subtitulo: "Configura la app y pide ayuda")

                ForEach(Self.secciones) { seccion in
                    VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(seccion.titulo)
                                .estiloTituloSeccion()
                                .accessibilityAddTraits(.isHeader)
                            if let insignia = seccion.insignia {
                                Insignia(insignia, tono: .lila)
                            }
                        }
                        .padding(.horizontal, Medidas.sangriaTitulo)

                        ListaTarjeta {
                            ForEach(seccion.elementos) { elemento in
                                fila(elemento)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .avisoFlotantePerfil($aviso)
        .cargaBloqueantePerfil(mensajeCarga)
        // Financiero
        .alert("Tasas de millaje del IRS", isPresented: $mostrarFinanciero) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text("La deducción se estima con la tasa oficial del IRS vigente en la fecha de cada viaje. Tu preparador confirma el importe final en tu declaración.")
        }
        // Cambiar cuenta
        .alert("Cambiar Cuenta", isPresented: $mostrarCambioCuenta) {
            Button("Cancelar", role: .cancel) {}
            Button("Cambiar") { cambiarCuenta() }
        } message: {
            Text("¿Deseas cerrar sesión y cambiar a otra cuenta?")
        }
        // Enlaces
        .confirmationDialog("Enlaces Útiles", isPresented: $mostrarEnlaces, titleVisibility: .visible) {
            Button("Sitio Web") { abrir(Soporte.sitio) }
            Button("Términos de Servicio") { abrir(Soporte.terminos) }
            Button("Política de Privacidad") { abrir(Soporte.privacidad) }
            Button("Cerrar", role: .cancel) {}
        } message: {
            Text("Accede a recursos adicionales")
        }
        // Soporte
        .confirmationDialog("Contactar Soporte", isPresented: $mostrarSoporte, titleVisibility: .visible) {
            Button("Email") { escribirCorreo() }
            Button("WhatsApp") { abrirWhatsApp() }
            Button("Llamar") { llamar() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("¿Cómo deseas contactarnos?")
        }
        .navigationDestination(isPresented: $mostrarNotificaciones) { PantallaAjustesNotificaciones().cubreBarraPestanas() }
        .sheet(isPresented: $mostrarPersonalizacion) {
            HojaPersonalizacion { aviso = AvisoFlotantePerfil("Configuración guardada", tono: .neutro) }
        }
    }

    @ViewBuilder
    private func fila(_ elemento: Elemento) -> some View {
        Group {
            switch elemento.accion {
            case .personalizacion:
                // La app solo tiene diseño claro por ahora
                FilaAjuste(elemento.titulo, simbolo: elemento.simbolo, valor: "Claro") { ejecutar(elemento.accion) }
            case .actualizaciones:
                FilaAjuste(elemento.titulo, simbolo: elemento.simbolo, valor: "v\(InfoAppPerfil.version)") { ejecutar(elemento.accion) }
            default:
                FilaAjuste(elemento.titulo, simbolo: elemento.simbolo, valor: "", flecha: true) { ejecutar(elemento.accion) }
            }
        }
        .accessibilityIdentifier("ajustes.\(elemento.accion.rawValue)")
    }

    // MARK: Acciones

    private func ejecutar(_ accion: Accion) {
        switch accion {
        case .cuenta:
            // La app híbrida navega al perfil; aquí vive en la pila de "Más"
            let dentroDeMas = pestanaAnfitriona == .mas
            estadoApp.abrirEnMas(.perfil)
            if !dentroDeMas { volver() }
        case .financiero: mostrarFinanciero = true
        case .personalizacion: mostrarPersonalizacion = true
        case .enlaces: mostrarEnlaces = true
        case .notificaciones: mostrarNotificaciones = true
        case .cambiarCuenta: mostrarCambioCuenta = true
        case .faq: abrir(Soporte.faq)
        case .soporte: mostrarSoporte = true
        case .actualizaciones:
            aviso = AvisoFlotantePerfil("Tu app está actualizada (v\(InfoAppPerfil.version))")
        }
    }

    /// Abre un enlace fuera de la app (Safari, Mail, Teléfono, WhatsApp).
    private func abrir(_ direccion: String, alAbrir: String? = nil, siFalla: String = "No se pudo abrir el enlace") {
        guard let url = URL(string: direccion) else {
            aviso = AvisoFlotantePerfil(siFalla, tono: .peligro)
            return
        }
        abrirURL(url) { abierto in
            if abierto {
                if let alAbrir { aviso = AvisoFlotantePerfil(alAbrir, tono: .neutro) }
            } else {
                aviso = AvisoFlotantePerfil(siFalla, tono: .peligro)
            }
        }
    }

    private func escribirCorreo() {
        var partes = URLComponents()
        partes.scheme = "mailto"
        partes.path = Soporte.correo
        partes.queryItems = [
            URLQueryItem(name: "subject", value: "Soporte TaxOffix"),
            URLQueryItem(name: "body", value: "Hola, necesito ayuda con...\n\n[Describe tu problema aquí]"),
        ]
        abrir(partes.string ?? "mailto:\(Soporte.correo)", alAbrir: "Abriendo aplicación de correo...",
              siFalla: "No hay una app de correo configurada. Escríbenos a \(Soporte.correo)")
    }

    private func abrirWhatsApp() {
        var partes = URLComponents(string: "https://wa.me/\(Soporte.whatsApp)")
        partes?.queryItems = [URLQueryItem(name: "text", value: "Hola, necesito ayuda con TaxOffix")]
        abrir(partes?.string ?? "https://wa.me/\(Soporte.whatsApp)", siFalla: "No se pudo abrir WhatsApp")
    }

    private func llamar() {
        abrir("tel:\(Soporte.telefono)", alAbrir: "Iniciando llamada...",
              siFalla: "Este dispositivo no puede hacer llamadas")
    }

    /// "Cambiar cuenta": cierra la sesión; la raíz de la app pasa sola al login.
    private func cambiarCuenta() {
        guard mensajeCarga == nil else { return }
        mensajeCarga = "Cerrando sesión…"
        Task {
            defer { mensajeCarga = nil }
            do {
                try await dependencias.autenticacion.cerrarSesion()
            } catch {
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "Error cerrando sesión"), tono: .peligro)
            }
        }
    }
}

// MARK: - Personalización

/// Personalización (`showCustomizationSettings` + "Más opciones"): modo oscuro, notificaciones, idioma y tamaño
/// del texto. Todo se guarda en `Preferencias` con las mismas claves que la app híbrida.
private struct HojaPersonalizacion: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar
    @Environment(\.openURL) private var abrirURL

    let alGuardar: () -> Void

    @State private var modoOscuro = false
    @State private var notificaciones = true
    @State private var idioma = "es"
    @State private var tamano = Preferencias.TamanoLetra.mediana
    @State private var cargado = false

    private static let idiomas = ["es", "en"]

    private static func nombreIdioma(_ codigo: String) -> String {
        switch codigo {
        case "es": return "Español"
        case "en": return "English"
        default: return codigo
        }
    }

    private static func nombreTamano(_ tamano: Preferencias.TamanoLetra) -> String {
        switch tamano {
        case .pequena: return "Pequeño"
        case .mediana: return "Normal"
        case .grande: return "Grande"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                Text("Personalización")
                    .estiloTituloSeccion()
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Medidas.sangriaTitulo)

                ListaTarjeta {
                    FilaAjuste("Modo oscuro",
                               descripcion: "Guardamos tu preferencia, pero todavía no se aplica: por ahora la app solo tiene diseño claro.",
                               simbolo: "moon", activo: $modoOscuro)
                    FilaAjuste("Notificaciones", descripcion: descripcionNotificaciones,
                               simbolo: "bell", activo: $notificaciones)
                    if permisoDenegado, let url = AvisosLocales.urlAjustes {
                        FilaAjuste("Abrir Ajustes", descripcion: "Permite las notificaciones de TaxOffix en los Ajustes de iOS.",
                                   simbolo: "gearshape", valor: "") { abrirURL(url) }
                            .accessibilityIdentifier("personalizacion.abrirAjustes")
                    }
                }

                ListaTarjeta {
                    FilaAjuste("Idioma",
                               descripcion: "La app está solo en español por ahora; guardamos tu preferencia.",
                               simbolo: "globe") {
                        MenuValorPerfil("Idioma", seleccion: $idioma,
                                        opciones: Self.idiomas.contains(idioma) ? Self.idiomas : Self.idiomas + [idioma],
                                        corto: Self.nombreIdioma, largo: Self.nombreIdioma)
                    }
                    FilaAjuste("Tamaño de texto",
                               descripcion: "El texto sigue el tamaño que elijas en los Ajustes de iOS; guardamos tu preferencia.",
                               simbolo: "textformat.size") {
                        MenuValorPerfil("Tamaño de texto", seleccion: $tamano,
                                        opciones: Preferencias.TamanoLetra.allCases,
                                        corto: Self.nombreTamano, largo: Self.nombreTamano)
                    }
                }

                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Cancelar", variante: .fantasma, tamano: .pequeno) { cerrar() }
                    BotonPrimario("Guardar", tamano: .pequeno) { guardar() }
                        .accessibilityIdentifier("personalizacion.guardar")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .fondoLienzo()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !cargado else { return }
            cargado = true
            let preferencias = dependencias.perfil.preferencias
            modoOscuro = preferencias.modoOscuro
            notificaciones = preferencias.notificaciones
            idioma = preferencias.idioma
            tamano = preferencias.tamanoLetra
        }
    }

    private var permisoDenegado: Bool { dependencias.avisos.permiso == .denegado }

    private var descripcionNotificaciones: String {
        permisoDenegado
            ? "Están desactivadas en los Ajustes de iOS: aunque las actives aquí, no llegarán."
            : "Mensajes, llamadas, avisos de tu oficina y recorridos en este iPhone"
    }

    private func guardar() {
        let preferencias = dependencias.perfil.preferencias
        preferencias.modoOscuro = modoOscuro
        preferencias.notificaciones = notificaciones
        preferencias.idioma = idioma
        preferencias.tamanoLetra = tamano
        // Si quedaron activadas y iOS todavía no preguntó, pregunta ahora
        let avisos = dependencias.avisos
        Task { await avisos.preferenciaCambiada() }
        alGuardar()
        cerrar()
    }
}

#Preview("Ajustes") {
    NavigationStack { PantallaAjustes() }.conDatosDeMuestra()
}

#Preview("Personalización") {
    Color.clear.sheet(isPresented: .constant(true)) { HojaPersonalizacion {} }.conDatosDeMuestra()
}
