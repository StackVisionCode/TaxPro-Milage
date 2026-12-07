import Foundation

// Motor de formularios: visibilidad, condiciones y validación de respuestas.
// Espejo de `shared/data-collection/engine` (`visibility.ts`, `conditions.ts`, `answers-validator.ts`, `formats.ts`).
// El servidor vuelve a validar siempre; esto solo adelanta los errores a la pantalla.

/// Dónde vive un componente dentro de la definición (`definition-index.ts`).
struct ContextoComponenteFormulario {
    let componente: ComponenteFormulario
    let seccion: SeccionFormulario
    /// Sección repetidora a la que pertenece, o nil.
    let idRepetidor: String?
}

struct IndiceFormulario {
    private(set) var componentes: [String: ContextoComponenteFormulario] = [:]
    private(set) var secciones: [String: SeccionFormulario] = [:]

    init(_ definicion: DefinicionFormulario) {
        for pagina in definicion.pages {
            for seccion in pagina.sections {
                if secciones[seccion.id] == nil { secciones[seccion.id] = seccion }
                for componente in seccion.components where componentes[componente.id] == nil {
                    componentes[componente.id] = ContextoComponenteFormulario(
                        componente: componente, seccion: seccion, idRepetidor: seccion.repeat == nil ? nil : seccion.id)
                }
            }
        }
    }
}

/// `VisibilityMap`: qué páginas, secciones y componentes se ven con las respuestas actuales.
struct VisibilidadFormulario {
    private var visibles: Set<String> = []
    private var filas: [String: Bool] = [:]
    private var conteos: [String: Int] = [:]

    func esVisible(_ id: String) -> Bool { visibles.contains(id) }
    func esVisible(_ idComponente: String, fila: String) -> Bool { filas["\(idComponente)\u{0}\(fila)"] == true }
    func conteoFilas(_ idSeccion: String, _ respuestas: RespuestasFormulario) -> Int {
        guard esVisible(idSeccion) else { return 0 }
        return conteos[idSeccion] ?? MotorFormulario.filas(respuestas, seccion: idSeccion).count
    }

    fileprivate mutating func marcar(_ id: String) { visibles.insert(id) }
    fileprivate mutating func fijar(_ idComponente: String, fila: String, visible: Bool) { filas["\(idComponente)\u{0}\(fila)"] = visible }
    fileprivate mutating func fijarConteo(_ idSeccion: String, _ conteo: Int) { conteos[idSeccion] = conteo }
}

enum MotorFormulario {
    /// `DEFAULT_DATA_COLLECTION_LIMITS`.
    static let maxFilasRepetidor = 50
    static let maxArchivosPorCampo = 20

    // MARK: Visibilidad

    static func visibilidad(_ definicion: DefinicionFormulario, _ respuestas: RespuestasFormulario) -> VisibilidadFormulario {
        let indice = IndiceFormulario(definicion)
        var mapa = VisibilidadFormulario()
        for pagina in definicion.pages {
            guard cumple(pagina.visibleWhen, respuestas, indice, mapa) else { continue }
            mapa.marcar(pagina.id)
            for seccion in pagina.sections {
                guard cumple(seccion.visibleWhen, respuestas, indice, mapa) else { continue }
                mapa.marcar(seccion.id)
                guard let repeticion = seccion.repeat else {
                    for componente in seccion.components where cumple(componente.visibleWhen, respuestas, indice, mapa) {
                        mapa.marcar(componente.id)
                    }
                    continue
                }
                let todas = filas(respuestas, seccion: seccion.id)
                mapa.fijarConteo(seccion.id, todas.count)
                for fila in todas.prefix(min(repeticion.maxRows, maxFilasRepetidor)) {
                    for componente in seccion.components {
                        let visible = cumple(componente.visibleWhen, respuestas, indice, mapa, fila: fila)
                        mapa.fijar(componente.id, fila: fila.rowId, visible: visible)
                        if visible { mapa.marcar(componente.id) }
                    }
                }
            }
        }
        return mapa
    }

    /// `readRows`.
    static func filas(_ respuestas: RespuestasFormulario, seccion: String) -> [FilaRepetidor] {
        guard let lista = respuestas.values[seccion]?["rows"]?.fLista else { return [] }
        return lista.compactMap { fila in
            guard fila.fObjeto != nil else { return nil }
            return FilaRepetidor(rowId: fila["rowId"]?.fTexto ?? "", values: fila["values"]?.fObjeto ?? [:])
        }
    }

    /// `createRowId`: `rw_` + 10 caracteres [a-z0-9].
    static func nuevoIdDeFila() -> String {
        let alfabeto = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var generador = SystemRandomNumberGenerator()
        return "rw_" + String((0..<10).map { _ in alfabeto[Int.random(in: 0..<alfabeto.count, using: &generador)] })
    }

    /// `isComponentRequired`.
    static func esRequerido(_ componente: ComponenteFormulario, _ definicion: DefinicionFormulario, _ respuestas: RespuestasFormulario,
                            _ visibilidad: VisibilidadFormulario, fila: FilaRepetidor? = nil) -> Bool {
        if componente.required == true { return true }
        guard let condicion = componente.requiredWhen else { return false }
        return cumple(condicion, respuestas, IndiceFormulario(definicion), visibilidad, fila: fila)
    }

    // MARK: Condiciones

    /// `evaluateCondition`.
    static func cumple(_ condicion: CondicionFormulario?, _ respuestas: RespuestasFormulario, _ indice: IndiceFormulario,
                       _ visibilidad: VisibilidadFormulario, fila: FilaRepetidor? = nil) -> Bool {
        guard let condicion else { return true }
        if let todas = condicion.all { return todas.allSatisfy { cumple($0, respuestas, indice, visibilidad, fila: fila) } }
        if let alguna = condicion.any { return alguna.contains { cumple($0, respuestas, indice, visibilidad, fila: fila) } }
        if let negada = condicion.not { return !cumple(negada, respuestas, indice, visibilidad, fila: fila) }
        if let seccion = condicion.rows {
            let conteo = visibilidad.conteoFilas(seccion, respuestas)
            guard let numero = condicion.value?.fNumero, numero.rounded() == numero else { return false }
            switch condicion.op {
            case "countGte": return conteo >= Int(numero)
            case "countLte": return conteo <= Int(numero)
            case "countEquals": return conteo == Int(numero)
            default: return false
            }
        }
        guard let campo = condicion.field, let destino = indice.componentes[campo] else { return false }
        let tipo = destino.componente.type
        let visible = destino.idRepetidor == nil
            ? visibilidad.esVisible(campo)
            : (fila.map { visibilidad.esVisible(campo, fila: $0.rowId) } ?? false)
        let valor: ValorJSON? = visible ? (destino.idRepetidor == nil ? respuestas.values[campo] : fila?.values[campo]) : nil
        let respondido = estaRespondido(valor, tipo: tipo)
        switch condicion.op {
        case "isAnswered": return respondido
        case "isNotAnswered": return !respondido
        case "isTrue": return respondido && valor?.fBool == true
        case "isFalse": return respondido && valor?.fBool == false
        default: break
        }
        guard respondido else { return false }
        let comparado = comparar(valor, condicion.value, tipo: tipo)
        switch condicion.op {
        case "equals": return comparado == 0
        case "notEquals": return comparado != nil && comparado != 0
        case "gt": return (comparado ?? 0) > 0
        case "gte": return comparado != nil && comparado! >= 0
        case "lt": return (comparado ?? 0) < 0
        case "lte": return comparado != nil && comparado! <= 0
        case "in":
            return (condicion.value?.fLista ?? []).contains { comparar(valor, $0, tipo: tipo) == 0 }
        case "notIn":
            guard let candidatos = condicion.value?.fLista else { return false }
            return candidatos.allSatisfy { candidato in
                let resultado = comparar(valor, candidato, tipo: tipo)
                return resultado != nil && resultado != 0
            }
        case "contains": return contiene(valor, condicion.value) == true
        case "notContains": return contiene(valor, condicion.value) == false
        default: return false
        }
    }

    /// `isAnswered`.
    static func estaRespondido(_ valor: ValorJSON?, tipo: String) -> Bool {
        guard let valor, !valor.fEsNulo else { return false }
        switch tipo {
        case "text", "textarea", "number", "currency", "date", "email", "phone", "select", "radio":
            return !(valor.fTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case "checkboxGroup", "file": return !(valor.fLista ?? []).isEmpty
        case "yesNo", "checkbox": return valor.fBool != nil
        case "address", "taxId": return valor.fObjeto != nil
        default: return false
        }
    }

    private static func comparar(_ izquierda: ValorJSON?, _ derecha: ValorJSON?, tipo: String) -> Int? {
        if tipo == "number" || tipo == "currency" {
            guard let numero = numeroPlano(izquierda?.fTexto), let otro = derecha?.fNumero, otro.isFinite else { return nil }
            return numero == otro ? 0 : (numero > otro ? 1 : -1)
        }
        if tipo == "date" {
            guard let a = izquierda?.fTexto, let b = derecha?.fTexto, esFechaISO(a), esFechaISO(b) else { return nil }
            return ordinal(a, b)
        }
        if let a = izquierda?.fTexto, let b = derecha?.fTexto {
            return tipo == "email" ? ordinal(a.uppercased(), b.uppercased()) : ordinal(a, b)
        }
        if let a = izquierda?.fBool, let b = derecha?.fBool { return a == b ? 0 : 1 }
        return nil
    }

    /// Comparación por unidades UTF-16, como `StringComparison.Ordinal` de .NET.
    private static func ordinal(_ a: String, _ b: String) -> Int {
        let ua = Array(a.utf16), ub = Array(b.utf16)
        if ua == ub { return 0 }
        return ua.lexicographicallyPrecedes(ub) ? -1 : 1
    }

    private static func contiene(_ valor: ValorJSON?, _ esperado: ValorJSON?) -> Bool? {
        guard let lista = valor?.fLista, let texto = esperado?.fTexto else { return nil }
        let textos = lista.compactMap(\.fTexto)
        guard textos.count == lista.count else { return nil }
        return textos.contains(texto)
    }

    // MARK: Validación

    /// `validateAnswers` en modo `submit`. Con `pagina` solo revisa esa página (botón Continuar del asistente).
    /// `zona`: zona de la oficina, para el "hoy" de los límites de fecha; sin ella, el día UTC.
    static func validar(_ definicion: DefinicionFormulario, _ respuestas: RespuestasFormulario, pagina: String? = nil,
                        zona: String? = nil, ahora: Date = .now) -> [IncidenciaFormulario] {
        let visibilidad = Self.visibilidad(definicion, respuestas)
        let indice = IndiceFormulario(definicion)
        let hoy = FechasSolicitudes.claveDeHoy(zona: zona ?? "UTC", ahora: ahora)
        var incidencias: [IncidenciaFormulario] = []
        for hoja in definicion.pages where pagina == nil || hoja.id == pagina {
            guard visibilidad.esVisible(hoja.id) else { continue }
            for seccion in hoja.sections where visibilidad.esVisible(seccion.id) {
                guard let repeticion = seccion.repeat else {
                    for componente in seccion.components where componente.esEntrada && visibilidad.esVisible(componente.id) {
                        validar(componente, respuestas.values[componente.id], ruta: "/values/\(componente.id)", respuestas, indice,
                                visibilidad, fila: nil, hoy: hoy, &incidencias)
                    }
                    continue
                }
                guard let crudo = respuestas.values[seccion.id], !crudo.fEsNulo else {
                    if repeticion.minRows > 0 { incidencias.append(.init(code: "answer.rows_below_min", path: "/values/\(seccion.id)")) }
                    continue
                }
                guard crudo["rows"]?.fLista != nil else {
                    incidencias.append(.init(code: "answer.type_mismatch", path: "/values/\(seccion.id)"))
                    continue
                }
                let todas = filas(respuestas, seccion: seccion.id)
                let maximo = min(repeticion.maxRows, maxFilasRepetidor)
                if todas.count > maximo { incidencias.append(.init(code: "answer.rows_above_max", path: "/values/\(seccion.id)/rows")) }
                if todas.count < repeticion.minRows { incidencias.append(.init(code: "answer.rows_below_min", path: "/values/\(seccion.id)/rows")) }
                for (posicion, fila) in todas.prefix(maximo).enumerated() {
                    for componente in seccion.components
                    where componente.esEntrada && visibilidad.esVisible(componente.id, fila: fila.rowId) {
                        validar(componente, fila.values[componente.id],
                                ruta: "/values/\(seccion.id)/rows/\(posicion)/values/\(componente.id)", respuestas, indice,
                                visibilidad, fila: fila, hoy: hoy, &incidencias)
                    }
                }
            }
        }
        return incidencias
    }

    private static func formaCompatible(_ tipo: String, _ valor: ValorJSON) -> Bool {
        switch tipo {
        case "text", "textarea", "number", "currency", "date", "email", "phone", "select", "radio": return valor.fTexto != nil
        case "checkboxGroup", "file": return valor.fLista != nil
        case "yesNo", "checkbox": return valor.fBool != nil
        case "address", "taxId": return valor.fObjeto != nil
        default: return false
        }
    }

    private static func validar(_ componente: ComponenteFormulario, _ valor: ValorJSON?, ruta: String,
                                _ respuestas: RespuestasFormulario, _ indice: IndiceFormulario,
                                _ visibilidad: VisibilidadFormulario, fila: FilaRepetidor?, hoy: String,
                                _ incidencias: inout [IncidenciaFormulario]) {
        let idFila = fila?.rowId
        func incidencia(_ codigo: String, _ sufijo: String = "") {
            incidencias.append(.init(code: codigo, path: ruta + sufijo, componentId: componente.id, rowId: idFila))
        }
        if let valor, !valor.fEsNulo, !formaCompatible(componente.type, valor) { return incidencia("answer.type_mismatch") }
        let respondido = estaRespondido(valor, tipo: componente.type)
        let requerido = componente.required == true
            || (componente.requiredWhen != nil && cumple(componente.requiredWhen, respuestas, indice, visibilidad, fila: fila))
        if requerido && !respondido { return incidencia("answer.required") }
        guard respondido, let valor else { return }

        switch componente.type {
        case "text", "textarea":
            let multilinea = componente.type == "textarea"
            let texto = (valor.fTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let maximo = componente.entero("maxLength", multilinea ? 2_000 : 200)
            let minimo = multilinea ? 0 : componente.entero("minLength", 0)
            let largo = texto.utf16.count
            if largo < minimo { incidencia("answer.too_short") }
            if largo > maximo { incidencia("answer.too_long") }
            if texto.unicodeScalars.contains(where: { $0.value < 32 && (!multilinea || !["\r", "\n", "\t"].contains($0)) }) {
                incidencia("answer.type_mismatch")
            }
            if pareceIdentificadorFiscal(texto) { incidencia("answer.looks_like_tax_identifier") }
            if pareceNumeroDeTarjeta(texto) { incidencia("answer.looks_like_card_number") }
        case "number", "currency":
            let moneda = componente.type == "currency"
            let texto = valor.fTexto ?? ""
            let patron = moneda ? #"^-?[0-9]{1,13}(\.[0-9]{1,2})?$"# : #"^-?[0-9]{1,15}(\.[0-9]{1,6})?$"#
            guard coincide(texto, patron), let numero = numeroPlano(texto) else { return incidencia("answer.type_mismatch") }
            let decimales = texto.firstIndex(of: ".").map { texto.distance(from: $0, to: texto.endIndex) - 1 } ?? 0
            if decimales > (moneda ? 2 : componente.entero("decimals", 0)) { incidencia("answer.too_many_decimals") }
            let minimo = componente.numero("min") ?? (moneda ? 0 : nil)
            let maximo = componente.numero("max")
            if moneda, numero < 0, !componente.booleano("allowNegative", false) { incidencia("answer.out_of_range") }
            if (minimo.map { numero < $0 } ?? false) || (maximo.map { numero > $0 } ?? false) { incidencia("answer.out_of_range") }
        case "date":
            guard let texto = valor.fTexto, esFechaISO(texto) else { return incidencia("answer.invalid_date") }
            let minimo = limiteDeFecha(componente, "min", hoy: hoy), maximo = limiteDeFecha(componente, "max", hoy: hoy)
            if (minimo.map { texto < $0 } ?? false) || (maximo.map { texto > $0 } ?? false) { incidencia("answer.out_of_range") }
        case "email":
            if !esCorreoValido((valor.fTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                incidencia("answer.invalid_email")
            }
        case "phone":
            if !esTelefonoValido(valor.fTexto ?? "") { incidencia("answer.invalid_phone") }
        case "select", "radio":
            if !componente.valoresDeOpciones.contains(valor.fTexto ?? "") { incidencia("answer.invalid_option") }
        case "checkboxGroup":
            let lista = valor.fLista ?? []
            let elegidos = lista.compactMap(\.fTexto)
            guard elegidos.count == lista.count else { return incidencia("answer.type_mismatch") }
            let permitidos = componente.valoresDeOpciones
            if Set(elegidos).count != elegidos.count || elegidos.contains(where: { !permitidos.contains($0) }) {
                incidencia("answer.invalid_option")
            }
            let minimo = componente.entero("minSelected", 0), maximo = componente.entero("maxSelected", permitidos.count)
            if elegidos.count < minimo || elegidos.count > maximo { incidencia("answer.selection_count") }
        case "yesNo":
            break
        case "checkbox":
            if requerido, valor.fBool != true { incidencia("answer.must_be_checked") }
        case "file":
            let lista = valor.fLista ?? []
            if lista.count > min(componente.entero("maxFiles", 5), maxArchivosPorCampo) { incidencia("answer.too_many_files") }
        case "address":
            let objeto = valor.fObjeto ?? [:]
            func parte(_ nombre: String) -> String? { objeto[nombre]?.fTexto?.trimmingCharacters(in: .whitespacesAndNewlines) }
            let linea1 = parte("line1"), linea2 = parte("line2"), ciudad = parte("city")
            let estado = parte("state"), postal = parte("postalCode"), pais = parte("country")
            if (linea1 ?? "").isEmpty || (ciudad ?? "").isEmpty || (estado ?? "").isEmpty || (postal ?? "").isEmpty {
                incidencia("answer.required")
            }
            if (linea1?.count ?? 0) > 100 || (linea2?.count ?? 0) > 100 || (ciudad?.count ?? 0) > 60 { incidencia("answer.too_long") }
            if let estado, !estado.isEmpty, !estadosDeEEUU.contains(estado) { incidencia("answer.invalid_state", "/state") }
            if let postal, !postal.isEmpty, !esCodigoPostalValido(postal) { incidencia("answer.invalid_postal_code", "/postalCode") }
            if let pais, pais != "US" { incidencia("answer.type_mismatch", "/country") }
        case "taxId":
            let objeto = valor.fObjeto ?? [:]
            let valido = objeto["sensitiveRef"]?.fTexto != nil
                && coincide(objeto["last4"]?.fTexto ?? "", "^[0-9]{4}$")
                && tiposDeIdentificador(componente).contains(objeto["kind"]?.fTexto ?? "")
            if !valido { incidencia("answer.sensitive_invalid") }
        default:
            incidencia("answer.type_mismatch")
        }
    }

    /// Tipos de identificación fiscal que admite un campo `taxId` (por defecto SSN e ITIN).
    static func tiposDeIdentificador(_ componente: ComponenteFormulario) -> [String] {
        let configurados = (componente.props?["kinds"]?.fLista ?? []).compactMap(\.fTexto)
            .filter { ["ssn", "itin", "ein"].contains($0) }
        return configurados.isEmpty ? ["ssn", "itin"] : configurados
    }

    /// Límite `min` / `max` de un campo de fecha; `today` es el día de la oficina.
    static func limiteDeFecha(_ componente: ComponenteFormulario, _ nombre: String, hoy: String) -> String? {
        guard let valor = componente.texto(nombre) else { return nil }
        if valor == "today" { return hoy }
        return esFechaISO(valor) ? valor : nil
    }

    /// Texto en español de cada código de incidencia. El portal web solo distingue cuatro; aquí se
    /// detallan los más comunes para que la persona sepa qué corregir.
    static func mensaje(codigo: String) -> String {
        switch codigo {
        case "answer.required": return "Falta una respuesta obligatoria."
        case "answer.type_mismatch": return "La respuesta no coincide con el tipo de campo."
        case "answer.looks_like_tax_identifier": return "Por tu seguridad, escribe identificaciones fiscales solo en el campo dedicado."
        case "answer.looks_like_card_number": return "No se pueden escribir números de tarjeta en los formularios."
        case "answer.too_short": return "La respuesta es demasiado corta."
        case "answer.too_long": return "La respuesta es demasiado larga."
        case "answer.too_many_decimals": return "El número tiene demasiados decimales."
        case "answer.out_of_range": return "El valor está fuera del rango permitido."
        case "answer.invalid_date": return "La fecha no es válida."
        case "answer.invalid_email": return "El correo electrónico no es válido."
        case "answer.invalid_phone": return "El teléfono no es válido. Incluye el código de área."
        case "answer.invalid_option": return "Elige una de las opciones disponibles."
        case "answer.selection_count": return "La cantidad de opciones elegidas no es la permitida."
        case "answer.must_be_checked": return "Debes marcar esta casilla para continuar."
        case "answer.too_many_files": return "Hay demasiados archivos en este campo."
        case "answer.invalid_state": return "El estado no es válido. Usa la abreviatura de dos letras."
        case "answer.invalid_postal_code": return "El código postal no es válido."
        case "answer.sensitive_invalid": return "La identificación fiscal no es válida."
        case "answer.rows_below_min": return "Faltan filas por agregar."
        case "answer.rows_above_max": return "Hay más filas de las permitidas."
        default: return "El formulario contiene un valor no válido."
        }
    }

    // MARK: Formatos (`formats.ts`)

    static let estadosDeEEUU: Set<String> = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD",
        "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC",
        "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY", "DC", "PR", "GU", "VI", "AS", "MP",
    ]

    static func coincide(_ texto: String, _ patron: String) -> Bool {
        texto.range(of: patron, options: .regularExpression) != nil
    }

    static func numeroPlano(_ texto: String?) -> Double? {
        guard let texto, coincide(texto, #"^-?[0-9]+(\.[0-9]+)?$"#), let numero = Double(texto), numero.isFinite else { return nil }
        return numero
    }

    static func esCorreoValido(_ valor: String) -> Bool {
        if valor.trimmingCharacters(in: .whitespaces).isEmpty || valor.count > 254 || coincide(valor, #"\s"#) { return false }
        let partes = valor.split(separator: "@", omittingEmptySubsequences: false)
        guard partes.count == 2, !partes[0].isEmpty else { return false }
        let dominio = partes[1]
        return dominio.count >= 3 && dominio.contains(".") && !valor.hasSuffix(".")
    }

    static func esTelefonoValido(_ valor: String) -> Bool { coincide(valor, #"^\+[1-9][0-9]{7,14}$"#) }

    /// `normalizePhone`: 10 dígitos de EE. UU. pasan a `+1…`; nil si no queda en formato E.164.
    static func telefonoNormalizado(_ valor: String, pais: String = "US") -> String? {
        if esTelefonoValido(valor) { return valor }
        let digitos = valor.filter(\.isNumber)
        let candidato = pais == "US" && digitos.count == 10 ? "+1\(digitos)" : (valor.hasPrefix("+") ? "+\(digitos)" : valor)
        return esTelefonoValido(candidato) ? candidato : nil
    }

    static func esCodigoPostalValido(_ valor: String) -> Bool { coincide(valor, "^[0-9]{5}(-[0-9]{4})?$") }

    static func esFechaISO(_ valor: String?) -> Bool {
        guard let valor, coincide(valor, "^[0-9]{4}-[0-9]{2}-[0-9]{2}$") else { return false }
        return FechasSolicitudes.fecha(deClave: valor).map { FechasSolicitudes.clave($0) == valor } ?? false
    }

    /// `normalizeTaxId`: 9 dígitos válidos para ese tipo (`ssn`, `itin`, `ein`), sin guiones ni espacios.
    static func identificadorNormalizado(_ valor: String, tipo: String) -> String? {
        let limpio = valor.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        return coincide(limpio, "^[0-9]{9}$") && esIdentificadorValido(limpio, tipo: tipo) ? limpio : nil
    }

    /// `maskTaxId`.
    static func identificadorEnmascarado(ultimos4: String, tipo: String) -> String {
        tipo == "ein" ? "••-•••\(ultimos4)" : "•••-••-\(ultimos4)"
    }

    private static func esIdentificadorValido(_ valor: String, tipo: String) -> Bool {
        let d = Array(valor)
        guard d.count == 9 else { return false }
        if tipo == "ein" { return String(d[0..<2]) != "00" }
        if tipo == "ssn" {
            let area = String(d[0..<3])
            return area != "000" && area != "666" && d[0] != "9" && String(d[3..<5]) != "00" && String(d[5...]) != "0000"
        }
        let medio = Int(String(d[3..<5])) ?? 0
        return d[0] == "9" && ((50...65).contains(medio) || (70...88).contains(medio) || (90...92).contains(medio) || (94...99).contains(medio))
    }

    private static func coincidencias(_ texto: String, _ patron: String) -> [String] {
        guard let expresion = try? NSRegularExpression(pattern: patron) else { return [] }
        let completo = NSRange(texto.startIndex..., in: texto)
        return expresion.matches(in: texto, range: completo).compactMap { Range($0.range, in: texto).map { String(texto[$0]) } }
    }

    static func pareceIdentificadorFiscal(_ texto: String) -> Bool {
        if !coincidencias(texto, "(?<![0-9])([0-9]{3}-[0-9]{2}-[0-9]{4}|[0-9]{2}-[0-9]{7})(?![0-9])").isEmpty { return true }
        return coincidencias(texto, "(?<![0-9])[0-9]{9}(?![0-9])").contains { candidato in
            ["ssn", "itin", "ein"].contains { esIdentificadorValido(candidato, tipo: $0) }
        }
    }

    static func pareceNumeroDeTarjeta(_ texto: String) -> Bool {
        for hallazgo in coincidencias(texto, "[0-9]+(?:[ -][0-9]+)*") {
            let bloques = hallazgo.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
            for inicio in bloques.indices {
                var digitos = ""
                var fin = inicio
                while fin < bloques.count, digitos.count + bloques[fin].count <= 19 {
                    digitos += bloques[fin]
                    if digitos.count >= 13, luhn(digitos) { return true }
                    fin += 1
                }
            }
        }
        return false
    }

    private static func luhn(_ digitos: String) -> Bool {
        var suma = 0
        var alterno = false
        for caracter in digitos.reversed() {
            guard var numero = caracter.wholeNumberValue else { return false }
            if alterno {
                numero *= 2
                if numero > 9 { numero -= 9 }
            }
            suma += numero
            alterno.toggle()
        }
        return suma % 10 == 0
    }
}
