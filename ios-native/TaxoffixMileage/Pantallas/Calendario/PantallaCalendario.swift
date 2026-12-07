import SwiftUI

/// Calendario del portal (`/client/calendar`): Semana (por defecto), Mes y Agenda en la zona de la oficina.
/// Suma citas, reuniones y vencimientos. Se empuja sobre un `NavigationStack` ajeno: no crea el suyo.
struct PantallaCalendario: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var volver
    @Environment(\.openURL) private var abrirURL

    enum Fase: Equatable {
        case cargando, lista, error(String)
    }

    private struct ClaveCarga: Hashable {
        var vista: VistaCalendario
        var ancla: String
        var intento: Int
    }

    private struct ClaveBusqueda: Hashable {
        var texto: String
        var estado: EstadoBusquedaCitas
        var intento: Int
    }

    @State private var vista = VistaCalendario.semana
    /// Día ancla de la vista ("YYYY-MM-DD" de la oficina); vacío hasta conocer la zona.
    @State private var ancla = ""
    @State private var diaElegido: String?
    @State private var fase = Fase.cargando
    @State private var intento = 0

    @State private var detalle: CitaPortal?
    @State private var reservando = false
    @State private var destinoReunion: DestinoReunion?
    /// Reunión a la que entrar en cuanto se cierre la hoja del detalle.
    @State private var reunionPendiente: String?
    @State private var aviso: String?

    // Búsqueda (vista Agenda)
    @State private var busqueda = ""
    @State private var estadoBusqueda = EstadoBusquedaCitas.todas
    @State private var resultados: ResultadoBusquedaCitas?
    @State private var faseBusqueda = Fase.lista
    @State private var intentoBusqueda = 0
    @State private var abriendoResultado: String?

    init() {}

    private var calendario: any ServicioCalendario { dependencias.calendario }
    private var formato: FormatoCalendario { calendario.formato }
    private var hoy: String { formato.hoy() }
    private var dias: [String] { ancla.isEmpty ? [] : LogicaCalendario.diasVisibles(vista, ancla: ancla) }
    private var buscando: Bool {
        vista == .agenda && LogicaCalendario.puedeBuscar(texto: busqueda, estado: estadoBusqueda)
    }

    var body: some View {
        let porDia = LogicaCalendario.agruparPorDia(calendario.entradas, zona: formato.zona)

        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack(spacing: 12) {
                    BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                        .accessibilityIdentifier("calendario.volver")
                    Spacer(minLength: 0)
                    if calendario.disponibilidad.estaDisponible {
                        SegmentoVistaCalendario(vista: $vista)
                    }
                }

                EncabezadoPagina("Calendario", subtitulo: subtitulo)

                if let mensaje = calendario.disponibilidad.mensaje, calendario.accesoListo {
                    EstadoVacio(simbolo: "calendar.badge.exclamationmark", titulo: "Calendario no disponible",
                                mensaje: mensaje, tituloAccion: "Escribe a tu oficina") { estadoApp.pestana = .chat }
                        .accessibilityIdentifier("calendario.noDisponible")
                } else {
                    contenido(porDia)
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await cargar(silencioso: true) }
        .safeAreaInset(edge: .bottom, spacing: 0) { pie }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .avisoFlotanteCalendario($aviso)
        .navigationDestination(isPresented: $reservando) {
            PantallaReservarCita { cita in abrirDespuesDeReservar(cita) }
                .cubreBarraPestanas()
        }
        .sheet(item: $detalle, onDismiss: entrarAReunionPendiente) { cita in
            HojaDetalleCita(cita: cita, alCambiar: { actualizada, cambio in atender(cambio, en: actualizada) },
                            alUnirse: { reunion in
                                reunionPendiente = reunion
                                detalle = nil
                            })
        }
        .presentaAntesalaReunion($destinoReunion)
        .task(id: ClaveCarga(vista: vista, ancla: ancla, intento: intento)) { await cargar(silencioso: false) }
        .task(id: ClaveBusqueda(texto: busqueda.trimmingCharacters(in: .whitespacesAndNewlines), estado: estadoBusqueda,
                                intento: intentoBusqueda)) { await buscar() }
        .onChange(of: vista) { _, nueva in
            // Semana siempre tiene un día elegido; Mes y Agenda empiezan sin ninguno.
            diaElegido = nueva == .semana ? diaPorDefecto(en: LogicaCalendario.diasVisibles(.semana, ancla: ancla)) : nil
        }
    }

    private var subtitulo: String {
        let referencia = (vista == .semana ? diaElegido : nil) ?? (ancla.isEmpty ? hoy : ancla)
        return "\(FormatoCalendario.mesYAnio(referencia)) · citas, reuniones y vencimientos"
    }

    // MARK: - Contenido

    @ViewBuilder
    private func contenido(_ porDia: [String: [EntradaCalendario]]) -> some View {
        if vista == .agenda { buscador }

        if buscando {
            resultadosDeBusqueda
        } else {
            barraDeRango
            switch fase {
            case .cargando:
                esqueleto
            case .error(let mensaje):
                VStack(alignment: .leading, spacing: 12) {
                    Aviso(mensaje)
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) { intento += 1 }
                        .accessibilityIdentifier("calendario.reintentar")
                }
            case .lista:
                switch vista {
                case .semana: semana(porDia)
                case .mes: mes(porDia)
                case .agenda: agenda(porDia)
                }
            }
        }
    }

    /// "16 – 22 nov, 2026" con Hoy y anterior / siguiente.
    private var barraDeRango: some View {
        let dias = self.dias
        let etiqueta: String
        if vista == .mes {
            etiqueta = FormatoCalendario.mesYAnio(ancla.isEmpty ? hoy : ancla)
        } else if let primero = dias.first, let ultimo = dias.last {
            etiqueta = FormatoCalendario.rango(primero: primero, ultimo: ultimo)
        } else {
            etiqueta = ""
        }
        let periodo = vista == .semana ? "Semana" : vista == .mes ? "Mes" : "Período"
        return HStack(spacing: 8) {
            Text(etiqueta)
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, Medidas.sangriaTitulo)
                .accessibilityAddTraits(.updatesFrequently)
            if !dias.contains(hoy) || (vista == .semana && diaElegido != hoy) {
                BotonVidrio("Hoy") { irAHoy() }
                    .accessibilityIdentifier("calendario.hoy")
            }
            BotonVidrio(simbolo: "chevron.left", etiqueta: "\(periodo) anterior") { mover(-1) }
            BotonVidrio(simbolo: "chevron.right", etiqueta: "\(periodo) siguiente") { mover(1) }
        }
    }

    private var esqueleto: some View {
        VStack(spacing: 10) {
            if vista == .semana {
                HStack(spacing: 6) { ForEach(0..<7, id: \.self) { _ in Esqueleto(alto: 68, radio: Medidas.radioAviso) } }
            }
            ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 76) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cargando tu calendario")
    }

    // MARK: - Semana

    @ViewBuilder
    private func semana(_ porDia: [String: [EntradaCalendario]]) -> some View {
        let dias = self.dias
        let elegido = diaElegido.flatMap { dias.contains($0) ? $0 : nil } ?? diaPorDefecto(en: dias)

        HStack(spacing: 6) {
            ForEach(dias, id: \.self) { dia in
                mosaicoDia(dia, elegido: dia == elegido, cuantos: porDia[dia]?.count ?? 0)
            }
        }

        if let elegido {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                Text(elegido == hoy ? "Hoy · \(FormatoCalendario.diaSemanaYNumero(elegido))" : FormatoCalendario.diaSemanaYNumero(elegido))
                    .estiloTituloSeccion()
                    .padding(.horizontal, Medidas.sangriaTitulo)
                    .accessibilityAddTraits(.isHeader)
                listaDelDia(porDia[elegido] ?? [])
            }
        }
    }

    private func mosaicoDia(_ dia: String, elegido: Bool, cuantos: Int) -> some View {
        let esHoy = dia == hoy
        return Button {
            diaElegido = dia
        } label: {
            VStack(spacing: 3) {
                Text(FormatoCalendario.diaSemanaCorto(dia))
                    .font(.inter(11, .medio, relativa: .caption2))
                    .foregroundStyle(elegido ? Color.white.opacity(0.85) : esHoy ? Paleta.primario : Paleta.apagado)
                Text(FormatoCalendario.numeroDia(dia))
                    .font(.inter(18, .seminegrita, relativa: .headline))
                    .monospacedDigit()
                    .foregroundStyle(elegido ? Color.white : Paleta.tinta)
                // Punto si el día tiene algo; el número si son varias cosas.
                Group {
                    if cuantos > 1 {
                        Text("\(cuantos)")
                            .font(.inter(9, .negrita, relativa: .caption2))
                            .foregroundStyle(elegido ? Paleta.primario : Color.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(elegido ? Color.white : Paleta.primario, in: Capsule())
                    } else {
                        Circle()
                            .fill(elegido ? Color.white : Paleta.primario)
                            .frame(width: 6, height: 6)
                            .opacity(cuantos == 1 ? 1 : 0)
                            .frame(height: 14)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(elegido ? Paleta.primario : Paleta.tarjeta,
                        in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiquetaDia(dia, cuantos: cuantos))
        .accessibilityAddTraits(elegido ? .isSelected : [])
        .accessibilityIdentifier("calendario.dia.\(dia)")
    }

    private func etiquetaDia(_ dia: String, cuantos: Int) -> String {
        let cosas = cuantos == 0 ? "nada programado" : "\(cuantos) \(cuantos == 1 ? "evento" : "eventos")"
        return "\(FormatoCalendario.diaCompleto(dia))\(dia == hoy ? ", hoy" : ""), \(cosas)"
    }

    private func diaPorDefecto(en dias: [String]) -> String? {
        dias.contains(hoy) ? hoy : dias.first
    }

    // MARK: - Mes

    @ViewBuilder
    private func mes(_ porDia: [String: [EntradaCalendario]]) -> some View {
        let dias = self.dias
        let columnas = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Array(dias.prefix(7)), id: \.self) { dia in
                    Text(FormatoCalendario.diaSemanaCorto(dia))
                        .font(.inter(11, .medio, relativa: .caption2))
                        .foregroundStyle(Paleta.apagado)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)

            LazyVGrid(columns: columnas, spacing: 0) {
                ForEach(dias, id: \.self) { dia in
                    celdaMes(dia, entradas: porDia[dia] ?? [])
                }
            }
            .background(Paleta.tarjeta)
            .clipShape(RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        }

        if let dia = diaElegido {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                Text(dia == hoy ? "Hoy" : FormatoCalendario.diaConMes(dia))
                    .estiloTituloSeccion()
                    .padding(.horizontal, Medidas.sangriaTitulo)
                    .accessibilityAddTraits(.isHeader)
                listaDelDia(porDia[dia] ?? [])
            }
        }
    }

    private func celdaMes(_ dia: String, entradas: [EntradaCalendario]) -> some View {
        let esHoy = dia == hoy
        let delMes = dia.prefix(7) == ancla.prefix(7)
        let elegido = diaElegido == dia
        return Button {
            diaElegido = elegido ? nil : dia
        } label: {
            VStack(spacing: 3) {
                Text(FormatoCalendario.numeroDia(dia))
                    .font(.inter(12, esHoy ? .negrita : .medio, relativa: .caption))
                    .monospacedDigit()
                    .foregroundStyle(esHoy ? Color.white : delMes ? Paleta.tinta : Paleta.apagado.opacity(0.55))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(esHoy ? Paleta.primario : Color.clear, in: Circle())
                // Hasta 2 entradas y "+N más".
                ForEach(entradas.prefix(2)) { entrada in
                    Text(entrada.titulo)
                        .font(.inter(9, .medio, relativa: .caption2))
                        .strikethrough(entrada.cancelada)
                        .foregroundStyle(tonoMes(entrada).tinta)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 3)
                        .frame(maxWidth: .infinity, minHeight: 14, alignment: .leading)
                        .background(tonoMes(entrada).fondo, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                if entradas.count > 2 {
                    Text("+\(entradas.count - 2) más")
                        .font(.inter(9, .seminegrita, relativa: .caption2))
                        .foregroundStyle(Paleta.primario)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .top)
            .background(elegido ? Paleta.primarioSuave : delMes ? Color.clear : Paleta.fondo.opacity(0.6))
            .overlay(alignment: .bottom) { Rectangle().fill(Paleta.linea).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiquetaDia(dia, cuantos: entradas.count))
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }

    private func tonoMes(_ entrada: EntradaCalendario) -> TonoPastel {
        if entrada.cancelada { return .neutro }
        switch entrada.clase {
        case .cita: return entrada.pendiente ? .mantequilla : .cielo
        case .reunion: return .lila
        case .vencimiento: return .mantequilla
        }
    }

    // MARK: - Agenda

    @ViewBuilder
    private func agenda(_ porDia: [String: [EntradaCalendario]]) -> some View {
        let conAlgo = dias.filter { !(porDia[$0] ?? []).isEmpty }
        if conAlgo.isEmpty {
            EstadoVacio(simbolo: "calendar", titulo: "Nada programado",
                        mensaje: "No hay citas, reuniones ni vencimientos en estos 30 días.",
                        tituloAccion: calendario.reservaInterna ? "Reservar una cita" : nil,
                        accion: calendario.reservaInterna ? { reservando = true } : nil)
        } else {
            ForEach(conAlgo, id: \.self) { dia in
                VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                    Text(dia == hoy ? "Hoy" : FormatoCalendario.diaConMes(dia))
                        .estiloTituloSeccion(color: dia == hoy ? Paleta.primario : Paleta.tinta)
                        .padding(.horizontal, Medidas.sangriaTitulo)
                        .accessibilityAddTraits(.isHeader)
                    listaDelDia(porDia[dia] ?? [])
                }
            }
        }
    }

    // MARK: - Lista de un día

    @ViewBuilder
    private func listaDelDia(_ entradas: [EntradaCalendario]) -> some View {
        if entradas.isEmpty {
            Text("Nada programado para este día.")
                .font(.detalle)
                .foregroundStyle(Paleta.apagado)
                .padding(Medidas.rellenoTarjeta)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.tarjeta.opacity(0.7), in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        } else {
            VStack(spacing: 10) {
                ForEach(entradas) { entrada in
                    TarjetaEntradaCalendario(entrada: entrada, formato: formato, alUnirse: accionUnirse(entrada)) {
                        tocar(entrada)
                    }
                    .accessibilityIdentifier("calendario.entrada.\(entrada.idRecurso)")
                }
            }
        }
    }

    /// "Unirse" solo cuando hay sala abierta: una reunión programada o en vivo, o una cita virtual confirmada.
    private func accionUnirse(_ entrada: EntradaCalendario) -> (() -> Void)? {
        switch entrada.clase {
        case .reunion:
            return { destinoReunion = .id(entrada.idRecurso) }
        case .cita:
            guard let cita = entrada.cita, calendario.sePuedeUnir(cita), let reunion = cita.meetingId else { return nil }
            return { destinoReunion = .id(reunion) }
        case .vencimiento:
            return nil
        }
    }

    private func tocar(_ entrada: EntradaCalendario) {
        switch entrada.clase {
        case .cita:
            if let cita = entrada.cita { detalle = cita }
        case .reunion:
            destinoReunion = .id(entrada.idRecurso)
        case .vencimiento:
            // Pedidos de documentos y formularios viven en Solicitudes.
            estadoApp.abrirEnMas(.solicitudes)
        }
    }

    // MARK: - Búsqueda

    @ViewBuilder
    private var buscador: some View {
        VStack(alignment: .leading, spacing: 12) {
            CampoBusqueda("Buscar en tus citas", texto: $busqueda)
                .accessibilityIdentifier("calendario.buscar")
                .onChange(of: busqueda) { _, nuevo in
                    if nuevo.count > 100 { busqueda = String(nuevo.prefix(100)) }
                }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Medidas.separacionCorta) {
                    ForEach(EstadoBusquedaCitas.allCases) { opcion in
                        // Tocar el chip activo vuelve a "Todas".
                        Chip(opcion.titulo, seleccionado: estadoBusqueda == opcion) {
                            estadoBusqueda = estadoBusqueda == opcion ? .todas : opcion
                        }
                        .accessibilityIdentifier("calendario.filtro.\(opcion.rawValue)")
                    }
                }
                .padding(.horizontal, Medidas.margen)
            }
            .padding(.horizontal, -Medidas.margen)
        }
    }

    @ViewBuilder
    private var resultadosDeBusqueda: some View {
        switch faseBusqueda {
        case .error(let mensaje):
            VStack(alignment: .leading, spacing: 12) {
                Aviso(mensaje)
                BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) { intentoBusqueda += 1 }
            }
        case .cargando where resultados == nil:
            VStack(spacing: 10) { ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 72) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Buscando")
        default:
            if let resultados, !resultados.items.isEmpty {
                Group {
                    grupoDeResultados("Próximas", resultados.proximas)
                    grupoDeResultados("Pasadas", resultados.pasadas)
                    if resultados.hasMore {
                        Text("Hay más resultados. Escribe algo más preciso para afinarlos.")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.apagado)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .opacity(faseBusqueda == .cargando ? 0.6 : 1)
            } else {
                let texto = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
                EstadoVacio(
                    simbolo: "magnifyingglass",
                    titulo: texto.isEmpty
                        ? "No hay citas \(estadoBusqueda.titulo.lowercased())"
                        : "Ninguna cita coincide con “\(texto)”\(estadoBusqueda == .todas ? "" : " en \(estadoBusqueda.titulo)")",
                    tituloAccion: "Limpiar") {
                        busqueda = ""
                        estadoBusqueda = .todas
                    }
            }
        }
    }

    @ViewBuilder
    private func grupoDeResultados(_ titulo: String, _ filas: [CitaEncontrada]) -> some View {
        if !filas.isEmpty {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                Text(titulo)
                    .estiloTituloSeccion()
                    .padding(.horizontal, Medidas.sangriaTitulo)
                    .accessibilityAddTraits(.isHeader)
                ListaTarjeta {
                    ForEach(filas) { fila in filaResultado(fila) }
                }
            }
        }
    }

    private func filaResultado(_ fila: CitaEncontrada) -> some View {
        let dia = formato.diaCorto(fila.inicio)
        let cuando = "\(fila.isRecurring && fila.isUpcoming ? "Próxima: " : "")\(dia) · \(formato.hora(fila.inicio))"
        var detalles: [String] = []
        if let tipo = fila.typeName, !tipo.isEmpty { detalles.append(tipo) }
        if fila.isVirtual { detalles.append("Videollamada") } else if let lugar = fila.location, !lugar.isEmpty { detalles.append(lugar) }
        if fila.isRecurring { detalles.append("Se repite") }
        let color: Color = fila.pendiente ? Paleta.mantequillaTinta : fila.cancelada ? Paleta.apagado.opacity(0.5)
            : (Color(hexCalendario: fila.colorHex) ?? Paleta.primario)

        return Button {
            Task { await abrir(idCita: fila.id) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Circle().fill(color).frame(width: 10, height: 10).padding(.top, 6).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(fila.title)
                            .font(.cuerpoFuerte)
                            .strikethrough(fila.cancelada)
                            .foregroundStyle(fila.cancelada ? Paleta.apagado : Paleta.tinta)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if fila.pendiente { Insignia("Pendiente", tono: .mantequilla) }
                        if fila.cancelada { Insignia("Cancelada", tono: .rosa) }
                    }
                    Text(cuando).font(.detalleFuerte).foregroundStyle(Paleta.sub)
                    if !detalles.isEmpty {
                        Text(detalles.joined(separator: " · "))
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if abriendoResultado == fila.id { CargadorInfinito(tamano: 22) } else { FlechaFila() }
            }
            .padding(Medidas.rellenoTarjeta)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(abriendoResultado != nil)
        .separadorDeFila()
        .accessibilityIdentifier("calendario.resultado.\(fila.id)")
    }

    // MARK: - Pie: zona y reserva

    @ViewBuilder
    private var pie: some View {
        if calendario.disponibilidad.estaDisponible {
            VStack(spacing: 12) {
                Label(formato.leyendaZona, systemImage: "globe")
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                    .accessibilityIdentifier("calendario.zona")

                if calendario.reservaInterna {
                    BotonPrimario("Reservar una cita", simbolo: "calendar.badge.plus") { reservando = true }
                        .accessibilityIdentifier("calendario.reservar")
                } else if let url = calendario.urlReservaExterna {
                    BotonPrimario("Reservar una cita", simbolo: "arrow.up.right", variante: .suave) { abrirURL(url) }
                        .accessibilityHint("Abre la página de reservas de tu oficina")
                        .accessibilityIdentifier("calendario.reservarExterna")
                } else if calendario.reservaSinAbrir {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Paleta.apagado)
                            .accessibilityHidden(true)
                        Text("La reserva en línea aún no está abierta para ti.")
                            .font(.detalle)
                            .foregroundStyle(Paleta.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Escribe a tu oficina") { estadoApp.pestana = .chat }
                            .font(.pildora)
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                    .accessibilityIdentifier("calendario.reservaSinAbrir")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background {
                LinearGradient(colors: [Paleta.fondo.opacity(0), Paleta.fondo], startPoint: .top,
                               endPoint: UnitPoint(x: 0.5, y: 0.3))
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    // MARK: - Acciones

    private func mover(_ direccion: Int) {
        guard !ancla.isEmpty else { return }
        ancla = LogicaCalendario.moverAncla(vista, ancla: ancla, direccion: direccion)
        diaElegido = vista == .semana ? diaPorDefecto(en: LogicaCalendario.diasVisibles(.semana, ancla: ancla)) : nil
    }

    private func irAHoy() {
        let hoy = self.hoy
        ancla = hoy
        diaElegido = vista == .agenda ? nil : hoy
    }

    /// Salta al día de una cita (después de reservar, mover o elegir un resultado de la búsqueda).
    private func saltar(a cita: CitaPortal) {
        guard let inicio = cita.inicio else { return }
        let dia = formato.claveDia(inicio)
        if !dias.contains(dia) { ancla = dia }
        if vista != .agenda { diaElegido = dia }
    }

    private func cargar(silencioso: Bool) async {
        await calendario.preparar()
        guard calendario.disponibilidad.estaDisponible else { fase = .lista; return }
        if ancla.isEmpty {
            // Primer paso: ya se conoce la zona de la oficina. Al fijar el ancla la tarea se relanza con ella.
            ancla = hoy
            diaElegido = hoy
            return
        }
        let dias = self.dias
        guard let primero = dias.first, let ultimo = dias.last else { return }
        // Sin parpadeo cuando ya hay algo a la vista y solo se refresca.
        if !silencioso || fase != .lista { fase = .cargando }
        do {
            try await calendario.cargar(desde: primero, hasta: ultimo)
            guard !Task.isCancelled else { return }
            fase = .lista
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            fase = .error(ErroresCalendario.mensaje(error, porDefecto: "No pudimos cargar tu calendario."))
        }
    }

    private func buscar() async {
        let texto = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        guard vista == .agenda, LogicaCalendario.puedeBuscar(texto: texto, estado: estadoBusqueda) else {
            resultados = nil
            faseBusqueda = .lista
            return
        }
        // Espera mientras la persona escribe; los chips y "Reintentar" llegan aquí igual, con la misma pausa corta.
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        faseBusqueda = .cargando
        do {
            let nuevos = try await calendario.buscar(texto: texto, estado: estadoBusqueda)
            guard !Task.isCancelled else { return }
            resultados = nuevos
            faseBusqueda = .lista
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            faseBusqueda = .error(ErroresCalendario.mensajeBusqueda(error))
        }
    }

    /// Abre una cita por id: si está en lo visible se usa esa; si no, se pide y se salta a su fecha.
    private func abrir(idCita: String) async {
        if let visible = calendario.citas.first(where: { $0.id == idCita }) {
            detalle = visible
            return
        }
        abriendoResultado = idCita
        defer { abriendoResultado = nil }
        do {
            let cita = try await calendario.cita(id: idCita)
            saltar(a: cita)
            detalle = cita
        } catch is CancellationError {
        } catch {
            aviso = "No encontramos esa cita. Puede que la hayan eliminado."
        }
    }

    private func atender(_ cambio: CambioDeCita, en cita: CitaPortal) {
        switch cambio {
        case .respondida:
            break
        case .cancelada(let eraSolicitud):
            aviso = eraSolicitud ? "Tu solicitud fue retirada." : "Tu cita fue cancelada."
            intento += 1
        case .movida:
            aviso = "Movida al \(formato.cuando(inicio: cita.inicio, fin: cita.fin).lowercased())."
            saltar(a: cita)
            intento += 1
        }
    }

    private func entrarAReunionPendiente() {
        guard let reunion = reunionPendiente else { return }
        reunionPendiente = nil
        destinoReunion = .id(reunion)
    }

    /// "Ver en calendario" del asistente: vuelve aquí, salta al día de la cita y abre su detalle.
    private func abrirDespuesDeReservar(_ cita: CitaPortal) {
        reservando = false
        busqueda = ""
        estadoBusqueda = .todas
        saltar(a: cita)
        intento += 1
        Task {
            // Deja terminar la animación de vuelta antes de presentar la hoja.
            try? await Task.sleep(nanoseconds: 450_000_000)
            detalle = cita
        }
    }
}

#Preview("Calendario") {
    NavigationStack { PantallaCalendario() }
        .conDatosDeMuestra()
}
