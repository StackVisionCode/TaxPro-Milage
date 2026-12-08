import SwiftUI

/// Lo que el detalle le cuenta al calendario cuando la cita cambió.
enum CambioDeCita: Equatable {
    case respondida
    /// `eraSolicitud`: se retiró una solicitud sin confirmar, no una cita.
    case cancelada(eraSolicitud: Bool)
    case movida
}

/// Detalle de una cita (el cajón de `customer-calendar.component.html`): cuándo, con quién, tipo y dónde;
/// RSVP, entrar a la videollamada, y cancelar / retirar la solicitud o reprogramar cuando el servidor lo permite.
struct HojaDetalleCita: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    private enum Modo {
        case ver, cancelar, mover
    }

    @State private var cita: CitaPortal
    @State private var modo = Modo.ver
    @State private var error: String?
    @State private var respondiendo: RespuestaAsistente?
    @State private var ocupado = false
    @State private var motivo = ""
    @State private var huecoNuevo: HuecoReserva?
    @FocusState private var motivoEnfocado: Bool

    private let alCambiar: (CitaPortal, CambioDeCita) -> Void
    private let alUnirse: (String) -> Void

    /// - Parameters:
    ///   - alCambiar: la cita se respondió, canceló o movió (ya viene actualizada).
    ///   - alUnirse: id de la reunión a la que entrar; quien presenta la hoja la cierra y abre la antesala.
    init(cita: CitaPortal, alCambiar: @escaping (CitaPortal, CambioDeCita) -> Void = { _, _ in },
         alUnirse: @escaping (String) -> Void = { _ in }) {
        _cita = State(initialValue: cita)
        self.alCambiar = alCambiar
        self.alUnirse = alUnirse
    }

    private var calendario: any ServicioCalendario { dependencias.calendario }
    private var formato: FormatoCalendario { calendario.formato }
    private var pasada: Bool { cita.yaPaso() }
    private var conAcciones: Bool {
        !cita.cancelada && calendario.puedeReservar && (cita.canReschedule || cita.canCancel)
    }

    var body: some View {
        VStack(spacing: 0) {
            encabezado
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if cita.pendiente { avisoPendiente }
                    if cita.cancelada {
                        Insignia("Cancelada", tono: .rosa, simbolo: "xmark")
                    } else if pasada {
                        Insignia("Pasada", tono: .neutro, simbolo: "clock")
                    }

                    datos

                    if !cita.cancelada, !cita.pendiente, !pasada, modo == .ver { asistencia }
                    if let error { Aviso(error) }
                    if modo == .cancelar { panelCancelar }
                    if modo == .mover { panelMover }
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            if conAcciones, modo != .cancelar { pie }
        }
        .background(Paleta.fondo)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(ocupado)
        .accessibilityIdentifier("calendario.detalle")
    }

    // MARK: Encabezado

    private var encabezado: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(cita.title)
                    .estiloTituloSeccion()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let tipo = cita.typeName, !tipo.isEmpty, tipo != cita.title {
                    Text(tipo).estiloDetalle()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BotonRedondo(simbolo: "xmark", etiqueta: "Cerrar", lado: 36, fondo: Paleta.tarjeta, color: Paleta.tinta) { cerrar() }
                .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 24)
        .padding(.bottom, 4)
    }

    private var avisoPendiente: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hourglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Paleta.mantequillaTinta)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Pendiente de confirmar")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.tinta)
                Text("Estamos apartando esta hora. Tu oficina la confirmará y te avisaremos por correo.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.mantequilla, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("calendario.detalle.pendiente")
    }

    // MARK: Datos

    private var datos: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 16) {
                FilaDatoCita(simbolo: "clock", etiqueta: "Cuándo") {
                    Text(formato.cuando(inicio: cita.inicio, fin: cita.fin))
                        .font(.detalleFuerte)
                        .strikethrough(cita.cancelada)
                        .foregroundStyle(Paleta.tinta)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(formato.leyendaZona)
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                }
                FilaDatoCita(simbolo: "person", etiqueta: "Con") {
                    Text(cita.preparerDisplayName.isEmpty ? "Tu oficina" : cita.preparerDisplayName)
                        .font(.detalleFuerte)
                        .foregroundStyle(Paleta.tinta)
                }
                if let tipo = cita.typeName, !tipo.isEmpty {
                    FilaDatoCita(simbolo: "tag", etiqueta: "Tipo") {
                        Text(tipo).font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    FilaDatoCita(simbolo: cita.isVirtual ? "video" : "mappin.and.ellipse", etiqueta: "Dónde") {
                        if cita.isVirtual {
                            Text("Videollamada").font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                            if let nota = notaDeSala {
                                Text(nota)
                                    .font(.etiqueta)
                                    .foregroundStyle(Paleta.apagado)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            Text(cita.location?.isEmpty == false ? cita.location! : "Tu oficina confirmará el lugar.")
                                .font(.detalleFuerte)
                                .foregroundStyle(Paleta.tinta)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if calendario.sePuedeUnir(cita), let reunion = cita.meetingId {
                    BotonPrimario("Unirse", simbolo: "video", tamano: .pequeno) { alUnirse(reunion) }
                        .accessibilityIdentifier("calendario.detalle.unirse")
                }
            }
        }
    }

    /// Texto bajo "Videollamada" cuando no hay botón para entrar.
    private var notaDeSala: String? {
        if cita.pendiente { return "El enlace llega cuando tu oficina confirme." }
        if cita.meetingId == nil, !cita.cancelada { return "Tu oficina compartirá el enlace de la reunión." }
        return nil
    }

    // MARK: RSVP

    private var asistencia: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(TextosCalendario.respuesta(cita.respuesta))
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .padding(.horizontal, Medidas.sangriaTitulo)
            HStack(spacing: Medidas.separacionCorta) {
                ForEach(RespuestaAsistente.elegibles, id: \.self) { opcion in
                    botonRespuesta(opcion)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tu respuesta")
    }

    private func botonRespuesta(_ opcion: RespuestaAsistente) -> some View {
        let elegida = cita.respuesta == opcion
        let tono: TonoPastel = opcion == .aceptada ? .menta : opcion == .quizas ? .mantequilla : .rosa
        return Button {
            Task { await responder(opcion) }
        } label: {
            HStack(spacing: 6) {
                if respondiendo == opcion {
                    CargadorInfinito(tamano: 18)
                } else {
                    Image(systemName: opcion.simbolo)
                        .font(.system(size: 12, weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(opcion.titulo)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.pildora)
            .foregroundStyle(elegida ? tono.tinta : Paleta.sub)
            .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
            .background(elegida ? tono.fondo : Paleta.tarjeta, in: Capsule())
            .overlay { Capsule().strokeBorder(elegida ? tono.tinta.opacity(0.5) : Paleta.linea, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(respondiendo != nil)
        .accessibilityAddTraits(elegida ? .isSelected : [])
        .accessibilityIdentifier("calendario.rsvp.\(opcion.rawValue)")
    }

    // MARK: Cancelar / retirar

    private var panelCancelar: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(cita.pendiente ? "¿Retirar esta solicitud?" : "¿Cancelar esta cita?")
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                Text(cita.pendiente ? "La hora quedará libre y avisaremos a tu oficina." : "Avisaremos a tu oficina.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Motivo (opcional)")
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                TextField("", text: $motivo, prompt: Text("Cuéntale a tu oficina por qué").foregroundStyle(Paleta.apagado),
                          axis: .vertical)
                    .lineLimit(3...6)
                    .font(.cuerpo)
                    .foregroundStyle(Paleta.tinta)
                    .tint(Paleta.primario)
                    .focused($motivoEnfocado)
                    .padding(14)
                    .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                    .accessibilityLabel("Motivo, opcional")
                    .accessibilityIdentifier("calendario.cancelar.motivo")
                    .onChange(of: motivo) { _, nuevo in
                        if nuevo.count > LimitesCalendario.largoMaximoDelMotivo {
                            motivo = String(nuevo.prefix(LimitesCalendario.largoMaximoDelMotivo))
                        }
                    }
            }
            HStack(spacing: Medidas.separacionCorta) {
                BotonPrimario("Conservarla", variante: .suave, tamano: .pequeno) {
                    motivoEnfocado = false
                    modo = .ver
                }
                .disabled(ocupado)
                BotonPrimario(cita.pendiente ? "Retirar" : "Cancelar cita", variante: .peligro, tamano: .pequeno,
                              cargando: ocupado) {
                    Task { await confirmarCancelacion() }
                }
                .accessibilityIdentifier("calendario.cancelar.confirmar")
            }
        }
        .padding(Medidas.rellenoTarjeta)
        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous)
                .strokeBorder(Paleta.rojo.opacity(0.35), lineWidth: 1)
        }
    }

    // MARK: Reprogramar

    @ViewBuilder
    private var panelMover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Elige una nueva hora")
                .font(.cuerpoFuerte)
                .foregroundStyle(Paleta.tinta)
                .accessibilityAddTraits(.isHeader)
            if let destino = LogicaCalendario.destinoParaMover(cita, opciones: calendario.opcionesReserva) {
                SelectorHorarios(tipo: destino.typeId, preparador: destino.preparerUserId, citaAMover: cita.id,
                                 seleccionado: $huecoNuevo)
            } else {
                Text("Esta cita no se puede mover en línea. Contacta a la oficina para cambiarla.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
            }
        }
    }

    // MARK: Pie

    private var pie: some View {
        HStack(spacing: Medidas.separacionCorta) {
            switch modo {
            case .mover:
                BotonPrimario("Atrás", variante: .suave, tamano: .pequeno) { modo = .ver }
                    .disabled(ocupado)
                BotonPrimario("Mover cita", tamano: .pequeno, cargando: ocupado) {
                    Task { await confirmarMovimiento() }
                }
                .disabled(huecoNuevo == nil)
                .accessibilityIdentifier("calendario.mover.confirmar")
            case .ver, .cancelar:
                if cita.canCancel {
                    BotonPrimario(cita.pendiente ? "Retirar solicitud" : "Cancelar cita", variante: .suave, tamano: .pequeno) {
                        error = nil
                        motivo = ""
                        modo = .cancelar
                    }
                    .accessibilityIdentifier("calendario.detalle.cancelar")
                }
                if cita.canReschedule, !cita.pendiente {
                    BotonPrimario("Reprogramar", simbolo: "arrow.left.arrow.right", tamano: .pequeno) {
                        error = nil
                        huecoNuevo = nil
                        modo = .mover
                    }
                    .accessibilityIdentifier("calendario.detalle.reprogramar")
                }
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Paleta.fondo)
    }

    // MARK: Acciones

    private func responder(_ opcion: RespuestaAsistente) async {
        guard respondiendo == nil, cita.respuesta != opcion else { return }
        respondiendo = opcion
        error = nil
        defer { respondiendo = nil }
        do {
            cita = try await calendario.responder(cita, con: opcion)
            alCambiar(cita, .respondida)
        } catch is CancellationError {
        } catch {
            self.error = ErroresCalendario.mensaje(error, porDefecto: "No pudimos guardar tu respuesta. Inténtalo de nuevo.")
        }
    }

    private func confirmarCancelacion() async {
        guard !ocupado else { return }
        ocupado = true
        error = nil
        motivoEnfocado = false
        defer { ocupado = false }
        let eraSolicitud = cita.pendiente
        do {
            cita = try await calendario.cancelar(cita, motivo: motivo)
            modo = .ver
            alCambiar(cita, .cancelada(eraSolicitud: eraSolicitud))
        } catch is CancellationError {
        } catch {
            self.error = ErroresCalendario.mensaje(
                error, porDefecto: eraSolicitud ? "No pudimos retirar la solicitud. Inténtalo de nuevo."
                                                : "No pudimos cancelar la cita. Inténtalo de nuevo.")
        }
    }

    private func confirmarMovimiento() async {
        guard !ocupado, let hueco = huecoNuevo else { return }
        ocupado = true
        error = nil
        defer { ocupado = false }
        do {
            cita = try await calendario.mover(cita, a: hueco.startUtc)
            modo = .ver
            huecoNuevo = nil
            alCambiar(cita, .movida)
        } catch is CancellationError {
        } catch {
            self.error = ErroresCalendario.mensaje(error, porDefecto: "No pudimos mover la cita. Inténtalo de nuevo.")
        }
    }
}

#Preview("Detalle de cita") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            HojaDetalleCita(cita: CitaPortal(
                id: "cita-revision", startUtc: FechasAPI.texto(.now.addingTimeInterval(7200)),
                endUtc: FechasAPI.texto(.now.addingTimeInterval(9000)), title: "Revisión de tu declaración",
                typeName: "Revisión de declaración", isVirtual: true, meetingId: "reunion-1",
                preparerDisplayName: "Marta Peña", canCancel: true, canReschedule: true,
                typeId: "tipo-revision", preparerUserId: "prep-marta"))
        }
        .conDatosDeMuestra()
}
