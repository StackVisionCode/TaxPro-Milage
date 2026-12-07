import SwiftUI

// Piezas compartidas por el calendario, el detalle de la cita y el asistente de reserva.

// MARK: - Textos de una entrada

enum TextosCalendario {
    /// Segunda línea de una tarjeta: "Marta Peña · Videollamada", "Marta Peña · Pendiente de confirmar"…
    static func subtitulo(_ entrada: EntradaCalendario) -> String {
        switch entrada.clase {
        case .cita:
            guard let cita = entrada.cita else { return "Cita" }
            let estado: String
            if cita.cancelada { estado = "Cancelada" }
            else if cita.pendiente { estado = "Pendiente de confirmar" }
            else if cita.isVirtual { estado = "Videollamada" }
            else { estado = cita.typeName ?? "En persona" }
            return [cita.preparerDisplayName, estado].filter { !$0.isEmpty }.joined(separator: " · ")
        case .reunion:
            return entrada.enVivo ? "Reunión · En vivo ahora" : "Reunión · Videollamada"
        case .vencimiento:
            if case .formulario = entrada.destino { return "Formulario pedido por tu oficina" }
            return "Solicitud de documentos"
        }
    }

    /// Lectura de VoiceOver de una entrada (`entryAria`).
    static func accesibilidad(_ entrada: EntradaCalendario, formato: FormatoCalendario) -> String {
        let clase: String
        switch entrada.clase {
        case .cita: clase = "Cita"
        case .reunion: clase = "Reunión"
        case .vencimiento: clase = "Vencimiento"
        }
        let estado = entrada.cancelada ? ", cancelada" : entrada.pendiente ? ", pendiente de confirmar" : ""
        if entrada.clase == .vencimiento {
            let dia = FechasCalendario.claveCivil(entrada.startUtc)
            return "\(clase): \(entrada.titulo), \(FormatoCalendario.diaCompleto(dia))"
        }
        return "\(clase)\(estado): \(entrada.titulo), \(formato.diaLargo(entrada.inicio)) a las \(formato.hora(entrada.inicio))"
    }

    /// Pregunta o estado del RSVP (`responseLabel`).
    static func respuesta(_ respuesta: RespuestaAsistente?) -> String {
        switch respuesta {
        case .aceptada: return "Vas a asistir"
        case .quizas: return "Quizás asistas"
        case .rechazada: return "No vas a asistir"
        default: return "¿Vas a asistir?"
        }
    }

    static func modalidad(virtual: Bool) -> String { virtual ? "Videollamada" : "En persona" }
}

extension Color {
    /// Color de un tipo de cita ("#8B5CF6"); nil si el texto no es un hexadecimal RGB.
    init?(hexCalendario texto: String?) {
        guard let texto, texto.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil,
              let valor = UInt32(texto.dropFirst(), radix: 16) else { return nil }
        self.init(hex: valor)
    }
}

// MARK: - Control segmentado de vidrio

/// Semana / Mes / Agenda: píldora de vidrio con la opción activa rellena de azul.
struct SegmentoVistaCalendario: View {
    @Binding var vista: VistaCalendario

    var body: some View {
        HStack(spacing: 2) {
            ForEach(VistaCalendario.allCases) { opcion in
                let activa = opcion == vista
                Button {
                    vista = opcion
                } label: {
                    Text(opcion.titulo)
                        .font(.pildora)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(activa ? Color.white : Paleta.sub)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(activa ? Paleta.primario : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityAddTraits(activa ? .isSelected : [])
                .accessibilityIdentifier("calendario.vista.\(opcion.rawValue)")
            }
        }
        .padding(4)
        .frame(minHeight: Medidas.tactil)
        .vidrio(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vista del calendario")
    }
}

// MARK: - Tarjeta de una entrada

/// Tarjeta de radio 24 coloreada por clase: reunión lila, vencimiento mantequilla, cita blanca.
struct TarjetaEntradaCalendario: View {
    let entrada: EntradaCalendario
    let formato: FormatoCalendario
    /// Con sala abierta: aparece la píldora oscura "Unirse".
    var alUnirse: (() -> Void)? = nil
    let alTocar: () -> Void

    /// Una cita virtual confirmada con sala se pinta como la reunión que es.
    private var esVideollamada: Bool {
        if entrada.clase == .reunion { return true }
        guard let cita = entrada.cita else { return false }
        return cita.isVirtual && cita.meetingId != nil && !cita.cancelada && !cita.pendiente
    }

    private var tono: TonoPastel? {
        if entrada.cancelada { return nil }
        if entrada.clase == .vencimiento { return .mantequilla }
        return esVideollamada ? .lila : nil
    }

    private var tinta: Color { entrada.cancelada ? Paleta.apagado : (tono?.tinta ?? Paleta.tinta) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: alTocar) {
                HStack(alignment: .center, spacing: 12) {
                    columnaHora
                        .frame(width: 76, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entrada.titulo)
                            .font(.cuerpoFuerte)
                            .strikethrough(entrada.cancelada)
                            .foregroundStyle(tinta)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(TextosCalendario.subtitulo(entrada))
                            .font(.detalle)
                            .foregroundStyle(tono.map { $0.tinta.opacity(0.75) } ?? Paleta.apagado)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(EstiloPresionable())
            .accessibilityLabel(TextosCalendario.accesibilidad(entrada, formato: formato))
            .accessibilityHint(entrada.clase == .cita ? "Abre el detalle de la cita" : "")

            if let alUnirse {
                Button(action: alUnirse) {
                    Text("Unirse")
                        .font(.pildora)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 36)
                        .background(Paleta.lilaTinta, in: Capsule())
                        .frame(minHeight: Medidas.tactil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel("Unirse a \(entrada.titulo)")
            }
        }
        .padding(Medidas.rellenoTarjeta)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tono?.fondo ?? Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        .overlay {
            if entrada.cancelada {
                RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous)
                    .strokeBorder(Paleta.linea, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }
    }

    @ViewBuilder
    private var columnaHora: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch entrada.clase {
            case .vencimiento:
                Text("Vence")
                    .font(.inter(18, .seminegrita, relativa: .headline))
                Text(formato.vencimientoRelativo(FechasCalendario.claveCivil(entrada.startUtc)))
                    .font(.etiqueta)
            case .cita, .reunion:
                if entrada.enVivo {
                    Text("En vivo")
                        .font(.inter(16, .seminegrita, relativa: .headline))
                } else {
                    (Text(formato.horaCorta(entrada.inicio)).font(.inter(18, .seminegrita, relativa: .headline))
                        + Text(" \(formato.sufijoHora(entrada.inicio))").font(.inter(10, .medio, relativa: .caption2)))
                        .monospacedDigit()
                }
                if let minutos = entrada.minutos {
                    Text(FormatoCalendario.duracion(minutos))
                        .font(.etiqueta)
                }
            }
        }
        .foregroundStyle(tinta)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - Fila de dato (Cuándo / Con / Tipo / Dónde)

struct FilaDatoCita<Contenido: View>: View {
    let simbolo: String
    let etiqueta: String
    @ViewBuilder var contenido: Contenido

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: simbolo)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Paleta.apagado)
                .frame(width: 24, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(etiqueta)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                contenido
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Aviso flotante

private struct AvisoFlotanteCalendario: ViewModifier {
    @Binding var mensaje: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let mensaje {
                    Text(mensaje)
                        .font(.detalleFuerte)
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Paleta.tinta.opacity(0.92), in: Capsule())
                        .padding(.horizontal, Medidas.margen)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityAddTraits(.isStaticText)
                        .task(id: mensaje) {
                            try? await Task.sleep(nanoseconds: 3_200_000_000)
                            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { self.mensaje = nil } }
                        }
                }
            }
            .animation(.easeOut(duration: 0.2), value: mensaje)
            .onChange(of: mensaje) { _, nuevo in
                if let nuevo { AccessibilityNotification.Announcement(nuevo).post() }
            }
    }
}

extension View {
    /// Mensaje breve que baja desde arriba y se va solo ("Tu cita fue cancelada.").
    func avisoFlotanteCalendario(_ mensaje: Binding<String?>) -> some View {
        modifier(AvisoFlotanteCalendario(mensaje: mensaje))
    }
}
