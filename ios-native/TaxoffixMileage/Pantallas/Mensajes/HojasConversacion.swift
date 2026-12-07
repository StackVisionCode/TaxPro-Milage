import SwiftUI

/// Información de la conversación (`conversation-info-dialog`): en un grupo, descripción, miembros con su rol,
/// silenciar y salir; en una directa, con quién hablas. Los clientes nunca administran el grupo.
struct HojaInfoConversacion: View {
    let idConversacion: String

    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar
    @State private var ocupado = false
    @State private var confirmandoSalida = false
    @State private var error: String?

    var body: some View {
        let servicio = dependencias.mensajes
        let conversacion = servicio.conversaciones.first { $0.id == idConversacion }
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(conversacion?.nombre(yo: servicio.idUsuario) ?? "Conversación").estiloTituloHoja()
                        if let conversacion {
                            Text(conversacion.rol).font(.detalle).foregroundStyle(Paleta.apagado)
                        }
                    }
                    Spacer()
                    BotonVidrio(simbolo: "xmark", etiqueta: "Cerrar") { cerrar() }
                }

                if let error { Aviso(error) }

                if let conversacion {
                    if let descripcion = conversacion.description, !descripcion.isEmpty {
                        Text(descripcion)
                            .font(.cuerpo)
                            .foregroundStyle(Paleta.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if conversacion.esGrupo {
                        ListaTarjeta {
                            FilaAjuste("Silenciar notificaciones", descripcion: "No suma a tus mensajes sin leer", simbolo: "bell.slash",
                                       activo: Binding(get: { conversacion.isMuted ?? false }, set: { silenciar($0) }))
                                .disabled(ocupado)
                        }
                    }

                    VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                        EncabezadoSeccion(conversacion.esGrupo ? "Miembros" : "Participantes")
                        ListaTarjeta {
                            ForEach(conversacion.participants) { persona in
                                HStack(spacing: 12) {
                                    AvatarChat(nombre: persona.displayName, clave: persona.userId,
                                               presencia: servicio.presencia[persona.userId], lado: Medidas.ladoMosaicoAjuste)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(persona.displayName + (persona.userId == servicio.idUsuario ? " (tú)" : ""))
                                            .font(.inter(15, .medio, relativa: .subheadline))
                                            .foregroundStyle(Paleta.tinta)
                                        if persona.isPrimaryPreparer {
                                            Text("Tu preparador").font(.etiqueta).foregroundStyle(Paleta.apagado)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if persona.role == "Owner" {
                                        Insignia("Propietario", tono: .lila)
                                    } else if persona.role == "Admin" {
                                        Insignia("Admin", tono: .cielo)
                                    }
                                }
                                .padding(.vertical, 10)
                                .separadorDeFila()
                            }
                        }
                    }

                    if conversacion.esGrupo {
                        BotonPrimario("Salir del grupo", simbolo: "rectangle.portrait.and.arrow.right", variante: .peligro,
                                      tamano: .pequeno, cargando: ocupado && confirmandoSalida) { confirmandoSalida = true }
                            .disabled(ocupado)
                    }
                } else {
                    EstadoVacio(simbolo: "bubble.left", titulo: "Esta conversación ya no está disponible")
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(Medidas.margen)
            .padding(.top, 8)
        }
        .background(Paleta.fondo)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .confirmationDialog("¿Salir del grupo?", isPresented: $confirmandoSalida, titleVisibility: .visible) {
            Button("Salir del grupo", role: .destructive) { salir() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Dejarás de recibir sus mensajes. Solo tu oficina puede volver a agregarte.")
        }
    }

    private func silenciar(_ valor: Bool) {
        guard !ocupado else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do {
                try await dependencias.mensajes.silenciar(idConversacion, valor)
                error = nil
            } catch {
                self.error = dependencias.mensajes.mensajeDeError(error, porDefecto: "No se pudieron cambiar las notificaciones. Inténtalo de nuevo.")
            }
        }
    }

    private func salir() {
        guard !ocupado else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do {
                try await dependencias.mensajes.salirDelGrupo(idConversacion)
                cerrar()
            } catch {
                self.error = dependencias.mensajes.mensajeDeError(error, porDefecto: "No se pudo salir del grupo. Inténtalo de nuevo.")
            }
        }
    }
}

/// Versiones anteriores de un mensaje editado, de la más reciente a la original.
struct HojaEdicionesMensaje: View {
    let mensaje: Mensaje

    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar
    @State private var ediciones: EdicionesMensaje?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack {
                    Text("Historial de ediciones").estiloTituloHoja()
                    Spacer()
                    BotonVidrio(simbolo: "xmark", etiqueta: "Cerrar") { cerrar() }
                }
                if let error {
                    Aviso(error)
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) { Task { await cargar() } }
                } else if let ediciones {
                    version(titulo: "Actual" + (ediciones.editedAtUtc.map { " · \(FormatoMensajes.hora($0))" } ?? ""), cuerpo: ediciones.currentBody)
                    ForEach(ediciones.versions.sorted { $0.revision > $1.revision }) { anterior in
                        version(titulo: "Versión \(anterior.revision) · reemplazada \(FormatoMensajes.enLista(anterior.replacedAtUtc)) \(FormatoMensajes.hora(anterior.replacedAtUtc))",
                                cuerpo: anterior.body)
                    }
                } else {
                    Esqueleto(alto: 64)
                    Esqueleto(alto: 64)
                }
            }
            .padding(Medidas.margen)
            .padding(.top, 8)
        }
        .background(Paleta.fondo)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await cargar() }
    }

    private func version(titulo: String, cuerpo: String) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 6) {
                Text(titulo).font(.etiqueta).foregroundStyle(Paleta.apagado)
                Text(cuerpo).font(.cuerpo).foregroundStyle(Paleta.tinta).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func cargar() async {
        error = nil
        do {
            ediciones = try await dependencias.mensajes.ediciones(de: mensaje)
        } catch {
            self.error = dependencias.mensajes.mensajeDeError(error, porDefecto: "No se pudo cargar el historial de ediciones.")
        }
    }
}
