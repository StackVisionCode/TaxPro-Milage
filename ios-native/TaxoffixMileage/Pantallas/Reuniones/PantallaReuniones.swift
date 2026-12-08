import SwiftUI

/// Reuniones con la oficina (`customer-meetings-dashboard`): próximas y en vivo / pasadas, la reunión en vivo
/// destacada, unirse con código, ficha y grabación de las pasadas. El cliente solo se une: nunca agenda.
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaReuniones: View {
    @Environment(Dependencias.self) private var dependencias

    /// Reunión pedida por un aviso (`?meetingId=` en la web): si ya se hizo abre su ficha; si no, su antesala.
    private let idReunionEnlazada: String?

    @State private var ambito = AmbitoReuniones.proximas
    @State private var destino: DestinoReunion?
    @State private var codigoAbierto = false
    @State private var codigoPendiente: String?
    @State private var ficha: ReunionResumen?
    @State private var grabacion: RutaGrabacion?
    @State private var enlaceResuelto = false

    init(idReunion: String? = nil) { idReunionEnlazada = idReunion }

    var body: some View {
        let servicio = dependencias.reuniones
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorComunicacion {
                    if servicio.acceso.estaDisponible {
                        BotonVidrio("Unirse con código", simbolo: "keyboard", simboloAlFinal: false) { codigoAbierto = true }
                    }
                }
                EncabezadoPagina("Reuniones", subtitulo: "Videollamadas con tu oficina")
                if servicio.acceso.estaDisponible {
                    FilaDeChips(AmbitoReuniones.allCases, seleccion: $ambito) { $0.titulo }
                        .padding(.horizontal, -Medidas.margen)
                    contenido(servicio)
                } else {
                    ModuloComunicacionNoDisponible(modulo: "Reuniones", acceso: servicio.acceso, simbolo: "video")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .refreshable { await servicio.cargar(ambito, silencioso: true) }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .navigationDestination(item: $ficha) { reunion in
            PantallaDetalleReunion(reunion: reunion).cubreBarraPestanas()
        }
        .navigationDestination(item: $grabacion) { PantallaGrabacion($0).cubreBarraPestanas() }
        .presentaAntesalaReunion($destino)
        .sheet(isPresented: $codigoAbierto, onDismiss: {
            // La antesala se abre cuando la hoja ya terminó de cerrarse
            if let codigo = codigoPendiente { destino = .codigo(codigo) }
            codigoPendiente = nil
        }) {
            HojaUnirseConCodigo { codigo in codigoPendiente = codigo }
        }
        .task { await servicio.refrescarAcceso() }
        .task(id: ambito) {
            // Con datos ya cargados se refresca sin indicador
            await servicio.cargar(ambito, silencioso: servicio.cargada(ambito))
            await abrirEnlazada()
        }
    }

    // MARK: - Contenido

    @ViewBuilder private func contenido(_ servicio: any ServicioReuniones) -> some View {
        let lista = servicio.lista(ambito)
        if !servicio.cargada(ambito), servicio.error(ambito) == nil {
            Esqueleto(alto: 168, radio: Medidas.radioVidrio)
            Esqueleto(alto: 150)
        } else if let error = servicio.error(ambito), lista.isEmpty {
            Aviso(error)
            BotonPrimario("Reintentar", variante: .suave, tamano: .pequeno) {
                Task { await servicio.cargar(ambito, silencioso: false) }
            }
        } else if lista.isEmpty {
            Tarjeta {
                EstadoVacio(simbolo: "video", titulo: ambito == .proximas ? "No hay reuniones programadas" : "Aún no hay reuniones pasadas",
                            mensaje: "Tu oficina te enviará una invitación cuando programe una reunión.")
            }
        } else {
            let enVivo = lista.filter(\.enVivo)
            let otras = lista.filter { !$0.enVivo }
            ForEach(enVivo) { reunion in
                TarjetaReunionEnVivo(reunion: reunion, anfitrion: servicio.nombreAnfitrion(de: reunion)) { abrir(reunion) }
            }
            if !otras.isEmpty {
                VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                    EncabezadoSeccion(ambito == .proximas ? "Programadas" : "Reuniones pasadas")
                    ListaTarjeta {
                        ForEach(otras) { reunion in
                            FilaReunion(reunion: reunion, pasada: ambito == .pasadas, alAbrir: { abrir(reunion) },
                                        alVerGrabacion: { grabacion = RutaGrabacion(origen: .reunion(reunion.id), titulo: reunion.title) })
                        }
                    }
                }
            }
        }
    }

    /// `openMeeting`: la ficha si ya se hizo; la antesala si está en vivo o agendada.
    private func abrir(_ reunion: ReunionResumen) {
        if reunion.tieneFicha { ficha = reunion }
        else if reunion.abrible { destino = .id(reunion.id) }
    }

    /// `resolveLinkedMeeting`: busca la reunión del enlace en Próximas y, si no está, en Pasadas.
    private func abrirEnlazada() async {
        guard let id = idReunionEnlazada, !enlaceResuelto else { return }
        let servicio = dependencias.reuniones
        if let reunion = servicio.lista(ambito).first(where: { $0.id == id }) {
            enlaceResuelto = true
            abrir(reunion)
        } else if ambito == .proximas, servicio.cargada(.proximas) {
            ambito = .pasadas
        } else if servicio.cargada(ambito) {
            enlaceResuelto = true
        }
    }
}

// MARK: - Tarjeta en vivo

/// La reunión en vivo: tarjeta con degradado azul, insignia "EN VIVO AHORA", título, línea y la píldora blanca.
private struct TarjetaReunionEnVivo: View {
    let reunion: ReunionResumen
    let anfitrion: String?
    let alUnirse: () -> Void

    private var linea: String {
        var partes: [String] = []
        if let fecha = reunion.startedAtUtc ?? reunion.scheduledForUtc { partes.append(FormatoComunicaciones.diaRelativo(fecha)) }
        let n = reunion.participantes
        partes.append(n == 1 ? "1 participante" : "\(n) participantes")
        if let anfitrion, !anfitrion.isEmpty { partes.append(anfitrion) }
        return partes.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(.white).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text("EN VIVO AHORA")
                        .font(.inter(11, .negrita, relativa: .caption2))
                        .tracking(0.6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.2), in: Capsule())
                Spacer()
                Image(systemName: "video")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityHidden(true)
            }
            Text(reunion.title)
                .font(.inter(22, .seminegrita, relativa: .title2))
                .tracking(-0.5)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .padding(.top, 14)
            Text(linea)
                .font(.inter(14, .medio, relativa: .subheadline))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.top, 4)
            BotonPrimario("Unirse ahora", variante: .fantasma, tamano: .pequeno, accion: alUnirse)
                .padding(.top, 18)
        }
        .padding(Medidas.rellenoVidrio)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Paleta.primario, Paleta.primarioClaro], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Fila

/// Fila de una reunión agendada o pasada: mosaico con el día, título, "Vie 20 nov · 10:00 AM · 30 min" y la acción.
private struct FilaReunion: View {
    let reunion: ReunionResumen
    let pasada: Bool
    let alAbrir: () -> Void
    let alVerGrabacion: () -> Void

    private var detalle: String {
        var partes = [FormatoComunicaciones.diaYHora(reunion.fecha)]
        if pasada {
            if reunion.participantes > 0 { partes.append(reunion.participantes == 1 ? "1 participante" : "\(reunion.participantes) participantes") }
            if let extra = reunion.detallePasada { partes.append(extra) }
        } else if let minutos = reunion.scheduledDurationMinutes, minutos > 0 {
            partes.append(FormatoDuracionComunicacion.duracion(minutos * 60) ?? "")
        }
        return partes.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Texto de la derecha: "Abrir" si es hoy, "Programada" si falta, "Detalles" para las pasadas con ficha.
    private var accion: (texto: String, color: Color)? {
        if reunion.tieneFicha { return ("Detalles", Paleta.primario) }
        if reunion.programada {
            let hoy = reunion.scheduledForUtc.map { FormatoComunicaciones.diasDesdeHoy($0) <= 0 } ?? true
            return hoy ? ("Abrir", Paleta.primario) : ("Programada", Paleta.apagado)
        }
        return (reunion.estadoTexto, Paleta.apagado)
    }

    private var tocable: Bool { reunion.tieneFicha || reunion.abrible }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: alAbrir) {
                HStack(spacing: 12) {
                    mosaico
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reunion.title)
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.tinta)
                        Text(detalle)
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let accion, !(pasada && reunion.tieneGrabacion) {
                        Text(accion.texto)
                            .font(.inter(13, .seminegrita, relativa: .footnote))
                            .foregroundStyle(accion.color)
                            .layoutPriority(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(EstiloPresionable())
            .disabled(!tocable)
            .accessibilityLabel("\(reunion.title). \(detalle). \(reunion.estadoTexto)")
            .accessibilityHint(reunion.tieneFicha ? "Ver los detalles" : (reunion.abrible ? "Abrir la antesala" : ""))
            if pasada, reunion.tieneGrabacion {
                Button(action: alVerGrabacion) {
                    Label("Grabación", systemImage: "play.circle")
                        .font(.inter(13, .seminegrita, relativa: .footnote))
                        .foregroundStyle(Paleta.primario)
                        .padding(.horizontal, 12)
                        .frame(minHeight: Medidas.tactil)
                        .background(Paleta.primarioSuave, in: Capsule())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel("Grabación de \(reunion.title)")
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
        .separadorDeFila()
    }

    @ViewBuilder private var mosaico: some View {
        if let fecha = reunion.fecha {
            let partes = FormatoComunicaciones.mosaico(fecha)
            VStack(spacing: 0) {
                Text(partes.mes)
                    .font(.custom("Inter-Bold", fixedSize: 9))
                    .foregroundStyle(Paleta.apagado)
                Text(partes.dia)
                    .font(.custom("Inter-Bold", fixedSize: 17))
                    .foregroundStyle(Paleta.tinta)
            }
            .frame(width: Medidas.ladoMosaico, height: Medidas.ladoMosaico)
            .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioMosaico, style: .continuous))
            .accessibilityHidden(true)
        } else {
            Mosaico(simbolo: "video", tono: .neutro)
        }
    }
}

// MARK: - Unirse con código

/// Hoja "Unirse con código": valida el código contra el servidor y, si existe, abre la antesala.
struct HojaUnirseConCodigo: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    /// Recibe el código ya validado.
    let alEncontrar: (String) -> Void

    @State private var codigo = ""
    @State private var buscando = false
    @State private var error: String?
    @FocusState private var enfocado: Bool

    private var limpio: String { codigo.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Unirse con código").estiloTituloSeccion()
            Text("Escribe el código que te compartió tu oficina.")
                .font(.cuerpo)
                .foregroundStyle(Paleta.sub)
            CampoTexto("ABC123XYZ", texto: $codigo, simbolo: "keyboard")
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .monospaced()
                .submitLabel(.join)
                .focused($enfocado)
                .onSubmit { buscar() }
                .onChange(of: codigo) { _, _ in error = nil }
                .accessibilityLabel("Código de la reunión")
            if let error {
                Aviso(error)
            } else {
                Text("Ejemplo: ABC123XYZ")
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
                    .padding(.leading, Medidas.sangriaTitulo)
            }
            Spacer(minLength: 0)
            HStack(spacing: Medidas.separacionCorta) {
                BotonPrimario("Cancelar", variante: .suave, tamano: .pequeno) { cerrar() }
                BotonPrimario("Unirse", tamano: .pequeno, cargando: buscando) { buscar() }
                    .disabled(limpio.isEmpty)
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .background(Paleta.tarjeta.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Medidas.radioHoja)
        .onAppear { enfocado = true }
    }

    private func buscar() {
        let valor = limpio
        guard !valor.isEmpty, !buscando else { return }
        buscando = true
        error = nil
        Task {
            do {
                _ = try await dependencias.reuniones.buscarPorCodigo(valor)
                alEncontrar(valor)
                cerrar()
            } catch is CancellationError {
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? TextosReuniones.codigoNoEncontrado
            }
            buscando = false
        }
    }
}

#Preview("Reuniones") {
    NavigationStack { PantallaReuniones() }.conDatosDeMuestra()
}
