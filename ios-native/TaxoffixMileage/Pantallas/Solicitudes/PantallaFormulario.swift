import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Asistente de un formulario pedido por la oficina (`/client/forms/:requestId`).
/// No tiene marco propio en `milage.pen`: usa el lenguaje del resto (cielo, botón de vidrio, tarjetas blancas,
/// píldoras primarias y el indicador "Paso X de N" del nodo `y6ish`).
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaFormulario: View {
    @Environment(Dependencias.self) private var dependencias
    private let idSolicitud: String
    @State private var sesion: SesionFormulario?

    init(idSolicitud: String) {
        self.idSolicitud = idSolicitud
    }

    var body: some View {
        ZStack {
            if let sesion {
                ContenidoFormulario(sesion: sesion)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard sesion == nil else { return }
            let nueva = SesionFormulario(idSolicitud: idSolicitud, servicio: dependencias.solicitudes)
            sesion = nueva
            await nueva.cargar()
        }
        // Al volver a la bandeja, el avance y los conteos reflejan lo que se guardó o envió
        .onDisappear { dependencias.solicitudes.notificarCambio() }
    }
}

/// Campo de archivos para el que se abrió la hoja de selección.
private struct DestinoDeArchivos: Identifiable {
    let componente: ComponenteFormulario
    let idFila: String?
    var id: String { "\(componente.id)|\(idFila ?? "")" }
}

private struct ContenidoFormulario: View {
    let sesion: SesionFormulario

    @Environment(\.dismiss) private var cerrar
    @State private var pasosAbiertos = false
    @State private var confirmandoEnvio = false
    @State private var confirmandoSalida = false
    @State private var saliendo = false
    @State private var abriendoCopia = false
    @State private var copiaDescargada: URL?
    @State private var destinoDeArchivos: DestinoDeArchivos?
    @State private var filaPorQuitar: (seccion: SeccionFormulario, idFila: String, numero: Int)?
    @State private var ancla: String?
    @State private var aviso: AvisoFlotanteSolicitudes?

    private var muestraPie: Bool { sesion.fase == .listo && !sesion.soloLectura && sesion.consentimientoActivo == nil }

    var body: some View {
        ScrollViewReader { lector in
            ScrollView {
                VStack(alignment: .leading, spacing: Medidas.separacion) {
                    barraSuperior
                    cuerpo
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: sesion.indiceActual) { _, _ in
                withAnimation { lector.scrollTo("inicio", anchor: .top) }
            }
            .onChange(of: ancla) { _, destino in
                guard let destino else { return }
                withAnimation { lector.scrollTo(destino, anchor: .center) }
                ancla = nil
            }
            .onChange(of: sesion.incidencias) { _, nuevas in
                if !nuevas.isEmpty { withAnimation { lector.scrollTo("incidencias", anchor: .top) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if muestraPie { pie }
        }
        .overlay { if sesion.enviando { veloDeEnvio } }
        .background { GestoAtras() }
        .onChange(of: sesion.aviso) { _, nuevo in
            guard let nuevo else { return }
            aviso = AvisoFlotanteSolicitudes(texto: nuevo.texto, esError: nuevo.esError)
            sesion.aviso = nil
        }
        .onDisappear { sesion.detener() }
        .toolbar {
            // Los teclados numéricos no traen tecla para cerrar
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Listo") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .avisoFlotanteSolicitudes($aviso)
        .quickLookPreview($copiaDescargada)
        .sheet(isPresented: $pasosAbiertos) {
            HojaPasosFormulario(sesion: sesion) { indice in
                Task { await sesion.ir(a: indice) }
            }
        }
        .sheet(item: $destinoDeArchivos) { destino in
            hojaDeArchivos(destino)
        }
        .alert("¿Enviar a tu oficina de impuestos?", isPresented: $confirmandoEnvio) {
            Button("Enviar formulario") { Task { await sesion.enviar() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Puedes revisar tus respuestas ahora. Después de enviarlo, tu oficina tendrá que devolverte el formulario para que puedas editarlo otra vez.")
        }
        .alert("¿Salir sin guardar?", isPresented: $confirmandoSalida) {
            Button("Salir de todos modos", role: .destructive) { cerrar() }
            Button("Quedarme", role: .cancel) {}
        } message: {
            Text("Algunos de tus últimos cambios no se guardaron. Si sales ahora, se perderán.")
        }
        .alert("¿Quitar esta fila?", isPresented: Binding(get: { filaPorQuitar != nil }, set: { if !$0 { filaPorQuitar = nil } })) {
            Button("Quitar fila", role: .destructive) {
                if let fila = filaPorQuitar { sesion.quitarFila(fila.idFila, de: fila.seccion) }
                filaPorQuitar = nil
            }
            Button("Cancelar", role: .cancel) { filaPorQuitar = nil }
        } message: {
            Text("Las respuestas de esta fila se quitarán.")
        }
    }

    // MARK: - Barra superior

    private var barraSuperior: some View {
        HStack(spacing: 14) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: sesion.puedeEditar ? "Guardar y salir" : "Volver") { salir() }
                .disabled(saliendo)
                .accessibilityIdentifier("formulario.volver")
            if sesion.fase == .listo, !sesion.soloLectura, sesion.consentimientoActivo == nil {
                Button { pasosAbiertos = true } label: {
                    IndicadorPasosFormulario(actual: sesion.indiceActual, total: sesion.totalPasos)
                        .frame(minHeight: Medidas.tactil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityHint("Muestra todos los pasos")
            } else {
                Spacer()
            }
        }
        .id("inicio")
    }

    private func salir() {
        guard sesion.fase == .listo, !sesion.soloLectura else { return cerrar() }
        saliendo = true
        Task {
            let listo = await sesion.guardarParaSalir()
            saliendo = false
            if listo { cerrar() } else { confirmandoSalida = true }
        }
    }

    // MARK: - Estados

    @ViewBuilder private var cuerpo: some View {
        switch sesion.fase {
        case .cargando:
            VStack(spacing: Medidas.separacionSeccion) {
                Esqueleto(alto: 44, ancho: 220, radio: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 130) }
            }
            .accessibilityElement()
            .accessibilityLabel("Cargando tu formulario")
        case .sinAcceso:
            Tarjeta {
                EstadoVacio(simbolo: "lock", titulo: "Este formulario no está disponible",
                            mensaje: "Comunícate con tu oficina de impuestos si crees que deberías tener acceso.")
            }
        case .error:
            VStack(spacing: Medidas.separacionSeccion) {
                Aviso("No pudimos cargar este formulario.")
                BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                    Task { await sesion.cargar() }
                }
            }
        case .enviado:
            enviado
        case .listo:
            if let detalle = sesion.detalle { formulario(detalle) }
        }
    }

    private var enviado: some View {
        Tarjeta(relleno: 24) {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Paleta.verdeVivo)
                    .accessibilityHidden(true)
                Text("Ya se lo enviamos a tu oficina")
                    .estiloTituloSeccion()
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Tus respuestas están guardadas y tu oficina de impuestos ya puede revisarlas.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .multilineTextAlignment(.center)
                BotonPrimario("Volver a solicitudes", simbolo: "arrow.left") { cerrar() }
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 24)
    }

    private var veloDeEnvio: some View {
        ZStack {
            Paleta.tinta.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                CargadorInfinito(tamano: 64)
                Text("Enviando a tu oficina…").font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
            }
            .padding(28)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }

    // MARK: - Formulario

    @ViewBuilder private func formulario(_ detalle: DetalleFormulario) -> some View {
        encabezado(detalle)
        avisos(detalle)
        if !sesion.conflictos.isEmpty { TarjetaConflictosFormulario(sesion: sesion) }
        if let consentimiento = sesion.consentimientoActivo {
            TarjetaConsentimientoFormulario(sesion: sesion, consentimiento: consentimiento) {
                if sesion.consentimientoDeEntradaPendiente?.componentId == consentimiento.componentId {
                    cerrar()
                } else {
                    sesion.cerrarConsentimiento()
                }
            }
        } else {
            if !sesion.subidas.isEmpty || !sesion.fallidas.isEmpty || sesion.escaneoDetenido {
                TarjetaSubidasFormulario(sesion: sesion)
            }
            if !sesion.incidencias.isEmpty { resumenDeIncidencias.id("incidencias") }
            if sesion.soloLectura || sesion.enRevision {
                if !sesion.requeridosFaltantes.isEmpty { requeridosFaltantes }
                VistaRespuestasFormulario(sesion: sesion, editable: !sesion.soloLectura && detalle.definition.esAsistente) { idPagina in
                    Task { await sesion.ir(aPagina: idPagina) }
                }
            } else if detalle.definition.esAsistente {
                if let pagina = sesion.paginaActual { self.pagina(pagina) }
            } else {
                ForEach(sesion.paginasVisibles) { self.pagina($0) }
            }
        }
    }

    private func encabezado(_ detalle: DetalleFormulario) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            EncabezadoPagina(detalle.title, subtitulo: subtitulo(detalle))
                .accessibilityIdentifier("formulario.titulo")
            if !sesion.soloLectura {
                estadoDeGuardado
            }
            if sesion.idArchivoDeCopia != nil {
                BotonPrimario("Ver mi copia", simbolo: "doc.text", variante: .suave, tamano: .pequeno,
                              cargando: abriendoCopia) {
                    abriendoCopia = true
                    Task {
                        defer { abriendoCopia = false }
                        guard let enlace = await sesion.enlaceDeCopia() else { return }
                        do {
                            // Dentro de la app: en Safari se vería el enlace del servidor
                            copiaDescargada = try await DescargadorArchivosPortal.descargar(
                                enlace, nombre: "\(detalle.title).pdf", clave: sesion.idArchivoDeCopia ?? "copia")
                        } catch {
                            aviso = AvisoFlotanteSolicitudes(texto: "No pudimos abrir tu copia.", esError: true)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func subtitulo(_ detalle: DetalleFormulario) -> String? {
        var partes: [String] = []
        if !sesion.soloLectura, sesion.consentimientoActivo == nil {
            partes.append("\(sesion.tituloPaso) · paso \(sesion.indiceActual + 1) de \(sesion.totalPasos)")
        }
        if let vence = FechasSolicitudes.media(detalle.dueOn ?? detalle.dueAtUtc) { partes.append("Vence el \(vence)") }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    private var estadoDeGuardado: some View {
        HStack(spacing: 6) {
            switch sesion.guardado {
            case .guardando:
                ProgressView().controlSize(.small)
            case .error:
                Image(systemName: "exclamationmark.circle").foregroundStyle(Paleta.rojo)
            case .conflicto:
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Paleta.mantequillaTinta)
            case .pendiente:
                Image(systemName: "clock").foregroundStyle(Paleta.apagado)
            case .guardado:
                Image(systemName: "checkmark.circle").foregroundStyle(Paleta.verde)
            }
            Text(sesion.etiquetaGuardado)
                .font(.detalleFuerte)
                .foregroundStyle(sesion.guardado == .error ? Paleta.rojo : Paleta.sub)
            if sesion.guardado == .error {
                Button { sesion.reintentarGuardado() } label: {
                    Label("Reintentar", systemImage: "arrow.clockwise")
                        .font(.pildora)
                        .foregroundStyle(Paleta.primario)
                        .frame(minHeight: Medidas.tactil)
                }
                .padding(.leading, 6)
            }
        }
        .padding(.leading, Medidas.sangriaTitulo)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("formulario.guardado")
    }

    @ViewBuilder private func avisos(_ detalle: DetalleFormulario) -> some View {
        if detalle.status == .submitted {
            FranjaFormulario(simbolo: "hourglass", tono: .info) {
                (Text("Enviado").font(.detalleFuerte) + Text(" — tu oficina lo está revisando.").font(.detalle))
                    .foregroundStyle(Paleta.cieloTinta)
            }
        } else if detalle.status == .completed {
            FranjaFormulario(simbolo: "checkmark.circle", tono: .exito) {
                Text("Completado por tu oficina.").font(.detalleFuerte).foregroundStyle(Paleta.mentaTinta)
            }
        } else if detalle.status == .cancelled {
            FranjaFormulario(simbolo: "nosign", tono: .neutro) {
                Text("Tu oficina ya no necesita este formulario.").font(.detalleFuerte).foregroundStyle(Paleta.sub)
            }
        }
        if let mensaje = detalle.messageToClient, !mensaje.isEmpty {
            FranjaFormulario(simbolo: "text.bubble", tono: .info) {
                Text(mensaje).font(.detalle).foregroundStyle(Paleta.cieloTinta).fixedSize(horizontal: false, vertical: true)
            }
        }
        if detalle.status == .returned {
            let cantidad = sesion.comentarios.count
            FranjaFormulario(simbolo: "exclamationmark.bubble", tono: .aviso) {
                Text("Cambios solicitados").font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                if let mensaje = detalle.review?.message, !mensaje.isEmpty {
                    Text(mensaje).font(.detalle).foregroundStyle(Paleta.sub).fixedSize(horizontal: false, vertical: true)
                }
                Text(cantidad == 1 ? "1 campo necesita tu atención." : "\(cantidad) campos necesitan tu atención.")
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.mantequillaTinta)
            }
        }
    }

    // MARK: - Errores y requeridos

    private var resumenDeIncidencias: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Revisa estas respuestas", systemImage: "exclamationmark.circle")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.rosaTinta)
                .accessibilityAddTraits(.isHeader)
            ForEach(sesion.incidencias) { incidencia in
                Button {
                    Task { ancla = await sesion.ir(a: incidencia) }
                } label: {
                    Text(incidencia.componentId == nil ? incidencia.message : "\(sesion.etiqueta(de: incidencia)): \(incidencia.message)")
                        .font(.detalle)
                        .foregroundStyle(Paleta.rosaTinta)
                        .underline()
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                }
            }
        }
        .padding(14)
        .background(Paleta.rosa, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
    }

    private var requeridosFaltantes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Faltan respuestas obligatorias")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.mantequillaTinta)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(sesion.requeridosFaltantes.enumerated()), id: \.offset) { _, faltante in
                Button {
                    Task { ancla = await sesion.ir(a: faltante.incidencia) }
                } label: {
                    Text(faltante.etiqueta)
                        .font(.detalle)
                        .foregroundStyle(Paleta.mantequillaTinta)
                        .underline()
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                }
            }
        }
        .padding(14)
        .background(Paleta.mantequilla, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
    }

    // MARK: - Página, secciones y repetidores

    private func pagina(_ pagina: PaginaFormulario) -> some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            VStack(alignment: .leading, spacing: 4) {
                Text(pagina.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Detalles del formulario")
                    .estiloTituloSeccion()
                    .accessibilityAddTraits(.isHeader)
                if let descripcion = pagina.description { TextoEnriquecidoFormulario(documento: descripcion) }
            }
            .padding(.leading, Medidas.sangriaTitulo)
            ForEach(pagina.sections.filter { sesion.visibilidad.esVisible($0.id) }) { seccion in
                self.seccion(seccion)
            }
        }
    }

    private func seccion(_ seccion: SeccionFormulario) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 16) {
                if let titulo = seccion.title, !titulo.isEmpty {
                    Text(titulo).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta).accessibilityAddTraits(.isHeader)
                }
                if let descripcion = seccion.description { TextoEnriquecidoFormulario(documento: descripcion) }
                if let repeticion = seccion.repeat {
                    if sesion.prellenado(seccion.id) {
                        Text("Prellenado desde tu formulario anterior — revísalo").font(.etiqueta).foregroundStyle(Paleta.cieloTinta)
                    }
                    repetidor(seccion, repeticion)
                } else {
                    ForEach(seccion.components.filter { sesion.visibilidad.esVisible($0.id) }) { componente in
                        CampoFormulario(sesion: sesion, componente: componente, alPedirArchivos: pedirArchivos)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func repetidor(_ seccion: SeccionFormulario, _ repeticion: RepeticionFormulario) -> some View {
        let filas = sesion.filas(de: seccion.id)
        let nombre = repeticion.rowLabel.flatMap { $0.isEmpty ? nil : $0 } ?? "Fila"
        ForEach(Array(filas.enumerated()), id: \.element.rowId) { indice, fila in
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("\(nombre) \(indice + 1)").font(.detalleFuerte).foregroundStyle(Paleta.sub)
                    Spacer()
                    if sesion.puedeEditar, filas.count > repeticion.minRows {
                        Button("Quitar") { filaPorQuitar = (seccion, fila.rowId, indice + 1) }
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.rojo)
                            .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                            .accessibilityLabel("Quitar \(nombre) \(indice + 1)")
                    }
                }
                ForEach(seccion.components.filter { sesion.visibilidad.esVisible($0.id, fila: fila.rowId) }) { componente in
                    CampoFormulario(sesion: sesion, componente: componente, fila: fila, alPedirArchivos: pedirArchivos)
                }
            }
            .padding(14)
            .overlay {
                RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous).strokeBorder(Paleta.linea, lineWidth: 1.5)
            }
        }
        if sesion.puedeEditar, filas.count < repeticion.maxRows {
            BotonPrimario(repeticion.addLabel.flatMap { $0.isEmpty ? nil : $0 } ?? "Agregar fila", simbolo: "plus",
                          variante: .suave, tamano: .pequeno) {
                sesion.agregarFila(a: seccion)
            }
        }
    }

    // MARK: - Archivos de un campo

    private func pedirArchivos(_ componente: ComponenteFormulario, _ idFila: String?) {
        destinoDeArchivos = DestinoDeArchivos(componente: componente, idFila: idFila)
    }

    private func tipos(de componente: ComponenteFormulario) -> [UTType] {
        (componente.props?["allowedTypes"]?.fLista ?? []).compactMap(\.fTexto).compactMap { tipo in
            if tipo.hasPrefix(".") { return UTType(filenameExtension: String(tipo.dropFirst())) }
            if tipo.hasSuffix("/*") { return tipo.hasPrefix("image") ? .image : nil }
            return UTType(mimeType: tipo)
        }
    }

    private func hojaDeArchivos(_ destino: DestinoDeArchivos) -> some View {
        let maximo = destino.componente.entero("maxFiles", 5)
        let tope = destino.componente.entero("maxFileBytes", 10 * 1024 * 1024)
        return HojaElegirArchivoSolicitud(
            titulo: destino.componente.label.flatMap { $0.isEmpty ? nil : $0 } ?? "Agregar archivos",
            pista: destino.componente.texto("instructions") ?? "Hasta \(maximo) \(maximo == 1 ? "archivo" : "archivos")",
            varios: maximo > 1,
            tipos: tipos(de: destino.componente)
        ) { elegidos in
            destinoDeArchivos = nil
            // El tope del campo lo fija quien diseñó el formulario
            let admitidos = elegidos.filter { $0.tamano <= tope }
            if admitidos.count < elegidos.count {
                aviso = AvisoFlotanteSolicitudes(
                    texto: "Se omitieron los archivos de más de \(LogicaSolicitudes.tamano(tope)).", esError: true)
            }
            guard !admitidos.isEmpty else { return }
            Task { await sesion.subir(maximo > 1 ? admitidos : Array(admitidos.prefix(1)), a: destino.componente.id, fila: destino.idFila) }
        }
    }

    // MARK: - Pie

    private var pie: some View {
        HStack(spacing: Medidas.separacionCorta) {
            if sesion.indiceActual > 0 {
                BotonPrimario("Atrás", variante: .suave, anchoCompleto: false) {
                    Task { await sesion.atras() }
                }
            }
            if sesion.enRevision {
                BotonPrimario(sesion.enviando ? "Enviando…" : sesion.etiquetaEnviar, cargando: sesion.enviando) {
                    if sesion.pedirEnvio() { confirmandoEnvio = true }
                }
                .disabled(sesion.envioBloqueado || sesion.enviando)
            } else {
                BotonPrimario("Continuar") {
                    Task { await sesion.continuar() }
                }
                .disabled(sesion.edicionBloqueada)
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }
}

#Preview("Formulario") {
    NavigationStack { PantallaFormulario(idSolicitud: "form-organizador") }.conDatosDeMuestra()
}

#Preview("Formulario devuelto") {
    NavigationStack { PantallaFormulario(idSolicitud: "form-cambios") }.conDatosDeMuestra()
}
