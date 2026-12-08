import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Hilo de una conversación: encabezado con presencia, mensajes agrupados por día, adjuntos, notas de voz,
/// indicador de escritura y el compositor fijo sobre el teclado. Se empuja desde `PantallaMensajes`.
struct PantallaConversacion: View {
    let idConversacion: String

    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var volver
    @Environment(\.scenePhase) private var fase
    @Environment(\.proveedorMedios) private var medios

    @State private var texto = ""
    @State private var editando: Mensaje?
    @State private var buscando = false
    @State private var infoAbierta = false
    @State private var edicionesDe: Mensaje?
    @State private var porEliminar: Mensaje?
    @State private var vistaPrevia: URL?
    @State private var descargando: String?
    @State private var alerta: String?
    @State private var eligiendoFoto = false
    @State private var fotoElegida: PhotosPickerItem?
    @State private var eligiendoArchivo = false
    @State private var resaltado: String?
    @State private var registro = RegistroEntradas()
    /// Se está viendo el final del hilo: lo que llega lo mantiene abajo.
    @State private var alFinal = true
    @State private var saliendoDelFinal: Task<Void, Never>?
    @State private var saltarA: String?
    @State private var saliendo = false
    @State private var reproductor = ReproductorNotaDeVoz()
    @State private var grabadora = GrabadoraNotaDeVoz()
    /// Repite `chat.recording.start` mientras se graba (el servidor lo deja caducar).
    @State private var latidoGrabacion: Task<Void, Never>?
    @FocusState private var campoActivo: Bool

    private var servicio: any ServicioMensajes { dependencias.mensajes }
    private var conversacion: Conversacion? { servicio.conversaciones.first { $0.id == idConversacion } }

    var body: some View {
        VStack(spacing: 0) {
            encabezado
            if buscando {
                BuscadorConversacion(alElegir: irA) { buscando = false }
            } else {
                hilo
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !buscando { pie }
        }
        .fondoCielo(nubes: false)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            saliendo = false
            await servicio.abrir(idConversacion)
        }
        .onDisappear {
            saliendo = true
            reproductor.detener()
            // Una nota de voz a medias no se manda sola al salir
            if grabadora.grabando { cancelarNotaDeVoz() }
            servicio.cerrar()
        }
        .onChange(of: fase, initial: true) { _, nueva in servicio.pantallaVisible(nueva == .active) }
        // Me sacaron del grupo o salí: la conversación ya no existe
        .onChange(of: servicio.idConversacionAbierta) { anterior, actual in
            if anterior == idConversacion, actual == nil, !saliendo { volver() }
        }
        .onChange(of: texto) { _, nuevo in
            if nuevo.isEmpty { servicio.dejarDeEscribir() } else if editando == nil { servicio.avisarEscritura() }
        }
        .sheet(isPresented: $infoAbierta) {
            HojaInfoConversacion(idConversacion: idConversacion)
        }
        .sheet(item: $edicionesDe) { mensaje in
            HojaEdicionesMensaje(mensaje: mensaje)
        }
        .confirmationDialog("¿Eliminar este mensaje?", isPresented: Binding(get: { porEliminar != nil }, set: { if !$0 { porEliminar = nil } }),
                            titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { eliminarConfirmado() }
            Button("Cancelar", role: .cancel) { porEliminar = nil }
        } message: {
            Text("Se eliminará para todos en la conversación.")
        }
        .quickLookPreview($vistaPrevia)
        .photosPicker(isPresented: $eligiendoFoto, selection: $fotoElegida, matching: .images)
        .onChange(of: fotoElegida) { _, foto in
            if let foto { subir(foto: foto) }
        }
        .fileImporter(isPresented: $eligiendoArchivo, allowedContentTypes: [.item]) { resultado in
            subir(archivo: resultado)
        }
        .alert("Mensajes", isPresented: Binding(get: { alerta != nil }, set: { if !$0 { alerta = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(alerta ?? "")
        }
    }

    // MARK: - Encabezado

    private var encabezado: some View {
        let yo = servicio.idUsuario
        let nombre = conversacion?.nombre(yo: yo) ?? "Conversación"
        let presencia = conversacion.flatMap { servicio.presencia(de: $0) }
        return HStack(spacing: 10) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
            AvatarChat(nombre: nombre, clave: idConversacion, esGrupo: conversacion?.esGrupo ?? false)
            VStack(alignment: .leading, spacing: 1) {
                Text(nombre)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if let presencia, servicio.textoEscribiendo == nil {
                        Circle()
                            .fill(presencia.enLinea ? Paleta.verdeVivo : presencia.ocupado ? Paleta.mantequillaTinta : Paleta.flecha)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                    Text(servicio.textoEscribiendo ?? lineaDePresencia(presencia))
                        .font(.etiqueta)
                        .foregroundStyle(servicio.textoEscribiendo == nil ? Paleta.sub : Paleta.primario)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            // Las llamadas necesitan el transporte de audio/video (`ProveedorMedios`); con los datos de muestra no lo hay
            if let medios, conversacion?.esDirecta == true, let otro = conversacion?.otroParticipante(yo: yo) {
                if servicio.puedeLlamar {
                    BotonVidrio(simbolo: "phone", etiqueta: "Llamada de audio") { llamar(otro, .audio, con: medios, presencia: presencia) }
                }
                if servicio.puedeVideollamar {
                    BotonVidrio(simbolo: "video", etiqueta: "Videollamada") { llamar(otro, .video, con: medios, presencia: presencia) }
                }
            }
            Menu {
                Button("Buscar en la conversación", systemImage: "magnifyingglass") {
                    campoActivo = false
                    buscando = true
                }
                Button("Información", systemImage: "info.circle") { infoAbierta = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Paleta.tinta)
                    .frame(width: Medidas.tactil, height: Medidas.tactil)
                    .vidrio(Circle())
            }
            .accessibilityLabel("Más opciones")
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func lineaDePresencia(_ presencia: PresenciaChat?) -> String {
        guard let conversacion else { return "" }
        if conversacion.esGrupo { return conversacion.rol }
        let rol = conversacion.rol
        guard let presencia else { return rol }
        return "\(presencia.texto) · \(rol)"
    }

    /// Devolver una llamada desde su aviso en el hilo: solo en chats directos, con el transporte de
    /// audio/video disponible y el permiso del tipo de llamada. Sin eso el aviso no enseña el botón.
    private var accionDevolverLlamada: ((TipoLlamada) -> Void)? {
        guard let medios, let conversacion, conversacion.esDirecta,
              let otro = conversacion.otroParticipante(yo: servicio.idUsuario), servicio.puedeLlamar else { return nil }
        return { tipo in
            let efectivo: TipoLlamada = tipo == .video && !servicio.puedeVideollamar ? .audio : tipo
            llamar(otro, efectivo, con: medios, presencia: servicio.presencia[otro.userId])
        }
    }

    private func llamar(_ persona: ParticipanteConversacion, _ tipo: TipoLlamada, con medios: any ProveedorMedios, presencia: PresenciaChat?) {
        if let sesion = medios.sesion {
            alerta = sesion.clase == .reunion ? "Estás en una reunión. Sal de ella para llamar." : "Ya estás en una llamada."
            return
        }
        if presencia?.ocupado == true {
            alerta = "\(persona.displayName.isEmpty ? "Esta persona" : persona.displayName) está en una llamada."
            return
        }
        Task {
            do {
                // La llamada en curso la enseña el presentador de la raíz, por encima de esta pantalla
                try await medios.iniciarLlamada(a: ContactoOficina(userId: persona.userId, displayName: persona.displayName,
                                                                   isPrimaryPreparer: persona.isPrimaryPreparer),
                                                tipo: tipo, idConversacion: idConversacion)
            } catch let fallo as ErrorMedios {
                alerta = fallo.errorDescription
            } catch {
                alerta = TextosLlamadas.errorAlIniciar(error)
            }
        }
    }

    // MARK: - Hilo

    private var hilo: some View {
        registro.actualizar(servicio.mensajes, pendientes: servicio.pendientes, yo: servicio.idUsuario)
        let elementos = ElementoHilo.construir(mensajes: servicio.mensajes, pendientes: servicio.pendientes,
                                               esGrupo: conversacion?.esGrupo ?? false, yo: servicio.idUsuario)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if servicio.hayAnteriores, !elementos.isEmpty {
                        if servicio.cargandoAnteriores {
                            CargadorInfinito(tamano: 28, etiqueta: "Cargando mensajes anteriores")
                                .frame(minHeight: Medidas.tactil)
                        } else {
                            Button("Ver mensajes anteriores") {
                                let ancla = servicio.mensajes.first?.id
                                Task {
                                    await servicio.cargarAnteriores()
                                    if let ancla { proxy.scrollTo(ancla, anchor: .top) }
                                }
                            }
                            .font(.inter(13, .seminegrita, relativa: .footnote))
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                        }
                    }

                    if elementos.isEmpty {
                        estadoSinMensajes
                    }
                    ForEach(elementos) { elemento in
                        fila(elemento).id(elemento.id)
                    }
                    if let escribiendo = servicio.textoEscribiendo {
                        IndicadorEscritura(texto: escribiendo)
                            .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
                    }
                    Color.clear.frame(height: 1).id("fin")
                        .onAppear {
                            saliendoDelFinal?.cancel()
                            alFinal = true
                        }
                        .onDisappear {
                            // Con margen: un mensaje nuevo empuja el final fuera antes de poder bajar
                            saliendoDelFinal?.cancel()
                            saliendoDelFinal = Task {
                                try? await Task.sleep(for: .milliseconds(400))
                                if !Task.isCancelled { alFinal = false }
                            }
                        }
                }
                .animation(.spring(duration: 0.35, bounce: 0.2), value: servicio.textoEscribiendo)
                .padding(.horizontal, Medidas.margen)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: servicio.textoEscribiendo) { _, nuevo in
                guard nuevo != nil, alFinal else { return }
                // Cuando la burbuja ya ocupa su sitio
                Task { withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("fin", anchor: .bottom) } }
            }
            .onChange(of: servicio.pendientes.count) { _, _ in
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("fin", anchor: .bottom) }
            }
            .onChange(of: servicio.mensajes.last?.id) { _, _ in
                // Lo mío siempre baja; lo ajeno solo si ya estaba al final
                if let ultimo = servicio.mensajes.last, servicio.esMio(ultimo) || alFinal {
                    withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("fin", anchor: .bottom) }
                }
            }
            .onChange(of: saltarA) { _, id in
                guard let id else { return }
                saltarA = nil
                proxy.scrollTo(id, anchor: .center)
                resaltado = id
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    if resaltado == id { withAnimation { resaltado = nil } }
                }
            }
        }
    }

    @ViewBuilder
    private var estadoSinMensajes: some View {
        if servicio.cargandoMensajes {
            VStack(spacing: 10) {
                Esqueleto(alto: 64, ancho: 230, radio: 20).frame(maxWidth: .infinity, alignment: .leading)
                Esqueleto(alto: 44, ancho: 190, radio: 20).frame(maxWidth: .infinity, alignment: .trailing)
                Esqueleto(alto: 56, ancho: 250, radio: 20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityLabel("Cargando mensajes")
        } else if let error = servicio.errorMensajes {
            VStack(spacing: Medidas.separacionCorta) {
                Aviso(error)
                BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                    Task { await servicio.abrir(idConversacion) }
                }
            }
        } else {
            EstadoVacio(simbolo: "bubble.left", titulo: "Aún no hay mensajes",
                        mensaje: servicio.bloqueoRedaccion == nil ? "Escribe el primero." : nil)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        }
    }

    @ViewBuilder
    private func fila(_ elemento: ElementoHilo) -> some View {
        switch elemento {
        case .dia(let texto, _):
            PildoraDia(texto: texto)
        case .pendiente(let pendiente):
            BurbujaPendiente(pendiente: pendiente) { servicio.reintentar(pendiente) } alDescartar: { servicio.descartar(pendiente) }
                .modifier(EntradaMensaje(id: pendiente.id, mio: true, registro: registro))
        case .mensaje(let mensaje, let conRemitente):
            if mensaje.esSistema {
                PildoraSistema(mensaje: mensaje, descargando: descargando == mensaje.attachmentFileId,
                               alAbrirAdjunto: { abrirAdjunto(mensaje) }, alLlamar: accionDevolverLlamada)
            } else {
                filaMensaje(mensaje, conRemitente: conRemitente)
                    .modifier(EntradaMensaje(id: mensaje.id, mio: servicio.esMio(mensaje), registro: registro))
            }
        }
    }

    private func filaMensaje(_ mensaje: Mensaje, conRemitente: Bool) -> some View {
        let mio = servicio.esMio(mensaje)
        return VStack(alignment: mio ? .trailing : .leading, spacing: 4) {
            if conRemitente {
                Text(mensaje.senderDisplayName)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                    .padding(.leading, 6)
            }
            contenido(mensaje, mio: mio)
                .contextMenu { menu(mensaje, mio: mio) }
            if let reacciones = mensaje.reactions, !reacciones.isEmpty, !mensaje.isDeleted {
                ReaccionesMensaje(reacciones: reacciones, yo: servicio.idUsuario, activas: servicio.puedeReaccionar) { emoji in
                    reaccionar(mensaje, emoji)
                }
            }
        }
        .frame(maxWidth: 310, alignment: mio ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: mio ? .trailing : .leading)
        .padding(3)
        .background(resaltado == mensaje.id ? Paleta.primarioSuave : Color.clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func contenido(_ mensaje: Mensaje, mio: Bool) -> some View {
        if mensaje.isDeleted {
            VStack(alignment: mio ? .trailing : .leading, spacing: 3) {
                Text("Mensaje eliminado")
                    .font(.cuerpo)
                    .italic()
                    .foregroundStyle(Paleta.apagado)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .overlay { FormaBurbuja(mia: mio).strokeBorder(Paleta.flecha, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                PieMensaje(mensaje: mensaje, mio: mio)
            }
        } else if mensaje.esNotaDeVoz {
            VStack(alignment: mio ? .trailing : .leading, spacing: 3) {
                BurbujaNotaDeVoz(mensaje: mensaje, mio: mio, reproductor: reproductor) {
                    reproductor.alternar(mensaje) { try await servicio.descargarAdjunto(de: mensaje) }
                } alTranscribir: {
                    Task {
                        do { try await servicio.pedirTranscripcion(mensaje) } catch {
                            alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo iniciar la transcripción. Inténtalo de nuevo.")
                        }
                    }
                }
                PieMensaje(mensaje: mensaje, mio: mio).padding(.horizontal, 6)
            }
        } else if mensaje.esAdjunto {
            VStack(alignment: mio ? .trailing : .leading, spacing: 3) {
                TarjetaAdjunto(vista: mensaje.attachmentFileId.flatMap { servicio.adjuntos[$0] },
                               descargando: descargando == mensaje.attachmentFileId) { abrirAdjunto(mensaje) }
                if let cuerpo = mensaje.body, !cuerpo.isEmpty {
                    TextoMensaje(texto: cuerpo, mio: false).padding(.horizontal, 6)
                }
                PieMensaje(mensaje: mensaje, mio: mio).padding(.horizontal, 6)
            }
        } else {
            VStack(alignment: mio ? .trailing : .leading, spacing: 4) {
                TextoMensaje(texto: mensaje.body ?? "", mio: mio)
                PieMensaje(mensaje: mensaje, mio: mio, sobreAzul: mio) { edicionesDe = mensaje }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(mio ? Paleta.primario : Paleta.tarjeta, in: FormaBurbuja(mia: mio))
        }
    }

    @ViewBuilder
    private func menu(_ mensaje: Mensaje, mio: Bool) -> some View {
        if !mensaje.isDeleted {
            if servicio.puedeReaccionar, let catalogo = servicio.politicaReacciones?.catalog, !catalogo.isEmpty {
                ControlGroup {
                    ForEach(Array(catalogo.prefix(6)), id: \.self) { emoji in
                        Button(emoji) { reaccionar(mensaje, emoji) }
                    }
                }
                .controlGroupStyle(.compactMenu)
            }
            if let cuerpo = mensaje.body, !cuerpo.isEmpty {
                Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = cuerpo }
            }
            if servicio.puedeEditar(mensaje) {
                Button("Editar", systemImage: "pencil") {
                    editando = mensaje
                    texto = mensaje.body ?? ""
                    campoActivo = true
                }
            }
            if mensaje.isEdited {
                Button("Ver ediciones", systemImage: "clock.arrow.circlepath") { edicionesDe = mensaje }
            }
            if mio, servicio.bloqueoRedaccion != .cerrada {
                Button("Eliminar", systemImage: "trash", role: .destructive) { porEliminar = mensaje }
            }
        }
    }

    // MARK: - Compositor

    private var pie: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bloqueo = servicio.bloqueoRedaccion {
                Label(bloqueo.texto, systemImage: bloqueo.simbolo)
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
                    .multilineTextAlignment(.center)
            } else {
                if let editando {
                    HStack(spacing: 8) {
                        Image(systemName: "pencil").foregroundStyle(Paleta.primario).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Editando mensaje").font(.etiqueta).foregroundStyle(Paleta.primario)
                            Text(editando.body ?? "").font(.detalle).foregroundStyle(Paleta.apagado).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            self.editando = nil
                            texto = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Paleta.apagado)
                                .frame(width: Medidas.tactil, height: Medidas.tactil)
                        }
                        .accessibilityLabel("Cancelar edición")
                    }
                }
                if servicio.subiendoAdjunto {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Subiendo archivo…").font(.detalle).foregroundStyle(Paleta.apagado)
                    }
                }
                if grabadora.grabando {
                    barraDeGrabacion
                } else {
                HStack(alignment: .bottom, spacing: 8) {
                    Menu {
                        Button("Foto", systemImage: "photo") { eligiendoFoto = true }
                        Button("Archivo", systemImage: "doc") { eligiendoArchivo = true }
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Paleta.tinta)
                            .frame(width: Medidas.tactil, height: Medidas.tactil)
                            .background(Paleta.azulNeutro, in: Circle())
                    }
                    .disabled(servicio.subiendoAdjunto || editando != nil)
                    .accessibilityLabel("Adjuntar")

                    TextField("Escribe un mensaje", text: $texto, axis: .vertical)
                        .lineLimit(1...5)
                        .font(.cuerpo)
                        .foregroundStyle(Paleta.tinta)
                        .focused($campoActivo)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .frame(minHeight: Medidas.tactil)
                        .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    if editando == nil, texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        // Sin texto, el botón graba una nota de voz
                        BotonRedondo(simbolo: "mic", etiqueta: "Grabar nota de voz") { empezarNotaDeVoz() }
                            .disabled(servicio.subiendoAdjunto)
                            .opacity(servicio.subiendoAdjunto ? 0.4 : 1)
                    } else {
                        BotonRedondo(simbolo: editando == nil ? "arrow.up" : "checkmark",
                                     etiqueta: editando == nil ? "Enviar" : "Guardar cambios") { enviar() }
                            .disabled(!textoValido)
                            .opacity(textoValido ? 1 : 0.4)
                    }
                }
                }
                if largo >= LimitesMensaje.aviso {
                    Text("\(largo) / \(LimitesMensaje.maximo)")
                        .font(.etiqueta)
                        .monospacedDigit()
                        .foregroundStyle(largo > LimitesMensaje.maximo ? Paleta.rojo : Paleta.apagado)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Medidas.radioVidrio, topTrailingRadius: Medidas.radioVidrio, style: .continuous)
                .fill(Paleta.tarjeta)
                .shadow(color: Paleta.sombra, radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Largo como lo cuenta el servidor (unidades UTF-16).
    private var largo: Int { texto.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count }
    private var textoValido: Bool { largo > 0 && largo <= LimitesMensaje.maximo }

    // MARK: - Acciones

    // MARK: - Nota de voz

    /// Mientras se graba: descartar, el reloj con el nivel del micrófono y enviar.
    private var barraDeGrabacion: some View {
        HStack(spacing: 8) {
            Button { cancelarNotaDeVoz() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Paleta.rojo)
                    .frame(width: Medidas.tactil, height: Medidas.tactil)
                    .background(Paleta.azulNeutro, in: Circle())
            }
            .accessibilityLabel("Descartar la nota de voz")
            HStack(spacing: 10) {
                Circle()
                    .fill(Paleta.rojo)
                    .frame(width: 10, height: 10)
                    .scaleEffect(1 + grabadora.nivel * 0.8)
                    .animation(.easeOut(duration: 0.1), value: grabadora.nivel)
                    .accessibilityHidden(true)
                Text("Grabando · \(FormatoDuracionComunicacion.reloj(grabadora.segundos))")
                    .font(.cuerpo)
                    .monospacedDigit()
                    .foregroundStyle(Paleta.tinta)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
            .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
            BotonRedondo(simbolo: "arrow.up", etiqueta: "Enviar la nota de voz") { enviarNotaDeVoz() }
        }
    }

    private func empezarNotaDeVoz() {
        // El micrófono es de la llamada o de la reunión en curso
        if medios?.sesion != nil {
            alerta = "No se puede grabar una nota de voz durante una llamada o una reunión."
            return
        }
        campoActivo = false
        reproductor.detener()
        grabadora.alLlegarAlMaximo = { enviarNotaDeVoz() }
        Task {
            do {
                try await grabadora.empezar()
                servicio.avisarGrabacion(true)
                latidoGrabacion?.cancel()
                latidoGrabacion = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(12))
                        if Task.isCancelled { return }
                        servicio.avisarGrabacion(true)
                    }
                }
            } catch {
                alerta = (error as? LocalizedError)?.errorDescription ?? "No se pudo empezar a grabar."
            }
        }
    }

    private func pararAvisoDeGrabacion() {
        guard latidoGrabacion != nil else { return }
        latidoGrabacion?.cancel()
        latidoGrabacion = nil
        servicio.avisarGrabacion(false)
    }

    private func cancelarNotaDeVoz() {
        pararAvisoDeGrabacion()
        grabadora.cancelar()
    }

    private func enviarNotaDeVoz() {
        pararAvisoDeGrabacion()
        guard grabadora.grabando else { return }
        guard let nota = grabadora.terminar() else {
            alerta = "La nota de voz es demasiado corta. Mantén la grabación al menos un segundo."
            return
        }
        Task {
            do {
                try await servicio.enviarNotaDeVoz(datos: nota.datos, duracionMs: nota.duracionMs, onda: nota.onda)
            } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo enviar la nota de voz.")
            }
        }
    }

    private func enviar() {
        guard textoValido else { return }
        if let mensaje = editando {
            let nuevo = texto
            editando = nil
            texto = ""
            Task {
                do { try await servicio.editar(mensaje, texto: nuevo) } catch {
                    alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo editar el mensaje.")
                }
            }
        } else {
            servicio.enviar(texto: texto)
            texto = ""
        }
    }

    private func eliminarConfirmado() {
        guard let mensaje = porEliminar else { return }
        porEliminar = nil
        Task {
            do { try await servicio.eliminar(mensaje) } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo eliminar el mensaje.")
            }
        }
    }

    private func reaccionar(_ mensaje: Mensaje, _ emoji: String) {
        Task {
            do { try await servicio.alternarReaccion(mensaje, emoji: emoji) } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo actualizar la reacción.")
            }
        }
    }

    private func abrirAdjunto(_ mensaje: Mensaje) {
        guard descargando == nil, let idArchivo = mensaje.attachmentFileId else { return }
        descargando = idArchivo
        Task {
            defer { descargando = nil }
            do {
                vistaPrevia = try await servicio.descargarAdjunto(de: mensaje)
            } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo abrir el archivo.")
            }
        }
    }

    private func irA(_ mensaje: Mensaje) {
        guard servicio.mensajes.contains(where: { $0.id == mensaje.id }) else {
            alerta = "Ese mensaje está más atrás en la conversación. Toca «Ver mensajes anteriores» para cargarlo."
            return
        }
        buscando = false
        // Espera a que el hilo vuelva a estar en pantalla
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            saltarA = mensaje.id
        }
    }

    private func subir(foto: PhotosPickerItem) {
        fotoElegida = nil
        Task {
            do {
                guard let datos = try await foto.loadTransferable(type: Data.self) else { throw ErrorApp.mensaje("No se pudo leer la foto.") }
                let tipo = foto.supportedContentTypes.first
                let nombre = "foto-\(Int(Date.now.timeIntervalSince1970)).\(tipo?.preferredFilenameExtension ?? "jpg")"
                try await servicio.enviarAdjunto(datos: datos, nombre: nombre, tipo: tipo?.preferredMIMEType ?? "image/jpeg")
            } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo enviar la foto.")
            }
        }
    }

    private func subir(archivo resultado: Result<URL, Error>) {
        guard case .success(let url) = resultado else { return }
        let conAcceso = url.startAccessingSecurityScopedResource()
        defer { if conAcceso { url.stopAccessingSecurityScopedResource() } }
        guard let datos = try? Data(contentsOf: url), !datos.isEmpty else {
            alerta = "No se pudo leer el archivo."
            return
        }
        let nombre = url.lastPathComponent
        let tipo = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        Task {
            do {
                try await servicio.enviarAdjunto(datos: datos, nombre: nombre, tipo: tipo)
            } catch {
                alerta = servicio.mensajeDeError(error, porDefecto: "No se pudo enviar el archivo.")
            }
        }
    }
}

// MARK: - Búsqueda

/// Búsqueda dentro de la conversación abierta (`GET …/messages/search`): también encuentra notas de voz por su transcripción.
private struct BuscadorConversacion: View {
    let alElegir: (Mensaje) -> Void
    let alCerrar: () -> Void

    @Environment(Dependencias.self) private var dependencias
    @State private var consulta = ""
    @State private var resultados: [Mensaje] = []
    @State private var cargando = false
    @State private var error: String?

    var body: some View {
        let servicio = dependencias.mensajes
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                HStack(spacing: 8) {
                    CampoBusqueda("Buscar mensajes y notas de voz", texto: $consulta)
                    Button("Cerrar", action: alCerrar)
                        .font(.pildora)
                        .foregroundStyle(Paleta.primario)
                        .frame(minHeight: Medidas.tactil)
                }
                if let error {
                    Aviso(error)
                } else if cargando, resultados.isEmpty {
                    Esqueleto(alto: 60)
                    Esqueleto(alto: 60)
                } else if consulta.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                    Text("Escribe al menos 2 letras.")
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .padding(.leading, Medidas.sangriaTitulo)
                } else if resultados.isEmpty {
                    Tarjeta {
                        EstadoVacio(simbolo: "magnifyingglass", titulo: "Sin resultados", mensaje: "Ningún mensaje coincide con «\(consulta)».")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                } else {
                    ListaTarjeta {
                        ForEach(resultados) { mensaje in
                            Button { alElegir(mensaje) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(servicio.esMio(mensaje) ? "Tú" : mensaje.senderDisplayName)
                                            .font(.detalleFuerte)
                                            .foregroundStyle(Paleta.tinta)
                                        Spacer()
                                        Text("\(FormatoMensajes.enLista(mensaje.createdAtUtc))")
                                            .font(.etiqueta)
                                            .foregroundStyle(Paleta.apagado)
                                    }
                                    Text(ResumenMensaje.texto(mensaje))
                                        .font(.detalle)
                                        .foregroundStyle(Paleta.sub)
                                        .lineLimit(3)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(EstiloPresionable())
                            .separadorDeFila()
                        }
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: consulta) {
            let texto = consulta.trimmingCharacters(in: .whitespacesAndNewlines)
            guard texto.count >= 2 else {
                resultados = []
                error = nil
                cargando = false
                return
            }
            cargando = true
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                resultados = try await servicio.buscar(texto)
                error = nil
            } catch is CancellationError {
                return
            } catch {
                self.error = servicio.mensajeDeError(error, porDefecto: "No se pudo buscar. Inténtalo de nuevo.")
            }
            cargando = false
        }
    }
}

#Preview("Conversación") {
    NavigationStack {
        PantallaConversacion(idConversacion: "c-marta")
    }
    .conDatosDeMuestra()
}

#Preview("Grupo de solo anuncios") {
    NavigationStack {
        PantallaConversacion(idConversacion: "c-oficina")
    }
    .conDatosDeMuestra()
}
