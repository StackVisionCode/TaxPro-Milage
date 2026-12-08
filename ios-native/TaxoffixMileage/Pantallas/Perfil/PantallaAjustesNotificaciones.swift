import SwiftUI

/// Ajustes → Notificaciones (`notification-settings.page.ts`): avisos de la oficina y promociones dentro de la app.
/// El canal Push no se muestra: el iPhone todavía no recibe push remoto (README) y el interruptor no haría nada aquí.
struct PantallaAjustesNotificaciones: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var volver

    @State private var filas: [PreferenciaAviso]?
    @State private var falloCarga = false
    @State private var guardando: Set<String> = []
    @State private var aviso: AvisoFlotantePerfil?

    private static let grupos = [
        (categoria: "OfficeUpdates", titulo: "Avisos de tu oficina de impuestos", simbolo: "bell",
         detalle: "Recordatorios y novedades sobre tus documentos, solicitudes y citas."),
        (categoria: "Promotions", titulo: "Promociones y ofertas", simbolo: "tag",
         detalle: "Ofertas y anuncios de tu oficina de impuestos."),
    ]

    private var visibles: [PreferenciaAviso] {
        (filas ?? []).filter { f in
            f.channel == "InApp" && f.available != false && Self.grupos.contains { $0.categoria == f.category }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                EncabezadoPagina("Notificaciones", subtitulo: "Elige qué mensajes de tu oficina ves en la app")

                if falloCarga {
                    Aviso("No pudimos cargar tus ajustes de notificaciones.")
                    BotonPrimario("Intentar de nuevo", variante: .fantasma, tamano: .pequeno) { Task { await cargar() } }
                } else if filas == nil {
                    Esqueleto()
                    Esqueleto()
                } else if visibles.isEmpty {
                    Aviso("Tu oficina no tiene avisos que configurar por ahora.", tipo: .info)
                } else {
                    ListaTarjeta {
                        ForEach(Self.grupos, id: \.categoria) { grupo in
                            if let fila = visibles.first(where: { $0.category == grupo.categoria }) {
                                FilaAjuste(grupo.titulo, descripcion: grupo.detalle, simbolo: grupo.simbolo, activo: activo(fila))
                                    .disabled(fila.locked == true || guardando.contains(fila.id))
                                    .accessibilityIdentifier("notificaciones.\(grupo.categoria)")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .avisoFlotantePerfil($aviso)
        .task { await cargar() }
    }

    private func cargar() async {
        falloCarga = false
        do {
            filas = try await dependencias.notificaciones.preferencias()
        } catch is CancellationError {
        } catch {
            falloCarga = true
        }
    }

    /// Cambia al momento y, si no se guarda, vuelve atrás.
    private func activo(_ fila: PreferenciaAviso) -> Binding<Bool> {
        Binding(get: { filas?.first { $0.id == fila.id }?.enabled ?? false }, set: { nuevo in
            guard !guardando.contains(fila.id) else { return }
            poner(fila.id, nuevo)
            guardando.insert(fila.id)
            Task {
                defer { guardando.remove(fila.id) }
                do {
                    try await dependencias.notificaciones.guardar(fila, activa: nuevo)
                } catch {
                    poner(fila.id, !nuevo)
                    aviso = AvisoFlotantePerfil("No pudimos guardar ese cambio. Inténtalo de nuevo.", tono: .peligro)
                }
            }
        })
    }

    private func poner(_ id: String, _ activa: Bool) {
        guard let i = filas?.firstIndex(where: { $0.id == id }) else { return }
        filas?[i].enabled = activa
    }
}

#Preview {
    NavigationStack { PantallaAjustesNotificaciones() }.conDatosDeMuestra()
}
