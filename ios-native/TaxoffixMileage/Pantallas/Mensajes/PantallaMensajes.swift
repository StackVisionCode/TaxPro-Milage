import SwiftUI

/// Destinos de la pila de la pestaña Chat.
enum RutaMensajes: Hashable {
    case conversacion(String)
}

/// Pestaña Chat (`/client/chat`): conversaciones con la oficina, "Mi oficina" y el acceso al hilo.
/// Es raíz de pestaña: tiene su propio `NavigationStack`.
struct PantallaMensajes: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    /// Solo existe dentro de `ContenedorPrincipal`.
    @Environment(ControlBarraPestanas.self) private var barra: ControlBarraPestanas?
    @Environment(\.proveedorMedios) private var medios

    @State private var ruta: [RutaMensajes] = []
    @State private var busqueda = ""
    @State private var cargaInicialHecha = false
    @State private var abriendo: String?
    @State private var eligiendoPersona = false
    @State private var alerta: String?

    init() {}

    private var servicio: any ServicioMensajes { dependencias.mensajes }

    var body: some View {
        NavigationStack(path: $ruta) {
            contenido
                .navigationDestination(for: RutaMensajes.self) { destino in
                    switch destino {
                    case .conversacion(let id): PantallaConversacion(idConversacion: id).cubreBarraPestanas()
                    }
                }
                .toolbar(.hidden, for: .navigationBar)
        }
        .onChange(of: barra?.repeticiones(de: .chat) ?? 0) { _, _ in ruta.removeAll() }
        .onChange(of: estadoApp.pestana) { _, nueva in
            if nueva == .chat { estadoApp.trasElCambio(a: .chat) { await servicio.cargarConversaciones() } }
        }
        // Enlace profundo (notificación → conversación)
        .onChange(of: servicio.conversacionPorAbrir, initial: true) { _, id in
            guard let id else { return }
            servicio.conversacionPorAbrir = nil
            ruta = [.conversacion(id)]
        }
        .sheet(isPresented: $eligiendoPersona) { hojaNuevoMensaje }
        .alert("Mensajes", isPresented: Binding(get: { alerta != nil }, set: { if !$0 { alerta = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(alerta ?? "")
        }
    }

    // MARK: - Contenido

    private var contenido: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                EncabezadoPagina("Mensajes", subtitulo: subtitulo) {
                    if servicio.disponible, servicio.puedeIniciarConversacion, !servicio.oficina.isEmpty {
                        BotonVidrio(simbolo: "square.and.pencil", etiqueta: "Nuevo mensaje") { eligiendoPersona = true }
                            .disabled(abriendo != nil)
                    }
                }

                if let motivo = servicio.motivoNoDisponible {
                    MensajesNoDisponible(motivo: motivo)
                } else {
                    CampoBusqueda("Buscar conversaciones", texto: $busqueda)

                    if !servicio.conectado, cargaInicialHecha, !dependencias.esMuestra {
                        Aviso("Reconectando con tu oficina… Los mensajes nuevos aparecerán al volver la conexión.", tipo: .info)
                    }
                    if let error = servicio.errorConversaciones {
                        VStack(alignment: .leading, spacing: Medidas.separacionCorta) {
                            Aviso(error)
                            BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                                Task { await servicio.cargarConversaciones() }
                            }
                        }
                    }

                    lista

                    if !servicio.oficina.isEmpty { miOficina }

                    if !servicio.conversaciones.isEmpty {
                        Text(servicio.puedeIniciarConversacion ? "Tu oficina ve todas las conversaciones."
                                                               : "Tu oficina inicia las conversaciones nuevas.")
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await servicio.iniciar() }
        .fondoCielo()
        .task {
            await servicio.iniciar()
            cargaInicialHecha = true
        }
    }

    private var subtitulo: String {
        let n = servicio.totalSinLeer
        return n > 0 ? "Conversaciones con tu oficina · \(n) sin leer" : "Conversaciones con tu oficina"
    }

    private var filtradas: [Conversacion] {
        let consulta = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !consulta.isEmpty else { return servicio.conversaciones }
        let yo = servicio.idUsuario
        return servicio.conversaciones.filter { c in
            c.nombre(yo: yo).localizedCaseInsensitiveContains(consulta)
                || (servicio.vistasPrevias[c.id] ?? "").localizedCaseInsensitiveContains(consulta)
                || c.participants.contains { $0.displayName.localizedCaseInsensitiveContains(consulta) }
        }
    }

    @ViewBuilder
    private var lista: some View {
        let conversaciones = filtradas
        if servicio.conversaciones.isEmpty, !cargaInicialHecha || servicio.cargandoConversaciones {
            VStack(spacing: Medidas.separacionCorta) {
                ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 68) }
            }
            .accessibilityLabel("Cargando conversaciones")
        } else if servicio.conversaciones.isEmpty {
            if servicio.errorConversaciones == nil {
                Tarjeta {
                    EstadoVacio(simbolo: "bubble.left.and.bubble.right", titulo: "Aún no tienes conversaciones",
                                mensaje: servicio.puedeIniciarConversacion && !servicio.oficina.isEmpty
                                    ? "Escríbele a tu oficina desde «Mi oficina»."
                                    : "Tu oficina inicia las conversaciones nuevas. Aparecerán aquí.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                }
            }
        } else if conversaciones.isEmpty {
            Tarjeta {
                EstadoVacio(simbolo: "magnifyingglass", titulo: "Sin resultados", mensaje: "Ninguna conversación coincide con «\(busqueda)».")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            }
        } else {
            ListaTarjeta {
                ForEach(conversaciones) { conversacion in
                    FilaConversacion(conversacion: conversacion, yo: servicio.idUsuario,
                                     vistaPrevia: servicio.vistasPrevias[conversacion.id],
                                     presencia: servicio.presencia(de: conversacion)) {
                        ruta.append(.conversacion(conversacion.id))
                    }
                }
            }
        }
    }

    // MARK: - Mi oficina

    private var miOficina: some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Mi oficina")
            ListaTarjeta {
                ForEach(servicio.oficina) { persona in
                    HStack(spacing: 12) {
                        AvatarChat(nombre: persona.displayName, clave: persona.userId, presencia: servicio.presencia[persona.userId])
                        VStack(alignment: .leading, spacing: 2) {
                            Text(persona.displayName.isEmpty ? "Tu oficina" : persona.displayName)
                                .font(.cuerpoFuerte)
                                .foregroundStyle(Paleta.tinta)
                            Text(persona.etiqueta)
                                .font(.detalle)
                                .foregroundStyle(Paleta.apagado)
                        }
                        Spacer(minLength: 8)
                        if tieneChat(con: persona) || servicio.puedeIniciarConversacion {
                            BotonRedondo(simbolo: "bubble.left", etiqueta: "Enviar mensaje a \(persona.displayName)",
                                         fondo: Paleta.primarioSuave, color: Paleta.primario) { abrirChat(con: persona) }
                                .disabled(abriendo != nil)
                        }
                        // La llamada necesita el transporte de audio/video; sin él no se ofrece el botón
                        if let medios, servicio.puedeLlamar {
                            BotonRedondo(simbolo: "phone", etiqueta: "Llamar a \(persona.displayName)",
                                         fondo: Paleta.primarioSuave, color: Paleta.primario) {
                                llamar(a: persona, con: medios)
                            }
                        }
                    }
                    .padding(.vertical, 12)
                    .separadorDeFila()
                }
            }
        }
    }

    private func tieneChat(con persona: PersonaOficina) -> Bool {
        servicio.conversaciones.contains { c in c.esDirecta && c.participants.contains { $0.userId == persona.userId } }
    }

    // MARK: - Nuevo mensaje

    /// Hoja "Nuevo mensaje": las personas a las que el cliente puede escribir, en el orden del servidor.
    private var hojaNuevoMensaje: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nuevo mensaje")
                        .font(.inter(24, .medio, relativa: .title2))
                        .foregroundStyle(Paleta.tinta)
                    Text("¿A quién quieres escribir?")
                        .font(.detalle)
                        .foregroundStyle(Paleta.sub)
                }
                .padding(.horizontal, 4)

                if servicio.oficina.isEmpty {
                    Tarjeta {
                        EstadoVacio(simbolo: "person.2", titulo: "Nadie disponible todavía",
                                    mensaje: "Tu oficina se pondrá en contacto contigo.")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                } else {
                    ListaTarjeta {
                        ForEach(servicio.oficina) { persona in
                            Button { abrirChat(con: persona) } label: {
                                HStack(spacing: 12) {
                                    AvatarChat(nombre: persona.displayName, clave: persona.userId)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(persona.displayName.isEmpty ? "Tu oficina" : persona.displayName)
                                            .font(.cuerpoFuerte)
                                            .foregroundStyle(Paleta.tinta)
                                        Text(persona.etiqueta)
                                            .font(.detalle)
                                            .foregroundStyle(Paleta.apagado)
                                    }
                                    Spacer(minLength: 8)
                                    if abriendo == persona.userId {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Paleta.flecha)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            // Doble toque: mientras se abre un chat, los demás contactos quedan bloqueados
                            .disabled(abriendo != nil)
                            .opacity(abriendo != nil && abriendo != persona.userId ? 0.5 : 1)
                            .accessibilityLabel("Escribir a \(persona.displayName), \(persona.etiqueta)")
                            .separadorDeFila()
                        }
                    }
                    .accessibilityLabel("Personas a las que puedes escribir")

                    Text("Solo aparecen las personas de tu oficina a las que puedes escribir.")
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .background(Paleta.fondo)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func abrirChat(con persona: PersonaOficina) {
        guard abriendo == nil else { return }
        abriendo = persona.userId
        Task {
            defer { abriendo = nil }
            do {
                let id = try await servicio.iniciarConversacion(con: persona.userId)
                eligiendoPersona = false
                ruta.append(.conversacion(id))
            } catch {
                eligiendoPersona = false
                alerta = servicio.mensajeDeError(error, porDefecto: "No pudimos iniciar la conversación. Inténtalo de nuevo.")
            }
        }
    }

    private func llamar(a persona: PersonaOficina, con medios: any ProveedorMedios) {
        Task {
            do {
                try await medios.iniciarLlamada(a: ContactoOficina(userId: persona.userId, displayName: persona.displayName,
                                                                   isPrimaryPreparer: persona.isPrimaryPreparer), tipo: .audio)
            } catch {
                alerta = TextosLlamadas.errorAlIniciar(error)
            }
        }
    }
}

// MARK: - Fila

/// Fila de una conversación: iniciales con presencia, nombre, último mensaje (o el rol), hora y "N nuevos".
private struct FilaConversacion: View {
    let conversacion: Conversacion
    let yo: String
    let vistaPrevia: String?
    let presencia: PresenciaChat?
    let accion: () -> Void

    var body: some View {
        let nombre = conversacion.nombre(yo: yo)
        let sinLeer = conversacion.unreadCount
        Button(action: accion) {
            HStack(spacing: 12) {
                AvatarChat(nombre: nombre, clave: conversacion.id, esGrupo: conversacion.esGrupo, presencia: presencia)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(nombre)
                            .font(sinLeer > 0 ? .cuerpoFuerte : .inter(16, .medio))
                            .foregroundStyle(Paleta.tinta)
                            .lineLimit(1)
                        if conversacion.esSoporte { Insignia("Soporte", tono: .neutro) }
                        if conversacion.isMuted == true {
                            Image(systemName: "bell.slash")
                                .font(.system(size: 11))
                                .foregroundStyle(Paleta.apagado)
                                .accessibilityLabel("Silenciada")
                        }
                    }
                    Text(vistaPrevia ?? conversacion.rol)
                        .font(.detalle)
                        .foregroundStyle(sinLeer > 0 ? Paleta.sub : Paleta.apagado)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(FormatoMensajes.enLista(conversacion.lastMessageAtUtc))
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                    if sinLeer > 0 {
                        Text("\(sinLeer > 99 ? "99+" : String(sinLeer)) \(sinLeer == 1 ? "nuevo" : "nuevos")")
                            .font(.inter(12, .seminegrita, relativa: .caption))
                            .foregroundStyle(Paleta.primario)
                    }
                }
            }
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .separadorDeFila()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre la conversación")
    }
}

#Preview("Mensajes") {
    PantallaMensajes().conDatosDeMuestra()
}
