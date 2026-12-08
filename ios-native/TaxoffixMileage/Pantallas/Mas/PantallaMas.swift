import SwiftUI

/// Pestaña "Más" (diseño "P · 14 Más (menú)"): el menú con todas las secciones del portal.
/// Es la raíz de la quinta pestaña y dueña de su `NavigationStack`; cada fila empuja su pantalla.
///
/// Otras pantallas abren una sección con `estadoApp.abrirEnMas(.perfil)` (ver `EstadoApp`).
struct PantallaMas: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(ControlBarraPestanas.self) private var barra: ControlBarraPestanas?

    @State private var ruta: [DestinoMas] = []
    @State private var aviso: AvisoFlotantePerfil?
    @State private var confirmarCierre = false
    @State private var cerrando = false

    init() {}

    private var resumen: ResumenPortal { ResumenPortal(dependencias) }

    var body: some View {
        NavigationStack(path: $ruta) {
            menu
                .navigationDestination(for: DestinoMas.self) { destino in
                    pantalla(destino).cubreBarraPestanas()
                }
                .toolbar(.hidden, for: .navigationBar)
        }
        // Peticiones de otras pantallas (avatar del inicio, fila "Cuenta" de ajustes, engranaje del perfil)
        .onChange(of: estadoApp.destinoMas, initial: true) { _, destino in
            guard let destino else { return }
            atender(destino, apilado: estadoApp.destinoMasApilado)
            estadoApp.destinoMasAtendido()
        }
        // Tocar de nuevo la pestaña activa vuelve al menú.
        .onChange(of: barra?.repeticiones(de: .mas) ?? 0) { _, _ in ruta.removeAll() }
        // Las pestañas siguen vivas al cambiar de una a otra: al volver se refrescan los contadores.
        .onChange(of: estadoApp.pestana) { _, nueva in
            if nueva == .mas { estadoApp.trasElCambio(a: .mas) { await resumen.refrescar() } }
        }
        .task { await resumen.refrescar() }
        .alert("Cerrar sesión", isPresented: $confirmarCierre) {
            Button("Cancelar", role: .cancel) {}
            Button("Cerrar sesión", role: .destructive) { cerrarSesion() }
        } message: {
            Text("¿Estás seguro de que deseas cerrar sesión?")
        }
    }

    // MARK: - Menú

    private var menu: some View {
        let resumen = resumen
        return ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                EncabezadoPagina("Más", subtitulo: "Todas las secciones de tu portal")

                ListaTarjeta {
                    fila(.solicitudes, resumen)
                    fila(.documentos, resumen)
                    fila(.finanzas, resumen)
                }
                ListaTarjeta {
                    fila(.calendario, resumen)
                    fila(.reuniones, resumen)
                    fila(.llamadas, resumen)
                    fila(.soporte, resumen)
                }
                ListaTarjeta {
                    fila(.notificaciones, resumen)
                    fila(.perfil, resumen)
                    fila(.ajustes, resumen)
                }

                botonCerrarSesion
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .refreshable { await resumen.refrescar() }
        .fondoCielo()
        .avisoFlotantePerfil($aviso)
    }

    private func fila(_ destino: DestinoMas, _ resumen: ResumenPortal) -> some View {
        FilaMas(
            titulo: destino.tituloEnMenu,
            simbolo: destino.simbolo,
            valor: resumen.valor(de: destino),
            bloqueada: resumen.motivoNoDisponible(destino) != nil
        ) {
            ruta.append(destino)
        }
        .accessibilityIdentifier("mas.\(destino.rawValue)")
    }

    /// Píldora blanca de 56 pt con texto rojo, como en el diseño.
    private var botonCerrarSesion: some View {
        Button { confirmarCierre = true } label: {
            HStack(spacing: 8) {
                if cerrando {
                    ProgressView().tint(Paleta.rojo)
                } else {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 16, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text("Cerrar sesión").font(.boton)
            }
            .foregroundStyle(Paleta.rojo)
            .frame(maxWidth: .infinity, minHeight: Medidas.altoBoton)
            .background(Paleta.tarjeta, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(cerrando)
        .accessibilityIdentifier("mas.cerrarSesion")
    }

    // MARK: - Navegación

    @ViewBuilder
    private func pantalla(_ destino: DestinoMas) -> some View {
        if let motivo = resumen.motivoNoDisponible(destino) {
            PantallaModuloNoDisponible(titulo: destino.tituloEnMenu, simbolo: destino.simbolo, motivo: motivo)
        } else {
            switch destino {
            case .solicitudes: PantallaSolicitudes()
            case .documentos: PantallaDocumentos()
            case .finanzas: PantallaFinanzas()
            case .calendario: PantallaCalendario()
            case .reuniones:
                PantallaReuniones(idReunion: estadoApp.idReunionPorAbrir)
                    .onDisappear { estadoApp.idReunionPorAbrir = nil }
            case .llamadas: PantallaLlamadas()
            case .soporte: PantallaSoporte()
            case .notificaciones: PantallaNotificaciones()
            case .perfil: PantallaPerfil()
            case .ajustes: PantallaAjustes()
            }
        }
    }

    /// Desde otra pestaña el destino queda justo encima del menú. Desde una pantalla de "Más" se vuelve a él
    /// si ya estaba en la pila (Ajustes → "Cuenta" → Perfil) o se apila encima (Perfil → engranaje → Ajustes).
    private func atender(_ destino: DestinoMas, apilado: Bool) {
        if apilado, let indice = ruta.firstIndex(of: destino) {
            ruta.removeSubrange((indice + 1)...)
        } else if apilado {
            ruta.append(destino)
        } else if ruta != [destino] {
            ruta = [destino]
        }
    }

    // MARK: - Cierre de sesión (misma confirmación que el perfil)

    private func cerrarSesion() {
        guard !cerrando else { return }
        cerrando = true
        Task {
            defer { cerrando = false }
            do {
                try await dependencias.autenticacion.cerrarSesion()   // la raíz de la app pasa sola al login
            } catch {
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "Error cerrando sesión"), tono: .peligro)
            }
        }
    }
}

// MARK: - Textos e iconos de cada sección

extension DestinoMas {
    /// Nombre de la sección en el menú "Más".
    var tituloEnMenu: String {
        switch self {
        case .solicitudes: return "Solicitudes"
        case .documentos: return "Documentos"
        case .finanzas: return "Finanzas"
        case .calendario: return "Calendario"
        case .reuniones: return "Reuniones"
        case .llamadas: return "Llamadas"
        case .soporte: return "Soporte"
        case .notificaciones: return "Notificaciones"
        case .perfil: return "Perfil y vehículos"
        case .ajustes: return "Ajustes"
        }
    }

    /// SF Symbol equivalente al icono del diseño.
    var simbolo: String {
        switch self {
        case .solicitudes: return "list.clipboard"
        case .documentos: return "folder"
        case .finanzas: return "chart.bar"
        case .calendario: return "calendar"
        case .reuniones: return "video"
        case .llamadas: return "phone"
        case .soporte: return "lifepreserver"
        case .notificaciones: return "bell"
        case .perfil: return "person"
        case .ajustes: return "gearshape"
        }
    }
}

// MARK: - Fila del menú

/// Valor al final de una fila del menú ("2 por hacer", "1 en vivo"), con su color.
struct ValorFilaMas: Equatable {
    enum Tono { case apagado, primario, verde, rojo }

    let texto: String
    var tono: Tono = .apagado

    var color: Color {
        switch tono {
        case .apagado: return Paleta.apagado
        case .primario: return Paleta.primario
        case .verde: return Paleta.verde
        case .rojo: return Paleta.rojo
        }
    }
}

/// Fila "V2/SettingRow" del diseño: mosaico neutro de 40 pt, etiqueta de 15 seminegrita, valor de 14 y flecha.
/// Una sección no disponible para la cuenta cambia el valor por un candado.
private struct FilaMas: View {
    let titulo: String
    let simbolo: String
    let valor: ValorFilaMas?
    let bloqueada: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: simbolo)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(bloqueada ? Paleta.apagado : Paleta.tinta)
                    .frame(width: Medidas.ladoMosaicoAjuste, height: Medidas.ladoMosaicoAjuste)
                    .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(titulo)
                    .font(.inter(15, .seminegrita, relativa: .subheadline))
                    .foregroundStyle(bloqueada ? Paleta.apagado : Paleta.tinta)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if bloqueada {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityHidden(true)
                } else if let valor {
                    Text(valor.texto)
                        .font(.detalleFuerte)
                        .foregroundStyle(valor.color)
                        .multilineTextAlignment(.trailing)
                }
                FlechaFila()
            }
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .separadorDeFila()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo)
        .accessibilityValue(bloqueada ? "No disponible para tu cuenta" : (valor?.texto ?? ""))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Sección no disponible

/// Lo que se abre al tocar una sección bloqueada: explica por qué no está disponible para esta cuenta.
struct PantallaModuloNoDisponible: View {
    @Environment(\.dismiss) private var volver
    private let titulo: String
    private let simbolo: String
    private let motivo: String

    init(titulo: String, simbolo: String, motivo: String) {
        self.titulo = titulo
        self.simbolo = simbolo
        self.motivo = motivo
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                EncabezadoPagina(titulo, subtitulo: "No disponible para tu cuenta")
                Tarjeta {
                    EstadoVacio(simbolo: "lock", titulo: "\(titulo) no está disponible", mensaje: motivo)
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
    }
}

#Preview("Más") {
    PantallaMas().conDatosDeMuestra()
}

#Preview("Sección no disponible") {
    NavigationStack {
        PantallaModuloNoDisponible(titulo: "Finanzas", simbolo: "chart.bar",
                                   motivo: "Tu oficina no tiene activado este módulo. Pídeselo a tu preparador.")
    }
    .conDatosDeMuestra()
}
