import SwiftUI

/// Documentos del cliente (`customer-documents.component.ts`, vista móvil de la "bóveda"): héroe sobre el cielo,
/// tarjeta de vidrio con el resumen del año fiscal, píldoras de año, y una hoja blanca con las colecciones,
/// los archivos recientes y "Enviar documentos".
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaDocumentos: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    /// nil hasta que cargan los archivos: entonces se elige el año más reciente.
    @State private var anio: AnioDocumentos?
    @State private var destino: DestinoDocumentos?
    @State private var enviando = false

    private static let recientesVisibles = 5

    init() {}

    private var servicio: any ServicioDocumentos { dependencias.documentos }

    /// Años de mayor a menor, luego "Todos" y "Sin año", como en el diseño.
    private var pestanas: [PestanaAnioDocumentos] {
        let todas = servicio.pestanasAnio
        let anios = todas.filter { if case .anio = $0.anio { return true } else { return false } }
        return anios + todas.filter { $0.anio == .todos } + todas.filter { $0.anio == .sinAnio }
    }

    private var anioActivo: AnioDocumentos { anio ?? pestanas.first?.anio ?? .todos }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heroe
                    .padding(.horizontal, Medidas.margen)
                    .padding(.top, 8)
                contenido
            }
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await servicio.cargar() }
        .task { await servicio.cargar() }
        .destinosDocumentos($destino) { _ in destino = nil }
        .sheet(isPresented: $enviando) {
            HojaEnviarDocumentos()
        }
    }

    // MARK: - Héroe

    private var heroe: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { cerrar() }
                Spacer()
                BotonVidrio(simbolo: "magnifyingglass", etiqueta: "Buscar documentos") {
                    destino = .coleccion(.todos, .todos, buscar: true)
                }
                .disabled(!servicio.disponibilidad.estaDisponible)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Tus archivos con la oficina")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.sub)
                Text("Documentos")
                    .font(.inter(40, .regular, relativa: .largeTitle))
                    .tracking(-1.4)
                    .foregroundStyle(Paleta.tinta)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, Medidas.sangriaTitulo)
        }
    }

    // MARK: - Contenido según el estado

    @ViewBuilder
    private var contenido: some View {
        if case .noDisponible(let motivo) = servicio.disponibilidad {
            Tarjeta { EstadoNoDisponibleDocumentos(motivo: motivo, modulo: "Documentos") }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, Medidas.separacion)
        } else {
            switch servicio.estadoArchivos {
            case .cargando:
                VStack(spacing: Medidas.separacionSeccion) {
                    Esqueleto(alto: 190, radio: Medidas.radioVidrio)
                    Esqueleto(alto: Medidas.altoChip, radio: Medidas.altoChip / 2)
                    ForEach(0..<4, id: \.self) { _ in Esqueleto() }
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, Medidas.separacion)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cargando tus documentos")
            case .error(let mensaje):
                VStack(spacing: Medidas.separacionSeccion) {
                    Aviso(mensaje)
                    BotonPrimario("Reintentar", variante: .fantasma, tamano: .pequeno) {
                        Task { await servicio.cargar() }
                    }
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, Medidas.separacion)
            case .listo:
                tarjetasDeAnio
                    .padding(.top, Medidas.separacion)
                pildoras
                    .padding(.top, 16)
                hoja
                    .padding(.top, Medidas.separacion)
            }
        }
    }

    // MARK: - Tarjetas de año

    private var tarjetasDeAnio: some View {
        let posicion = Binding<AnioDocumentos?>(
            get: { anioActivo },
            set: { if let nuevo = $0 { anio = nuevo } })
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(pestanas) { pestana in
                    tarjeta(servicio.resumen(anio: pestana.anio))
                        .containerRelativeFrame(.horizontal) { ancho, _ in
                            // La siguiente tarjeta asoma por la derecha.
                            pestanas.count > 1 ? max(240, ancho - 2 * Medidas.margen - 44) : ancho - 2 * Medidas.margen
                        }
                        .id(pestana.anio)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, 12)
        }
        .contentMargins(.horizontal, Medidas.margen, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: posicion)
        // La sombra de las tarjetas (40 pt) no cabe en el margen de 12: sin esto se corta en una franja gris
        .scrollClipDisabled()
        .padding(.vertical, -12)
    }

    private func tarjeta(_ resumen: ResumenAnioDocumentos) -> some View {
        TarjetaVidrio(infinito: true) {
            Label(resumen.anio.etiqueta, systemImage: "folder")
                .font(.pildora)
                .foregroundStyle(Paleta.tinta)
        } contenido: {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(resumen.anio == .todos ? "Archivos en total" : resumen.anio == .sinAnio ? "Archivos sin año" : "Archivos este año")
                        .estiloSubtitulo()
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(resumen.cuenta)\(resumen.anio == .todos && resumen.totalParcial ? "+" : "")")
                            .estiloCifraGrande()
                        if resumen.anio != .todos {
                            Text("de \(resumen.total)\(resumen.totalParcial ? "+" : "") en total")
                                .font(.detalleFuerte)
                                .foregroundStyle(Paleta.sub)
                        }
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    dato("Último agregado", resumen.ultimoAgregado.map(FormatoDocumentos.relativa) ?? "—")
                    dato("Necesitan atención", resumen.necesitanAtencion == 0 ? "Ninguno" : FormatoDocumentos.archivos(resumen.necesitanAtencion))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dato(_ etiqueta: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etiqueta)
                .font(.etiqueta)
                .foregroundStyle(Paleta.sub)
            Text(valor)
                .font(.inter(15, .seminegrita, relativa: .subheadline))
                .foregroundStyle(Paleta.tinta)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Píldoras de año

    private var pildoras: some View {
        HStack(spacing: Medidas.separacionCorta) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Medidas.separacionCorta) {
                    ForEach(pestanas) { pestana in
                        Chip(pestana.anio.etiquetaCorta, seleccionado: pestana.anio == anioActivo) {
                            withAnimation(.easeOut(duration: 0.25)) { anio = pestana.anio }
                        }
                        .accessibilityValue(FormatoDocumentos.archivos(pestana.cuenta))
                    }
                }
                .padding(.leading, Medidas.margen)
                .padding(.trailing, 28)
            }
            // Las píldoras se desvanecen antes del botón en vez de cortarse en seco (asomaba un filo)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88),
                                       .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Año fiscal")
            if servicio.puedeEnviarDocumentos {
                BotonRedondo(simbolo: "arrow.up", etiqueta: "Enviar documentos") { enviando = true }
                    .padding(.trailing, Medidas.margen)
            }
        }
    }

    // MARK: - Hoja blanca

    private var hoja: some View {
        let conteos = servicio.conteos(anio: anioActivo)
        let recientes = LogicaDocumentos.ordenar(servicio.archivos(anio: anioActivo, coleccion: .todos), por: .recientes)
        let vinculos = servicio.vinculos

        return HojaBlanca {
            HStack {
                Button { destino = .coleccion(.todos, anioActivo, buscar: false) } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Paleta.tinta)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                }
                .accessibilityLabel("Ver todos los documentos")
                Text("Colecciones")
                    .estiloTituloHoja()
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                Color.clear.frame(width: Medidas.tactil, height: Medidas.tactil)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Medidas.separacionCorta), count: 3),
                      spacing: Medidas.separacionCorta) {
                mosaico(.recientes, conteos, .cielo)
                mosaico(.firmados, conteos, .menta)
                mosaicoCarpetas
                mosaico(.solicitudes, conteos, .neutro)
                mosaico(.correo, conteos, .neutro)
                mosaico(.atencion, conteos, .rosa)
                mosaico(.formularios, conteos, .mantequilla)
            }

            if servicio.archivos.isEmpty {
                EstadoVacio(simbolo: "folder", titulo: "Aún no hay documentos", mensaje: "Tu oficina compartirá archivos aquí.")
            } else if recientes.isEmpty {
                EstadoVacio(simbolo: "calendar",
                            titulo: anioActivo == .sinAnio ? "No hay archivos sin año fiscal" : "No hay archivos de \(anioActivo.etiquetaCorta)")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recientes")
                        .font(.detalleFuerte)
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityAddTraits(.isHeader)
                    ListaTarjeta(enTarjeta: false) {
                        ForEach(recientes.prefix(Self.recientesVisibles)) { archivo in
                            FilaArchivoDocumentos(archivo: archivo, solicitud: vinculos[archivo.id]) {
                                destino = .archivo(archivo)
                            }
                        }
                    }
                    if recientes.count > Self.recientesVisibles {
                        Button { destino = .coleccion(.todos, anioActivo, buscar: false) } label: {
                            Text("Ver los \(recientes.count)\(anioActivo == .todos && servicio.hayMasEnServidor ? "+" : "") archivos")
                                .font(.pildora)
                                .foregroundStyle(Paleta.primario)
                                .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
                        }
                    }
                }
            }

            if servicio.puedeEnviarDocumentos {
                BotonPrimario("Enviar documentos", simbolo: "arrow.up") { enviando = true }
            } else {
                Aviso(servicio.puedeSubir
                        ? "Tu oficina desactivó el envío de documentos para tu cuenta."
                        : "Tu oficina no ha habilitado el envío de documentos para ti.",
                      tipo: .info, simbolo: "lock")
            }
        }
    }

    private func mosaico(_ coleccion: ColeccionDocumentos, _ conteos: [ColeccionDocumentos: Int], _ tono: TonoPastel) -> some View {
        MosaicoColeccionDocumentos(simbolo: coleccion.simbolo, titulo: coleccion.tituloCorto, cuenta: conteos[coleccion] ?? 0,
                                   tono: tono, etiqueta: coleccion.titulo) {
            destino = .coleccion(coleccion, anioActivo, buscar: false)
        }
    }

    private var mosaicoCarpetas: some View {
        MosaicoColeccionDocumentos(simbolo: "folder", titulo: "Carpetas", cuenta: servicio.carpetasRaiz.count, tono: .lila,
                                   etiqueta: "Carpetas") {
            destino = .carpetas
        }
    }
}

/// Mosaico pastel de una colección: icono arriba y "Nombre · N" abajo.
private struct MosaicoColeccionDocumentos: View {
    let simbolo: String
    let titulo: String
    let cuenta: Int
    let tono: TonoPastel
    let etiqueta: String
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: simbolo)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(tono.tintaMosaico)
                    .accessibilityHidden(true)
                Text("\(titulo) · \(cuenta)")
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(tono.tinta)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            .padding(12)
            .background(tono.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiqueta)
        .accessibilityValue("\(cuenta)")
    }
}

#Preview("Documentos") {
    NavigationStack {
        PantallaDocumentos()
    }
    .conDatosDeMuestra()
}
