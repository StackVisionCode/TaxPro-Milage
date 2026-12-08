import SwiftUI

// Piezas del asistente de formularios: texto enriquecido, indicador de pasos, hoja de pasos,
// consentimiento, conflictos, subidas y la vista de respuestas (Revisar / solo lectura).

// MARK: - Texto enriquecido

/// `dc-markdown`: párrafos, títulos (nivel 2 y 3) y listas, con negrita, cursiva, subrayado, color y enlaces https.
struct TextoEnriquecidoFormulario: View {
    let documento: TextoEnriquecido
    var fuente: Font = .detalle
    var color: Color = Paleta.sub

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(documento.blocks.enumerated()), id: \.offset) { _, bloque in
                self.bloque(bloque)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func bloque(_ bloque: BloqueTexto) -> some View {
        let alineacion = Self.alineacion(bloque.align)
        switch bloque.type {
        case "heading":
            Text(Self.atribuido(bloque.children ?? []))
                .font(bloque.level == 3 ? .cuerpoFuerte : .tituloHoja)
                .foregroundStyle(Paleta.tinta)
                .multilineTextAlignment(alineacion.texto)
                .frame(maxWidth: .infinity, alignment: alineacion.marco)
                .accessibilityAddTraits(.isHeader)
        case "bulletList", "orderedList":
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array((bloque.items ?? []).enumerated()), id: \.offset) { indice, elemento in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(bloque.type == "orderedList" ? "\(indice + 1)." : "•")
                            .monospacedDigit()
                            .accessibilityHidden(bloque.type != "orderedList")
                        Text(Self.atribuido(elemento)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(fuente)
            .foregroundStyle(color)
        default:
            Text(Self.atribuido(bloque.children ?? []))
                .font(fuente)
                .foregroundStyle(color)
                .multilineTextAlignment(alineacion.texto)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alineacion.marco)
        }
    }

    static func alineacion(_ valor: String?) -> (texto: TextAlignment, marco: Alignment) {
        switch valor {
        case "center": return (.center, .center)
        case "right": return (.trailing, .trailing)
        default: return (.leading, .leading)
        }
    }

    private static func colorDeTexto(_ nombre: String?) -> Color? {
        switch nombre {
        case "ink": return Paleta.tinta
        case "secondary": return Paleta.sub
        case "muted": return Paleta.apagado
        case "brand": return Paleta.primario
        case "accent", "warning": return Paleta.mantequillaTinta
        case "success": return Paleta.verde
        case "danger": return Paleta.rojo
        case "info": return Paleta.cieloTinta
        default: return nil
        }
    }

    static func atribuido(_ trozos: [TrozoTexto]) -> AttributedString {
        var resultado = AttributedString()
        for trozo in trozos {
            if trozo.type == "link" {
                var parte = AttributedString(TrozoTexto.plano(trozo.children))
                // Solo https, como el portal web
                if let enlace = trozo.href?.trimmingCharacters(in: .whitespacesAndNewlines),
                   enlace.lowercased().hasPrefix("https://"), let url = URL(string: enlace) {
                    parte.link = url
                    parte.underlineStyle = .single
                    parte.foregroundColor = Paleta.primario
                }
                resultado += parte
            } else if trozo.type == "text" {
                var parte = AttributedString(trozo.text ?? "")
                let marcas = trozo.marks ?? []
                var intencion: InlinePresentationIntent = []
                if marcas.contains("bold") { intencion.insert(.stronglyEmphasized) }
                if marcas.contains("italic") { intencion.insert(.emphasized) }
                if !intencion.isEmpty { parte.inlinePresentationIntent = intencion }
                if marcas.contains("underline") { parte.underlineStyle = .single }
                if let color = colorDeTexto(trozo.color) { parte.foregroundColor = color }
                resultado += parte
            }
        }
        return resultado
    }
}

// MARK: - Indicador de pasos

/// "Paso X de N" como en el nodo `y6ish`: segmentos en cápsula y el conteo a la derecha.
struct IndicadorPasosFormulario: View {
    let actual: Int
    let total: Int

    var body: some View {
        HStack(spacing: 12) {
            if total <= 8 {
                HStack(spacing: 5) {
                    ForEach(0..<max(total, 1), id: \.self) { indice in
                        Capsule()
                            .fill(indice < actual ? Paleta.primario : (indice == actual ? Paleta.primarioClaro : Paleta.tarjeta.opacity(0.75)))
                            .frame(maxWidth: 28)
                            .frame(height: 5)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                BarraAvanceSolicitud(fraccion: Double(actual + 1) / Double(max(total, 1)), pista: Paleta.tarjeta.opacity(0.75), alto: 5)
                    .frame(maxWidth: .infinity)
            }
            Text("\(min(actual + 1, total)) de \(total)")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel("Paso \(min(actual + 1, total)) de \(total)")
    }
}

// MARK: - Hoja de pasos

struct HojaPasosFormulario: View {
    let sesion: SesionFormulario
    let alElegir: (Int) -> Void
    @Environment(\.dismiss) private var cerrar

    private func presentacion(_ estado: SesionFormulario.EstadoPaso) -> (simbolo: String, color: Color, texto: String) {
        switch estado {
        case .requiereAtencion: return ("exclamationmark.circle", Paleta.mantequillaTinta, "Requiere atención")
        case .completado: return ("checkmark.circle.fill", Paleta.verde, "Completado")
        case .enCurso: return ("circle.inset.filled", Paleta.primario, "En curso")
        case .sinEmpezar: return ("circle.dashed", Paleta.apagado, "Sin empezar")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pasos del formulario")
                    .estiloTituloHoja()
                    .padding(.bottom, 8)
                ForEach(Array(sesion.paginasVisibles.enumerated()), id: \.element.id) { indice, pagina in
                    let estado = presentacion(sesion.estado(de: pagina, indice: indice))
                    fila(titulo: pagina.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Paso \(indice + 1)", detalle: estado.texto,
                         simbolo: estado.simbolo, color: estado.color, actual: sesion.indiceActual == indice) {
                        alElegir(indice)
                        cerrar()
                    }
                }
                Rectangle().fill(Paleta.linea).frame(height: 1).padding(.vertical, 4)
                fila(titulo: "Revisar", detalle: nil, simbolo: "checklist", color: Paleta.apagado, actual: sesion.enRevision) {
                    alElegir(sesion.indiceRevision)
                    cerrar()
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 24)
            .padding(.bottom, 16)
        }
        .background(Paleta.tarjeta)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Medidas.radioHoja)
    }

    private func fila(titulo: String, detalle: String?, simbolo: String, color: Color, actual: Bool,
                      accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: simbolo)
                    .font(.system(size: 18))
                    .foregroundStyle(color)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo)
                        .font(actual ? .cuerpoFuerte : .cuerpo)
                        .foregroundStyle(Paleta.tinta)
                        .multilineTextAlignment(.leading)
                    if let detalle {
                        Text(detalle).font(.etiqueta).foregroundStyle(color)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(actual ? Paleta.primarioSuave : Color.clear,
                        in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityAddTraits(actual ? .isSelected : [])
    }
}

// MARK: - Avisos de estado

/// Franja informativa dentro del formulario (estado, mensaje de la oficina, cambios pedidos).
struct FranjaFormulario<Contenido: View>: View {
    let simbolo: String
    let tono: TonoSolicitud
    @ViewBuilder let contenido: () -> Contenido

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: simbolo)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tono.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3, content: contenido)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(tono.pastel.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Consentimiento

struct TarjetaConsentimientoFormulario: View {
    let sesion: SesionFormulario
    let consentimiento: ConsentimientoFormulario
    let alVolver: () -> Void

    private var esDeEntrada: Bool { sesion.consentimientoDeEntradaPendiente?.componentId == consentimiento.componentId }
    private var tituloBoton: String {
        if sesion.registrandoConsentimiento { return "Registrando…" }
        if !consentimiento.esAceptacion { return "Continuar" }
        return consentimiento.acceptanceText.flatMap { $0.isEmpty ? nil : $0 } ?? "Acepto y continúo"
    }

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                Label(consentimiento.esAceptacion ? "PRIVACIDAD Y CONSENTIMIENTO" : "AVISO DE PRIVACIDAD", systemImage: "checkmark.shield")
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.primario)
                Text(consentimiento.esAceptacion ? "Revisa antes de continuar" : "Cómo se usará tu información")
                    .estiloTituloHoja()
                    .accessibilityAddTraits(.isHeader)
                TextoEnriquecidoFormulario(documento: consentimiento.body)
                    .padding(14)
                    .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                if let texto = consentimiento.acceptanceText, !texto.isEmpty {
                    Text(texto).font(.detalleFuerte).foregroundStyle(Paleta.tinta).fixedSize(horizontal: false, vertical: true)
                }
                Text("Aviso \(consentimiento.noticeKey) · versión \(consentimiento.noticeVersionNumber)")
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                if consentimiento.aceptado {
                    Label("Ya lo aceptaste", systemImage: "checkmark.circle.fill").font(.detalleFuerte).foregroundStyle(Paleta.verde)
                } else {
                    BotonPrimario(tituloBoton, tamano: .pequeno, cargando: sesion.registrandoConsentimiento) {
                        Task { await sesion.aceptar(consentimiento) }
                    }
                }
                BotonPrimario(esDeEntrada ? "Volver a solicitudes" : "Volver al formulario", variante: .suave, tamano: .pequeno,
                              accion: alVolver)
            }
        }
    }
}

// MARK: - Conflictos

struct TarjetaConflictosFormulario: View {
    let sesion: SesionFormulario

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Mosaico(simbolo: "exclamationmark.triangle", tono: .mantequilla, lado: Medidas.ladoMosaicoAjuste)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Elige qué respuestas conservar")
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.tinta)
                            .accessibilityAddTraits(.isHeader)
                        Text("Estas respuestas cambiaron en este dispositivo y en otro. Nada se guarda hasta que elijas, y mientras tanto el formulario es de solo lectura.")
                            .font(.detalle)
                            .foregroundStyle(Paleta.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(sesion.conflictos) { conflicto in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(conflicto.etiqueta).font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                        opcion(conflicto, .local, origen: "En este dispositivo", valor: conflicto.textoLocal, accion: "Conservar este dispositivo")
                        opcion(conflicto, .remoto, origen: "Guardado desde otro dispositivo", valor: conflicto.textoRemoto,
                               accion: "Conservar la otra versión")
                    }
                }
                BotonPrimario(sesion.resolviendoConflictos ? "Guardando…" : "Guardar mis elecciones", tamano: .pequeno,
                              cargando: sesion.resolviendoConflictos) {
                    Task { await sesion.resolverConflictos() }
                }
                .disabled(!sesion.conflictosElegidos || sesion.resolviendoConflictos)
            }
        }
    }

    private func opcion(_ conflicto: SesionFormulario.Conflicto, _ eleccion: SesionFormulario.EleccionConflicto, origen: String,
                        valor: String, accion: String) -> some View {
        let elegida = sesion.elecciones[conflicto.id] == eleccion
        return Button { sesion.elegir(conflicto.id, eleccion) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(origen).font(.etiqueta).foregroundStyle(Paleta.apagado)
                Text(valor).font(.detalleFuerte).foregroundStyle(Paleta.tinta).multilineTextAlignment(.leading)
                Text(accion).font(.etiqueta).foregroundStyle(Paleta.primario).padding(.top, 2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(elegida ? Paleta.primarioSuave : Paleta.azulNeutro,
                        in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous)
                    .strokeBorder(elegida ? Paleta.primario : Color.clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }
}

// MARK: - Subidas

/// "Subidas de archivos": lo que está subiendo o escaneándose, lo que sigue en escaneo y lo que no se aceptó.
struct TarjetaSubidasFormulario: View {
    let sesion: SesionFormulario

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                Label("Subidas de archivos", systemImage: "arrow.up.circle").font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                ForEach(sesion.subidas) { subida in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Text(subida.nombre)
                                .font(.detalleFuerte)
                                .foregroundStyle(Paleta.tinta)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(subida.revisando ? "Escaneando…" : "Subiendo \(subida.porcentaje)%")
                                .font(.etiqueta)
                                .foregroundStyle(Paleta.apagado)
                                .monospacedDigit()
                        }
                        BarraAvanceSolicitud(fraccion: subida.revisando ? 1 : Double(subida.porcentaje) / 100, alto: 6)
                    }
                    .accessibilityElement(children: .combine)
                }
                if sesion.escaneoDetenido {
                    HStack(alignment: .top, spacing: 10) {
                        Text("Algunos archivos siguen en escaneo. Puede tardar unos minutos; puedes salir y volver.")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.cieloTinta)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Volver a comprobar") { sesion.volverAComprobarEscaneos() }
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                    }
                    .padding(.horizontal, 12)
                    .background(Paleta.cielo, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
                }
                ForEach(sesion.fallidas) { fallida in
                    HStack(spacing: 10) {
                        Label("\(fallida.archivo.nombre) no se pudo aceptar.", systemImage: "xmark.circle")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.rosaTinta)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Reintentar") { Task { await sesion.reintentar(fallida) } }
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                            .accessibilityLabel("Reintentar \(fallida.archivo.nombre)")
                    }
                    .padding(.horizontal, 12)
                    .background(Paleta.rosa, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
                }
            }
        }
    }
}

// MARK: - Revisar / solo lectura

/// `dc-answers-view`: todas las respuestas por página; en el paso Revisar cada página ofrece "Editar".
struct VistaRespuestasFormulario: View {
    let sesion: SesionFormulario
    let editable: Bool
    let alEditar: (String) -> Void

    private struct Entrada: Identifiable {
        let id: String
        let componente: ComponenteFormulario
        let idFila: String?
        let etiquetaDeFila: String?
        let valor: ValorJSON?
    }

    private func entradas(_ pagina: PaginaFormulario) -> [Entrada] {
        var resultado: [Entrada] = []
        for seccion in pagina.sections where sesion.visibilidad.esVisible(seccion.id) {
            let entradas = seccion.components.filter(\.esEntrada)
            guard let repeticion = seccion.repeat else {
                for componente in entradas where sesion.visibilidad.esVisible(componente.id) {
                    resultado.append(Entrada(id: componente.id, componente: componente, idFila: nil, etiquetaDeFila: nil,
                                             valor: sesion.respuestas.values[componente.id]))
                }
                continue
            }
            for (indice, fila) in sesion.filas(de: seccion.id).enumerated() {
                let etiqueta = "\(repeticion.rowLabel.flatMap { $0.isEmpty ? nil : $0 } ?? "Fila") \(indice + 1)"
                for componente in entradas where sesion.visibilidad.esVisible(componente.id, fila: fila.rowId) {
                    resultado.append(Entrada(id: "\(componente.id)|\(fila.rowId)", componente: componente, idFila: fila.rowId,
                                             etiquetaDeFila: etiqueta, valor: fila.values[componente.id]))
                }
            }
        }
        return resultado
    }

    var body: some View {
        let grupos = sesion.paginasVisibles.map { (pagina: $0, entradas: entradas($0)) }.filter { !$0.entradas.isEmpty }
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            VStack(alignment: .leading, spacing: 4) {
                Text(editable ? "Revisa tus respuestas" : "Tus respuestas")
                    .estiloTituloSeccion()
                    .accessibilityAddTraits(.isHeader)
                if editable {
                    Text("Comprueba cada respuesta antes de enviar.").font(.detalle).foregroundStyle(Paleta.apagado)
                }
            }
            .padding(.leading, Medidas.sangriaTitulo)
            if grupos.isEmpty {
                Tarjeta {
                    Text("Todavía no hay respuestas para revisar.")
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(Array(grupos.enumerated()), id: \.element.pagina.id) { indice, grupo in
                Tarjeta {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(grupo.pagina.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Paso \(indice + 1)")
                                .font(.cuerpoFuerte)
                                .foregroundStyle(Paleta.tinta)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 8)
                            if editable {
                                Button("Editar") { alEditar(grupo.pagina.id) }
                                    .font(.pildora)
                                    .foregroundStyle(Paleta.primario)
                                    .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                                    .accessibilityLabel("Editar \(grupo.pagina.title ?? "paso \(indice + 1)")")
                            }
                        }
                        ForEach(grupo.entradas) { entrada in
                            fila(entrada)
                        }
                    }
                }
            }
        }
    }

    private func fila(_ entrada: Entrada) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text([entrada.etiquetaDeFila, entrada.componente.label.flatMap { $0.isEmpty ? nil : $0 } ?? "Campo sin título"]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
            Text(FormatoRespuestas.texto(entrada.componente, entrada.valor,
                                         adjuntos: sesion.adjuntos(de: entrada.componente.id, fila: entrada.idFila)))
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.tinta)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(sesion.comentarios(de: entrada.componente.id, fila: entrada.idFila).enumerated()), id: \.offset) { _, comentario in
                Text(comentario.comment)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.mantequillaTinta)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Paleta.mantequilla, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
