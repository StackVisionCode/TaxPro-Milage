import SwiftUI

/// Soporte (`customer-support.component.ts`): bandeja de solicitudes activas y cerradas con sus respuestas sin
/// leer, búsqueda, conversación de cada solicitud y "Nueva solicitud". Los tickets van al soporte de la plataforma.
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaSoporte: View {
    @Environment(Dependencias.self) private var dependencias

    /// Ticket que se abre al entrar (enlace de un aviso, `?ticket=` en la web).
    private let idTicketEnlazado: String?

    @State private var filtro = FiltroSoporte.activas
    @State private var busqueda = ""
    @State private var formularioAbierto = false
    @State private var ticketAbierto: String?
    /// Ticket recién creado o enlazado, hasta que se pueda abrir.
    @State private var ticketPendiente: String?

    init(idTicket: String? = nil) {
        idTicketEnlazado = idTicket
        _ticketPendiente = State(initialValue: idTicket)
    }

    var body: some View {
        let servicio = dependencias.soporte
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorComunicacion {
                    if servicio.acceso.estaDisponible { botonNueva }
                }
                EncabezadoPagina("Soporte", subtitulo: subtitulo(servicio))
                if servicio.acceso.estaDisponible {
                    CampoBusqueda("Buscar solicitudes", texto: $busqueda)
                    chips(servicio)
                    lista(servicio)
                } else {
                    ModuloComunicacionNoDisponible(modulo: "Soporte", acceso: servicio.acceso, simbolo: "lifepreserver")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await servicio.cargar(silencioso: true) }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .navigationDestination(item: $ticketAbierto) { id in
            PantallaTicketSoporte(idTicket: id).cubreBarraPestanas()
        }
        .sheet(isPresented: $formularioAbierto, onDismiss: abrirPendiente) {
            HojaNuevaSolicitud { id in ticketPendiente = id }
        }
        .task {
            await servicio.refrescarAcceso()
            // Al volver de una conversación la lista se refresca sin indicador
            await servicio.cargar(silencioso: servicio.cargado)
            if !formularioAbierto { abrirPendiente() }
        }
    }

    private func subtitulo(_ servicio: any ServicioSoporte) -> String {
        guard servicio.acceso.estaDisponible, servicio.cargado else { return "Ayuda con tu cuenta del portal" }
        let n = servicio.activas.count
        return "Ayuda con tu cuenta del portal · \(n) \(n == 1 ? "activa" : "activas")"
    }

    private var botonNueva: some View {
        Button { formularioAbierto = true } label: {
            Label("Nueva", systemImage: "plus")
                .font(.pildora)
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: Medidas.tactil)
                .background(Paleta.primario, in: Capsule())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel("Nueva solicitud")
    }

    private func chips(_ servicio: any ServicioSoporte) -> some View {
        HStack(spacing: Medidas.separacionCorta) {
            chip(.activas, "Activas · \(servicio.activas.count)", sinLeer: servicio.sinLeerActivas)
            chip(.cerradas, "Cerradas · \(servicio.cerradas.count)", sinLeer: servicio.sinLeerCerradas)
            Spacer(minLength: 0)
        }
    }

    private func chip(_ valor: FiltroSoporte, _ titulo: String, sinLeer: Int) -> some View {
        Chip(titulo, seleccionado: filtro == valor) {
            withAnimation(.easeOut(duration: 0.2)) { filtro = valor }
        }
        .overlay(alignment: .topTrailing) {
            if sinLeer > 0 {
                Circle().fill(Paleta.rojo).frame(width: 10, height: 10)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                    .offset(x: 1, y: 3)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityValue(sinLeer > 0 ? "\(sinLeer) \(sinLeer == 1 ? "respuesta nueva" : "respuestas nuevas")" : "")
    }

    // MARK: - Lista

    @ViewBuilder private func lista(_ servicio: any ServicioSoporte) -> some View {
        if !servicio.cargado, servicio.errorCarga == nil {
            Esqueleto(alto: 150)
            Esqueleto(alto: 130)
        } else if let error = servicio.errorCarga, servicio.tickets.isEmpty {
            Aviso(error)
            BotonPrimario("Reintentar", variante: .suave, tamano: .pequeno) { Task { await servicio.cargar(silencioso: false) } }
        } else {
            let filas = servicio.filas(filtro, busqueda: busqueda)
            if filas.isEmpty {
                Tarjeta { vacio(servicio) }
            } else {
                ForEach(filas) { ticket in
                    TarjetaTicket(ticket: ticket) { ticketAbierto = ticket.id }
                }
            }
        }
    }

    @ViewBuilder private func vacio(_ servicio: any ServicioSoporte) -> some View {
        if !busqueda.trimmingCharacters(in: .whitespaces).isEmpty {
            EstadoVacio(simbolo: "magnifyingglass", titulo: "Sin resultados", mensaje: "Prueba con otro asunto o borra la búsqueda.")
        } else if filtro == .activas {
            EstadoVacio(simbolo: "lifepreserver", titulo: "No tienes solicitudes activas",
                        mensaje: "Cuéntanos qué necesitas y el equipo de soporte te responderá aquí.",
                        tituloAccion: "Nueva solicitud") { formularioAbierto = true }
        } else {
            EstadoVacio(simbolo: "checkmark.circle", titulo: "Sin solicitudes cerradas",
                        mensaje: "Las solicitudes resueltas o cerradas aparecerán aquí.")
        }
    }

    /// Abre el ticket pendiente (recién creado o enlazado) cuando ya está en la lista.
    private func abrirPendiente() {
        guard let id = ticketPendiente, let ticket = dependencias.soporte.ticket(id: id) else {
            if dependencias.soporte.cargado { ticketPendiente = nil }
            return
        }
        ticketPendiente = nil
        filtro = ticket.terminado ? .cerradas : .activas
        ticketAbierto = ticket.id
    }
}

/// Tarjeta de una solicitud: insignia de estado, hora, asunto, vista previa y la línea "#48291 · Técnico · 1 respuesta nueva".
private struct TarjetaTicket: View {
    let ticket: TicketSoporte
    let accion: () -> Void

    private var nuevas: String? {
        guard ticket.sinLeer > 0 else { return nil }
        return ticket.sinLeer == 1 ? "1 respuesta nueva" : "\(ticket.sinLeer) respuestas nuevas"
    }

    var body: some View {
        Button(action: accion) {
            Tarjeta {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Insignia(ticket.estadoTitulo, tono: ticket.estadoTono)
                        Spacer()
                        Text(FormatoComunicaciones.horaODia(ticket.actividad))
                            .font(.inter(12, .medio, relativa: .caption))
                            .foregroundStyle(Paleta.apagado)
                    }
                    Text(ticket.subject)
                        .font(.inter(17, .seminegrita, relativa: .headline))
                        .tracking(-0.3)
                        .foregroundStyle(Paleta.tinta)
                        .multilineTextAlignment(.leading)
                    Text(ticket.vistaPrevia)
                        .font(.inter(14, .regular, relativa: .subheadline))
                        .foregroundStyle(Paleta.apagado)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    (Text("\(ticket.referencia) · \(ticket.categoriaTitulo)").foregroundColor(nuevas == nil ? Paleta.apagado : Paleta.primario)
                        + Text(nuevas.map { " · \($0)" } ?? "").foregroundColor(Paleta.primario))
                        .font(.inter(12, .seminegrita, relativa: .caption))
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ticket.subject). \(ticket.estadoTitulo). \(ticket.vistaPrevia). \(ticket.categoriaTitulo)\(nuevas.map { ". \($0)" } ?? "")")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Nueva solicitud

/// Formulario "Nueva solicitud": asunto con contador, categoría y un mensaje opcional.
struct HojaNuevaSolicitud: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    /// Recibe el id del ticket creado (la bandeja abre su conversación).
    let alCrear: (String) -> Void

    @State private var asunto = ""
    @State private var categoria = CategoriaTicket.otro
    @State private var mensaje = ""
    @State private var tocado = false
    @State private var enviando = false
    @State private var error: String?

    private var asuntoVacio: Bool { asunto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Nueva solicitud").estiloTituloSeccion()
                Text("Cuéntanos qué necesitas. El equipo de soporte te responde en esta misma conversación.")
                    .font(.cuerpo)
                    .foregroundStyle(Paleta.sub)

                VStack(alignment: .leading, spacing: 6) {
                    etiqueta("Asunto", contador: "\(asunto.count)/\(LimitesSoporte.asunto)")
                    CampoTexto("¿En qué te ayudamos?", texto: $asunto)
                        .onChange(of: asunto) { _, nuevo in
                            if nuevo.count > LimitesSoporte.asunto { asunto = String(nuevo.prefix(LimitesSoporte.asunto)) }
                        }
                        .accessibilityLabel("Asunto")
                    if tocado, asuntoVacio {
                        Text("Escribe un asunto.")
                            .font(.detalle)
                            .foregroundStyle(Paleta.rojo)
                            .padding(.leading, Medidas.sangriaTitulo)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    etiqueta("Categoría", contador: nil)
                    FilaDeChips(CategoriaTicket.allCases, seleccion: $categoria) { $0.titulo }
                        .padding(.horizontal, -Medidas.margen)
                }

                VStack(alignment: .leading, spacing: 6) {
                    etiqueta("Mensaje (opcional)", contador: "\(mensaje.count)/\(LimitesSoporte.mensaje)")
                    TextField("Añade los detalles que nos ayuden a entenderlo.", text: $mensaje, axis: .vertical)
                        .lineLimit(4...10)
                        .font(.cuerpo)
                        .foregroundStyle(Paleta.tinta)
                        .padding(16)
                        .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
                        .onChange(of: mensaje) { _, nuevo in
                            if nuevo.count > LimitesSoporte.mensaje { mensaje = String(nuevo.prefix(LimitesSoporte.mensaje)) }
                        }
                        .accessibilityLabel("Mensaje, opcional")
                }

                if let error { Aviso(error) }

                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Cancelar", variante: .suave, tamano: .pequeno) { cerrar() }
                        .disabled(enviando)
                    BotonPrimario("Enviar", tamano: .pequeno, cargando: enviando) { enviar() }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 28)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paleta.tarjeta.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Medidas.radioHoja)
        .interactiveDismissDisabled(enviando)
    }

    private func etiqueta(_ titulo: String, contador: String?) -> some View {
        HStack {
            Text(titulo).font(.detalleFuerte).foregroundStyle(Paleta.sub)
            Spacer()
            if let contador {
                Text(contador).font(.inter(12, .regular, relativa: .caption)).monospacedDigit().foregroundStyle(Paleta.apagado)
            }
        }
        .padding(.horizontal, Medidas.sangriaTitulo)
    }

    private func enviar() {
        tocado = true
        guard !asuntoVacio, !enviando else { return }
        enviando = true
        error = nil
        Task {
            do {
                let id = try await dependencias.soporte.crear(asunto: asunto, categoria: categoria, mensaje: mensaje)
                alCrear(id)
                cerrar()
            } catch is CancellationError {
            } catch {
                self.error = TextosSoporte.errorAlCrear(error)
            }
            enviando = false
        }
    }
}

#Preview("Soporte") {
    NavigationStack { PantallaSoporte() }.conDatosDeMuestra()
}

#Preview("Nueva solicitud") {
    Color.clear.sheet(isPresented: .constant(true)) { HojaNuevaSolicitud { _ in } }.conDatosDeMuestra()
}
