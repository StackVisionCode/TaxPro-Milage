import SwiftUI

/// Ficha de una reunión pasada (`meeting-details-dialog`): cuándo fue, cuánto duró, por qué terminó, quién
/// estuvo y cuánto tiempo, su grabación y el chat de la sala en solo lectura.
/// Va empujada; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaDetalleReunion: View {
    @Environment(Dependencias.self) private var dependencias

    let reunion: ReunionResumen

    @State private var ficha: FichaReunion?
    @State private var cargando = true
    @State private var mensajeError: String?
    @State private var intento = 0
    @State private var grabacion: RutaGrabacion?

    @State private var chatAbierto = false
    @State private var mensajes: [MensajeHiloComunicacion] = []
    @State private var cargandoChat = false
    @State private var errorChat = false
    @State private var chatAntes: String?
    @State private var chatCargado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorComunicacion()
                EncabezadoPagina(reunion.title, subtitulo: "Detalles de la reunión")
                if cargando {
                    Esqueleto(alto: 150)
                    Esqueleto(alto: 56)
                    Esqueleto(alto: 140)
                } else if let mensajeError {
                    Tarjeta {
                        EstadoVacio(simbolo: "exclamationmark.circle", titulo: "No se pudo cargar", mensaje: mensajeError,
                                    tituloAccion: "Reintentar") { intento += 1 }
                    }
                } else if let ficha {
                    datos(ficha)
                    if ficha.tieneGrabacion {
                        BotonPrimario("Ver la grabación", simbolo: "play.circle", variante: .fantasma, tamano: .pequeno) {
                            grabacion = RutaGrabacion(origen: .reunion(reunion.id), titulo: reunion.title)
                        }
                    }
                    participantes(ficha)
                    chat
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .navigationDestination(item: $grabacion) { PantallaGrabacion($0).cubreBarraPestanas() }
        .task(id: intento) { await cargar() }
    }

    // MARK: - Datos

    private func hechos(_ m: ReunionDeFicha) -> [(etiqueta: String, valor: String)] {
        var filas: [(String, String)] = []
        if let inicio = m.startedAtUtc {
            filas.append(("Fecha", FormatoComunicaciones.fechaConAnio(inicio)))
            let hora = FormatoComunicaciones.hora(inicio)
            filas.append(("Hora", m.endedAtUtc.map { "\(hora) – \(FormatoComunicaciones.hora($0))" } ?? hora))
        }
        if let duracion = FormatoDuracionComunicacion.duracion(m.durationSeconds) { filas.append(("Duración", duracion)) }
        if let motivo = m.motivoFin { filas.append(("Terminó", motivo)) }
        if let anfitrion = m.hostName, !anfitrion.isEmpty { filas.append(("Anfitrión", anfitrion)) }
        return filas
    }

    private func datos(_ ficha: FichaReunion) -> some View {
        let filas = hechos(ficha.meeting)
        return Tarjeta {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                      alignment: .leading, spacing: 14) {
                ForEach(filas, id: \.etiqueta) { fila in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fila.etiqueta.uppercased())
                            .font(.inter(11, .seminegrita, relativa: .caption2))
                            .tracking(0.5)
                            .foregroundStyle(Paleta.apagado)
                        Text(fila.valor)
                            .font(.detalleFuerte)
                            .foregroundStyle(Paleta.tinta)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func participantes(_ ficha: FichaReunion) -> some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Participantes · \(ficha.asistentes)")
            if ficha.participants.isEmpty {
                Tarjeta { Text("Nadie entró a esta reunión.").font(.detalle).foregroundStyle(Paleta.apagado) }
            } else {
                ListaTarjeta {
                    ForEach(ficha.participants) { p in
                        HStack(spacing: 12) {
                            Mosaico(iniciales: Mosaico.iniciales(de: p.displayName), tono: p.role == "Host" ? .cielo : .neutro, forma: .circular)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(p.displayName).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
                                    if let insignia = p.insignia { Insignia(insignia, tono: .cielo) }
                                }
                                let presencia = Self.presencia(p)
                                if !presencia.isEmpty {
                                    Text(presencia).font(.detalle).foregroundStyle(Paleta.apagado)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(p.estancia)
                                .font(.cuerpoFuerte)
                                .monospacedDigit()
                                .foregroundStyle(Paleta.tinta)
                                .accessibilityLabel("Tiempo en la reunión: \(p.estancia)")
                        }
                        .padding(.vertical, 12)
                        .frame(minHeight: Medidas.tactil)
                        .separadorDeFila()
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// "10:02 AM – 10:46 AM · entró 2 veces" (`presenceLine`).
    private static func presencia(_ p: ParticipanteReunion) -> String {
        let desde = FormatoComunicaciones.hora(p.firstJoinedAtUtc), hasta = FormatoComunicaciones.hora(p.lastLeftAtUtc)
        let rango = !desde.isEmpty && !hasta.isEmpty ? "\(desde) – \(hasta)" : desde
        guard let sesiones = p.sessions, sesiones > 1 else { return rango }
        return [rango, "entró \(sesiones) veces"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Chat

    private var chat: some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Chat", tituloAccion: chatAbierto ? "Ocultar" : "Mostrar",
                              simboloAccion: chatAbierto ? "chevron.up" : "chevron.down") { alternarChat() }
            if chatAbierto {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 14) {
                        if chatAntes != nil, !cargandoChat {
                            Button("Ver anteriores") { Task { await cargarChat() } }
                                .font(.inter(13, .seminegrita, relativa: .footnote))
                                .foregroundStyle(Paleta.primario)
                                .frame(minHeight: Medidas.tactil)
                        }
                        if errorChat {
                            Aviso("No pudimos cargar el chat.")
                            BotonPrimario("Reintentar", variante: .suave, tamano: .pequeno) { Task { await cargarChat() } }
                        }
                        if !cargandoChat, !errorChat, mensajes.isEmpty {
                            Text("No hubo mensajes en esta reunión.").font(.detalle).foregroundStyle(Paleta.apagado)
                        }
                        ForEach(mensajes) { mensaje in
                            VStack(alignment: .leading, spacing: 3) {
                                (Text(mensaje.senderDisplayName ?? "Participante").font(.inter(13, .seminegrita, relativa: .footnote)).foregroundColor(Paleta.tinta)
                                    + Text(" · \(FormatoComunicaciones.hora(mensaje.createdAtUtc))").font(.inter(12, .regular, relativa: .caption)).foregroundColor(Paleta.apagado))
                                Text(mensaje.texto)
                                    .font(.inter(15, .regular, relativa: .subheadline))
                                    .foregroundStyle(mensaje.eliminado || !mensaje.esTexto ? Paleta.apagado : Paleta.tinta)
                                    .italic(mensaje.eliminado)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                        if cargandoChat {
                            HStack(spacing: 10) {
                                CargadorInfinito(tamano: 28, etiqueta: "Cargando el chat")
                                Text("Cargando el chat…").font(.detalle).foregroundStyle(Paleta.apagado)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func alternarChat() {
        withAnimation(.easeOut(duration: 0.2)) { chatAbierto.toggle() }
        if chatAbierto, !chatCargado, !cargandoChat { Task { await cargarChat() } }
    }

    /// El API manda el más nuevo primero y pagina hacia atrás con `before`; aquí se ve el más viejo arriba.
    private func cargarChat() async {
        cargandoChat = true
        errorChat = false
        defer { cargandoChat = false }
        do {
            let pagina = try await dependencias.reuniones.chat(id: reunion.id, antes: chatAntes)
            let conocidos = Set(mensajes.map(\.id))
            mensajes = pagina.items.reversed().filter { !conocidos.contains($0.id) } + mensajes
            chatAntes = pagina.nextBeforeUtc
            chatCargado = true
        } catch {
            errorChat = true
        }
    }

    private func cargar() async {
        cargando = true
        mensajeError = nil
        do {
            ficha = try await dependencias.reuniones.ficha(id: reunion.id)
        } catch is CancellationError {
            return
        } catch {
            mensajeError = TextosReuniones.errorFicha(error)
        }
        cargando = false
    }
}

#Preview("Detalle de reunión") {
    NavigationStack { PantallaDetalleReunion(reunion: MuestrasReuniones.pasadas()[0]) }.conDatosDeMuestra()
}
