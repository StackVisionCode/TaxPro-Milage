import SwiftUI

/// Centro de notificaciones (`/client/notifications`): lista por día, filtro Todas / Sin leer, deslizar para
/// marcar o eliminar, selección múltiple y el detalle. Se empuja sobre un `NavigationStack` ajeno.
struct PantallaNotificaciones: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var volver
    @Environment(\.scenePhase) private var fase

    @State private var cargaInicialHecha = false
    @State private var seleccionando = false
    @State private var seleccion: Set<String> = []
    @State private var detalle: Notificacion?
    @State private var confirmandoEliminar = false
    @State private var alerta: String?
    /// Avanza cada minuto para refrescar los tiempos relativos.
    @State private var ahora = Date.now

    init() {}

    private var servicio: any ServicioNotificaciones { dependencias.notificaciones }

    var body: some View {
        List {
            barraSuperior
                .filaNotificaciones(arriba: 8)
            EncabezadoPagina("Notificaciones", subtitulo: subtitulo)
                .filaNotificaciones(arriba: 16)
            filtros
                .filaNotificaciones(arriba: 16)

            if let error = servicio.error {
                VStack(alignment: .leading, spacing: Medidas.separacionCorta) {
                    Aviso(error)
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                        Task { await servicio.cargar() }
                    }
                }
                .filaNotificaciones(arriba: 16)
            }

            contenido
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await servicio.cargar() }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if seleccionando { barraDeSeleccion }
        }
        .navigationDestination(item: $detalle) { notificacion in
            PantallaDetalleNotificacion(inicial: notificacion).cubreBarraPestanas()
        }
        .task {
            await servicio.cargar()
            cargaInicialHecha = true
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                ahora = .now
            }
        }
        // Al volver a primer plano la lista pudo cambiar
        .onChange(of: fase) { _, nueva in
            if nueva == .active, cargaInicialHecha { Task { await servicio.cargar() } }
        }
        .onChange(of: servicio.notificaciones.map(\.id)) { _, ids in
            seleccion.formIntersection(ids)
        }
        .confirmationDialog(seleccion.count == 1 ? "¿Eliminar esta notificación?" : "¿Eliminar \(seleccion.count) notificaciones?",
                            isPresented: $confirmandoEliminar, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { operar(alTerminar: terminarSeleccion) { try await servicio.eliminar(seleccion) } }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Notificaciones", isPresented: Binding(get: { alerta != nil }, set: { if !$0 { alerta = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(alerta ?? "")
        }
    }

    // MARK: - Cabecera

    private var subtitulo: String {
        let n = servicio.sinLeer
        return n > 0 ? "Novedades de tu oficina · \(n) sin leer" : "Novedades de tu oficina"
    }

    private var barraSuperior: some View {
        HStack(spacing: Medidas.separacionCorta) {
            if seleccionando {
                BotonVidrio("Cancelar") { terminarSeleccion() }
                Spacer()
                let todas = !servicio.notificaciones.isEmpty && seleccion.count == servicio.notificaciones.count
                BotonVidrio(todas ? "Ninguna" : "Todas") {
                    seleccion = todas ? [] : Set(servicio.notificaciones.map(\.id))
                }
            } else {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                Spacer()
                if !servicio.notificaciones.isEmpty {
                    BotonVidrio(simbolo: "checklist", etiqueta: "Seleccionar varias") { seleccionando = true }
                }
                BotonVidrio("Marcar todo leído", simbolo: "checkmark", simboloAlFinal: false) {
                    operar { try await servicio.marcarTodasLeidas() }
                }
                .disabled(servicio.sinLeer == 0 || servicio.operando)
                .opacity(servicio.sinLeer == 0 ? 0.5 : 1)
            }
        }
    }

    private var filtros: some View {
        HStack(spacing: Medidas.separacionCorta) {
            Chip("Todas", seleccionado: servicio.filtro == .todas) { cambiar(.todas) }
            Chip(servicio.sinLeer > 0 ? "Sin leer · \(servicio.sinLeer)" : "Sin leer", seleccionado: servicio.filtro == .sinLeer) {
                cambiar(.sinLeer)
            }
            Spacer()
        }
    }

    private func cambiar(_ filtro: FiltroNotificaciones) {
        guard servicio.filtro != filtro else { return }
        seleccion = []
        Task { await servicio.cambiarFiltro(filtro) }
    }

    // MARK: - Lista

    @ViewBuilder
    private var contenido: some View {
        let lista = servicio.notificaciones
        if lista.isEmpty, !cargaInicialHecha || servicio.cargando {
            VStack(spacing: Medidas.separacionCorta) {
                ForEach(0..<4, id: \.self) { _ in Esqueleto(alto: 68) }
            }
            .accessibilityLabel("Cargando notificaciones")
            .filaNotificaciones(arriba: 20)
        } else if lista.isEmpty {
            if servicio.error == nil {
                Tarjeta {
                    EstadoVacio(simbolo: "bell", titulo: "Sin notificaciones",
                                mensaje: servicio.filtro == .sinLeer ? "No tienes notificaciones sin leer." : "Estás al día.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                }
                .filaNotificaciones(arriba: 20)
            }
        } else {
            ForEach(GrupoNotificaciones.agrupar(lista, ahora: ahora)) { grupo in
                Text(grupo.titulo)
                    .estiloTituloSeccion()
                    .padding(.leading, Medidas.sangriaTitulo)
                    .filaNotificaciones(arriba: 22, abajo: 10)
                ForEach(Array(grupo.notificaciones.enumerated()), id: \.element.id) { indice, notificacion in
                    fila(notificacion, primera: indice == 0, ultima: indice == grupo.notificaciones.count - 1)
                }
            }
            if servicio.hayMas {
                CargadorInfinito(tamano: 28, etiqueta: "Cargando más notificaciones")
                    .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
                    .filaNotificaciones(arriba: 12)
                    .onAppear { Task { await servicio.cargarMas() } }
            }
            Color.clear.frame(height: 24).filaNotificaciones()
        }
    }

    private func fila(_ notificacion: Notificacion, primera: Bool, ultima: Bool) -> some View {
        let elegida = seleccion.contains(notificacion.id)
        return Button {
            if seleccionando {
                if elegida { seleccion.remove(notificacion.id) } else { seleccion.insert(notificacion.id) }
            } else {
                abrir(notificacion)
            }
        } label: {
            FilaNotificacion(notificacion: notificacion, ahora: ahora, seleccionando: seleccionando, elegida: elegida)
        }
        .buttonStyle(EstiloPresionable())
        .listRowInsets(EdgeInsets(top: 0, leading: Medidas.margen + Medidas.rellenoTarjeta, bottom: 0,
                                  trailing: Medidas.margen + Medidas.rellenoTarjeta))
        .listRowSeparator(.hidden)
        .listRowBackground(
            UnevenRoundedRectangle(topLeadingRadius: primera ? Medidas.radioTarjeta : 0,
                                   bottomLeadingRadius: ultima ? Medidas.radioTarjeta : 0,
                                   bottomTrailingRadius: ultima ? Medidas.radioTarjeta : 0,
                                   topTrailingRadius: primera ? Medidas.radioTarjeta : 0, style: .continuous)
                .fill(Paleta.tarjeta)
                .overlay(alignment: .top) {
                    if !primera { Rectangle().fill(Paleta.linea).frame(height: 1).padding(.horizontal, Medidas.rellenoTarjeta) }
                }
                .padding(.horizontal, Medidas.margen)
        )
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !seleccionando {
                Button {
                    let ids: Set<String> = [notificacion.id]
                    operar { notificacion.leida ? try await servicio.marcarNoLeidas(ids) : try await servicio.marcarLeidas(ids) }
                } label: {
                    Label(notificacion.leida ? "No leída" : "Leída", systemImage: notificacion.leida ? "envelope.badge" : "envelope.open")
                }
                .tint(Paleta.primario)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !seleccionando {
                Button(role: .destructive) {
                    operar { try await servicio.eliminar([notificacion.id]) }
                } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            }
        }
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }

    private func abrir(_ notificacion: Notificacion) {
        detalle = notificacion
        Task { await servicio.marcarLeida(notificacion.id) }
    }

    // MARK: - Selección

    private var barraDeSeleccion: some View {
        let elegidas = servicio.notificaciones.filter { seleccion.contains($0.id) }
        let haySinLeer = elegidas.contains { !$0.leida }
        let hayLeidas = elegidas.contains(where: \.leida)
        return VStack(spacing: 10) {
            Text(seleccion.isEmpty ? "Toca las notificaciones que quieras elegir"
                                   : "\(seleccion.count) \(seleccion.count == 1 ? "seleccionada" : "seleccionadas")")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
            HStack(spacing: Medidas.separacionCorta) {
                BotonPrimario("Leídas", variante: .suave, tamano: .pequeno) {
                    operar(alTerminar: terminarSeleccion) { try await servicio.marcarLeidas(seleccion) }
                }
                .disabled(!haySinLeer || servicio.operando)
                BotonPrimario("No leídas", variante: .suave, tamano: .pequeno) {
                    operar(alTerminar: terminarSeleccion) { try await servicio.marcarNoLeidas(seleccion) }
                }
                .disabled(!hayLeidas || servicio.operando)
                BotonPrimario("Eliminar", variante: .peligro, tamano: .pequeno) { confirmandoEliminar = true }
                    .disabled(seleccion.isEmpty || servicio.operando)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Medidas.radioVidrio, topTrailingRadius: Medidas.radioVidrio, style: .continuous)
                .fill(Paleta.tarjeta)
                .shadow(color: Paleta.sombra, radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func terminarSeleccion() {
        seleccionando = false
        seleccion = []
    }

    /// Ejecuta una operación del servicio y muestra el fallo si lo hay.
    private func operar(alTerminar: (() -> Void)? = nil, _ operacion: @escaping () async throws -> Void) {
        Task {
            do {
                try await operacion()
                alTerminar?()
            } catch {
                alerta = MensajesError.general(error, porDefecto: "No se pudo completar la acción. Inténtalo de nuevo.")
            }
        }
    }
}

// MARK: - Fila

/// Fila de una notificación: mosaico por tipo, título, cuerpo, tiempo relativo y "Nuevo" / "Urgente".
private struct FilaNotificacion: View {
    let notificacion: Notificacion
    let ahora: Date
    let seleccionando: Bool
    let elegida: Bool

    var body: some View {
        let texto = notificacion.texto
        let vista = notificacion.vistaTipo
        HStack(spacing: 12) {
            if seleccionando {
                Image(systemName: elegida ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(elegida ? Paleta.primario : Paleta.flecha)
                    .accessibilityHidden(true)
            }
            Mosaico(simbolo: vista.simbolo, tono: FormatoNotificaciones.tono(vista.tono))
            VStack(alignment: .leading, spacing: 2) {
                Text(texto.titulo)
                    .font(notificacion.leida ? .inter(16, .medio) : .cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .multilineTextAlignment(.leading)
                if !texto.cuerpo.isEmpty {
                    Text(texto.cuerpo)
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(FormatoNotificaciones.relativo(notificacion.momento, ahora: ahora))
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                if notificacion.urgente {
                    Text("Urgente").font(.inter(12, .seminegrita, relativa: .caption)).foregroundStyle(Paleta.rojo)
                } else if notificacion.prioridadAlta {
                    Text("Importante").font(.inter(12, .seminegrita, relativa: .caption)).foregroundStyle(Paleta.mantequillaTinta)
                } else if !notificacion.leida {
                    Text("Nuevo").font(.inter(12, .seminegrita, relativa: .caption)).foregroundStyle(Paleta.primario)
                }
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(notificacion.leida ? "Leída" : "Sin leer")
    }
}

private extension View {
    /// Fila de la lista sin adornos del sistema, con los márgenes de la pantalla.
    func filaNotificaciones(arriba: CGFloat = 0, abajo: CGFloat = 0) -> some View {
        listRowInsets(EdgeInsets(top: arriba, leading: Medidas.margen, bottom: abajo, trailing: Medidas.margen))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview("Notificaciones") {
    NavigationStack {
        PantallaNotificaciones()
    }
    .conDatosDeMuestra()
}
