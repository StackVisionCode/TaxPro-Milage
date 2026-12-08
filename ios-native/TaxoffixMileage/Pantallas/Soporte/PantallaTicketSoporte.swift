import SwiftUI

/// Conversación de una solicitud de soporte (`ticket-chat.component.ts`): mensajes en lista plana firmados
/// "Tú" / "Soporte", compositor, y —si está resuelta o cerrada— solo lectura con "Reabrir".
/// Va empujada; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaTicketSoporte: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    let idTicket: String

    @State private var borrador = ""
    @State private var enviando = false
    @State private var reabriendo = false
    @State private var error: String?
    @FocusState private var escribiendo: Bool

    private static let idFinal = "final-del-hilo"

    var body: some View {
        let servicio = dependencias.soporte
        let ticket = servicio.ticket(id: idTicket)
        let hilo = servicio.hilo?.idTicket == idTicket ? servicio.hilo : nil
        let cerrado = (ticket?.terminado ?? false) || (hilo?.archivado ?? false)

        ScrollViewReader { lector in
            ScrollView {
                VStack(alignment: .leading, spacing: Medidas.separacion) {
                    BarraSuperiorComunicacion()
                    cabecera(ticket)
                    cuerpo(hilo, servicio)
                    Color.clear.frame(height: 1).id(Self.idFinal)
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, 12)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: hilo?.mensajes.count ?? 0) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { lector.scrollTo(Self.idFinal, anchor: .bottom) }
            }
            .onChange(of: escribiendo) { _, activo in
                if activo { withAnimation(.easeOut(duration: 0.2)) { lector.scrollTo(Self.idFinal, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if ticket != nil { pie(cerrado: cerrado) }
        }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .task(id: ticket?.conversationId) {
            guard let ticket else {
                // Entrada directa sin la bandeja cargada
                if !servicio.cargado { await servicio.cargar(silencioso: false) }
                return
            }
            if servicio.hilo?.idTicket != ticket.id { await servicio.abrirHilo(ticket) }
        }
        .onDisappear { if servicio.hilo?.idTicket == idTicket { servicio.cerrarHilo() } }
    }

    // MARK: - Cabecera

    @ViewBuilder private func cabecera(_ ticket: TicketSoporte?) -> some View {
        if let ticket {
            VStack(alignment: .leading, spacing: 8) {
                Text(ticket.subject).estiloTituloSeccion()
                HStack(spacing: 8) {
                    Insignia(ticket.estadoTitulo, tono: ticket.estadoTono)
                    Text("\(ticket.referencia) · \(ticket.categoriaTitulo)")
                        .font(.inter(12, .seminegrita, relativa: .caption))
                        .foregroundStyle(Paleta.apagado)
                }
            }
            .padding(.horizontal, Medidas.sangriaTitulo)
        } else if dependencias.soporte.cargado {
            Tarjeta {
                EstadoVacio(simbolo: "questionmark.circle", titulo: "Solicitud no encontrada",
                            mensaje: "Esta solicitud ya no está en tu bandeja.", tituloAccion: "Volver") { cerrar() }
            }
        } else if let errorCarga = dependencias.soporte.errorCarga {
            Aviso(errorCarga)
        } else {
            Esqueleto(alto: 64)
        }
    }

    // MARK: - Mensajes

    @ViewBuilder private func cuerpo(_ hilo: HiloTicket?, _ servicio: any ServicioSoporte) -> some View {
        if let hilo {
            if let errorHilo = hilo.error, hilo.mensajes.isEmpty {
                Aviso(errorHilo)
                BotonPrimario("Reintentar", variante: .suave, tamano: .pequeno) { Task { await servicio.recargarHilo() } }
            } else if hilo.cargando, hilo.mensajes.isEmpty {
                Esqueleto(alto: 64)
                Esqueleto(alto: 64)
                Esqueleto(alto: 64)
            } else if hilo.mensajes.isEmpty {
                Tarjeta {
                    EstadoVacio(simbolo: "bubble.left.and.bubble.right", titulo: "Aún no hay mensajes",
                                mensaje: "Escríbele a soporte aquí abajo.")
                }
            } else {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(hilo.mensajes) { mensaje in
                            FilaMensajeSoporte(mensaje: mensaje, mio: mensaje.senderId == miId)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// Id propio para firmar "Tú": el del perfil con sesión.
    private var miId: String { dependencias.autenticacion.cliente?.userId ?? "" }

    // MARK: - Pie

    @ViewBuilder private func pie(cerrado: Bool) -> some View {
        VStack(spacing: 10) {
            if let error { Aviso(error) }
            if cerrado {
                Label("Esta solicitud está cerrada. Reábrela para seguir escribiendo.", systemImage: "lock")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                BotonPrimario("Reabrir solicitud", simbolo: "arrow.uturn.backward", tamano: .pequeno, cargando: reabriendo) { reabrir() }
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("Escribe un mensaje…", text: $borrador, axis: .vertical)
                        .lineLimit(1...5)
                        .font(.cuerpo)
                        .foregroundStyle(Paleta.tinta)
                        .focused($escribiendo)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)
                        .frame(minHeight: Medidas.altoBusqueda)
                        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .onChange(of: borrador) { _, nuevo in
                            if nuevo.count > LimitesSoporte.mensaje { borrador = String(nuevo.prefix(LimitesSoporte.mensaje)) }
                        }
                        .accessibilityLabel("Mensaje")
                    if enviando {
                        CargadorInfinito(tamano: 36, etiqueta: "Enviando")
                            .frame(width: Medidas.altoBusqueda, height: Medidas.altoBusqueda)
                    } else {
                        BotonRedondo(simbolo: "arrow.up", etiqueta: "Enviar mensaje", lado: Medidas.altoBusqueda) { enviar() }
                            .disabled(borrador.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .opacity(borrador.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
                    }
                }
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    private func enviar() {
        let texto = borrador.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty, !enviando else { return }
        enviando = true
        error = nil
        Task {
            do {
                try await dependencias.soporte.enviar(texto)
                // Solo se limpia si no se siguió escribiendo mientras tanto
                if borrador.trimmingCharacters(in: .whitespacesAndNewlines) == texto { borrador = "" }
            } catch is CancellationError {
            } catch {
                self.error = TextosSoporte.errorAlEnviar(error)
            }
            enviando = false
        }
    }

    private func reabrir() {
        guard !reabriendo else { return }
        reabriendo = true
        error = nil
        Task {
            do { try await dependencias.soporte.reabrir(id: idTicket) }
            catch { self.error = TextosSoporte.errorAlReabrir(error) }
            reabriendo = false
        }
    }
}

/// Mensaje en lista plana: avatar, quién y cuándo, y el texto debajo. Lo propio se firma "Tú".
private struct FilaMensajeSoporte: View {
    let mensaje: MensajeHiloComunicacion
    let mio: Bool

    private var quien: String { mio ? "Tú" : (mensaje.senderDisplayName?.isEmpty == false ? mensaje.senderDisplayName! : "Soporte") }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if mio {
                Mosaico(simbolo: "person.fill", tono: .neutro, forma: .circular, lado: 34)
            } else {
                Mosaico(simbolo: "lifepreserver", tono: .cielo, forma: .circular, lado: 34)
            }
            VStack(alignment: .leading, spacing: 4) {
                (Text(quien).font(.inter(13, .seminegrita, relativa: .footnote)).foregroundColor(Paleta.tinta)
                    + Text("  \(FormatoComunicaciones.horaODia(mensaje.createdAtUtc))\(mensaje.editado ? " · editado" : "")")
                        .font(.inter(12, .regular, relativa: .caption)).foregroundColor(Paleta.apagado))
                Text(mensaje.texto)
                    .font(.cuerpo)
                    .foregroundStyle(mensaje.eliminado || !mensaje.esTexto ? Paleta.apagado : Paleta.tinta)
                    .italic(mensaje.eliminado)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Conversación de soporte") {
    NavigationStack { PantallaTicketSoporte(idTicket: "48291") }.conDatosDeMuestra()
}

#Preview("Solicitud cerrada") {
    NavigationStack { PantallaTicketSoporte(idTicket: "47201") }.conDatosDeMuestra()
}
