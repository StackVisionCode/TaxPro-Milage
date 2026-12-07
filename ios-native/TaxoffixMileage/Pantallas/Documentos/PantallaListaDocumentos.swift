import SwiftUI

/// Qué lista se muestra.
enum ModoListaDocumentos: Hashable {
    /// Archivos de un año fiscal y una colección (con búsqueda global).
    case coleccion(ColeccionDocumentos, AnioDocumentos)
    /// Las carpetas de la raíz.
    case carpetas
    /// Una carpeta abierta, con el camino hasta ella.
    case carpeta(CarpetaDocumentos, migas: [MigaDocumentos])
}

/// Lista de archivos de una colección o de una carpeta: búsqueda, orden, filtro por tipo, grupos por mes,
/// "Cargar más", subcarpetas con migas y los estados vacíos del portal.
struct PantallaListaDocumentos: View {
    @Environment(Dependencias.self) private var dependencias

    private let modo: ModoListaDocumentos
    private let enfocarBusqueda: Bool
    private let alSaltar: (Int) -> Void

    @State private var busqueda = ""
    @State private var orden = OrdenDocumentos.recientes
    @State private var tipo: TipoArchivoDocumentos?
    @State private var visibles = LogicaDocumentos.paginaVisible
    @State private var destino: DestinoDocumentos?
    @State private var enviando = false
    @State private var cargandoMas = false
    @State private var aviso: String?
    @FocusState private var buscando: Bool

    // Carpeta abierta
    @State private var archivosCarpeta: [ArchivoDocumentos] = []
    @State private var subcarpetas: [CarpetaDocumentos] = []
    @State private var totalCarpeta = 0
    @State private var estadoCarpeta = EstadoCargaDocumentos.cargando
    @State private var intento = 0

    init(modo: ModoListaDocumentos, enfocarBusqueda: Bool = false, alSaltar: @escaping (Int) -> Void = { _ in }) {
        self.modo = modo
        self.enfocarBusqueda = enfocarBusqueda
        self.alSaltar = alSaltar
    }

    private var servicio: any ServicioDocumentos { dependencias.documentos }

    private var carpeta: CarpetaDocumentos? {
        if case .carpeta(let carpeta, _) = modo { return carpeta }
        return nil
    }
    private var migas: [MigaDocumentos] {
        guard case .carpeta(let carpeta, let previas) = modo else { return [] }
        return [MigaDocumentos(id: nil, nombre: "Documentos")] + previas + [MigaDocumentos(id: carpeta.id, nombre: carpeta.name)]
    }
    /// Posición de esta carpeta en las migas (1 = primera carpeta).
    private var profundidad: Int { max(0, migas.count - 1) }
    private var hayFiltros: Bool { !busqueda.trimmingCharacters(in: .whitespaces).isEmpty || tipo != nil }

    private var titulo: String {
        switch modo {
        case .carpetas: return "Carpetas"
        case .carpeta(let carpeta, _): return carpeta.name
        case .coleccion(let coleccion, let anio):
            if !busqueda.trimmingCharacters(in: .whitespaces).isEmpty { return "Resultados" }
            return anio == .todos ? coleccion.tituloCorto : "\(anio.etiquetaCorta) · \(coleccion.tituloCorto)"
        }
    }

    /// Archivos del contexto tras búsqueda, tipo y orden.
    private var filtrados: [ArchivoDocumentos] {
        let fuente: [ArchivoDocumentos]
        switch modo {
        case .carpetas: return []
        case .carpeta: fuente = archivosCarpeta
        case .coleccion(let coleccion, let anio):
            // En la raíz la búsqueda es global: en todos los archivos, sin importar la colección.
            fuente = busqueda.trimmingCharacters(in: .whitespaces).isEmpty
                ? servicio.archivos(anio: anio, coleccion: coleccion) : servicio.archivos
        }
        return LogicaDocumentos.ordenar(LogicaDocumentos.filtrar(fuente, busqueda: busqueda, tipo: tipo), por: orden)
    }

    private var hayMasEnCarpeta: Bool { carpeta != nil && archivosCarpeta.count < totalCarpeta }

    private var puedeEnviar: Bool {
        servicio.puedeEnviarDocumentos && !(carpeta?.subidaDenegada ?? false)
    }

    var body: some View {
        let filtrados = filtrados
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                BarraSuperiorDocumentos(titulo) {
                    if modo != .carpetas { menuOrden }
                }
                .padding(.top, 8)

                if modo == .carpetas {
                    listaDeCarpetas
                        .padding(.top, 10)
                } else {
                    if carpeta != nil { caminoDeMigas }
                    CampoBusqueda(carpeta == nil ? "Buscar por nombre" : "Buscar en esta carpeta", texto: $busqueda)
                        .focused($buscando)
                        .padding(.top, 6)
                    if let tipo {
                        Chip(tipo.plural, simbolo: "xmark", seleccionado: true) { self.tipo = nil }
                            .accessibilityHint("Quita el filtro de tipo")
                    }
                    if let banner = avisoDeCarpeta { Aviso(banner, tipo: .info, simbolo: "info.circle") }
                    if !subcarpetas.isEmpty { filaSubcarpetas }
                    cuerpoDeLista(filtrados)
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if puedeEnviar, modo != .carpetas {
                BotonPrimario("Enviar", simbolo: "arrow.up", anchoCompleto: false) { enviando = true }
                    .shadow(color: Paleta.sombra, radius: 12, y: 6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, Medidas.margen)
                    .padding(.bottom, 8)
                    .accessibilityLabel("Enviar documentos")
            }
        }
        .refreshable { await refrescar() }
        .task(id: intento) { await cargarInicial() }
        .task(id: sondeoActivo) { await sondear() }
        .onChange(of: busqueda) { _, _ in visibles = LogicaDocumentos.paginaVisible }
        .onChange(of: tipo) { _, _ in visibles = LogicaDocumentos.paginaVisible }
        .onChange(of: orden) { _, _ in visibles = LogicaDocumentos.paginaVisible }
        .onAppear { if enfocarBusqueda, busqueda.isEmpty { buscando = true } }
        .destinosDocumentos($destino) { indice in saltar(a: indice) }
        .sheet(isPresented: $enviando, onDismiss: { Task { await refrescar() } }) {
            HojaEnviarDocumentos()
        }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) {
            Button("Aceptar", role: .cancel) {}
        }
    }

    // MARK: - Orden y tipo

    private var menuOrden: some View {
        Menu {
            Picker("Ordenar", selection: $orden) {
                ForEach(OrdenDocumentos.allCases) { Text($0.titulo).tag($0) }
            }
            Picker("Tipo de archivo", selection: $tipo) {
                Text("Todos los tipos").tag(TipoArchivoDocumentos?.none)
                ForEach(TipoArchivoDocumentos.allCases) { Text($0.plural).tag(TipoArchivoDocumentos?.some($0)) }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .buttonStyle(EstiloBotonVidrio())
        .accessibilityLabel("Ordenar y filtrar")
        .accessibilityValue(tipo.map { "\(orden.titulo), \($0.plural)" } ?? orden.titulo)
    }

    // MARK: - Carpetas

    private var listaDeCarpetas: some View {
        Group {
            switch servicio.estadoCarpetas {
            case .cargando:
                VStack(spacing: Medidas.separacionSeccion) { ForEach(0..<3, id: \.self) { _ in Esqueleto() } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Cargando carpetas")
            case .error(let mensaje):
                VStack(spacing: Medidas.separacionSeccion) {
                    Aviso(mensaje)
                    BotonPrimario("Reintentar", variante: .fantasma, tamano: .pequeno) { Task { await servicio.recargarCarpetas() } }
                }
            case .listo:
                if servicio.carpetasRaiz.isEmpty {
                    Tarjeta { EstadoVacio(simbolo: "folder", titulo: "Aún no hay carpetas") }
                } else {
                    ListaTarjeta {
                        ForEach(servicio.carpetasRaiz) { carpeta in
                            FilaLista(carpeta.name, mosaico: Mosaico(simbolo: "folder", tono: .lila), flecha: true) {
                                destino = .carpeta(carpeta, migas: [])
                            }
                        }
                    }
                }
            }
        }
    }

    private var caminoDeMigas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(migas.enumerated()), id: \.offset) { indice, miga in
                    if indice == migas.count - 1 {
                        Text(miga.nombre)
                            .font(.detalleFuerte)
                            .foregroundStyle(Paleta.tinta)
                    } else {
                        Button(miga.nombre) { saltar(a: indice) }
                            .font(.detalleFuerte)
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Paleta.apagado)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, Medidas.sangriaTitulo)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ubicación")
    }

    private var filaSubcarpetas: some View {
        ListaTarjeta {
            ForEach(subcarpetas) { hija in
                FilaLista(hija.name, mosaico: Mosaico(simbolo: "folder", tono: .lila), flecha: true) {
                    destino = .carpeta(hija, migas: Array(migas.dropFirst()))
                }
            }
        }
    }

    /// Aviso suave: la oficina desactivó alguna acción en esta carpeta (su nota, si la escribió).
    private var avisoDeCarpeta: String? {
        guard let carpeta else { return nil }
        let hayDenegadas = (carpeta.effectiveCapabilities?.algunaDenegada ?? false)
            || archivosCarpeta.contains { $0.effectiveCapabilities?.algunaDenegada ?? false }
        guard hayDenegadas else { return nil }
        let notas = [carpeta.denyReason] + archivosCarpeta.map(\.denyReason)
        let nota = notas.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        return nota ?? "Tu oficina desactivó algunas acciones en esta carpeta. Contáctala si necesitas alguna."
    }

    private func saltar(a indice: Int) {
        if carpeta != nil, indice == profundidad {
            destino = nil
        } else {
            alSaltar(indice)
        }
    }

    // MARK: - Lista

    @ViewBuilder
    private func cuerpoDeLista(_ filtrados: [ArchivoDocumentos]) -> some View {
        let estado = carpeta == nil ? servicio.estadoArchivos : estadoCarpeta
        switch estado {
        case .cargando:
            VStack(spacing: Medidas.separacionSeccion) { ForEach(0..<4, id: \.self) { _ in Esqueleto() } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cargando archivos")
        case .error(let mensaje):
            Aviso(mensaje)
            BotonPrimario("Reintentar", variante: .fantasma, tamano: .pequeno) {
                if carpeta == nil { Task { await servicio.recargarArchivos() } } else { intento += 1 }
            }
        case .listo:
            if filtrados.isEmpty {
                // Con subcarpetas a la vista, una carpeta sin archivos propios no está "vacía".
                if hayFiltros || subcarpetas.isEmpty { Tarjeta { vacio } }
            } else {
                let vinculos = servicio.vinculos
                let pagina = Array(filtrados.prefix(visibles))
                let grupos = orden == .recientes ? LogicaDocumentos.gruposPorMes(pagina) : [GrupoMesDocumentos(titulo: "", archivos: pagina)]
                ForEach(grupos) { grupo in
                    if !grupo.titulo.isEmpty {
                        Text("\(grupo.titulo) · \(grupo.archivos.count)")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.apagado)
                            .padding(.leading, Medidas.sangriaTitulo)
                            .padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ListaTarjeta {
                        ForEach(grupo.archivos) { archivo in
                            FilaArchivoDocumentos(archivo: archivo, solicitud: vinculos[archivo.id], conUbicacion: carpeta == nil) {
                                destino = .archivo(archivo)
                            }
                        }
                    }
                }
                pie(mostrados: pagina.count, total: filtrados.count)
            }
        }
    }

    @ViewBuilder
    private var vacio: some View {
        if hayFiltros {
            EstadoVacio(simbolo: "magnifyingglass", titulo: "Ningún documento coincide con tu búsqueda", tituloAccion: "Limpiar filtros") {
                busqueda = ""
                tipo = nil
            }
        } else if carpeta != nil {
            EstadoVacio(simbolo: "folder", titulo: "Esta carpeta está vacía")
        } else if servicio.archivos.isEmpty {
            EstadoVacio(simbolo: "folder", titulo: "Aún no hay documentos", mensaje: "Tu oficina compartirá archivos aquí.")
        } else if case .coleccion(.todos, let anio) = modo {
            EstadoVacio(simbolo: "calendar",
                        titulo: anio == .sinAnio ? "No hay archivos sin año fiscal" : "No hay archivos de \(anio.etiquetaCorta)")
        } else {
            EstadoVacio(simbolo: "tray", titulo: "Aún no hay nada aquí")
        }
    }

    private func pie(mostrados: Int, total: Int) -> some View {
        let masEnServidor = carpeta == nil ? servicio.hayMasEnServidor : hayMasEnCarpeta
        return VStack(spacing: 8) {
            Text("Mostrando \(mostrados) de \(total)\(masEnServidor ? "+" : "")")
                .font(.detalle)
                .foregroundStyle(Paleta.apagado)
            if total > mostrados || masEnServidor {
                BotonPrimario("Cargar más", variante: .fantasma, tamano: .pequeno, cargando: cargandoMas) {
                    Task { await cargarMas(total: total) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // MARK: - Carga

    private func cargarInicial() async {
        guard let carpeta else {
            if modo == .carpetas, servicio.estadoCarpetas != .listo { await servicio.recargarCarpetas() }
            if case .coleccion = modo, servicio.estadoArchivos != .listo { await servicio.cargar() }
            return
        }
        if archivosCarpeta.isEmpty { estadoCarpeta = .cargando }
        do {
            // Una página, no la carpeta entera: una carpeta con cientos de archivos sería una respuesta sin techo.
            let contenido = try await servicio.contenidoCarpeta(id: carpeta.id, saltar: 0, tomar: LogicaDocumentos.paginaGlobal)
            archivosCarpeta = contenido.files
            subcarpetas = contenido.subfolders
            totalCarpeta = contenido.fileCount ?? contenido.files.count
            estadoCarpeta = .listo
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            estadoCarpeta = .error(MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.cargaCarpeta))
        }
    }

    private func refrescar() async {
        guard let carpeta else {
            if modo == .carpetas { await servicio.recargarCarpetas() } else { await servicio.recargarArchivos() }
            return
        }
        guard let contenido = try? await servicio.contenidoCarpeta(id: carpeta.id, saltar: 0, tomar: LogicaDocumentos.paginaGlobal) else { return }
        // Fusiona: no pisa lo traído con "Cargar más".
        archivosCarpeta = LogicaDocumentos.fusionar(archivosCarpeta, con: contenido.files)
        subcarpetas = contenido.subfolders
        totalCarpeta = contenido.fileCount ?? totalCarpeta
        estadoCarpeta = .listo
    }

    /// Primero muestra más filas; si ya se ven todas y el servidor tiene más, pide la siguiente página.
    private func cargarMas(total: Int) async {
        if total > visibles {
            visibles += LogicaDocumentos.paginaVisible
            return
        }
        guard !cargandoMas else { return }
        cargandoMas = true
        defer { cargandoMas = false }
        do {
            if let carpeta {
                guard hayMasEnCarpeta else { return }
                let contenido = try await servicio.contenidoCarpeta(id: carpeta.id, saltar: archivosCarpeta.count,
                                                                    tomar: LogicaDocumentos.paginaGlobal)
                let conocidos = Set(archivosCarpeta.map(\.id))
                archivosCarpeta += contenido.files.filter { !conocidos.contains($0.id) }
                totalCarpeta = contenido.files.isEmpty ? archivosCarpeta.count : (contenido.fileCount ?? totalCarpeta)
            } else {
                try await servicio.cargarMasArchivos()
            }
            visibles += LogicaDocumentos.paginaVisible
        } catch {
            aviso = MensajesDocumentos.cargarMas
        }
    }

    /// Dentro de una carpeta con archivos en revisión se vuelve a consultar (4 s × 8). La lista global la sondea el servicio.
    private var sondeoActivo: Bool { carpeta != nil && archivosCarpeta.contains(where: \.estaPendiente) }

    private func sondear() async {
        guard sondeoActivo else { return }
        for _ in 0..<LogicaDocumentos.maximoSondeos {
            try? await Task.sleep(for: LogicaDocumentos.intervaloSondeo)
            if Task.isCancelled { return }
            await refrescar()
            if !archivosCarpeta.contains(where: \.estaPendiente) { return }
        }
    }
}

#Preview("Colección") {
    NavigationStack {
        PantallaListaDocumentos(modo: .coleccion(.todos, .todos))
    }
    .conDatosDeMuestra()
}

#Preview("Carpeta") {
    NavigationStack {
        PantallaListaDocumentos(modo: .carpeta(MuestrasDocumentos.carpetas[0], migas: []))
    }
    .conDatosDeMuestra()
}
