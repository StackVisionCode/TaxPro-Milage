import SwiftUI

// Los 22 tipos de componente del esquema v1 (`dc-field.component.html`):
// diseño — heading, paragraph, callout, divider, spacer; cumplimiento — consent, signatureStep;
// entrada — text, textarea, number, currency, date, email, phone, select, radio, checkboxGroup, yesNo,
// checkbox, file, address, taxId. Un tipo que la app no conoce muestra "Este campo no es compatible".

// MARK: - Estilo de entrada

private struct EstiloEntradaFormulario: ViewModifier {
    var conError = false
    var altoMinimo: CGFloat = 52

    func body(content: Content) -> some View {
        content
            .font(.cuerpo)
            .foregroundStyle(Paleta.tinta)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: altoMinimo, alignment: .leading)
            .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous)
                    .strokeBorder(conError ? Paleta.rojo : Color.clear, lineWidth: 1.5)
            }
    }
}

extension View {
    fileprivate func entradaFormulario(conError: Bool = false, altoMinimo: CGFloat = 52) -> some View {
        modifier(EstiloEntradaFormulario(conError: conError, altoMinimo: altoMinimo))
    }
}

// MARK: - Campo

/// Un componente del formulario, suelto o dentro de una fila de repetidor.
struct CampoFormulario: View {
    let sesion: SesionFormulario
    let componente: ComponenteFormulario
    var fila: FilaRepetidor? = nil
    /// La pantalla abre la hoja para tomar una foto o elegir archivos para este campo.
    let alPedirArchivos: (ComponenteFormulario, String?) -> Void

    @FocusState private var enfocado: Bool

    private var idFila: String? { fila?.rowId }
    private var valor: ValorJSON? { fila == nil ? sesion.respuestas.values[componente.id] : fila?.values[componente.id] }
    private var bloqueado: Bool { !sesion.puedeEditar }
    private var requerido: Bool { sesion.esRequerido(componente, fila: fila) }
    private var error: String? { sesion.incidencias(de: componente.id, fila: idFila).first?.message }

    private func cambiar(_ nuevo: ValorJSON) { sesion.cambiar(componente.id, fila: idFila, a: nuevo) }

    private var texto: Binding<String> {
        Binding(get: { valor?.fTexto ?? "" }, set: { nuevo in
            if nuevo != (valor?.fTexto ?? "") { cambiar(.texto(nuevo)) }
        })
    }

    var body: some View {
        contenido
            .id(SesionFormulario.ancla(de: componente.id, fila: idFila))
            .onChange(of: enfocado) { _, ahora in
                if !ahora { alPerderFoco() }
            }
    }

    private func alPerderFoco() {
        if componente.type == "phone", let actual = valor?.fTexto, !actual.isEmpty,
           let normalizado = MotorFormulario.telefonoNormalizado(actual, pais: componente.texto("defaultCountry") ?? "US"),
           normalizado != actual {
            cambiar(.texto(normalizado))
        }
        sesion.guardarPronto()
    }

    @ViewBuilder private var contenido: some View {
        switch componente.type {
        case "heading": encabezado
        case "paragraph": parrafo
        case "callout": llamada
        case "divider": Rectangle().fill(Paleta.linea).frame(height: 1).accessibilityHidden(true)
        case "spacer": Color.clear.frame(height: CGFloat(componente.entero("size", 2)) * 8).accessibilityHidden(true)
        case "consent": consentimiento
        case "signatureStep": firma
        case "text", "email", "phone", "number", "currency": marco { campoDeTexto }
        case "textarea": marco { areaDeTexto }
        case "date":
            marco {
                CampoFechaFormulario(valor: valor?.fTexto, minimo: MotorFormulario.limiteDeFecha(componente, "min", hoy: sesion.hoy),
                                     maximo: MotorFormulario.limiteDeFecha(componente, "max", hoy: sesion.hoy), hoy: sesion.hoy,
                                     bloqueado: bloqueado, conError: error != nil) { nueva in
                    cambiar(.texto(nueva))
                    sesion.guardarPronto()
                }
            }
        case "select": marco { selector }
        case "radio": marco(etiquetaPorDefecto: "Elige una opción") { opcionesUnicas }
        case "checkboxGroup": marco(etiquetaPorDefecto: "Elige todas las que apliquen") { opcionesMultiples }
        case "yesNo": marco(etiquetaPorDefecto: "Elige sí o no") { siNo }
        case "checkbox": casilla
        case "file": marco { archivos }
        case "address":
            marco(etiquetaPorDefecto: "Dirección") {
                CampoDireccionFormulario(valor: valor, bloqueado: bloqueado, alCambiar: cambiar) { sesion.guardarPronto() }
            }
        case "taxId":
            marco {
                CampoIdentificacionFormulario(sesion: sesion, componente: componente, idFila: idFila, valor: valor, bloqueado: bloqueado)
            }
        default:
            Text("Este campo no es compatible con esta versión de la app (\(componente.type)).")
                .font(.detalle)
                .foregroundStyle(Paleta.apagado)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
        }
    }

    // MARK: Marco

    /// Etiqueta, asterisco de obligatorio, nota de prellenado, ayuda, control, comentarios de la oficina y error.
    private func marco<Control: View>(etiquetaPorDefecto: String = "Campo sin título",
                                      @ViewBuilder _ control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text(componente.label.flatMap { $0.isEmpty ? nil : $0 } ?? etiquetaPorDefecto).foregroundStyle(Paleta.tinta)
                + Text(requerido ? " *" : "").foregroundStyle(Paleta.rojo))
                .font(.detalleFuerte)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel((componente.label ?? etiquetaPorDefecto) + (requerido ? ", obligatorio" : ""))
            if sesion.prellenado(componente.id) { notaPrellenado }
            if let ayuda = componente.help { TextoEnriquecidoFormulario(documento: ayuda, fuente: .etiqueta, color: Paleta.apagado) }
            control()
            pie
        }
    }

    private var notaPrellenado: some View {
        Text("Prellenado desde tu formulario anterior — revísalo")
            .font(.etiqueta)
            .foregroundStyle(Paleta.cieloTinta)
    }

    @ViewBuilder private var pie: some View {
        ForEach(Array(sesion.comentarios(de: componente.id, fila: idFila).enumerated()), id: \.offset) { _, comentario in
            Label(comentario.comment, systemImage: "text.bubble")
                .font(.etiqueta)
                .foregroundStyle(Paleta.mantequillaTinta)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.mantequilla, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
                .accessibilityLabel("Comentario de tu oficina: \(comentario.comment)")
        }
        if let error {
            Label(error, systemImage: "exclamationmark.circle")
                .font(.etiqueta)
                .foregroundStyle(Paleta.rojo)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Diseño

    @ViewBuilder private var encabezado: some View {
        let alineacion = TextoEnriquecidoFormulario.alineacion(componente.style?.align)
        if let documento = componente.enriquecido("text") {
            TextoEnriquecidoFormulario(documento: documento, fuente: .cuerpoFuerte, color: Paleta.tinta)
        } else {
            Text(componente.texto("text") ?? componente.label ?? "")
                .font(componente.entero("level", 2) == 3 ? .cuerpoFuerte : .tituloHoja)
                .foregroundStyle(Paleta.tinta)
                .multilineTextAlignment(alineacion.texto)
                .frame(maxWidth: .infinity, alignment: alineacion.marco)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var parrafo: some View {
        let alineacion = TextoEnriquecidoFormulario.alineacion(componente.style?.align)
        if let documento = componente.enriquecido("text") {
            TextoEnriquecidoFormulario(documento: documento)
        } else {
            Text(componente.texto("text") ?? "")
                .font(.detalle)
                .foregroundStyle(Paleta.sub)
                .multilineTextAlignment(alineacion.texto)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alineacion.marco)
        }
    }

    private var llamada: some View {
        let tono: TonoSolicitud
        let simbolo: String
        switch componente.texto("tone") ?? "info" {
        case "warning": (tono, simbolo) = (.aviso, "exclamationmark.triangle")
        case "danger": (tono, simbolo) = (.peligro, "exclamationmark.octagon")
        case "success": (tono, simbolo) = (.exito, "checkmark.circle")
        default: (tono, simbolo) = (.info, "info.circle")
        }
        return FranjaFormulario(simbolo: simbolo, tono: tono) {
            Text(componente.texto("title") ?? componente.label ?? "Información")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.tinta)
            if let documento = componente.enriquecido("text") {
                TextoEnriquecidoFormulario(documento: documento)
            } else if let texto = componente.texto("text"), !texto.isEmpty {
                Text(texto).font(.detalle).foregroundStyle(Paleta.sub).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Cumplimiento

    private var consentimiento: some View {
        let esAceptacion = (componente.texto("mode") ?? "noticeOnly") == "acceptance"
        let version = componente.entero("noticeVersionNumber", 1)
        let aceptado = sesion.aceptadoEl(componente.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text(componente.label.flatMap { $0.isEmpty ? nil : $0 } ?? "Aviso de consentimiento")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.tinta)
            Text(componente.texto("acceptanceText") ?? "Revisa este aviso antes de continuar.")
                .font(.detalle)
                .foregroundStyle(Paleta.sub)
                .fixedSize(horizontal: false, vertical: true)
            Text("Aviso \(componente.texto("noticeKey") ?? "aviso") · versión \(version)")
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
            if esAceptacion, let aceptado {
                Label("Aceptado el \(FechasSolicitudes.media(aceptado) ?? "")", systemImage: "checkmark.circle.fill")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.verde)
            } else if esAceptacion {
                BotonPrimario(componente.booleano("blocking", false) ? "Revisar y aceptar" : "Revisar consentimiento",
                              variante: .suave, tamano: .pequeno) {
                    sesion.mostrarConsentimiento(componente.id)
                }
                .disabled(sesion.soloLectura)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.cielo.opacity(0.5), in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
    }

    /// El portal no firma: la firma ocurre en el enlace seguro que la oficina manda por correo.
    private var firma: some View {
        HStack(alignment: .top, spacing: 12) {
            Mosaico(simbolo: "signature", tono: .menta, lado: Medidas.ladoMosaicoAjuste)
            VStack(alignment: .leading, spacing: 4) {
                Text(componente.label.flatMap { $0.isEmpty ? nil : $0 } ?? "Firma electrónica")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.tinta)
                Text("Firmarás este documento desde un enlace seguro que te enviaremos por correo.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .fixedSize(horizontal: false, vertical: true)
                if let documento = componente.enriquecido("instructions") {
                    TextoEnriquecidoFormulario(documento: documento)
                } else if let texto = componente.texto("instructions"), !texto.isEmpty {
                    Text(texto).font(.detalle).foregroundStyle(Paleta.sub).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
    }

    // MARK: Texto y números

    private var esNumerico: Bool { componente.type == "number" || componente.type == "currency" }
    private var admiteNegativos: Bool {
        componente.type == "currency" ? componente.booleano("allowNegative", false) : (componente.numero("min") ?? -1) < 0
    }

    private var campoDeTexto: some View {
        HStack(spacing: 8) {
            if componente.type == "currency" {
                Text(componente.texto("currency") ?? "USD").font(.detalleFuerte).foregroundStyle(Paleta.apagado)
            }
            TextField("", text: esNumerico ? numero : texto)
                .focused($enfocado)
                .keyboardType(teclado)
                .textContentType(tipoDeContenido)
                .textInputAutocapitalization(componente.type == "text" ? .sentences : .never)
                .autocorrectionDisabled(componente.type != "text")
                .submitLabel(.done)
                .disabled(bloqueado)
                .accessibilityLabel(componente.label ?? "")
            if let unidad = componente.texto("unitLabel"), !unidad.isEmpty {
                Text(unidad).font(.detalle).foregroundStyle(Paleta.apagado)
            }
        }
        .entradaFormulario(conError: error != nil)
    }

    /// Los números viajan como texto con punto decimal (`"1250.50"`).
    private var numero: Binding<String> {
        Binding(get: { valor?.fTexto ?? "" }, set: { nuevo in
            let limpio = nuevo.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." || $0 == "-" }
            if limpio != (valor?.fTexto ?? "") { cambiar(.texto(limpio)) }
        })
    }

    private var teclado: UIKeyboardType {
        switch componente.type {
        case "email": return .emailAddress
        case "phone": return .phonePad
        case "number": return admiteNegativos ? .numbersAndPunctuation : (componente.entero("decimals", 0) > 0 ? .decimalPad : .numberPad)
        case "currency": return admiteNegativos ? .numbersAndPunctuation : .decimalPad
        default: return .default
        }
    }

    private var tipoDeContenido: UITextContentType? {
        switch componente.type {
        case "email": return .emailAddress
        case "phone": return .telephoneNumber
        default: return nil
        }
    }

    private var areaDeTexto: some View {
        TextField("", text: texto, axis: .vertical)
            .lineLimit(4...10)
            .focused($enfocado)
            .disabled(bloqueado)
            .padding(.vertical, 12)
            .entradaFormulario(conError: error != nil, altoMinimo: 110)
            .accessibilityLabel(componente.label ?? "")
    }

    // MARK: Opciones

    private var selector: some View {
        let opciones = componente.opciones
        let elegida = opciones.first { $0.value == valor?.fTexto }
        return Menu {
            ForEach(opciones) { opcion in
                Button {
                    cambiar(.texto(opcion.value))
                    sesion.guardarPronto()
                } label: {
                    if opcion.value == elegida?.value { Label(opcion.label, systemImage: "checkmark") } else { Text(opcion.label) }
                }
            }
            if elegida != nil, !requerido {
                Button("Quitar selección", role: .destructive) {
                    cambiar(.texto(""))
                    sesion.guardarPronto()
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(elegida?.label ?? componente.texto("placeholder") ?? "Elige una opción")
                    .foregroundStyle(elegida == nil ? Paleta.apagado : Paleta.tinta)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Paleta.apagado)
                    .accessibilityHidden(true)
            }
            .entradaFormulario(conError: error != nil)
        }
        .disabled(bloqueado)
    }

    private func filaDeOpcion(_ texto: String, simbolo: String, marcada: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: simbolo)
                    .font(.system(size: 20))
                    .foregroundStyle(marcada ? Paleta.primario : Paleta.flecha)
                    .accessibilityHidden(true)
                Text(texto)
                    .font(.cuerpo)
                    .foregroundStyle(Paleta.tinta)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(bloqueado)
        .accessibilityAddTraits(marcada ? .isSelected : [])
    }

    private var opcionesUnicas: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(componente.opciones) { opcion in
                let marcada = valor?.fTexto == opcion.value
                filaDeOpcion(opcion.label, simbolo: marcada ? "largecircle.fill.circle" : "circle", marcada: marcada) {
                    cambiar(.texto(opcion.value))
                    sesion.guardarPronto()
                }
            }
        }
    }

    private var opcionesMultiples: some View {
        let elegidas = (valor?.fLista ?? []).compactMap(\.fTexto)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(componente.opciones) { opcion in
                let marcada = elegidas.contains(opcion.value)
                filaDeOpcion(opcion.label, simbolo: marcada ? "checkmark.square.fill" : "square", marcada: marcada) {
                    let nuevas = marcada ? elegidas.filter { $0 != opcion.value } : elegidas + [opcion.value]
                    cambiar(.lista(nuevas.map { .texto($0) }))
                    sesion.guardarPronto()
                }
            }
        }
    }

    private var siNo: some View {
        HStack(spacing: Medidas.separacionCorta) {
            botonSiNo(componente.texto("yesLabel") ?? "Sí", valor: true)
            botonSiNo(componente.texto("noLabel") ?? "No", valor: false)
        }
    }

    private func botonSiNo(_ titulo: String, valor esperado: Bool) -> some View {
        let marcado = valor?.fBool == esperado
        return Button {
            cambiar(.booleano(esperado))
            sesion.guardarPronto()
        } label: {
            Text(titulo)
                .font(.pildora)
                .foregroundStyle(marcado ? Color.white : Paleta.tinta)
                .frame(maxWidth: .infinity, minHeight: Medidas.altoChip + 6)
                .background(marcado ? Paleta.primario : Paleta.azulNeutro, in: Capsule())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(bloqueado)
        .accessibilityAddTraits(marcado ? .isSelected : [])
    }

    private var casilla: some View {
        let marcada = valor?.fBool == true
        return VStack(alignment: .leading, spacing: 8) {
            filaDeOpcion((componente.texto("text") ?? componente.label ?? "Confirmar") + (requerido ? " *" : ""),
                         simbolo: marcada ? "checkmark.square.fill" : "square", marcada: marcada) {
                cambiar(.booleano(!marcada))
                sesion.guardarPronto()
            }
            if let ayuda = componente.help { TextoEnriquecidoFormulario(documento: ayuda, fuente: .etiqueta, color: Paleta.apagado) }
            pie
        }
    }

    // MARK: Archivos

    private var archivos: some View {
        let adjuntos = sesion.adjuntos(de: componente.id, fila: idFila)
        let maximo = componente.entero("maxFiles", 5)
        return VStack(alignment: .leading, spacing: 8) {
            if !bloqueado {
                Button { alPedirArchivos(componente, idFila) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.up.doc").font(.system(size: 20)).foregroundStyle(Paleta.primario)
                        Text("Agregar archivos").font(.pildora).foregroundStyle(Paleta.tinta)
                        Text(componente.texto("instructions") ?? "Hasta \(maximo) \(maximo == 1 ? "archivo" : "archivos")")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.apagado)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous)
                            .strokeBorder(error != nil ? Paleta.rojo : Paleta.flecha, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel("Agregar archivos para \(componente.label ?? "esta pregunta")")
            }
            ForEach(adjuntos) { adjunto in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "doc.text").foregroundStyle(Paleta.apagado).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(adjunto.displayName).font(.detalleFuerte).foregroundStyle(Paleta.tinta).lineLimit(2)
                        Text(sesion.textoDeEstado(adjunto))
                            .font(.etiqueta)
                            .foregroundStyle(adjunto.status == .rejected ? Paleta.rosaTinta : Paleta.apagado)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !bloqueado {
                        Button("Quitar") { Task { await sesion.quitar(adjunto) } }
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.rojo)
                            .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                            .accessibilityLabel("Quitar \(adjunto.displayName)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
            }
        }
    }
}

// MARK: - Fecha

/// Fecha civil (`YYYY-MM-DD`). El día se elige y se guarda en UTC para que no se corra con la zona del teléfono.
private struct CampoFechaFormulario: View {
    let valor: String?
    let minimo: String?
    let maximo: String?
    let hoy: String
    let bloqueado: Bool
    let conError: Bool
    let alCambiar: (String) -> Void

    private static let utc = TimeZone(identifier: "UTC") ?? .gmt
    private static var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = utc
        return calendario
    }

    private var rango: ClosedRange<Date> {
        let desde = minimo.flatMap(FechasSolicitudes.fecha(deClave:)) ?? FechasSolicitudes.fecha(deClave: "1900-01-01") ?? .distantPast
        let hasta = maximo.flatMap(FechasSolicitudes.fecha(deClave:)) ?? FechasSolicitudes.fecha(deClave: "2100-12-31") ?? .distantFuture
        return desde <= hasta ? desde...hasta : desde...desde
    }

    var body: some View {
        if let actual = valor.flatMap({ $0.isEmpty ? nil : FechasSolicitudes.fecha(deClave: $0) }) {
            HStack(spacing: 8) {
                Image(systemName: "calendar").foregroundStyle(Paleta.apagado).accessibilityHidden(true)
                DatePicker("Fecha", selection: Binding(get: { actual }, set: { alCambiar(FechasSolicitudes.clave($0)) }),
                           in: rango, displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, Self.utc)
                    .environment(\.calendar, Self.calendario)
                    .disabled(bloqueado)
                Spacer(minLength: 8)
                if !bloqueado {
                    Button("Quitar") { alCambiar("") }
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                        .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                        .accessibilityLabel("Quitar la fecha")
                }
            }
            .entradaFormulario(conError: conError)
        } else {
            Button {
                // Empieza en hoy (día de la oficina), dentro del rango permitido
                let inicial = min(max(FechasSolicitudes.fecha(deClave: hoy) ?? .now, rango.lowerBound), rango.upperBound)
                alCambiar(FechasSolicitudes.clave(inicial))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").accessibilityHidden(true)
                    Text("Elegir fecha")
                    Spacer()
                }
                .foregroundStyle(Paleta.apagado)
                .entradaFormulario(conError: conError)
            }
            .buttonStyle(EstiloPresionable())
            .disabled(bloqueado)
        }
    }
}

// MARK: - Dirección

/// Dirección de EE. UU.: `{ line1, line2, city, state, postalCode, country: "US" }`.
private struct CampoDireccionFormulario: View {
    let valor: ValorJSON?
    let bloqueado: Bool
    let alCambiar: (ValorJSON) -> Void
    let alPerderFoco: () -> Void

    @FocusState private var foco: String?

    private func parte(_ nombre: String) -> Binding<String> {
        Binding(get: { valor?[nombre]?.fTexto ?? "" }, set: { nuevo in
            guard nuevo != (valor?[nombre]?.fTexto ?? "") else { return }
            var objeto = valor?.fObjeto ?? [:]
            objeto["country"] = .texto("US")
            objeto[nombre] = .texto(nombre == "state" ? String(nuevo.uppercased().prefix(2)) : nuevo)
            alCambiar(.objeto(objeto))
        })
    }

    private func linea(_ titulo: String, _ nombre: String, contenido: UITextContentType, teclado: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.etiqueta).foregroundStyle(Paleta.apagado)
            TextField("", text: parte(nombre))
                .focused($foco, equals: nombre)
                .textContentType(contenido)
                .keyboardType(teclado)
                .textInputAutocapitalization(nombre == "state" ? .characters : .words)
                .autocorrectionDisabled()
                .disabled(bloqueado)
                .entradaFormulario(altoMinimo: 48)
                .accessibilityLabel(titulo)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            linea("Calle y número", "line1", contenido: .streetAddressLine1)
            linea("Apartamento, suite, etc.", "line2", contenido: .streetAddressLine2)
            linea("Ciudad", "city", contenido: .addressCity)
            HStack(alignment: .top, spacing: 10) {
                linea("Estado", "state", contenido: .addressState)
                linea("Código postal", "postalCode", contenido: .postalCode, teclado: .numbersAndPunctuation)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("País").font(.etiqueta).foregroundStyle(Paleta.apagado)
                Text("Estados Unidos").foregroundStyle(Paleta.apagado).entradaFormulario(altoMinimo: 48)
            }
            .accessibilityElement(children: .combine)
        }
        .onChange(of: foco) { _, _ in alPerderFoco() }
    }
}

// MARK: - Identificación fiscal

/// SSN / ITIN / EIN: se escribe una vez, se protege en el servidor y la app solo conserva los últimos 4 dígitos.
private struct CampoIdentificacionFormulario: View {
    let sesion: SesionFormulario
    let componente: ComponenteFormulario
    let idFila: String?
    let valor: ValorJSON?
    let bloqueado: Bool

    @State private var reemplazando = false
    @State private var mostrando = false
    @State private var entrada = ""
    @State private var tipoElegido: String?
    @State private var protegiendo = false
    @FocusState private var enfocado: Bool

    private var tipos: [String] { MotorFormulario.tiposDeIdentificador(componente) }
    private var tipo: String { tipoElegido.flatMap { tipos.contains($0) ? $0 : nil } ?? tipos.first ?? "ssn" }
    private var enmascarado: String? {
        guard let ultimos = valor?["last4"]?.fTexto, let guardado = valor?["kind"]?.fTexto else { return nil }
        return MotorFormulario.identificadorEnmascarado(ultimos4: ultimos, tipo: guardado)
    }
    private func etiqueta(_ tipo: String) -> String { tipo.uppercased() }

    var body: some View {
        if let enmascarado, !reemplazando {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(Paleta.verde).accessibilityHidden(true)
                Text(enmascarado).monospacedDigit().accessibilityLabel("Termina en \(valor?["last4"]?.fTexto ?? "")")
                Spacer(minLength: 8)
                if !bloqueado {
                    Button("Reemplazar") { reemplazando = true }
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.primario)
                        .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                }
            }
            .entradaFormulario()
        } else {
            captura
        }
    }

    private var captura: some View {
        VStack(alignment: .leading, spacing: 8) {
            if tipos.count > 1 {
                Picker("Tipo de identificación fiscal", selection: Binding(get: { tipo }, set: { tipoElegido = $0 })) {
                    ForEach(tipos, id: \.self) { Text(etiqueta($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(bloqueado)
            }
            HStack(spacing: 8) {
                Group {
                    if mostrando {
                        TextField("9 dígitos", text: $entrada)
                    } else {
                        SecureField("9 dígitos", text: $entrada)
                    }
                }
                .focused($enfocado)
                .keyboardType(.numbersAndPunctuation)
                .textContentType(.oneTimeCode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(bloqueado || protegiendo)
                .accessibilityLabel("\(componente.label ?? "Identificación fiscal"), \(etiqueta(tipo))")
                if !bloqueado {
                    Button(mostrando ? "Ocultar" : "Mostrar") { mostrando.toggle() }
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.primario)
                        .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                }
            }
            .entradaFormulario()
            // El formato no puede vivir solo en el marcador: desaparece al escribir
            Text("\(etiqueta(tipo)): 9 dígitos. Los guiones son opcionales.").font(.etiqueta).foregroundStyle(Paleta.apagado)
            if !bloqueado {
                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Proteger identificación", simbolo: "lock", tamano: .pequeno, cargando: protegiendo) { proteger() }
                        .disabled(entrada.isEmpty)
                    if let enmascarado {
                        BotonPrimario("Conservar \(enmascarado)", variante: .suave, tamano: .pequeno) {
                            entrada = ""
                            mostrando = false
                            reemplazando = false
                        }
                    }
                }
            }
        }
    }

    private func proteger() {
        let escrito = entrada
        guard !escrito.isEmpty, !protegiendo else { return }
        // El valor en claro sale del campo antes de viajar
        entrada = ""
        mostrando = false
        enfocado = false
        protegiendo = true
        Task {
            let listo = await sesion.asegurarIdentificador(escrito, tipo: tipo, idComponente: componente.id, fila: idFila)
            protegiendo = false
            if listo { reemplazando = false }
        }
    }
}
