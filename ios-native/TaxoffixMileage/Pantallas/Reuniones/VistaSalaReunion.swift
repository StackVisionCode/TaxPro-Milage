import SwiftUI

/// Sala de la reunión (diseño "Videollamada — Sala"): video del participante destacado a pantalla completa,
/// video propio en un recuadro con borde blanco fino, título + "En vivo · N participantes · reloj", la tira
/// de los demás participantes y la barra flotante oscura con micrófono / cámara / chat / más / colgar.
///
/// Es una vista de un `ProveedorMedios`: todo lo que enseña (video, participantes, reloj, mensajes) sale de él.
/// También cubre la sala de espera (el anfitrión aún no admite) y el final (el motivo unos segundos).
struct VistaSalaReunion: View {
    let proveedor: any ProveedorMedios

    @State private var chatAbierto = false
    @State private var masAbierto = false
    @State private var borrador = ""
    @State private var enviando = false
    @State private var errorChat: String?
    /// A quién eligió ver la persona; nil = el que proponga el proveedor.
    @State private var elegido: String?

    var body: some View {
        if let sesion = proveedor.sesion {
            ZStack {
                Color.black.ignoresSafeArea()
                switch sesion.fase {
                case .esperandoAnfitrion, .conectando, .llamando:
                    espera(sesion)
                case .terminada(let motivo):
                    final(motivo)
                case .enCurso, .reconectando:
                    sala(sesion)
                }
            }
            .preferredColorScheme(.dark)
            .sheet(isPresented: $chatAbierto) { hojaChat }
            .confirmationDialog("Más opciones", isPresented: $masAbierto, titleVisibility: .hidden) {
                if proveedor.camaraActiva {
                    Button("Voltear la cámara") { proveedor.voltearCamara() }
                }
                Button(proveedor.altavozActivo ? "Usar el auricular" : "Usar el altavoz") { proveedor.alternarAltavoz() }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    /// El participante a pantalla completa: quien comparte pantalla, el que eligió la persona o el que diga el proveedor.
    private func destacado(_ sesion: SesionMedios) -> ParticipanteMedios? {
        if let comparte = sesion.participantes.first(where: \.compartePantalla) { return comparte }
        if let elegido, let participante = sesion.participantes.first(where: { $0.id == elegido }) { return participante }
        return sesion.participantes.first { $0.id == sesion.idDestacado } ?? sesion.participantes.first
    }

    // MARK: - Sala

    private func sala(_ sesion: SesionMedios) -> some View {
        let principal = destacado(sesion)
        return ZStack {
            if let principal, principal.camaraActiva || principal.compartePantalla {
                proveedor.videoRemoto(de: principal.id)
                    .ignoresSafeArea()
                    .accessibilityLabel(principal.compartePantalla ? "Pantalla de \(principal.nombre)" : "Video de \(principal.nombre)")
            } else {
                sinVideo(principal)
            }
            VStack(spacing: 0) {
                encabezado(sesion)
                Spacer(minLength: 0)
                pie(sesion, principal: principal)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
    }

    /// Nadie más en la sala, o el destacado tiene la cámara apagada: su inicial en vez de un video negro.
    private func sinVideo(_ participante: ParticipanteMedios?) -> some View {
        VStack(spacing: 16) {
            if let participante {
                AvatarLlamada(nombre: participante.nombre)
                Text(participante.nombre)
                    .font(.inter(22, .seminegrita, relativa: .title2))
                    .foregroundStyle(.white)
                Label("Cámara apagada", systemImage: "video.slash")
                    .font(.detalleFuerte)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Image(systemName: "person.2")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityHidden(true)
                Text("Eres la única persona en la reunión")
                    .font(.inter(18, .seminegrita, relativa: .title3))
                    .foregroundStyle(.white)
                Text("Cuando alguien más entre lo verás aquí.")
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.llamadaOscuro.ignoresSafeArea())
    }

    // MARK: - Encabezado

    private func encabezado(_ sesion: SesionMedios) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(sesion.titulo)
                    .font(.inter(17, .seminegrita, relativa: .headline))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                TimelineView(.periodic(from: .now, by: 1)) { contexto in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(sesion.grabando ? Paleta.rojo : sesion.fase == .enCurso ? Paleta.verdeVivo : Color.white.opacity(0.5))
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                        Text(Self.linea(sesion, ahora: contexto.date)).monospacedDigit()
                    }
                    .font(.inter(13, .medio, relativa: .footnote))
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if proveedor.camaraActiva {
                proveedor.videoLocal()
                    .frame(width: 104, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5) }
                    .accessibilityLabel("Tu cámara")
            }
        }
    }

    /// "En vivo · 2 participantes · 12:04". El reloj solo aparece si el proveedor dio el inicio.
    static func linea(_ sesion: SesionMedios, ahora: Date) -> String {
        var partes: [String] = []
        switch sesion.fase {
        case .enCurso: partes.append(sesion.grabando ? "En vivo · Grabando" : "En vivo")
        case .esperandoAnfitrion: partes.append("Esperando al anfitrión")
        case .reconectando: partes.append("Reconectando…")
        case .terminada(let motivo): partes.append(motivo ?? "Reunión terminada")
        case .llamando, .conectando: partes.append("Conectando…")
        }
        // Los demás más la persona del iPhone
        let total = sesion.participantes.count + 1
        partes.append(total == 1 ? "1 participante" : "\(total) participantes")
        if sesion.fase == .enCurso, let inicio = sesion.inicio {
            partes.append(FormatoDuracionComunicacion.reloj(max(0, ahora.timeIntervalSince(inicio))))
        }
        return partes.joined(separator: " · ")
    }

    // MARK: - Pie

    private func pie(_ sesion: SesionMedios, principal: ParticipanteMedios?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AvisoSesionMedios(proveedor: proveedor).padding(.bottom, -12)
            PeticionGrabacionMedios(proveedor: proveedor).padding(.bottom, -12)
            if !proveedor.camaraDisponible {
                Label("Sin cámara en este dispositivo: solo audio", systemImage: "video.slash")
                    .font(.inter(12, .medio, relativa: .caption))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .background(.black.opacity(0.45), in: Capsule())
            }
            if let principal {
                Label(principal.esAnfitrion ? "\(principal.nombre) · Anfitrión" : principal.nombre,
                      systemImage: principal.microfonoActivo ? "mic.fill" : "mic.slash.fill")
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(.black.opacity(0.45), in: Capsule())
                    .accessibilityLabel("\(principal.nombre), micrófono \(principal.microfonoActivo ? "encendido" : "silenciado")")
            }
            if sesion.participantes.count > 1 {
                tira(sesion, principal: principal)
            }
            if let mensaje = sesion.ultimoMensaje, !mensaje.isEmpty {
                Label(mensaje, systemImage: "bubble.left")
                    .font(.inter(14, .regular, relativa: .subheadline))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.6), radius: 6, y: 1)
            }
            barra
        }
    }

    /// Los demás participantes en miniatura; tocar uno lo pone a pantalla completa.
    private func tira(_ sesion: SesionMedios, principal: ParticipanteMedios?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sesion.participantes.filter { $0.id != principal?.id }) { participante in
                    Button { elegido = participante.id } label: {
                        ZStack(alignment: .bottomLeading) {
                            if participante.camaraActiva {
                                proveedor.videoRemoto(de: participante.id)
                            } else {
                                Color(hex: 0x1C2029)
                                Text(Mosaico.iniciales(de: participante.nombre))
                                    .font(.inter(18, .seminegrita, relativa: .title3))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            HStack(spacing: 4) {
                                if !participante.microfonoActivo {
                                    Image(systemName: "mic.slash.fill").font(.system(size: 9, weight: .semibold))
                                }
                                Text(participante.nombre).lineLimit(1)
                            }
                            .font(.inter(10, .medio, relativa: .caption2))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.5), in: Capsule())
                            .padding(4)
                        }
                        .frame(width: 84, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EstiloPresionable())
                    .accessibilityLabel("Ver a \(participante.nombre)")
                }
            }
        }
    }

    private var barra: some View {
        HStack(spacing: 0) {
            control(proveedor.microfonoActivo ? "mic.fill" : "mic.slash.fill",
                    etiqueta: proveedor.microfonoActivo ? "Silenciar el micrófono" : "Activar el micrófono",
                    resaltado: !proveedor.microfonoActivo) { proveedor.alternarMicrofono() }
            control(proveedor.camaraActiva ? "video.fill" : "video.slash.fill",
                    etiqueta: !proveedor.camaraDisponible ? "Sin cámara en este dispositivo"
                        : proveedor.camaraActiva ? "Apagar la cámara" : "Encender la cámara",
                    resaltado: !proveedor.camaraActiva) { proveedor.alternarCamara() }
                .disabled(!proveedor.camaraDisponible)
                .opacity(proveedor.camaraDisponible ? 1 : 0.45)
            control("bubble.left.fill", etiqueta: "Chat de la reunión", resaltado: chatAbierto) { chatAbierto = true }
            control("ellipsis", etiqueta: "Más opciones", resaltado: false) { masAbierto = true }
            control("phone.down.fill", etiqueta: "Salir de la reunión", resaltado: false, fondo: Paleta.rojo) {
                Task { await proveedor.colgar() }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(Color(hex: 0x1C2029, opacidad: 0.92), in: Capsule())
    }

    private func control(_ simbolo: String, etiqueta: String, resaltado: Bool, fondo: Color? = nil, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(resaltado ? Paleta.llamadaOscuro : .white)
                .frame(width: 48, height: 48)
                .background(fondo ?? (resaltado ? Color.white : Color.white.opacity(0.14)), in: Circle())
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiqueta)
    }

    // MARK: - Sala de espera y final

    /// El anfitrión aún no admite (o se está entrando): la cámara propia si está encendida y cómo salir.
    private func espera(_ sesion: SesionMedios) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            if proveedor.camaraActiva {
                proveedor.videoLocal()
                    .frame(width: 180, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .accessibilityLabel("Tu cámara")
            } else {
                CargadorInfinito(tamano: 64, claro: true, etiqueta: "Esperando")
            }
            Text(sesion.fase == .esperandoAnfitrion ? "Esperando al anfitrión…" : "Entrando a la reunión…")
                .font(.inter(24, .seminegrita, relativa: .title))
                .tracking(-0.5)
                .foregroundStyle(.white)
                .padding(.top, 24)
            Text(sesion.fase == .esperandoAnfitrion
                ? "\(sesion.titulo) tiene sala de espera. Entrarás en cuanto el anfitrión te admita."
                : sesion.titulo)
                .font(.cuerpo)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Spacer(minLength: 24)
            AvisoSesionMedios(proveedor: proveedor)
            BotonPrimario("Salir", simbolo: "xmark", variante: .sobreAzul) {
                Task { await proveedor.colgar() }
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.llamadaOscuro.ignoresSafeArea())
    }

    private func final(_ motivo: String?) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            Text(motivo ?? "La reunión terminó")
                .font(.inter(22, .seminegrita, relativa: .title2))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            BotonPrimario("Cerrar", variante: .sobreAzul, tamano: .pequeno) {
                Task { await proveedor.colgar() }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.llamadaOscuro.ignoresSafeArea())
    }

    // MARK: - Chat

    private var hojaChat: some View {
        let mensajes = proveedor.sesion?.mensajes ?? []
        return VStack(alignment: .leading, spacing: 14) {
            Text("Chat de la reunión").estiloTituloHoja()
            if mensajes.isEmpty {
                Text("Los mensajes que se escriban durante la reunión aparecerán aquí.")
                    .font(.cuerpo)
                    .foregroundStyle(Paleta.sub)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { lector in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(mensajes) { mensaje in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mensaje.autor)
                                        .font(.inter(12, .seminegrita, relativa: .caption))
                                        .foregroundStyle(mensaje.mio ? Paleta.primario : Paleta.sub)
                                    Text(mensaje.texto)
                                        .font(.cuerpo)
                                        .foregroundStyle(Paleta.tinta)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(mensaje.id)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    .onChange(of: mensajes.last?.id, initial: true) { _, ultimo in
                        if let ultimo { lector.scrollTo(ultimo, anchor: .bottom) }
                    }
                }
            }
            if let errorChat { Aviso(errorChat) }
            CampoTexto("Escribe un mensaje…", texto: $borrador, simbolo: "bubble.left")
                .submitLabel(.send)
                .onSubmit { enviar() }
            BotonPrimario("Enviar", simbolo: "paperplane", cargando: enviando) { enviar() }
                .disabled(borrador.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .background(Paleta.tarjeta.ignoresSafeArea())
        .preferredColorScheme(.light)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func enviar() {
        let texto = borrador.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty, !enviando else { return }
        enviando = true
        errorChat = nil
        Task {
            do {
                try await proveedor.enviarMensajeSala(texto)
                borrador = ""
            } catch {
                errorChat = MensajesError.general(error, porDefecto: "No se pudo enviar el mensaje.")
            }
            enviando = false
        }
    }
}
