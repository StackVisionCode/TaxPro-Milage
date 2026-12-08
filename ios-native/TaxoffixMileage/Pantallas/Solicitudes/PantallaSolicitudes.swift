import SwiftUI

/// Solicitudes (`/client/requests`, nodo `nB9UY`): lo que la oficina pidió — documentos por subir y formularios por llenar.
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaSolicitudes: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var cerrar
    @Environment(\.scenePhase) private var faseDeEscena

    @State private var filtro = FiltroSolicitudes.porHacer
    @State private var mostradas = LogicaSolicitudes.tamanoPagina
    @State private var solicitudParaSubir: SolicitudDocumento?
    @State private var errorDeSubida: String?
    @State private var formularioAbierto: String?
    @State private var aviso: AvisoFlotanteSolicitudes?

    private var servicio: any ServicioSolicitudes { dependencias.solicitudes }

    private func elementos(_ filtro: FiltroSolicitudes) -> [ElementoSolicitud] {
        LogicaSolicitudes.visibles(solicitudes: servicio.solicitudes, formularios: servicio.formularios, filtro: filtro,
                                   enviadas: servicio.enviadasRecientes, zona: servicio.zonaHoraria)
    }

    private var subtitulo: String {
        let progreso = servicio.progreso
        guard servicio.estado == .lista, progreso.total > 0 else { return "Lo que tu oficina te pidió" }
        return "Lo que tu oficina te pidió · \(progreso.completas) de \(progreso.total) completas"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { cerrar() }
                    .accessibilityIdentifier("solicitudes.volver")
                VStack(alignment: .leading, spacing: 14) {
                    EncabezadoPagina("Solicitudes", subtitulo: subtitulo)
                    if servicio.estado == .lista, servicio.progreso.total > 0 {
                        BarraAvanceSolicitud(fraccion: servicio.progreso.fraccion, pista: Paleta.tarjeta.opacity(0.7))
                            .accessibilityElement()
                            .accessibilityLabel("Avance")
                            .accessibilityValue("\(servicio.progreso.completas) de \(servicio.progreso.total) solicitudes completas")
                    }
                }
                if servicio.estado != .sinAcceso {
                    FilaDeChips(FiltroSolicitudes.allCases, seleccion: $filtro) { titulo(de: $0) }
                        .padding(.horizontal, -Medidas.margen)
                }
                contenido
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .background { GestoAtras() }
        .refreshable { await servicio.cargar(silencioso: servicio.estado == .lista) }
        .task { await servicio.cargar(silencioso: servicio.estado == .lista) }
        .onChange(of: faseDeEscena) { _, fase in
            // Al volver a la app: la oficina pudo crear o revisar una solicitud mientras tanto
            guard fase == .active, servicio.estado != .cargando else { return }
            Task { await servicio.cargar(silencioso: true) }
        }
        .onChange(of: filtro) { _, _ in mostradas = LogicaSolicitudes.tamanoPagina }
        .task(id: estadoApp.solicitudPorAbrir) { await abrirPedida() }
        .sheet(item: $solicitudParaSubir, onDismiss: { errorDeSubida = nil }) { solicitud in
            HojaElegirArchivoSolicitud(
                titulo: "Subir \(solicitud.title)",
                pista: TextosSubidaSolicitudes.pista(servicio.politicaSubida),
                subida: servicio.subidas[solicitud.id],
                error: errorDeSubida,
                nota: "Tu oficina recibe un aviso cuando termina la subida."
            ) { archivos in
                subir(archivos, a: solicitud)
            }
        }
        .navigationDestination(item: $formularioAbierto) { id in
            PantallaFormulario(idSolicitud: id).cubreBarraPestanas()
        }
        .avisoFlotanteSolicitudes($aviso)
    }

    /// Abre lo que pidió una notificación: el formulario, o la hoja para subir el documento si sigue pendiente.
    private func abrirPedida() async {
        guard let pedida = estadoApp.solicitudPorAbrir else { return }
        // Primero termina la transición de entrada
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        switch pedida {
        case .formulario(let id):
            solicitudParaSubir = nil
            formularioAbierto = id
        case .documento(let id):
            formularioAbierto = nil
            // Una solicitud recién creada todavía no está en la lista guardada
            if !servicio.solicitudes.contains(where: { $0.id == id }) {
                await servicio.cargar(silencioso: servicio.estado == .lista)
                guard !Task.isCancelled else { return }
            }
            if let solicitud = servicio.solicitudes.first(where: { $0.id == id }) {
                let pendiente = LogicaSolicitudes.estadoEfectivo(solicitud, enviadas: servicio.enviadasRecientes) == .pending
                filtro = pendiente ? .porHacer : .todas
                errorDeSubida = nil
                solicitudParaSubir = pendiente && servicio.subidaDisponible.estaDisponible ? solicitud : nil
            } else if servicio.estado == .lista, !servicio.errorDocumentos {
                aviso = AvisoFlotanteSolicitudes(texto: "Esta solicitud ya no está disponible.", esError: true)
            }
        }
        estadoApp.solicitudPorAbrir = nil
    }

    private func titulo(de filtro: FiltroSolicitudes) -> String {
        switch filtro {
        case .porHacer:
            let cantidad = elementos(.porHacer).count
            return servicio.estado == .lista && cantidad > 0 ? "Por hacer · \(cantidad)" : "Por hacer"
        case .enviadas: return "Enviadas"
        case .todas: return "Todas"
        }
    }

    // MARK: - Estados

    @ViewBuilder private var contenido: some View {
        switch servicio.estado {
        case .cargando:
            VStack(spacing: Medidas.separacionSeccion) {
                ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 150) }
            }
            .accessibilityElement()
            .accessibilityLabel("Cargando tus solicitudes")
        case .sinAcceso:
            Tarjeta {
                EstadoVacio(simbolo: "lock", titulo: "Esta sección no está disponible",
                            mensaje: TextosAccesoSolicitudes.moduloNoDisponible(servicio.disponibilidad))
            }
        case .error:
            VStack(spacing: Medidas.separacionSeccion) {
                Aviso("No pudimos cargar tus solicitudes.")
                BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                    Task { await servicio.cargar(silencioso: false) }
                }
            }
        case .lista:
            lista
        }
    }

    @ViewBuilder private var lista: some View {
        let visibles = elementos(filtro)
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            if servicio.errorDocumentos || servicio.errorFormularios {
                Aviso("Algunas solicitudes no se pudieron cargar. Abajo se muestran las disponibles.", tipo: .info,
                      simbolo: "exclamationmark.triangle")
            }
            if servicio.solicitudes.isEmpty, servicio.formularios.isEmpty {
                Tarjeta {
                    EstadoVacio(simbolo: "checkmark.circle", titulo: "Estás al día",
                                mensaje: "Por ahora no hay solicitudes de tu oficina de impuestos.")
                }
            } else if visibles.isEmpty {
                Tarjeta {
                    EstadoVacio(simbolo: "line.3.horizontal.decrease", titulo: "No hay solicitudes en esta vista",
                                mensaje: "Prueba con otro filtro.")
                }
            } else {
                ForEach(visibles.prefix(mostradas)) { elemento in
                    tarjeta(elemento)
                }
                // Ningún endpoint pagina: se muestran de a 10, como en el portal web
                if visibles.count > LogicaSolicitudes.tamanoPagina {
                    HStack {
                        Text("Mostrando \(min(mostradas, visibles.count)) de \(visibles.count)")
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                            .monospacedDigit()
                        Spacer()
                        if mostradas < visibles.count {
                            BotonPrimario("Cargar más", variante: .suave, tamano: .pequeno, anchoCompleto: false) {
                                mostradas += LogicaSolicitudes.tamanoPagina
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    @ViewBuilder private func tarjeta(_ elemento: ElementoSolicitud) -> some View {
        switch elemento {
        case .formulario(let formulario):
            TarjetaFormularioSolicitud(
                formulario: formulario,
                vencimiento: LogicaSolicitudes.vencimiento(formulario.dueOn ?? formulario.dueAtUtc, zona: servicio.zonaHoraria)
            ) {
                formularioAbierto = formulario.id
            }
        case .documento(let solicitud):
            TarjetaDocumentoSolicitud(
                solicitud: solicitud,
                estado: LogicaSolicitudes.estadoEfectivo(solicitud, enviadas: servicio.enviadasRecientes),
                vencimiento: LogicaSolicitudes.vencimiento(solicitud.dueOn ?? solicitud.dueAtUtc, zona: servicio.zonaHoraria),
                subida: servicio.subidas[solicitud.id],
                puedeSubir: servicio.subidaDisponible.estaDisponible,
                alSubir: {
                    errorDeSubida = nil
                    solicitudParaSubir = solicitud
                },
                alEscribir: {
                    // La solicitud rechazada está cerrada: la conversación sigue en el chat con la oficina
                    estadoApp.pestana = .chat
                })
        }
    }

    private func subir(_ archivos: [ArchivoSolicitud], a solicitud: SolicitudDocumento) {
        guard let archivo = archivos.first else { return }
        errorDeSubida = nil
        Task {
            let resultado = await servicio.subir(archivo, aSolicitud: solicitud.id)
            let hojaAbierta = solicitudParaSubir?.id == solicitud.id
            if resultado.vinculado {
                if hojaAbierta { solicitudParaSubir = nil }
                aviso = AvisoFlotanteSolicitudes(texto: resultado.mensaje, esError: resultado.esError)
            } else if hojaAbierta {
                errorDeSubida = resultado.mensaje
            } else {
                aviso = AvisoFlotanteSolicitudes(texto: resultado.mensaje, esError: true)
            }
        }
    }
}

// MARK: - Piezas de tarjeta

/// Cabecera común: mosaico, título, "Tipo · vencimiento" e insignia de estado.
private struct CabeceraTarjetaSolicitud: View {
    let titulo: String
    let tipo: String
    let simbolo: String
    let tono: TonoPastel
    var vencimiento: VencimientoSolicitud?
    /// Texto que sustituye al vencimiento ("no aceptado").
    var notaDeEstado: String?
    var tonoDeNota: TonoSolicitud = .peligro
    var vencida = false
    var insignia: (texto: String, tono: TonoSolicitud)?

    private var detalle: (texto: String, color: Color)? {
        if let notaDeEstado { return (notaDeEstado, tonoDeNota.color) }
        guard let vencimiento else { return nil }
        // Con margen se lee la fecha; si urge, el plazo relativo del portal web
        if vencimiento.tono == .neutro, !vencida { return ("vence el \(vencimiento.fecha)", Paleta.apagado) }
        let texto = vencimiento.dias >= 0 && vencida ? "Vencida · \(vencimiento.fecha)" : "\(vencimiento.etiqueta) · \(vencimiento.fecha)"
        return (texto, vencimiento.vencida || vencida ? Paleta.rosaTinta : Paleta.mantequillaTinta)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Mosaico(simbolo: simbolo, tono: tono)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                (Text(tipo).foregroundStyle(Paleta.apagado)
                    + Text(detalle.map { _ in " · " } ?? "").foregroundStyle(Paleta.apagado)
                    + Text(detalle?.texto ?? "").foregroundStyle(detalle?.color ?? Paleta.apagado))
                    .font(.detalle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let insignia {
                Insignia(insignia.texto, tono: insignia.tono.pastel)
            }
        }
    }
}

/// Archivos adjuntos a una solicitud, cada uno con su estado de revisión.
private struct ArchivosDeSolicitud: View {
    let documentos: [DocumentoSolicitud]
    var tachados = false

    private func estado(_ estado: EstadoAdjuntoSolicitud) -> (texto: String, tono: TonoSolicitud) {
        switch estado {
        case .pending: return ("Revisando…", .neutro)
        case .available: return ("Listo", .exito)
        case .rejected: return ("Rechazado", .peligro)
        case .detached: return ("Quitado", .neutro)
        // "En revisión" ya nombra a la solicitud enviada; el archivo usa otra palabra para no confundir
        case .underReview: return ("Revisión de contenido", .aviso)
        case .desconocido: return ("", .neutro)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(documentos) { documento in
                let presentacion = estado(documento.status)
                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 13))
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(documento.displayName)
                            .font(.detalleFuerte)
                            .foregroundStyle(tachados ? Paleta.apagado : Paleta.tinta)
                            .strikethrough(tachados)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !tachados {
                            Text(LogicaSolicitudes.tamano(documento.sizeBytes)).font(.etiqueta).foregroundStyle(Paleta.apagado)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(presentacion.texto)
                        .font(.etiqueta)
                        .foregroundStyle(presentacion.tono.color)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Tarjeta de documento

private struct TarjetaDocumentoSolicitud: View {
    let solicitud: SolicitudDocumento
    let estado: EstadoSolicitudDocumento
    let vencimiento: VencimientoSolicitud?
    let subida: SubidaSolicitud?
    let puedeSubir: Bool
    let alSubir: () -> Void
    let alEscribir: () -> Void

    private var mosaico: (simbolo: String, tono: TonoPastel) {
        switch estado {
        case .pending, .desconocido: return ("arrow.up.doc", .mantequilla)
        case .submitted: return ("hourglass", .cielo)
        case .accepted: return ("checkmark.circle", .menta)
        case .rejected: return ("xmark.circle", .rosa)
        case .cancelled: return ("nosign", .neutro)
        }
    }

    private var insignia: (texto: String, tono: TonoSolicitud)? {
        switch estado {
        case .pending: return ("Pendiente", .aviso)
        case .submitted: return ("En revisión", .info)
        case .accepted: return ("Aceptada", .exito)
        case .cancelled: return ("Ya no se necesita", .neutro)
        case .rejected, .desconocido: return nil
        }
    }

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                CabeceraTarjetaSolicitud(
                    titulo: solicitud.title, tipo: "Documento", simbolo: mosaico.simbolo, tono: mosaico.tono,
                    vencimiento: estado == .pending ? vencimiento : nil,
                    notaDeEstado: estado == .rejected ? "no aceptado" : nil,
                    insignia: insignia)
                if let detalles = solicitud.details, !detalles.isEmpty {
                    Text(detalles)
                        .font(.detalle)
                        .foregroundStyle(Paleta.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                cuerpo
            }
        }
    }

    @ViewBuilder private var cuerpo: some View {
        switch estado {
        case .rejected:
            if let motivo = solicitud.resolutionNote, !motivo.isEmpty {
                Text("Motivo: \(motivo)")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.rosaTinta)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paleta.rosa, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
            }
            if !solicitud.documents.isEmpty { ArchivosDeSolicitud(documentos: solicitud.documents, tachados: true) }
            Text("Esta solicitud está cerrada. Escríbele a tu oficina si necesitas que te pida otra subida.")
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
                .fixedSize(horizontal: false, vertical: true)
            BotonPrimario("Escribir a mi oficina", simbolo: "bubble.left", variante: .suave, tamano: .pequeno, accion: alEscribir)
        case .pending:
            if let subida {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text(subida.nombreArchivo)
                            .font(.detalleFuerte)
                            .foregroundStyle(Paleta.tinta)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(subida.etiqueta).font(.etiqueta).foregroundStyle(Paleta.apagado).monospacedDigit()
                    }
                    BarraAvanceSolicitud(fraccion: subida.fraccion)
                }
                .padding(14)
                .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                .accessibilityElement(children: .combine)
            } else if puedeSubir {
                BotonPrimario("Tomar foto o elegir archivo", simbolo: "camera", tamano: .pequeno, accion: alSubir)
                    .accessibilityHint("Sube el documento para \(solicitud.title)")
            } else {
                Text(TextosAccesoSolicitudes.subidaNoDisponible)
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
            }
        default:
            if !solicitud.documents.isEmpty { ArchivosDeSolicitud(documentos: solicitud.documents) }
            if estado == .accepted, let nota = solicitud.resolutionNote, !nota.isEmpty {
                Text(nota).font(.detalle).foregroundStyle(Paleta.sub).fixedSize(horizontal: false, vertical: true)
            }
            if estado == .cancelled {
                Text("Tu oficina ya no necesita esta solicitud.").font(.detalle).foregroundStyle(Paleta.apagado)
            }
        }
    }
}

// MARK: - Tarjeta de formulario

private struct TarjetaFormularioSolicitud: View {
    let formulario: ResumenFormulario
    let vencimiento: VencimientoSolicitud?
    let alAbrir: () -> Void

    /// Etiqueta, tono y acción de cada estado (`formStatus` del portal web).
    private var presentacion: (insignia: (texto: String, tono: TonoSolicitud)?, accion: String?, simbolo: String, tono: TonoPastel) {
        switch formulario.status {
        case .pending, .desconocido:
            return formulario.progressPercent > 0
                ? (nil, "Continuar formulario", "list.clipboard", .cielo)
                : (("Por hacer", .aviso), "Empezar", "list.clipboard", .cielo)
        case .returned: return (("Cambios solicitados", .aviso), "Revisar cambios", "list.clipboard", .mantequilla)
        case .submitted: return (("Enviado", .info), "Ver", "hourglass", .cielo)
        case .completed: return (("Completado", .exito), "Ver", "checkmark.circle", .menta)
        case .cancelled: return (("Cancelado", .neutro), nil, "nosign", .neutro)
        }
    }

    var body: some View {
        let presentacion = self.presentacion
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                CabeceraTarjetaSolicitud(
                    titulo: formulario.title, tipo: "Formulario", simbolo: presentacion.simbolo, tono: presentacion.tono,
                    vencimiento: formulario.status == .pending || formulario.status == .returned ? vencimiento : nil,
                    vencida: formulario.isOverdue,
                    insignia: presentacion.insignia)
                if formulario.status != .cancelled {
                    HStack(spacing: 12) {
                        BarraAvanceSolicitud(fraccion: Double(formulario.progressPercent) / 100)
                        Text("\(formulario.progressPercent)%")
                            .font(.detalleFuerte)
                            .foregroundStyle(Paleta.sub)
                            .monospacedDigit()
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Avance")
                    .accessibilityValue("\(formulario.progressPercent) por ciento")
                } else {
                    Text("Tu oficina ya no necesita este formulario.").font(.detalle).foregroundStyle(Paleta.apagado)
                }
                if let accion = presentacion.accion {
                    BotonPrimario(accion, variante: .suave, tamano: .pequeno, accion: alAbrir)
                        .accessibilityHint(formulario.title)
                }
            }
        }
    }
}

#Preview("Solicitudes") {
    NavigationStack { PantallaSolicitudes() }.conDatosDeMuestra()
}
