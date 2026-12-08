import SwiftUI

/// Elemento del hilo ya ordenado: píldora de día, mensaje o envío pendiente.
enum ElementoHilo: Identifiable {
    case dia(String, Date)
    case mensaje(Mensaje, conRemitente: Bool)
    case pendiente(MensajePendiente)

    var id: String {
        switch self {
        case .dia(_, let fecha): return "dia-\(Int(fecha.timeIntervalSince1970))"
        case .mensaje(let m, _): return m.id
        case .pendiente(let p): return "pendiente-\(p.id)"
        }
    }

    /// Mensajes agrupados por día (zona del iPhone), con el nombre del remitente en los grupos cuando cambia.
    static func construir(mensajes: [Mensaje], pendientes: [MensajePendiente], esGrupo: Bool, yo: String,
                          calendario: Calendar = .current) -> [ElementoHilo] {
        var salida: [ElementoHilo] = []
        var diaAnterior: Date?
        var remitenteAnterior: String?
        for mensaje in mensajes {
            let dia = calendario.startOfDay(for: mensaje.createdAtUtc)
            if dia != diaAnterior {
                salida.append(.dia(FormatoMensajes.dia(mensaje.createdAtUtc, calendario: calendario), dia))
                diaAnterior = dia
                remitenteAnterior = nil
            }
            let ajeno = mensaje.senderId != yo && !mensaje.esSistema
            salida.append(.mensaje(mensaje, conRemitente: esGrupo && ajeno && remitenteAnterior != mensaje.senderId))
            remitenteAnterior = mensaje.esSistema ? nil : mensaje.senderId
        }
        if let primero = pendientes.first, diaAnterior != calendario.startOfDay(for: primero.creado) {
            salida.append(.dia("Hoy", calendario.startOfDay(for: primero.creado)))
        }
        salida.append(contentsOf: pendientes.map { .pendiente($0) })
        return salida
    }
}

/// Forma de la burbuja: radio 20 con una esquina de 6 del lado de quien habla.
struct FormaBurbuja: InsettableShape {
    var mia: Bool
    var margen: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mia ? 20 : 6,
                               bottomTrailingRadius: mia ? 6 : 20, topTrailingRadius: 20, style: .continuous)
            .path(in: rect.insetBy(dx: margen, dy: margen))
    }

    func inset(by cantidad: CGFloat) -> FormaBurbuja {
        FormaBurbuja(mia: mia, margen: margen + cantidad)
    }
}

/// Píldora centrada del día ("Hoy").
struct PildoraDia: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.etiqueta)
            .foregroundStyle(Paleta.sub)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Paleta.tarjeta.opacity(0.85), in: Capsule())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Texto del mensaje con los enlaces http(s) tocables. Nunca interpreta formato: es texto plano.
struct TextoMensaje: View {
    let texto: String
    let mio: Bool

    var body: some View {
        Text(Self.conEnlaces(texto, mio: mio))
            .font(.cuerpo)
            .foregroundStyle(mio ? Color.white : Paleta.tinta)
            .tint(mio ? Color.white : Paleta.primario)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func conEnlaces(_ texto: String, mio: Bool) -> AttributedString {
        var salida = AttributedString(texto)
        guard let detector, texto.contains(".") else { return salida }
        let ns = texto as NSString
        for hallazgo in detector.matches(in: texto, range: NSRange(location: 0, length: ns.length)) {
            // Solo http/https y sin credenciales incrustadas (como `safeHref` del portal web)
            guard let url = hallazgo.url, let esquema = url.scheme?.lowercased(), esquema == "http" || esquema == "https",
                  url.user == nil, url.password == nil,
                  let rango = Range(hallazgo.range, in: texto),
                  let inicio = AttributedString.Index(rango.lowerBound, within: salida),
                  let fin = AttributedString.Index(rango.upperBound, within: salida) else { continue }
            salida[inicio..<fin].link = url
            salida[inicio..<fin].underlineStyle = .single
        }
        return salida
    }
}

/// Hora y acuse bajo el contenido: "2:12 PM · Visto".
struct PieMensaje: View {
    let mensaje: Mensaje
    let mio: Bool
    /// Sobre la burbuja azul (texto blanco) o sobre fondo claro.
    var sobreAzul = false
    var alVerEdiciones: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Text(FormatoMensajes.hora(mensaje.createdAtUtc))
            if mensaje.isEdited, !mensaje.isDeleted {
                Text("·")
                if let alVerEdiciones {
                    Button("editado", action: alVerEdiciones)
                        .buttonStyle(.plain)
                        .underline()
                        .accessibilityHint("Muestra las versiones anteriores")
                } else {
                    Text("editado")
                }
            }
            if mio, !mensaje.isDeleted {
                Text("·")
                Text(mensaje.estadoAcuse.texto)
                    .fontWeight(mensaje.estadoAcuse == .leido ? .semibold : .regular)
            }
        }
        .font(.inter(11, .regular, relativa: .caption2))
        .foregroundStyle(sobreAzul ? Color.white.opacity(0.8) : Paleta.apagado)
    }
}

/// Fichas de reacciones bajo un mensaje.
struct ReaccionesMensaje: View {
    let reacciones: [ReaccionMensaje]
    let yo: String
    let activas: Bool
    let alTocar: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(reacciones, id: \.emoji) { reaccion in
                let mia = reaccion.userIds.contains(yo)
                Button { alTocar(reaccion.emoji) } label: {
                    HStack(spacing: 4) {
                        Text(reaccion.emoji)
                        Text("\(reaccion.count)")
                            .font(.inter(12, .seminegrita, relativa: .caption))
                            .foregroundStyle(mia ? Paleta.primario : Paleta.sub)
                    }
                    .padding(.horizontal, 9)
                    .frame(minHeight: 28)
                    .background(mia ? Paleta.primarioSuave : Paleta.tarjeta, in: Capsule())
                    .overlay { Capsule().stroke(mia ? Paleta.primario.opacity(0.4) : Paleta.linea, lineWidth: 1) }
                }
                .buttonStyle(EstiloPresionable())
                .disabled(!activas)
                .accessibilityLabel("Reacción \(reaccion.emoji), \(reaccion.count)\(mia ? ", la tuya incluida" : "")")
            }
        }
    }
}

/// Mensaje de sistema: píldora centrada con icono (llamada, miembros, aviso).
struct PildoraSistema: View {
    let mensaje: Mensaje
    var descargando = false
    var alAbrirAdjunto: (() -> Void)?
    /// Devolver la llamada (solo en avisos de llamada de un chat directo). `nil` = sin botón.
    var alLlamar: ((TipoLlamada) -> Void)?

    /// Aviso de llamada interpretado: el servidor manda el texto en inglés ("Video call · 0:39", "Missed call").
    private var llamada: (texto: String, video: Bool, perdida: Bool)? {
        let cuerpo = mensaje.body ?? ""
        let esLlamada = mensaje.systemKind == "Call"
            || (mensaje.systemKind == nil && cuerpo.range(of: #"\bcall\b"#, options: [.regularExpression, .caseInsensitive]) != nil)
        guard esLlamada else { return nil }
        let video = cuerpo.localizedCaseInsensitiveContains("video")
        let perdida = cuerpo.range(of: "missed|declined|no answer|unanswered|cancell?ed|failed",
                                   options: [.regularExpression, .caseInsensitive]) != nil
        if perdida { return (video ? "Videollamada perdida" : "Llamada perdida", video, true) }
        let duracion = cuerpo.range(of: #"\d+:\d{2}(:\d{2})?"#, options: .regularExpression).map { String(cuerpo[$0]) }
        return ((video ? "Videollamada" : "Llamada") + (duracion.map { " · \($0)" } ?? ""), video, false)
    }

    private var simbolo: String {
        if let llamada { return llamada.video ? "video" : "phone" }
        switch mensaje.systemKind {
        case "Membership": return "person.2"
        default: return "info.circle"
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: simbolo).accessibilityHidden(true)
                Text(llamada?.texto ?? mensaje.body ?? "")
                    .multilineTextAlignment(.center)
                Text("· \(FormatoMensajes.hora(mensaje.createdAtUtc))")
                    .foregroundStyle(llamada?.perdida == true ? Paleta.rojo.opacity(0.75) : Paleta.apagado)
            }
            .font(.etiqueta)
            .foregroundStyle(llamada?.perdida == true ? Paleta.rojo : Paleta.sub)
            if let llamada, let alLlamar {
                Button { alLlamar(llamada.video ? .video : .audio) } label: {
                    Label(llamada.perdida ? "Devolver llamada" : "Volver a llamar",
                          systemImage: llamada.video ? "video.fill" : "phone.fill")
                        .font(.inter(13, .seminegrita, relativa: .footnote))
                        .foregroundStyle(Paleta.primario)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .background(Paleta.primarioSuave, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            // Transcripción de una llamada: llega como adjunto del mensaje de sistema
            if mensaje.attachmentFileId != nil, !mensaje.isDeleted, let alAbrirAdjunto {
                Button(action: alAbrirAdjunto) {
                    HStack(spacing: 6) {
                        if descargando { ProgressView().controlSize(.mini) }
                        Text("Ver transcripción")
                    }
                    .font(.inter(12, .seminegrita, relativa: .caption))
                    .foregroundStyle(Paleta.primario)
                    .frame(minHeight: Medidas.tactil)
                }
                .buttonStyle(.plain)
                .disabled(descargando)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Paleta.tarjeta.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }
}

/// Tarjeta de archivo adjunto: mosaico rosa, nombre, "PDF · 182 KB" y descarga.
struct TarjetaAdjunto: View {
    let vista: VistaAdjunto?
    let descargando: Bool
    let alAbrir: () -> Void

    var body: some View {
        let disponible = vista?.disponible ?? false
        Button(action: alAbrir) {
            HStack(spacing: 12) {
                Mosaico(simbolo: simbolo, tono: vista?.noDisponible == true ? .neutro : .rosa)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vista?.nombre ?? "Archivo adjunto")
                        .font(.inter(15, .seminegrita, relativa: .subheadline))
                        .foregroundStyle(Paleta.tinta)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(vista?.detalle ?? "Cargando…")
                        .font(.etiqueta)
                        .foregroundStyle(vista?.noDisponible == true ? Paleta.rojo : Paleta.apagado)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if descargando {
                    ProgressView().frame(width: Medidas.tactil, height: Medidas.tactil)
                } else if disponible {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Paleta.tinta)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 10)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(EstiloPresionable())
        .disabled(!disponible || descargando)
        .accessibilityLabel("\(vista?.nombre ?? "Archivo adjunto"), \(vista?.detalle ?? "cargando")")
        .accessibilityHint(disponible ? "Descarga y abre el archivo" : "")
    }

    private var simbolo: String {
        let tipo = (vista?.tipo ?? "").lowercased()
        if tipo.hasPrefix("image/") { return "photo" }
        if tipo.hasPrefix("video/") { return "film" }
        if tipo.hasPrefix("audio/") { return "waveform" }
        return "doc.text"
    }
}

/// Nota de voz: reproducir, forma de onda y duración. Se reproduce solo si el archivo es audio que iOS entiende.
struct BurbujaNotaDeVoz: View {
    let mensaje: Mensaje
    let mio: Bool
    let reproductor: ReproductorNotaDeVoz
    let alReproducir: () -> Void
    let alTranscribir: () -> Void

    var body: some View {
        let activa = reproductor.idMensaje == mensaje.id
        let progreso = activa ? reproductor.progreso : 0
        let total = (mensaje.audioDurationMs ?? 0) / 1000
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: alReproducir) {
                    ZStack {
                        Circle().fill(Paleta.primario)
                        if activa, reproductor.cargando {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: activa && reproductor.sonando ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel(activa && reproductor.sonando ? "Pausar nota de voz" : "Reproducir nota de voz")

                OndaNotaDeVoz(picos: mensaje.audioWaveform ?? [], progreso: progreso)
                    .frame(height: 28)
                    .frame(maxWidth: 150)
                    .accessibilityHidden(true)

                Text(FormatoMensajes.duracion(segundos: activa && reproductor.transcurrido > 0 ? reproductor.transcurrido : total))
                    .font(.etiqueta)
                    .monospacedDigit()
                    .foregroundStyle(Paleta.apagado)
            }
            if activa, let error = reproductor.error {
                Text(error)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.rojo)
                    .fixedSize(horizontal: false, vertical: true)
            }
            transcripcion
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private var transcripcion: some View {
        switch mensaje.transcriptState {
        case "Ready":
            if let texto = mensaje.transcriptText, !texto.isEmpty {
                Text(texto)
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case "Processing":
            Text("Transcribiendo…")
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
        case "NotRequested", "Failed":
            Button(mensaje.transcriptState == "Failed" ? "No se pudo transcribir. Reintentar" : "Transcribir", action: alTranscribir)
                .font(.inter(12, .seminegrita, relativa: .caption))
                .foregroundStyle(Paleta.primario)
                .buttonStyle(.plain)
                .frame(minHeight: 32)
        default:
            EmptyView()
        }
    }
}

/// Barras de la forma de onda (picos 0–100). Sin picos, una onda plana.
struct OndaNotaDeVoz: View {
    let picos: [Double]
    let progreso: Double

    var body: some View {
        GeometryReader { geo in
            let cuenta = max(8, min(32, Int(geo.size.width / 5)))
            let barras = Self.remuestrear(picos, a: cuenta)
            HStack(alignment: .center, spacing: 2) {
                ForEach(barras.indices, id: \.self) { i in
                    Capsule()
                        .fill(Double(i) / Double(cuenta) < progreso ? Paleta.primario : Paleta.flecha)
                        .frame(height: max(3, geo.size.height * barras[i]))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    static func remuestrear(_ picos: [Double], a cuenta: Int) -> [Double] {
        guard !picos.isEmpty else { return Array(repeating: 0.25, count: cuenta) }
        return (0..<cuenta).map { i in
            let desde = i * picos.count / cuenta
            let hasta = max(desde + 1, (i + 1) * picos.count / cuenta)
            let tramo = picos[desde..<min(hasta, picos.count)]
            return min(1, max(0.08, (tramo.max() ?? 0) / 100))
        }
    }
}

/// "Marta está escribiendo…": burbuja con tres puntos en movimiento.
struct IndicadorEscritura: View {
    let texto: String
    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reducirMovimiento)) { linea in
                let t = linea.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { i in
                        let onda = reducirMovimiento ? 0.5 : max(0, sin(t * 5.5 - Double(i) * 0.8))
                        Circle()
                            .fill(Paleta.primario.opacity(0.35 + 0.65 * onda))
                            .frame(width: 8, height: 8)
                            .offset(y: reducirMovimiento ? 0 : -4 * onda)
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Paleta.tarjeta, in: FormaBurbuja(mia: false))
            Text(texto).font(.etiqueta).foregroundStyle(Paleta.sub).padding(.leading, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(texto)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Recuerda qué mensajes ya se vieron, para animar solo los que llegan al final con el hilo abierto
/// (ni la carga inicial, ni los anteriores, ni el propio que sustituye a su "Enviando…").
final class RegistroEntradas {
    private var vistos: Set<String> = []
    private var nuevos: Set<String> = []
    private var ultimosPendientes = 0

    func actualizar(_ mensajes: [Mensaje], pendientes: [MensajePendiente], yo: String) {
        let recientes = mensajes.reversed().prefix { !vistos.contains($0.id) }
        if !vistos.isEmpty, recientes.count <= 3 {
            for m in recientes where m.senderId != yo || (pendientes.isEmpty && ultimosPendientes == 0) { nuevos.insert(m.id) }
        }
        vistos.formUnion(mensajes.map(\.id))
        for p in pendientes where !vistos.contains(p.id) {
            vistos.insert(p.id)
            if Date.now.timeIntervalSince(p.creado) < 2 { nuevos.insert(p.id) }
        }
        ultimosPendientes = pendientes.count
    }

    func esNuevo(_ id: String) -> Bool { nuevos.contains(id) }
    func animado(_ id: String) { nuevos.remove(id) }
}

/// El mensaje nuevo sube y crece desde la esquina de quien lo manda.
struct EntradaMensaje: ViewModifier {
    let id: String
    let mio: Bool
    let registro: RegistroEntradas
    @State private var colocado: Bool
    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento

    init(id: String, mio: Bool, registro: RegistroEntradas) {
        self.id = id
        self.mio = mio
        self.registro = registro
        _colocado = State(initialValue: !registro.esNuevo(id))
    }

    func body(content: Content) -> some View {
        let quieto = colocado || reducirMovimiento
        content
            .scaleEffect(quieto ? 1 : 0.6, anchor: mio ? .bottomTrailing : .bottomLeading)
            .offset(y: quieto ? 0 : 28)
            .opacity(colocado ? 1 : 0)
            .onAppear {
                registro.animado(id)
                if !colocado { withAnimation(.spring(duration: 0.42, bounce: 0.28)) { colocado = true } }
            }
    }
}

/// Envío propio sin confirmar: burbuja atenuada con "Enviando…" o el fallo y sus acciones.
struct BurbujaPendiente: View {
    let pendiente: MensajePendiente
    let alReintentar: () -> Void
    let alDescartar: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            VStack(alignment: .trailing, spacing: 4) {
                if let texto = pendiente.texto {
                    Text(texto)
                        .font(.cuerpo)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label(pendiente.nombreArchivo ?? "Archivo adjunto", systemImage: "paperclip")
                        .font(.cuerpo)
                        .foregroundStyle(.white)
                }
                if !pendiente.fallido {
                    Text("Enviando…")
                        .font(.inter(11, .regular, relativa: .caption2))
                        .foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Paleta.primario.opacity(pendiente.fallido ? 0.45 : 0.7), in: FormaBurbuja(mia: true))

            if case .fallido(let motivo) = pendiente.estado {
                Text(motivo)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.rojo)
                    .multilineTextAlignment(.trailing)
                HStack(spacing: 16) {
                    Button("Descartar", action: alDescartar)
                        .foregroundStyle(Paleta.apagado)
                    Button("Reintentar", action: alReintentar)
                        .foregroundStyle(Paleta.primario)
                }
                .font(.inter(13, .seminegrita, relativa: .footnote))
                .buttonStyle(.plain)
                .frame(minHeight: Medidas.tactil)
            }
        }
        .frame(maxWidth: 300, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
