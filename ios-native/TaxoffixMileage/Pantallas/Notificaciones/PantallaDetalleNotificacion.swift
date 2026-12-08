import SwiftUI

/// Detalle de una notificación: texto completo, el enlace "Abrir" hacia su pantalla dentro de la app (o una
/// indicación cuando no la hay), categoría, prioridad y cuándo ocurrió. Equivale al diálogo de detalle del portal web.
struct PantallaDetalleNotificacion: View {
    /// La notificación tal como estaba al abrir; se prefiere la versión viva del servicio.
    let inicial: Notificacion

    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var volver
    @Environment(\.abrirDestinoNotificacion) private var abrirDestino

    @State private var ocupado = false
    @State private var confirmandoEliminar = false
    @State private var aviso: String?
    @State private var error: String?

    private var servicio: any ServicioNotificaciones { dependencias.notificaciones }
    private var notificacion: Notificacion { servicio.notificacion(id: inicial.id) ?? inicial }

    var body: some View {
        let n = notificacion
        let texto = n.texto
        let vista = n.vistaTipo
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack(spacing: Medidas.separacionCorta) {
                    BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                    Spacer()
                    Menu {
                        if n.leida {
                            Button("Marcar como no leída", systemImage: "envelope.badge") {
                                operar(cerrar: true) { try await servicio.marcarNoLeidas([n.id]) }
                            }
                        }
                        Button("Eliminar", systemImage: "trash", role: .destructive) { confirmandoEliminar = true }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Paleta.tinta)
                            .frame(width: Medidas.tactil, height: Medidas.tactil)
                            .vidrio(Circle())
                    }
                    .disabled(ocupado)
                    .accessibilityLabel("Más opciones")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Mosaico(simbolo: vista.simbolo, tono: FormatoNotificaciones.tono(vista.tono), lado: 56)
                    Text(texto.titulo)
                        .estiloTituloSeccion()
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if n.urgente {
                            Insignia("Urgente", tono: .rosa)
                        } else if n.prioridadAlta {
                            Insignia("Importante", tono: .mantequilla)
                        }
                        Insignia(n.categoriaVisible, tono: .neutro)
                    }
                    if !texto.cuerpo.isEmpty {
                        Text(texto.cuerpo)
                            .font(.cuerpo)
                            .foregroundStyle(Paleta.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let error { Aviso(error) }

                if let destino = n.destino {
                    BotonPrimario("Abrir", simbolo: "arrow.right") { abrir(destino) }
                    if let aviso { Aviso(aviso, tipo: .info) }
                } else {
                    Aviso(n.indicacion, tipo: .info)
                }

                ListaTarjeta {
                    FilaAjuste("Categoría", simbolo: "tag", valor: n.categoriaVisible)
                    FilaAjuste("Prioridad", simbolo: "flag", tono: n.urgente ? .rosa : .neutro, valor: n.prioridadVisible)
                    FilaAjuste("Ocurrió", simbolo: "clock", valor: FormatoNotificaciones.absoluto(n.momento))
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .task { await servicio.marcarLeida(inicial.id) }
        .confirmationDialog("¿Eliminar esta notificación?", isPresented: $confirmandoEliminar, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { operar(cerrar: true) { try await servicio.eliminar([inicial.id]) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func abrir(_ destino: DestinoNotificacion) {
        if let abrirDestino {
            abrirDestino(destino)
            return
        }
        // Sin enrutador instalado: el chat se abre aquí mismo; lo demás se indica dónde está
        if case .conversacion(let id) = destino {
            if let id { dependencias.mensajes.conversacionPorAbrir = id }
            estadoApp.pestana = .chat
        } else {
            aviso = "Lo encuentras en la sección «\(destino.seccion)» de la app."
        }
    }

    private func operar(cerrar: Bool, _ operacion: @escaping () async throws -> Void) {
        guard !ocupado else { return }
        ocupado = true
        Task {
            defer { ocupado = false }
            do {
                try await operacion()
                if cerrar { volver() }
            } catch {
                self.error = MensajesError.general(error, porDefecto: "No se pudo completar la acción. Inténtalo de nuevo.")
            }
        }
    }
}

#Preview("Detalle de notificación") {
    NavigationStack {
        PantallaDetalleNotificacion(inicial: Notificacion(
            id: "n1", kind: "document_rejected", priority: "Urgent", category: "Documents",
            resourceType: "client_request", resourceId: "sol-1098", title: "1099-INT no aceptado",
            body: "La foto está borrosa.", createdAtUtc: .now))
    }
    .conDatosDeMuestra()
}
