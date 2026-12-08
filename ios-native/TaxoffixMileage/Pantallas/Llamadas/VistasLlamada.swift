import SwiftUI

// Vistas de llamada del diseño: "Llamada entrante" (oscura) y "Llamada en curso" (azul, o el video del
// par a pantalla completa en una videollamada). La de en curso solo lee de un `ProveedorMedios`: sin
// proveedor no se muestra nunca, así que jamás enseña un reloj ni un participante inventado.

// MARK: - Avatar con anillo

/// Iniciales dentro de un círculo con anillo translúcido, como en las pantallas de llamada.
struct AvatarLlamada: View {
    let nombre: String
    var lado: CGFloat = 112
    var claro = false

    var body: some View {
        Text(Mosaico.iniciales(de: nombre))
            .font(.inter(lado * 0.3, .negrita, relativa: .largeTitle))
            .foregroundStyle(Paleta.primario)
            .frame(width: lado, height: lado)
            .background(claro ? Color.white : Paleta.cielo, in: Circle())
            .padding(lado * 0.14)
            .background(.white.opacity(claro ? 0.22 : 0.1), in: Circle())
            .accessibilityHidden(true)
    }
}

// MARK: - Llamada entrante

/// Pantalla de llamada entrante: fondo oscuro con el infinito, etiqueta, avatar, nombre, línea de rol y los
/// botones de 72 pt. No decide nada: avisa por los cierres.
struct VistaLlamadaEntrante: View {
    let llamada: LlamadaEntrante
    /// "Preparadora · Peña Tax Services".
    let lineaRol: String?
    /// Se está mandando el rechazo.
    var rechazando = false
    /// Se está contestando (permiso de micrófono + `call.accept`).
    var aceptando = false
    var error: String?
    /// El error se arregla en Ajustes (micrófono negado): se ofrece el botón.
    var errorOfreceAjustes = false
    let alRechazar: () -> Void
    let alAceptar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento

    private var llamando: Bool { !rechazando && !aceptando }
    private var etiqueta: String { llamada.tipo == .video ? "Videollamada entrante" : "Llamada entrante" }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            Text(etiqueta.uppercased())
                .font(.inter(12, .seminegrita, relativa: .caption))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.7))
            AvatarLlamada(nombre: llamada.nombre)
                .background { if llamando, !reducirMovimiento { OndasLlamada() } }
                .padding(.top, 22)
            Text(llamada.nombre)
                .font(.inter(30, .seminegrita, relativa: .largeTitle))
                .tracking(-0.6)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 22)
            if let lineaRol {
                Text(lineaRol)
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            Spacer(minLength: 24)
            if let error {
                Aviso(error).padding(.bottom, errorOfreceAjustes ? 10 : 20)
                if errorOfreceAjustes {
                    BotonPrimario("Abrir Ajustes", simbolo: "gearshape", variante: .sobreAzul, tamano: .pequeno) { PermisosMedios.abrirAjustes() }
                        .padding(.bottom, 20)
                }
            }
            HStack {
                boton(simbolo: "phone.down.fill", titulo: rechazando ? "Rechazando…" : "Rechazar", fondo: Paleta.rojo, accion: alRechazar)
                    .disabled(rechazando || aceptando)
                    .opacity(rechazando ? 0.6 : 1)
                Spacer()
                boton(simbolo: llamada.tipo == .video ? "video.fill" : "phone.fill", titulo: aceptando ? "Conectando…" : "Aceptar",
                      fondo: Paleta.verde, salta: llamando && !reducirMovimiento, accion: alAceptar)
                    .disabled(rechazando || aceptando)
                    .opacity(aceptando ? 0.6 : 1)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .padding(.horizontal, Medidas.margen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { FondoInfinito(.oscuro) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(etiqueta) de \(llamada.nombre)")
    }

    private func boton(simbolo: String, titulo: String, fondo: Color, salta: Bool = false, accion: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            BotonRedondo(simbolo: simbolo, etiqueta: titulo, lado: 72, fondo: fondo, accion: accion)
                .modifier(SaltoAlLlamar(activo: salta))
            Text(titulo)
                .font(.inter(13, .seminegrita, relativa: .footnote))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        }
    }
}

/// Ondas que salen del avatar mientras suena. Las mismas de la pantalla de Android.
private struct OndasLlamada: View {
    private static let vuelta = 2.4
    private static let ondas = 3

    var body: some View {
        TimelineView(.animation) { linea in
            Canvas { lienzo, medida in
                let centro = CGPoint(x: medida.width / 2, y: medida.height / 2)
                let base = min(medida.width, medida.height) / 4
                let ahora = linea.date.timeIntervalSinceReferenceDate / Self.vuelta
                for onda in 0..<Self.ondas {
                    let avance = (ahora + Double(onda) / Double(Self.ondas)).truncatingRemainder(dividingBy: 1)
                    let radio = base * (1 + avance)
                    let circulo = Path(ellipseIn: CGRect(x: centro.x - radio, y: centro.y - radio, width: radio * 2, height: radio * 2))
                    lienzo.stroke(circulo, with: .color(.white.opacity(0.3 * (1 - avance))), lineWidth: 2)
                }
            }
        }
        .frame(width: 288, height: 288)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Salto corto del botón Aceptar cada par de segundos, para que se vea dónde contestar.
private struct SaltoAlLlamar: ViewModifier {
    let activo: Bool

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat.zero, repeating: activo) { vista, alto in
            vista.offset(y: activo ? alto : 0)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(-12, duration: 0.22)
                CubicKeyframe(0, duration: 0.2)
                CubicKeyframe(-5, duration: 0.14)
                CubicKeyframe(0, duration: 0.14)
                LinearKeyframe(0, duration: 1.3)
            }
        }
    }
}

// MARK: - Llamada en curso

/// Pantalla de llamada en curso. Con audio: fondo azul con el infinito, avatar, nombre y la píldora de estado.
/// Con video: la imagen del par a pantalla completa y la cámara propia en un recuadro. Abajo, el panel de
/// vidrio con Silenciar / Altavoz / Video / Voltear (o Chat) y la píldora roja "Colgar". Todo sale del proveedor.
struct VistaLlamadaEnCurso: View {
    let proveedor: any ProveedorMedios
    /// Abre la conversación con ese contacto. Sin cierre no hay botón de chat (nunca un botón muerto).
    var alAbrirChat: (() -> Void)?

    var body: some View {
        if let sesion = proveedor.sesion {
            let par = sesion.participantes.first
            let viva = sesion.fase == .enCurso || sesion.fase == .reconectando
            // Se ve video del par cuando la llamada está viva y él tiene la cámara encendida o comparte pantalla
            let conVideoRemoto = viva && (par?.camaraActiva == true || par?.compartePantalla == true)
            ZStack {
                if conVideoRemoto {
                    Color.black.ignoresSafeArea()
                    proveedor.videoRemoto(de: nil)
                        .ignoresSafeArea()
                        .accessibilityLabel("Video de \(sesion.titulo)")
                }
                VStack(spacing: 0) {
                    if conVideoRemoto {
                        cabeceraSobreVideo(sesion)
                        Spacer(minLength: 12)
                    } else {
                        cabeceraConAvatar(sesion)
                    }
                    AvisoSesionMedios(proveedor: proveedor)
                    PeticionGrabacionMedios(proveedor: proveedor)
                    panel(sesion)
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if !conVideoRemoto { FondoInfinito(.azul) } }
        }
    }

    private func cabeceraConAvatar(_ sesion: SesionMedios) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                recuadroPropio
            }
            .frame(height: proveedor.camaraActiva ? 140 : 0)
            .padding(.top, 8)
            Spacer(minLength: 16)
            AvatarLlamada(nombre: sesion.titulo, claro: true)
            Text(sesion.titulo)
                .font(.inter(28, .seminegrita, relativa: .largeTitle))
                .tracking(-0.5)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 20)
            if let subtitulo = sesion.subtitulo {
                Text(subtitulo)
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            pildoraEstado(sesion).padding(.top, 14)
            if let par = sesion.participantes.first, !par.microfonoActivo, sesion.fase == .enCurso {
                Label("\(sesion.titulo) silenció su micrófono", systemImage: "mic.slash.fill")
                    .font(.detalle)
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.top, 10)
            }
            Spacer(minLength: 16)
        }
    }

    private func cabeceraSobreVideo(_ sesion: SesionMedios) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(sesion.titulo)
                    .font(.inter(20, .seminegrita, relativa: .title3))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                pildoraEstado(sesion)
                if let par = sesion.participantes.first, !par.microfonoActivo {
                    Label("Micrófono silenciado", systemImage: "mic.slash.fill")
                        .font(.detalle)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(.black.opacity(0.45), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            recuadroPropio
        }
        .padding(.top, 8)
    }

    /// La cámara propia, solo mientras está encendida.
    @ViewBuilder private var recuadroPropio: some View {
        if proveedor.camaraActiva {
            proveedor.videoLocal()
                .frame(width: 104, height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5) }
                .accessibilityLabel("Tu cámara")
        }
    }

    private func pildoraEstado(_ sesion: SesionMedios) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { contexto in
            HStack(spacing: 6) {
                if sesion.grabando {
                    Circle().fill(Paleta.rojo).frame(width: 8, height: 8).accessibilityHidden(true)
                }
                Text(Self.textoEstado(sesion, ahora: contexto.date))
                    .monospacedDigit()
            }
            .font(.pildora)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .vidrioSobreAzul(Capsule())
        }
    }

    /// "04:27 · Grabando", "Llamando…", "Conectando…". El reloj solo existe si el proveedor dio el inicio.
    static func textoEstado(_ sesion: SesionMedios, ahora: Date) -> String {
        switch sesion.fase {
        case .llamando: return "Llamando…"
        case .conectando: return "Conectando…"
        case .esperandoAnfitrion: return "Esperando al anfitrión…"
        case .reconectando: return "Reconectando…"
        case .terminada(let motivo): return motivo ?? "Llamada terminada"
        case .enCurso:
            var partes: [String] = []
            if let inicio = sesion.inicio { partes.append(FormatoDuracionComunicacion.reloj(max(0, ahora.timeIntervalSince(inicio)))) }
            if sesion.grabando { partes.append("Grabando") }
            return partes.isEmpty ? "En llamada" : partes.joined(separator: " · ")
        }
    }

    private func panel(_ sesion: SesionMedios) -> some View {
        let terminada: Bool = { if case .terminada = sesion.fase { return true } else { return false } }()
        // La cámara se puede tocar cuando ya hay captura armada (la llamada dejó de sonar)
        let camaraLista = sesion.fase == .enCurso || sesion.fase == .reconectando
        return VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 0) {
                control("Silenciar", simbolo: proveedor.microfonoActivo ? "mic" : "mic.slash.fill", activo: !proveedor.microfonoActivo) {
                    proveedor.alternarMicrofono()
                }
                control("Altavoz", simbolo: "speaker.wave.2.fill", activo: proveedor.altavozActivo) { proveedor.alternarAltavoz() }
                control(proveedor.camaraDisponible ? "Video" : "Sin cámara",
                        simbolo: proveedor.camaraActiva ? "video.fill" : "video.slash", activo: proveedor.camaraActiva) {
                    proveedor.alternarCamara()
                }
                .disabled(!proveedor.camaraDisponible || !camaraLista)
                .opacity(proveedor.camaraDisponible && camaraLista ? 1 : 0.45)
                if proveedor.camaraActiva {
                    control("Voltear", simbolo: "arrow.triangle.2.circlepath.camera", activo: false) { proveedor.voltearCamara() }
                } else if let alAbrirChat {
                    control("Chat", simbolo: "bubble.left", activo: false, accion: alAbrirChat)
                }
            }
            .disabled(terminada)
            Button {
                Task { await proveedor.colgar() }
            } label: {
                Label(terminada ? "Cerrar" : "Colgar", systemImage: terminada ? "xmark" : "phone.down.fill")
                    .font(.boton)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: Medidas.altoBoton)
                    .background(Paleta.rojo, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(EstiloPresionable())
        }
        .padding(Medidas.rellenoVidrio)
        .vidrioSobreAzul(RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous))
    }

    private func control(_ titulo: String, simbolo: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            VStack(spacing: 8) {
                Image(systemName: simbolo)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(activo ? Paleta.primario : .white)
                    .frame(width: 56, height: 56)
                    .background(activo ? Color.white : Color.white.opacity(0.16), in: Circle())
                Text(titulo)
                    .font(.inter(12, .medio, relativa: .caption))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(titulo)
        .accessibilityAddTraits(activo ? .isSelected : [])
    }
}

// MARK: - Avisos de la sesión (llamada y reunión)

/// Aviso pasajero de la sesión ("El anfitrión te silenció", "Activa el micrófono en Ajustes…"), con el botón
/// a Ajustes cuando es un permiso negado. Sin aviso no ocupa nada.
struct AvisoSesionMedios: View {
    let proveedor: any ProveedorMedios

    var body: some View {
        if let sesion = proveedor.sesion, let aviso = sesion.aviso {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: sesion.avisoOfreceAjustes ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                    Text(aviso)
                        .font(.detalleFuerte)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { proveedor.descartarAviso() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: Medidas.tactil, height: Medidas.tactil, alignment: .topTrailing)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Cerrar el aviso")
                }
                if sesion.avisoOfreceAjustes {
                    BotonPrimario("Abrir Ajustes", simbolo: "gearshape", variante: .sobreAzul, tamano: .pequeno) { PermisosMedios.abrirAjustes() }
                }
            }
            .padding(14)
            .background(Color(hex: 0x1C2029, opacidad: 0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.bottom, 12)
            .transition(.opacity)
        }
    }
}

/// La oficina pide grabar: se pregunta y se responde de verdad (`*.consent.respond`). Sin petición no ocupa nada.
struct PeticionGrabacionMedios: View {
    let proveedor: any ProveedorMedios

    var body: some View {
        if let quien = proveedor.sesion?.consentimientoGrabacion {
            VStack(alignment: .leading, spacing: 12) {
                Label("\(quien) quiere grabar", systemImage: "record.circle")
                    .font(.cuerpoFuerte)
                    .foregroundStyle(.white)
                Text("Si aceptas, la conversación se graba y tu oficina la conserva. Puedes negarte y seguir hablando.")
                    .font(.detalle)
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    BotonPrimario("No permitir", variante: .sobreAzul, tamano: .pequeno) { proveedor.responderConsentimientoGrabacion(false) }
                    BotonPrimario("Permitir", tamano: .pequeno) { proveedor.responderConsentimientoGrabacion(true) }
                }
            }
            .padding(16)
            .background(Color(hex: 0x1C2029, opacidad: 0.96), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.bottom, 12)
            .accessibilityElement(children: .contain)
        }
    }
}

// MARK: - Antes de llamar

/// Antesala de una llamada saliente a la oficina. Enseña a quién se llama y, si es de video, la cámara propia.
/// "Llamar ahora" pide el micrófono si hace falta y hace sonar el teléfono de la oficina (`call.initiate`); en
/// cuanto suena, la antesala se cierra y la llamada sigue en la pantalla de llamada en curso de la raíz.
/// Sin `ProveedorMedios` (datos de muestra) el botón lo explica y no se manda nada.
struct PantallaAntesLlamada: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.proveedorMedios) private var proveedor
    @Environment(\.dismiss) private var cerrar

    let contacto: ContactoOficina
    let tipo: TipoLlamada

    @State private var camara = ModeloCamaraLocal()
    @State private var explicando = false
    @State private var llamando = false
    @State private var error: String?
    @State private var errorOfreceAjustes = false

    private var cliente: PerfilCliente? { dependencias.autenticacion.cliente }

    var body: some View {
        antesala
            .preferredColorScheme(.dark)
            .sheet(isPresented: $explicando) {
                HojaMediosProximamente(titulo: "Llamadas en iPhone",
                                       mensaje: "Las llamadas no están disponibles con los datos de muestra. Con una cuenta real se llama desde aquí.",
                                       enlace: EnlacesPortalWeb.llamadas(cliente: cliente),
                                       tituloEnlace: "Llamar desde el portal web")
                    .preferredColorScheme(.light)
            }
            .task { if tipo == .video { await camara.encender() } }
            .onDisappear { camara.apagar() }
    }

    private var antesala: some View {
        VStack(spacing: 0) {
            HStack {
                BotonVidrio(simbolo: "xmark", etiqueta: "Cerrar", sobreAzul: true) { cerrar() }
                Spacer()
            }
            if tipo == .video {
                RecuadroCamaraPropia(camara: camara, nombre: cliente?.nombreCompleto ?? "Tú")
                    .padding(.top, 16)
            } else {
                Spacer()
                AvatarLlamada(nombre: contacto.displayName)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(tipo == .video ? "Videollamada a \(contacto.displayName)" : "Llamar a \(contacto.displayName)")
                    .font(.inter(24, .seminegrita, relativa: .title))
                    .tracking(-0.5)
                    .foregroundStyle(.white)
                Text([contacto.esPreparadorPrincipal ? "Tu preparador" : nil, cliente?.tenant.name].compactMap { $0 }
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 20)
            if let error {
                Aviso(error).padding(.top, 14)
                if errorOfreceAjustes {
                    BotonPrimario("Abrir Ajustes", simbolo: "gearshape", variante: .sobreAzul, tamano: .pequeno) { PermisosMedios.abrirAjustes() }
                        .padding(.top, 10)
                }
            }
            HStack(spacing: 12) {
                if tipo == .video {
                    BotonRedondo(simbolo: camara.estado == .activa ? "video.fill" : "video.slash.fill",
                                 etiqueta: camara.estado == .activa ? "Apagar la cámara" : "Encender la cámara",
                                 lado: 56, fondo: .white.opacity(0.16)) {
                        Task { await camara.alternar() }
                    }
                }
                BotonPrimario(tipo == .video ? "Iniciar videollamada" : "Llamar ahora",
                              simbolo: tipo == .video ? "video" : "phone", cargando: llamando) { llamar() }
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.llamadaOscuro.ignoresSafeArea())
    }

    private func llamar() {
        guard let proveedor else {
            explicando = true
            return
        }
        guard !llamando else { return }
        llamando = true
        error = nil
        errorOfreceAjustes = false
        let camaraEncendida = camara.estado == .activa
        // El proveedor toma la cámara: se suelta la vista previa
        camara.apagar()
        Task {
            do {
                try await proveedor.iniciarLlamada(a: contacto, tipo: tipo)
                // Ya suena: la llamada sigue en la pantalla de llamada en curso
                cerrar()
            } catch let fallo as ErrorMedios {
                self.error = fallo.errorDescription
                errorOfreceAjustes = true
            } catch {
                self.error = TextosLlamadas.errorAlIniciar(error)
            }
            if self.error != nil, camaraEncendida { await camara.encender() }
            llamando = false
        }
    }
}

#Preview("Llamada entrante") {
    VistaLlamadaEntrante(llamada: MuestrasLlamadas.entrante, lineaRol: "Preparadora · Peña Tax Services",
                         alRechazar: {}, alAceptar: {})
}

#Preview("Antes de llamar") {
    PantallaAntesLlamada(contacto: MuestrasLlamadas.preparadora, tipo: .video).conDatosDeMuestra()
}

#if DEBUG
/// Solo para la vista previa del diseño de "Llamada en curso". No es una implementación: no transporta nada
/// y no se compila en Release.
@MainActor @Observable
private final class ProveedorSoloVistaPrevia: ProveedorMedios {
    var sesion: SesionMedios? = SesionMedios(id: "previa", clase: .llamada(.audio), fase: .enCurso, titulo: "Marta Peña",
                                             subtitulo: "Preparadora · Peña Tax Services",
                                             inicio: Date.now.addingTimeInterval(-267), grabando: true, participantes: [])
    var microfonoActivo = true
    var camaraActiva = false
    var altavozActivo = true
    func iniciarLlamada(a contacto: ContactoOficina, tipo: TipoLlamada, idConversacion: String?) async throws {}
    func aceptarLlamada(_ entrante: LlamadaEntrante) async throws {}
    func unirseAReunion(_ destino: DestinoReunion, titulo: String, microfono: Bool, camara: Bool,
                        codigoAcceso: String?) async throws -> ResultadoUnionReunion { .dentro }
    func colgar() async { sesion = nil }
    func alternarMicrofono() { microfonoActivo.toggle() }
    func alternarCamara() { camaraActiva.toggle() }
    func alternarAltavoz() { altavozActivo.toggle() }
    func voltearCamara() {}
    func enviarMensajeSala(_ texto: String) async throws {}
    func videoLocal() -> AnyView { AnyView(Color.black) }
    func videoRemoto(de idParticipante: String?) -> AnyView { AnyView(Color.black) }
}

#Preview("Llamada en curso (solo diseño)") {
    VistaLlamadaEnCurso(proveedor: ProveedorSoloVistaPrevia(), alAbrirChat: {})
}
#endif
