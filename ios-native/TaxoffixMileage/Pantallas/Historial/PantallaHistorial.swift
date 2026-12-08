import SwiftUI

/// Historial de recorridos (`history.page.ts`): búsqueda, filtros rápidos, rango de fechas, propósito,
/// resumen del período y la lista agrupada por día con compartir y eliminar al deslizar.
struct PantallaHistorial: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    /// Solo existe dentro de `ContenedorPrincipal`.
    @Environment(ControlBarraPestanas.self) private var barra: ControlBarraPestanas?

    @State private var filtro = FiltroHistorial()
    @State private var filtrosAbiertos = false
    @State private var cargaInicialHecha = false
    @State private var errorCarga: String?
    /// Cuántas filas se muestran; crece de 20 en 20 al llegar al final (`pageSize` de la app híbrida).
    @State private var limite = PantallaHistorial.tamanoPagina
    @State private var ruta: [String] = []
    @State private var compartido: TextoCompartidoViaje?
    @State private var porEliminar: Viaje?
    @State private var idEliminando: String?
    @State private var alerta: String?

    private static let tamanoPagina = 20
    /// Los cinco valores del filtro de propósito de la app híbrida (nil = todos).
    private static let propositos: [PropositoViaje?] = [nil, .negocios, .medico, .beneficencia, .mudanza]

    init() {}

    var body: some View {
        NavigationStack(path: $ruta) {
            lista
                .navigationDestination(for: String.self) { id in
                    PantallaDetalleViaje(idViaje: id).cubreBarraPestanas()
                }
                .toolbar(.hidden, for: .navigationBar)
        }
        // Tocar de nuevo la pestaña activa vuelve a la lista.
        .onChange(of: barra?.repeticiones(de: .historial) ?? 0) { _, _ in ruta.removeAll() }
        // Las pestañas siguen vivas al cambiar de una a otra: al volver se recarga, como `ionViewWillEnter`.
        .onChange(of: estadoApp.pestana) { _, nueva in
            if nueva == .historial { estadoApp.trasElCambio(a: .historial) { await cargar() } }
        }
    }

    // MARK: - Lista

    private var lista: some View {
        let todos = dependencias.viajes.viajes
        let filtrados = filtro.aplicar(a: todos).sorted { $0.startTime > $1.startTime }
        let grupos = GrupoDeViajes.agrupar(Array(filtrados.prefix(limite)))
        let cargando = todos.isEmpty && (!cargaInicialHecha || dependencias.viajes.cargando)

        return List {
            EncabezadoPagina("Historial", subtitulo: subtitulo(filtrados.count)) {
                BotonVidrio(simbolo: "slider.horizontal.3", etiqueta: "Mostrar u ocultar filtros") {
                    withAnimation(.easeOut(duration: 0.2)) { filtrosAbiertos.toggle() }
                }
                .accessibilityValue(filtrosAbiertos ? "Abiertos" : "Cerrados")
                .accessibilityIdentifier("historial.filtros")
            }
            .filaHistorial(arriba: 12)

            CampoBusqueda("Buscar viajes", texto: $filtro.busqueda)
                .accessibilityIdentifier("historial.buscar")
                .filaHistorial(arriba: Medidas.separacion)

            filtrosRapidos
                .filaHistorial(arriba: 14, lateral: 0)

            if filtrosAbiertos {
                panelDeFiltros
                    .filaHistorial(arriba: 14)
            }

            resumen(viajes: filtrados.count, millas: filtro.totalMillas(todos), deduccion: filtro.deduccionTotal(todos))
                .filaHistorial(arriba: 14)

            if let errorCarga {
                Aviso(errorCarga)
                    .filaHistorial(arriba: 14)
            }

            if cargando {
                VStack(spacing: Medidas.separacionSeccion) {
                    ForEach(0..<5, id: \.self) { _ in Esqueleto() }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cargando viajes")
                .filaHistorial(arriba: Medidas.separacion)
            } else if filtrados.isEmpty {
                EstadoVacio(simbolo: "car.side", titulo: "No hay viajes",
                            mensaje: "No se encontraron viajes para los filtros seleccionados.",
                            tituloAccion: "Limpiar filtros") {
                    withAnimation(.easeOut(duration: 0.2)) { filtro.restablecer() }
                }
                .filaHistorial(arriba: Medidas.separacion)
            } else {
                ForEach(grupos) { grupo in
                    EncabezadoSeccion(grupo.titulo)
                        .padding(.horizontal, Medidas.sangriaTitulo)
                        .filaHistorial(arriba: Medidas.separacion, abajo: Medidas.separacionSeccion)
                    ForEach(grupo.viajes) { viaje in
                        fila(viaje, primera: viaje.id == grupo.viajes.first?.id, ultima: viaje.id == grupo.viajes.last?.id)
                    }
                }
                if filtrados.count > limite {
                    BotonPrimario("Cargar más viajes", variante: .fantasma, tamano: .pequeno) { cargarMas() }
                        .onAppear { cargarMas() }
                        .id(limite)
                        .filaHistorial(arriba: Medidas.separacion)
                }
            }

            Color.clear
                .frame(height: 24)
                .accessibilityHidden(true)
                .filaHistorial()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.immediately)
        .fondoCielo()
        .refreshable { await Task { await cargar() }.value }
        // También al volver del detalle.
        .task { await cargar() }
        .onChange(of: filtro) { _, _ in limite = Self.tamanoPagina }
        .hojaCompartirViaje($compartido)
        .alert("¿Eliminar este recorrido?", isPresented: hayPorEliminar, presenting: porEliminar) { viaje in
            Button("Eliminar", role: .destructive) { Task { await eliminar(viaje) } }
            Button("Cancelar", role: .cancel) {}
        }
        .alert(alerta ?? "", isPresented: hayAlerta) {
            Button("Aceptar", role: .cancel) {}
        }
    }

    private func subtitulo(_ cuenta: Int) -> String {
        let base = "\(cuenta) \(cuenta == 1 ? "viaje" : "viajes")"
        switch filtro.rapido {
        case .hoy: return base + " hoy"
        case .semana: return base + " en los últimos 7 días"
        case .mes: return base + " este mes"
        case .todo, nil: return base
        }
    }

    // MARK: - Filtros

    private func etiqueta(_ rapido: FiltroHistorial.Rapido) -> String {
        switch rapido {
        case .hoy: return "Hoy"
        case .semana: return "7 días"
        case .mes: return "Este mes"
        case .todo: return "Todo"
        }
    }

    private var filtrosRapidos: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Medidas.separacionCorta) {
                ForEach(FiltroHistorial.Rapido.allCases) { rapido in
                    Chip(etiqueta(rapido), seleccionado: filtro.rapido == rapido) {
                        withAnimation(.easeOut(duration: 0.2)) { filtro.aplicar(rapido) }
                    }
                    .accessibilityIdentifier("historial.rapido.\(rapido.rawValue)")
                }
            }
            .padding(.horizontal, Medidas.margen)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rango de fechas")
    }

    private var panelDeFiltros: some View {
        let hoy = Date()
        let desde = Binding<Date>(
            get: { min(filtro.desde ?? hoy, hoy) },
            set: { filtro.fijarFechas(desde: Calendar.current.startOfDay(for: $0), hasta: filtro.hasta) })
        let hasta = Binding<Date>(
            get: { min(filtro.hasta ?? hoy, hoy) },
            set: { filtro.fijarFechas(desde: filtro.desde, hasta: $0) })

        return Tarjeta {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        selectorDeFecha("Desde", desde, maximo: hoy)
                        selectorDeFecha("Hasta", hasta, maximo: hoy)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        selectorDeFecha("Desde", desde, maximo: hoy)
                        selectorDeFecha("Hasta", hasta, maximo: hoy)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Propósito")
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityHidden(true)
                    // Pista gris: los chips sin seleccionar son blancos y la tarjeta también.
                    FilaDeChips(Self.propositos, seleccion: $filtro.proposito, margen: 4,
                                simbolo: { $0?.simbolo }, titulo: { $0?.etiqueta ?? "Todos" })
                        .background(Paleta.fondo)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Propósito")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("historial.panelFiltros")
    }

    private func selectorDeFecha(_ titulo: String, _ seleccion: Binding<Date>, maximo: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo)
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
                .accessibilityHidden(true)
            DatePicker(titulo, selection: seleccion, in: ...maximo, displayedComponents: .date)
                .datePickerStyle(.compact)
                .labelsHidden()
                .tint(Paleta.primario)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Resumen del período

    private func resumen(viajes: Int, millas: Double, deduccion: Double?) -> some View {
        HStack(alignment: .top, spacing: Medidas.separacionCorta) {
            cifra("Millas", FormatoHistorial.fijo(millas, 1), .cielo)
            cifra("Viajes", "\(viajes)", .lila)
            if let deduccion {
                cifra("Deducción", FormatoHistorial.deduccionTotal(deduccion), .menta)
            } else {
                CifraSinEstimacion()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// `TarjetaCifra` estirada al alto de la fila (el fondo repetido rellena lo que falte).
    private func cifra(_ etiqueta: String, _ valor: String, _ tono: TonoPastel) -> some View {
        TarjetaCifra(etiqueta, valor: valor, tono: tono)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(tono.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
    }

    // MARK: - Fila de viaje

    private func fila(_ viaje: Viaje, primera: Bool, ultima: Bool) -> some View {
        let deduccion = FormatoHistorial.deduccionFila(viaje)
        return FilaLista(viaje.purpose.etiqueta, subtitulo: detalle(viaje),
                         mosaico: Mosaico(simbolo: viaje.purpose.simbolo, tono: viaje.purpose.tonoHistorial),
                         valor: "\(FormatoHistorial.fijo(viaje.distanceMiles)) mi",
                         nota: deduccion ?? FormatoHistorial.sinTarifa,
                         tonoNota: deduccion == nil ? .apagado : .verde) {
            ruta.append(viaje.id)
        }
        // La primera fila de cada tarjeta no lleva línea encima.
        .environment(\.dentroDeListaTarjeta, !primera)
        .accessibilityLabel(descripcion(viaje, deduccion: deduccion))
        .accessibilityHint("Abre el detalle del viaje")
        .padding(.horizontal, Medidas.rellenoTarjeta)
        .padding(.top, primera ? 6 : 0)
        .padding(.bottom, ultima ? 6 : 0)
        .background(
            Paleta.tarjeta,
            in: UnevenRoundedRectangle(
                topLeadingRadius: primera ? Medidas.radioTarjeta : 0,
                bottomLeadingRadius: ultima ? Medidas.radioTarjeta : 0,
                bottomTrailingRadius: ultima ? Medidas.radioTarjeta : 0,
                topTrailingRadius: primera ? Medidas.radioTarjeta : 0,
                style: .continuous))
        .opacity(idEliminando == viaje.id ? 0.4 : 1)
        .filaHistorial()
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Sin `role: .destructive`: la fila no debe desaparecer antes de confirmar.
            Button { pedirEliminar(viaje) } label: { Label("Eliminar viaje", systemImage: "trash") }
                .tint(Paleta.rojo)
            Button { compartido = TextoCompartidoViaje(viaje) } label: { Label("Compartir viaje", systemImage: "square.and.arrow.up") }
                .tint(Paleta.primario)
        }
        .contextMenu {
            Button { compartido = TextoCompartidoViaje(viaje) } label: { Label("Compartir viaje", systemImage: "square.and.arrow.up") }
            Button(role: .destructive) { pedirEliminar(viaje) } label: { Label("Eliminar viaje", systemImage: "trash") }
        }
        .accessibilityIdentifier("historial.viaje.\(viaje.id)")
    }

    /// Estado que acompaña a la hora: "Pendiente" si falta sincronizar, o el estado si no está completado.
    private func estado(_ viaje: Viaje) -> String? {
        if viaje.pendiente { return "Pendiente" }
        return viaje.status == .completado ? nil : viaje.status.etiqueta
    }

    private func detalle(_ viaje: Viaje) -> String {
        var partes = [FormatoHistorial.hora(viaje.startTime), FormatoHistorial.duracion(viaje.durationSeconds)]
        if let estado = estado(viaje) { partes.append(estado) }
        return partes.joined(separator: " · ")
    }

    private func descripcion(_ viaje: Viaje, deduccion: String?) -> String {
        var partes = [
            "Viaje de \(viaje.purpose.etiqueta.lowercased())",
            "\(FormatoHistorial.tituloDia(viaje.startTime).lowercased()) a las \(FormatoHistorial.hora(viaje.startTime))",
            FormatoHistorial.duracionHablada(viaje.durationSeconds),
            "\(FormatoHistorial.fijo(viaje.distanceMiles)) millas",
            deduccion.map { "deducción \($0)" } ?? "sin tarifa",
        ]
        if viaje.pendiente {
            partes.append("pendiente de sincronizar")
        } else if let estado = estado(viaje) {
            partes.append(estado.lowercased())
        }
        return partes.joined(separator: ", ")
    }

    // MARK: - Acciones

    private var hayPorEliminar: Binding<Bool> {
        Binding(get: { porEliminar != nil }, set: { if !$0 { porEliminar = nil } })
    }

    private var hayAlerta: Binding<Bool> {
        Binding(get: { alerta != nil }, set: { if !$0 { alerta = nil } })
    }

    private func cargar() async {
        do {
            _ = try await dependencias.viajes.cargarViajes()
            errorCarga = nil
        } catch {
            // Al abrir un detalle la carga en curso se cancela: eso no es un error que mostrar.
            if Task.isCancelled || error is CancellationError { return }
            errorCarga = MensajesError.general(error, porDefecto: "No se pudieron cargar los viajes.")
        }
        cargaInicialHecha = true
    }

    private func cargarMas() {
        limite += Self.tamanoPagina
    }

    private func pedirEliminar(_ viaje: Viaje) {
        if viaje.pendiente {
            alerta = FormatoHistorial.esperaSincronizacion
        } else {
            porEliminar = viaje
        }
    }

    private func eliminar(_ viaje: Viaje) async {
        guard !viaje.pendiente else {
            alerta = FormatoHistorial.esperaSincronizacion
            return
        }
        idEliminando = viaje.id
        defer { idEliminando = nil }
        do {
            try await dependencias.viajes.eliminarViaje(id: viaje.id)
            AccessibilityNotification.Announcement("Viaje eliminado").post()
        } catch {
            alerta = "No se pudo eliminar. Comprueba la conexión y que el recorrido esté finalizado."
        }
    }
}

// MARK: - Piezas

/// Viajes de un mismo día, con su título ("Hoy", "Ayer" o la fecha).
private struct GrupoDeViajes: Identifiable {
    let dia: Date
    let viajes: [Viaje]

    var id: Date { dia }
    var titulo: String { FormatoHistorial.tituloDia(dia) }

    /// Agrupa por día conservando el orden (más recientes primero).
    static func agrupar(_ viajes: [Viaje]) -> [GrupoDeViajes] {
        let calendario = Calendar.current
        var grupos: [GrupoDeViajes] = []
        var dia: Date?
        var delDia: [Viaje] = []
        for viaje in viajes {
            let inicio = calendario.startOfDay(for: viaje.startTime)
            if let actual = dia, actual != inicio {
                grupos.append(GrupoDeViajes(dia: actual, viajes: delDia))
                delDia = []
            }
            dia = inicio
            delDia.append(viaje)
        }
        if let dia { grupos.append(GrupoDeViajes(dia: dia, viajes: delDia)) }
        return grupos
    }
}

/// La tarjeta de deducción cuando no hay estimación: el texto no cabe con el tamaño de cifra de `TarjetaCifra`.
private struct CifraSinEstimacion: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Deducción")
                .font(.inter(12, .seminegrita, relativa: .caption))
                .opacity(0.75)
            Text(FormatoHistorial.sinEstimacion)
                .font(.inter(13, .seminegrita, relativa: .footnote))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(TonoPastel.menta.tinta)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(TonoPastel.menta.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Deducción")
        .accessibilityValue(FormatoHistorial.sinEstimacion)
    }
}

private extension View {
    /// Fila de la lista sin adornos del sistema: sin separador, sin fondo y con los márgenes de la pantalla.
    func filaHistorial(arriba: CGFloat = 0, abajo: CGFloat = 0, lateral: CGFloat = Medidas.margen) -> some View {
        listRowInsets(EdgeInsets(top: arriba, leading: lateral, bottom: abajo, trailing: lateral))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview("Historial") {
    PantallaHistorial().conDatosDeMuestra()
}
