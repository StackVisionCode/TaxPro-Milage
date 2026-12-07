import Foundation
import Observation

/// Una sesión de llenado de un formulario: carga, autoguardado, pasos, adjuntos, consentimientos y envío.
/// Equivale a `customer-form-fill.component.ts` más la parte de `DraftSaveCoordinator` que aplica a un iPhone
/// (guardado con espera de 5 s, guardado al salir de un campo, fusión de tres vías ante un 409 y conflictos por respuesta).
/// Lo de varias pestañas del navegador ("abierto en otra pestaña", tomar el control) no existe aquí.
///
/// `PantallaFormulario` crea una por pantalla: `SesionFormulario(idSolicitud:servicio:)`.
@MainActor @Observable
final class SesionFormulario {
    enum Fase: Equatable { case cargando, listo, error, sinAcceso, enviado }
    /// Estado del autoguardado: "Todos los cambios guardados", "Cambios por guardar", "Guardando…",
    /// "No se pudo guardar" (con Reintentar) y "Revisa los cambios en conflicto".
    enum Guardado: Equatable { case guardado, pendiente, guardando, error, conflicto }
    enum EstadoPaso: Equatable { case requiereAtencion, completado, enCurso, sinEmpezar }
    enum EleccionConflicto: Equatable { case local, remoto }

    /// Una respuesta cambiada aquí y en otro dispositivo: nada se guarda hasta elegir.
    struct Conflicto: Identifiable {
        let id: String
        let etiqueta: String
        let local: ValorJSON?
        let textoLocal: String
        let textoRemoto: String
    }
    struct Subida: Identifiable, Equatable {
        let id: String
        var nombre: String
        var revisando: Bool
        var porcentaje: Int
    }
    struct SubidaFallida: Identifiable {
        let id: String
        let idComponente: String
        let idFila: String?
        let archivo: ArchivoSolicitud
    }
    struct Aviso: Identifiable, Equatable {
        let id = UUID()
        var texto: String
        var esError: Bool
    }

    /// Espera antes de guardar tras el último cambio (`debounceMs` del coordinador web).
    private static let esperaDeGuardado: Duration = .seconds(5)
    /// Sondeo del veredicto de los adjuntos: cada 3 s durante 2 min; vencer el plazo no rechaza nada.
    private static let pausaDeSondeo: Duration = .seconds(3)
    private static let plazoDeSondeo: TimeInterval = 120
    private static let motivosDeRechazo: [String: String] = [
        "infected": "el escaneo de seguridad encontró un problema en este archivo",
        "blocked_by_policy": "este archivo va contra nuestra política de contenido",
        "scan_failed": "no pudimos escanear este archivo",
        "upload_incomplete": "la subida no terminó",
    ]

    let idSolicitud: String
    @ObservationIgnored private let servicio: any ServicioSolicitudes

    private(set) var fase: Fase = .cargando
    private(set) var detalle: DetalleFormulario?
    private(set) var respuestas = RespuestasFormulario()
    private(set) var visibilidad = VisibilidadFormulario()
    private(set) var indicePagina = 0
    private(set) var guardado: Guardado = .guardado
    private(set) var conflictos: [Conflicto] = []
    private(set) var elecciones: [String: EleccionConflicto] = [:]
    private(set) var resolviendoConflictos = false
    private(set) var incidencias: [IncidenciaFormulario] = []
    private(set) var subidas: [Subida] = []
    private(set) var fallidas: [SubidaFallida] = []
    /// El plazo del sondeo venció con archivos aún en escaneo ("Volver a comprobar").
    private(set) var escaneoDetenido = false
    private(set) var consentimientoActivo: ConsentimientoFormulario?
    private(set) var registrandoConsentimiento = false
    private(set) var enviando = false
    /// Mensaje pasajero para la pantalla; ella lo borra al mostrarlo.
    var aviso: Aviso?

    @ObservationIgnored private var base = RespuestasFormulario()
    @ObservationIgnored private var rowVersion = ""
    @ObservationIgnored private var temporizador: Task<Void, Never>?
    @ObservationIgnored private var ultimaOperacion: Task<Void, Never>?
    @ObservationIgnored private var sondeo: Task<Void, Never>?
    @ObservationIgnored private var limiteDeSondeo = Date.distantPast
    @ObservationIgnored private var fuentes: [String: SubidaFallida] = [:]
    @ObservationIgnored private var cargas = 0

    init(idSolicitud: String, servicio: any ServicioSolicitudes) {
        self.idSolicitud = idSolicitud
        self.servicio = servicio
    }

    // MARK: - Lectura para la pantalla

    var definicion: DefinicionFormulario? { detalle?.definition }
    /// El formulario no admite cambios (enviado, completado, cancelado).
    var soloLectura: Bool { detalle?.readOnly ?? true }
    /// Con un conflicto pendiente no se edita.
    var edicionBloqueada: Bool { !conflictos.isEmpty }
    var puedeEditar: Bool { !soloLectura && !edicionBloqueada }
    var zona: String? { detalle?.officeTimeZoneId }
    /// Hoy en la oficina (`YYYY-MM-DD`): el mismo día que usa el validador del servidor.
    var hoy: String { FechasSolicitudes.claveDeHoy(zona: zona ?? "UTC") }

    var paginasVisibles: [PaginaFormulario] {
        definicion?.pages.filter { visibilidad.esVisible($0.id) } ?? []
    }
    /// Índice del paso "Revisar": después de todas las páginas (o de la única, en una sola página).
    var indiceRevision: Int { definicion?.esAsistente == false ? 1 : paginasVisibles.count }
    var indiceActual: Int { min(indicePagina, indiceRevision) }
    var totalPasos: Int { indiceRevision + 1 }
    var enRevision: Bool { indiceActual >= indiceRevision }
    var paginaActual: PaginaFormulario? { enRevision ? nil : paginasVisibles[safe: indiceActual] }
    var tituloPaso: String {
        if enRevision { return "Revisar" }
        return paginaActual?.title?.sNoVacio ?? "Paso \(indiceActual + 1)"
    }

    var adjuntos: [AdjuntoFormulario] { (detalle?.attachments ?? []).filter { $0.status != .detached } }
    func adjuntos(de idComponente: String, fila: String?) -> [AdjuntoFormulario] {
        adjuntos.filter { $0.componentId == idComponente && $0.rowId == fila }
    }
    var hayArchivosPendientes: Bool { !subidas.isEmpty || adjuntos.contains { $0.status == .pending } }
    /// El servidor no acepta el envío con un archivo en revisión de contenido.
    var hayArchivosEnRevision: Bool { adjuntos.contains { $0.status == .underReview } }
    var etiquetaEnviar: String {
        hayArchivosPendientes ? "Esperando el escaneo" : (hayArchivosEnRevision ? "Esperando la revisión" : "Enviar a tu oficina")
    }
    var envioBloqueado: Bool { hayArchivosPendientes || hayArchivosEnRevision || edicionBloqueada }

    var comentarios: [ComentarioCampoFormulario] { detalle?.review?.fieldComments ?? [] }
    func comentarios(de idComponente: String, fila: String?) -> [ComentarioCampoFormulario] {
        comentarios.filter { $0.componentId == idComponente && $0.rowId == fila }
    }
    func prellenado(_ id: String) -> Bool { detalle?.prefilledComponentIds?.contains(id) ?? false }
    func incidencias(de idComponente: String, fila: String?) -> [IncidenciaFormulario] {
        incidencias.filter { $0.componentId == idComponente && $0.rowId == fila }
    }
    /// Fecha en que ya se aceptó un consentimiento (vale para toda la solicitud).
    func aceptadoEl(_ idComponente: String) -> String? {
        detalle?.consents.first { $0.componentId == idComponente && $0.aceptado }?.evidence?.recordedAtUtc
    }

    /// Copia en PDF lista para descargar (solo en formularios completados).
    var idArchivoDeCopia: String? {
        guard let detalle, detalle.status == .completed, detalle.summary?.pdfStatus == "Ready" else { return nil }
        return detalle.summary?.pdfFileId?.sNoVacio
    }

    var etiquetaGuardado: String {
        switch guardado {
        case .guardando: return "Guardando…"
        case .pendiente: return "Cambios por guardar"
        case .conflicto: return "Revisa los cambios en conflicto"
        case .error: return "No se pudo guardar"
        case .guardado: return "Todos los cambios guardados"
        }
    }

    func estado(de pagina: PaginaFormulario, indice: Int) -> EstadoPaso {
        let comentados = Set(comentarios.map(\.componentId))
        if pagina.sections.contains(where: { $0.components.contains { comentados.contains($0.id) } }) { return .requiereAtencion }
        if indiceActual > indice { return .completado }
        return indiceActual == indice ? .enCurso : .sinEmpezar
    }

    /// Requeridos que faltan, con su etiqueta, para el paso Revisar.
    var requeridosFaltantes: [(incidencia: IncidenciaFormulario, etiqueta: String)] {
        guard let definicion, enRevision, !soloLectura else { return [] }
        return MotorFormulario.validar(definicion, respuestas, zona: zona)
            .filter { $0.code == "answer.required" }
            .map { ($0, etiqueta(de: $0)) }
    }

    func valor(_ idComponente: String, fila: String?) -> ValorJSON? {
        guard let fila else { return respuestas.values[idComponente] }
        for (clave, _) in respuestas.values {
            if let hallada = MotorFormulario.filas(respuestas, seccion: clave).first(where: { $0.rowId == fila }) {
                return hallada.values[idComponente]
            }
        }
        return nil
    }

    func filas(de idSeccion: String) -> [FilaRepetidor] { MotorFormulario.filas(respuestas, seccion: idSeccion) }

    func esRequerido(_ componente: ComponenteFormulario, fila: FilaRepetidor?) -> Bool {
        guard let definicion else { return false }
        return MotorFormulario.esRequerido(componente, definicion, respuestas, visibilidad, fila: fila)
    }

    func textoDeEstado(_ adjunto: AdjuntoFormulario) -> String {
        switch adjunto.status {
        case .pending: return escaneoDetenido ? "Sigue en escaneo. Puede tardar unos minutos." : "Escaneando…"
        case .available: return "Listo"
        case .underReview:
            return "En revisión según nuestra política de contenido. Podrás enviar el formulario cuando se apruebe, o quítalo y sube otro archivo."
        default:
            let motivo = adjunto.rejectionCode.flatMap { Self.motivosDeRechazo[$0] } ?? "no pudimos verificar este archivo"
            return "No se pudo aceptar: \(motivo). Quítalo e inténtalo de nuevo."
        }
    }

    // MARK: - Carga

    func cargar() async {
        cargas += 1
        let turno = cargas
        fase = .cargando
        do {
            var nuevo = try await servicio.detalleFormulario(id: idSolicitud)
            if !nuevo.readOnly { nuevo.rowVersion = try await servicio.abrirFormulario(id: idSolicitud) }
            guard turno == cargas else { return }
            instalar(nuevo)
            consentimientoActivo = consentimientoDeEntradaPendiente
            fase = .listo
        } catch is CancellationError {
        } catch {
            guard turno == cargas else { return }
            fase = (error as? ErrorAPI)?.estado == 403 ? .sinAcceso : .error
        }
    }

    private func instalar(_ nuevo: DetalleFormulario) {
        temporizador?.cancel()
        sondeo?.cancel()
        sondeo = nil
        detalle = nuevo
        base = nuevo.answers
        rowVersion = nuevo.rowVersion
        fijar(nuevo.answers)
        conflictos = []
        elecciones = [:]
        incidencias = []
        guardado = .guardado
        indicePagina = min(indicePagina, indiceRevision)
        guard !nuevo.readOnly else { return }
        reconciliarArchivos()
        if !idsPendientes.isEmpty { asegurarSondeo() }
    }

    private func fijar(_ nuevas: RespuestasFormulario) {
        respuestas = nuevas
        if let definicion { visibilidad = MotorFormulario.visibilidad(definicion, nuevas) }
    }

    /// Al cerrar la pantalla: corta el sondeo e intenta el último guardado.
    func detener() {
        sondeo?.cancel()
        sondeo = nil
        temporizador?.cancel()
        guard puedeEditar, respuestas != base else { return }
        Task { try? await self.vaciar() }
    }

    // MARK: - Respuestas

    /// Cambia una respuesta (campo suelto o de una fila de repetidor). Devuelve false si ahora no se puede editar.
    @discardableResult
    func cambiar(_ idComponente: String, fila: String?, a valor: ValorJSON) -> Bool {
        guard puedeEditar else { return false }
        var nuevas = respuestas
        if let fila {
            guard let idSeccion = seccion(de: fila) else { return false }
            let filas = MotorFormulario.filas(nuevas, seccion: idSeccion).map { actual -> FilaRepetidor in
                guard actual.rowId == fila else { return actual }
                var copia = actual
                copia.values[idComponente] = valor
                return copia
            }
            nuevas.values[idSeccion] = .objeto(["rows": .lista(filas.map(\.json))])
        } else {
            nuevas.values[idComponente] = valor
        }
        aplicar(nuevas)
        return true
    }

    func agregarFila(a seccion: SeccionFormulario) {
        guard puedeEditar, let repeticion = seccion.repeat else { return }
        let actuales = filas(de: seccion.id)
        guard actuales.count < repeticion.maxRows else { return }
        var nuevas = respuestas
        let filas = actuales + [FilaRepetidor(rowId: MotorFormulario.nuevoIdDeFila(), values: [:])]
        nuevas.values[seccion.id] = .objeto(["rows": .lista(filas.map(\.json))])
        aplicar(nuevas)
    }

    func quitarFila(_ idFila: String, de seccion: SeccionFormulario) {
        guard puedeEditar else { return }
        var nuevas = respuestas
        let filas = self.filas(de: seccion.id).filter { $0.rowId != idFila }
        nuevas.values[seccion.id] = .objeto(["rows": .lista(filas.map(\.json))])
        aplicar(nuevas)
    }

    private func seccion(de idFila: String) -> String? {
        respuestas.values.keys.first { clave in
            MotorFormulario.filas(respuestas, seccion: clave).contains { $0.rowId == idFila }
        }
    }

    private func aplicar(_ nuevas: RespuestasFormulario) {
        fijar(nuevas)
        // Como el renderer web: al cambiar una respuesta se limpian los errores de la validación local
        incidencias = []
        indicePagina = min(indicePagina, indiceRevision)
        if respuestas != base {
            guardado = .pendiente
            programarGuardado()
        }
    }

    // MARK: - Autoguardado

    private func programarGuardado() {
        temporizador?.cancel()
        temporizador = Task { [weak self] in
            try? await Task.sleep(for: Self.esperaDeGuardado)
            guard !Task.isCancelled else { return }
            try? await self?.vaciar()
        }
    }

    /// Al salir de un campo: guarda ya, sin esperar los 5 s.
    func guardarPronto() {
        guard puedeEditar, respuestas != base else { return }
        Task { try? await self.vaciar() }
    }

    /// Botón "Reintentar" de "No se pudo guardar".
    func reintentarGuardado() {
        Task {
            do { try await self.vaciar() } catch {
                self.avisar("No pudimos guardar tus últimos cambios. Inténtalo de nuevo.")
            }
        }
    }

    /// Operaciones contra el servidor de una en una: un guardado nunca se cruza con un registro de adjunto o un envío.
    private func enSerie<T: Sendable>(_ operacion: @escaping @MainActor () async throws -> T) async throws -> T {
        let anterior = ultimaOperacion
        let tarea = Task { @MainActor () throws -> T in
            await anterior?.value
            return try await operacion()
        }
        ultimaOperacion = Task { _ = try? await tarea.value }
        return try await tarea.value
    }

    /// Guarda lo pendiente y espera a que termine. Sin nada que guardar (o en solo lectura) vuelve enseguida.
    func vaciar() async throws {
        temporizador?.cancel()
        temporizador = nil
        guard !soloLectura else { return }
        if !conflictos.isEmpty { throw ErrorSolicitudes.conflictoPendiente }
        try await enSerie { try await self.guardarPendiente() }
    }

    private func guardarPendiente() async throws {
        var relecturas = 0
        while respuestas != base {
            if !conflictos.isEmpty { throw ErrorSolicitudes.conflictoPendiente }
            let foto = respuestas
            guardado = .guardando
            do {
                let resultado = try await servicio.guardarBorrador(id: idSolicitud, respuestas: foto, rowVersion: rowVersion)
                guard resultado.saved, let version = resultado.rowVersion else {
                    incidencias = (resultado.issues ?? []).map(\.traducida)
                    throw ErrorSolicitudes.validacion(resultado.issues ?? [])
                }
                base = foto
                rowVersion = version
            } catch ErrorSolicitudes.conflicto {
                relecturas += 1
                guard relecturas <= 3, let remoto = try? await servicio.detalleFormulario(id: idSolicitud) else {
                    guardado = .error
                    throw ErrorSolicitudes.conflicto
                }
                adoptar(remoto)
                if !conflictos.isEmpty { throw ErrorSolicitudes.conflictoPendiente }
            } catch ErrorSolicitudes.noEditable {
                guardado = .error
                manejarNoEditable()
                throw ErrorSolicitudes.noEditable
            } catch {
                guardado = conflictos.isEmpty ? .error : .conflicto
                throw error
            }
        }
        guardado = .guardado
    }

    /// Adopta lo que tiene el servidor. Fusión de tres vías por respuesta: lo cambiado solo aquí se conserva,
    /// lo cambiado solo allá se toma, y lo cambiado en ambos lados con valores distintos queda como conflicto.
    private func adoptar(_ remoto: DetalleFormulario) {
        aplicarDetalle(remoto)
        guard !remoto.readOnly else {
            base = remoto.answers
            rowVersion = remoto.rowVersion
            fijar(remoto.answers)
            conflictos = []
            guardado = .guardado
            return
        }
        let locales = respuestas.values, anteriores = base.values, remotas = remoto.answers.values
        var fusion = remotas
        var nuevos: [Conflicto] = []
        for clave in Set(locales.keys).union(anteriores.keys).union(remotas.keys).sorted() {
            guard locales[clave] != anteriores[clave] else { continue }
            if remotas[clave] != anteriores[clave], remotas[clave] != locales[clave] {
                nuevos.append(Conflicto(id: clave, etiqueta: etiqueta(deClave: clave), local: locales[clave],
                                        textoLocal: texto(deClave: clave, locales[clave]),
                                        textoRemoto: texto(deClave: clave, remotas[clave])))
                continue
            }
            fusion[clave] = locales[clave]
        }
        base = remoto.answers
        rowVersion = remoto.rowVersion
        fijar(RespuestasFormulario(schemaVersion: remoto.answers.schemaVersion, values: fusion))
        conflictos = nuevos
        elecciones = elecciones.filter { eleccion in nuevos.contains { $0.id == eleccion.key } }
        if !nuevos.isEmpty { guardado = .conflicto } else if respuestas != base { guardado = .pendiente }
    }

    func elegir(_ idConflicto: String, _ eleccion: EleccionConflicto) { elecciones[idConflicto] = eleccion }
    var conflictosElegidos: Bool { conflictos.allSatisfy { elecciones[$0.id] != nil } }

    func resolverConflictos() async {
        guard !conflictos.isEmpty, conflictosElegidos, !resolviendoConflictos else { return }
        resolviendoConflictos = true
        defer { resolviendoConflictos = false }
        var nuevas = respuestas
        for conflicto in conflictos where elecciones[conflicto.id] == .local {
            nuevas.values[conflicto.id] = conflicto.local
        }
        conflictos = []
        elecciones = [:]
        fijar(nuevas)
        guardado = respuestas != base ? .pendiente : .guardado
        do {
            try await vaciar()
            avisar("Tus elecciones se guardaron.", error: false)
        } catch ErrorSolicitudes.conflictoPendiente {
            avisar("El formulario cambió otra vez en otro dispositivo. Revisa las diferencias actualizadas.")
        } catch {
            avisar("No pudimos guardar tus elecciones. Inténtalo de nuevo.")
        }
    }

    /// Operación de servidor en serie con el guardado (registro, quitar adjunto, identificación, consentimiento).
    /// Después se relee el detalle y se adopta; si esa lectura falla, el siguiente guardado lo resuelve con su 409.
    private func exclusiva<T: Sendable>(_ operacion: @escaping @MainActor () async throws -> T) async throws -> T {
        try await enSerie {
            let valor = try await operacion()
            if let remoto = try? await self.servicio.detalleFormulario(id: self.idSolicitud) { self.adoptar(remoto) }
            return valor
        }
    }

    private func manejarNoEditable() {
        avisar("Este formulario ya no se puede editar. Mostramos la versión más reciente.")
        Task { await self.cargar() }
    }

    // MARK: - Pasos

    /// "Continuar": valida la página (o todo, en una sola página) y avanza.
    func continuar() async {
        guard let definicion, !enRevision else { return }
        let hallazgos = MotorFormulario.validar(definicion, respuestas, pagina: definicion.esAsistente ? paginaActual?.id : nil, zona: zona)
        incidencias = hallazgos
        guard hallazgos.isEmpty else { return }
        await ir(a: indiceActual + 1)
    }

    func atras() async {
        guard indiceActual > 0 else { return }
        incidencias = []
        await ir(a: indiceActual - 1)
    }

    /// La página cambia cuando el guardado se confirma.
    func ir(a indice: Int) async {
        do {
            try await vaciar()
            indicePagina = max(0, min(indice, indiceRevision))
        } catch ErrorSolicitudes.conflictoPendiente {
            avisar("Elige qué versión conservar antes de pasar a otro paso.")
        } catch {
            avisar("Guarda tus cambios antes de pasar a otro paso.")
        }
    }

    func ir(aPagina id: String) async {
        if let indice = paginasVisibles.firstIndex(where: { $0.id == id }) { await ir(a: indice) }
    }

    /// Lleva a la página del campo con el problema. Devuelve el ancla (`ancla(de:fila:)`) para desplazarse a él.
    func ir(a incidencia: IncidenciaFormulario) async -> String? {
        guard let idComponente = incidencia.componentId else { return nil }
        let indice = definicion?.esAsistente == false ? 0 : self.indice(dePaginaCon: idComponente)
        guard let indice else { return nil }
        if indice != indiceActual { await ir(a: indice) }
        return Self.ancla(de: idComponente, fila: incidencia.rowId)
    }

    static func ancla(de idComponente: String, fila: String?) -> String { "campo-\(idComponente)-\(fila ?? "raiz")" }

    private func indice(dePaginaCon id: String) -> Int? {
        paginasVisibles.firstIndex { pagina in
            pagina.sections.contains { $0.id == id || $0.components.contains { $0.id == id } }
        }
    }

    /// "Guardar y salir": true si se puede cerrar la pantalla sin perder nada.
    func guardarParaSalir() async -> Bool {
        guard !soloLectura, fase == .listo else { return true }
        if conflictos.isEmpty, respuestas == base { return true }
        do {
            try await vaciar()
            return respuestas == base
        } catch {
            return false
        }
    }

    // MARK: - Adjuntos

    private var idsPendientes: [String] { (detalle?.attachments ?? []).filter { $0.status == .pending }.map(\.id) }

    func subir(_ archivos: [ArchivoSolicitud], a idComponente: String, fila: String?) async {
        guard puedeEditar else {
            avisar("Podrás agregar archivos cuando el formulario se pueda editar.")
            return
        }
        // Se suben en orden; el veredicto de todos se espera con un solo sondeo
        for archivo in archivos { await enviarUno(archivo, idComponente: idComponente, fila: fila) }
    }

    func reintentar(_ fallida: SubidaFallida) async {
        fallidas.removeAll { $0.id == fallida.id }
        await enviarUno(fallida.archivo, idComponente: fallida.idComponente, fila: fallida.idFila)
    }

    func volverAComprobarEscaneos() { asegurarSondeo() }

    private func enviarUno(_ archivo: ArchivoSolicitud, idComponente: String, fila: String?) async {
        let clave = "\(idComponente):\(fila ?? ""):\(archivo.nombre):\(archivo.id.uuidString)"
        let origen = SubidaFallida(id: clave, idComponente: idComponente, idFila: fila, archivo: archivo)
        fallidas.removeAll { $0.id == clave }
        subidas.append(Subida(id: clave, nombre: archivo.nombre, revisando: false, porcentaje: 0))
        defer { subidas.removeAll { $0.id == clave } }
        do {
            let idArchivo = try await servicio.prepararAdjunto(archivo) { [weak self] porcentaje in
                guard let self, let posicion = self.subidas.firstIndex(where: { $0.id == clave }) else { return }
                self.subidas[posicion].porcentaje = porcentaje
            }
            // El registro va en la cola del guardado: su RowVersion se adopta sin esperar un 409
            let registrado = try await exclusiva {
                try await self.servicio.registrarAdjunto(id: self.idSolicitud, idComponente: idComponente, idFila: fila,
                                                         idArchivo: idArchivo, archivo: archivo)
            }
            try await servicio.completarAdjunto(idArchivo: idArchivo)
            if let posicion = subidas.firstIndex(where: { $0.id == clave }) { subidas[posicion].revisando = true }
            fuentes[registrado.id] = origen
            if detalle?.attachments.contains(where: { $0.id == registrado.id }) == false {
                detalle?.attachments.append(registrado.adjunto)
            }
            reconciliarArchivos()
            asegurarSondeo()
        } catch ErrorSolicitudes.archivoRechazado(let mensaje) {
            // Un archivo que la oficina no admite no se reintenta: se explica por qué
            avisar(mensaje)
        } catch is CancellationError {
        } catch {
            fallidas.append(origen)
            avisar("No pudimos subir \(archivo.nombre). Inténtalo de nuevo.")
        }
    }

    func quitar(_ adjunto: AdjuntoFormulario) async {
        guard puedeEditar else {
            avisar("Podrás quitar archivos cuando el formulario se pueda editar.")
            return
        }
        do {
            _ = try await exclusiva { try await self.servicio.quitarAdjunto(id: self.idSolicitud, idAdjunto: adjunto.id) }
            detalle?.attachments.removeAll { $0.id == adjunto.id }
            let restantes = (valor(adjunto.componentId, fila: adjunto.rowId)?.fLista ?? [])
                .filter { $0["fileId"]?.fTexto != adjunto.fileId }
            cambiar(adjunto.componentId, fila: adjunto.rowId, a: .lista(restantes))
            guardarPronto()
        } catch {
            avisar("No pudimos quitar ese archivo.")
        }
    }

    /// Actualiza el detalle y registra los veredictos nuevos (rechazado → se ofrece reintentar).
    private func aplicarDetalle(_ remoto: DetalleFormulario) {
        let anterior = detalle
        detalle = remoto
        for adjunto in remoto.attachments {
            let antes = anterior?.attachments.first { $0.id == adjunto.id }
            guard antes?.status == .pending, adjunto.status != .pending else { continue }
            if adjunto.status == .rejected, let origen = fuentes[adjunto.id] {
                fallidas.removeAll { $0.id == origen.id }
                fallidas.append(origen)
            }
            fuentes[adjunto.id] = nil
        }
        if idsPendientes.isEmpty { escaneoDetenido = false }
    }

    /// Todo adjunto disponible debe estar en las respuestas, también tras recargar con escaneos en curso.
    private func reconciliarArchivos() {
        guard puedeEditar, let detalle else { return }
        var escribio = false
        for adjunto in detalle.attachments where adjunto.status == .available {
            let actuales = valor(adjunto.componentId, fila: adjunto.rowId)?.fLista ?? []
            guard !actuales.contains(where: { $0["fileId"]?.fTexto == adjunto.fileId }) else { continue }
            if cambiar(adjunto.componentId, fila: adjunto.rowId, a: .lista(actuales + [.objeto(["fileId": .texto(adjunto.fileId)])])) {
                escribio = true
            }
        }
        // La referencia al archivo se guarda ya, sin esperar los 5 s
        if escribio { guardarPronto() }
    }

    private func asegurarSondeo() {
        guard !idsPendientes.isEmpty else { return }
        limiteDeSondeo = Date.now.addingTimeInterval(Self.plazoDeSondeo)
        escaneoDetenido = false
        guard sondeo == nil else { return }
        sondeo = Task { [weak self] in
            while !Task.isCancelled {
                guard let yo = self, !yo.idsPendientes.isEmpty else { break }
                if Date.now >= yo.limiteDeSondeo {
                    yo.escaneoDetenido = true
                    break
                }
                try? await Task.sleep(for: Self.pausaDeSondeo)
                if Task.isCancelled { break }
                await yo.leerVeredictos()
            }
            self?.sondeo = nil
        }
    }

    /// Lectura del sondeo dentro de la cola del guardado: no puede leer una versión vieja mientras un PUT confirma otra.
    private func leerVeredictos() async {
        if puedeEditar {
            _ = try? await enSerie {
                let remoto = try await self.servicio.detalleFormulario(id: self.idSolicitud)
                self.adoptar(remoto)
            }
        } else if let remoto = try? await servicio.detalleFormulario(id: idSolicitud) {
            aplicarDetalle(remoto)
        }
        reconciliarArchivos()
    }

    // MARK: - Identificación fiscal

    /// Guarda un SSN/ITIN/EIN (`tipo`: `ssn`, `itin`, `ein`). El valor en claro nunca se queda en la app.
    func asegurarIdentificador(_ valor: String, tipo: String, idComponente: String, fila: String?) async -> Bool {
        guard puedeEditar else { return false }
        let tipoAPI = tipo.prefix(1).uppercased() + tipo.dropFirst()
        do {
            let asegurado = try await exclusiva {
                try await self.servicio.asegurarIdentificador(id: self.idSolicitud, idComponente: idComponente, idFila: fila,
                                                              tipo: tipoAPI, valor: valor)
            }
            cambiar(idComponente, fila: fila, a: .objeto([
                "sensitiveRef": .texto(asegurado.sensitiveRef), "last4": .texto(asegurado.last4), "kind": .texto(tipo),
            ]))
            guardarPronto()
            return true
        } catch {
            avisar("No pudimos proteger esa identificación fiscal. Revísala e inténtalo de nuevo.")
            return false
        }
    }

    // MARK: - Consentimientos

    /// Un consentimiento oculto por una condición no se exige (el servidor solo exige los visibles).
    private func seMuestra(_ idComponente: String) -> Bool {
        guard let definicion else { return true }
        let conocido = definicion.pages.contains { $0.sections.contains { $0.components.contains { $0.id == idComponente } } }
        return !conocido || visibilidad.esVisible(idComponente)
    }

    /// El aviso o consentimiento que hay que pasar antes de ver el formulario.
    var consentimientoDeEntradaPendiente: ConsentimientoFormulario? {
        let visibles = (detalle?.consents ?? []).filter { seMuestra($0.componentId) }
        if let aviso = visibles.first(where: { $0.mode == "noticeOnly" && $0.evidence?.outcome != "Presented" }) { return aviso }
        return visibles.first { $0.esAceptacion && $0.blocking && $0.timing == "beforeCollection" && !$0.aceptado }
    }

    func mostrarConsentimiento(_ idComponente: String) {
        if let consentimiento = detalle?.consents.first(where: { $0.componentId == idComponente }) {
            consentimientoActivo = consentimiento
        }
    }

    /// Cierra un consentimiento abierto a mano; el de entrada no se puede saltar.
    func cerrarConsentimiento() {
        guard let activo = consentimientoActivo, consentimientoDeEntradaPendiente?.componentId != activo.componentId else { return }
        consentimientoActivo = nil
    }

    func aceptar(_ consentimiento: ConsentimientoFormulario) async {
        guard !registrandoConsentimiento else { return }
        registrandoConsentimiento = true
        defer { registrandoConsentimiento = false }
        do {
            try await vaciar()
            let registro: ConsentimientoRegistrado
            if soloLectura {
                registro = try await servicio.aceptarConsentimiento(id: idSolicitud, idComponente: consentimiento.componentId)
            } else {
                registro = try await exclusiva {
                    try await self.servicio.aceptarConsentimiento(id: self.idSolicitud, idComponente: consentimiento.componentId)
                }
            }
            if let posicion = detalle?.consents.firstIndex(where: { $0.componentId == consentimiento.componentId }) {
                detalle?.consents[posicion].evidence = ConsentimientoFormulario.Evidencia(
                    outcome: consentimiento.esAceptacion ? "Accepted" : "Presented", recordedAtUtc: registro.acceptedAtUtc)
            }
            consentimientoActivo = consentimientoDeEntradaPendiente
            avisar(consentimiento.esAceptacion ? "Consentimiento registrado." : "Aviso registrado.", error: false)
        } catch {
            avisar("No pudimos registrar tu consentimiento. Inténtalo de nuevo.")
        }
    }

    // MARK: - Envío

    /// Antes de confirmar: si falta un consentimiento obligatorio lo abre y devuelve false.
    func pedirEnvio() -> Bool {
        guard !envioBloqueado else { return false }
        if let pendiente = detalle?.consents.first(where: {
            $0.esAceptacion && $0.blocking && !$0.aceptado && seMuestra($0.componentId)
        }) {
            consentimientoActivo = pendiente
            return false
        }
        return true
    }

    func enviar() async {
        guard detalle != nil, !soloLectura, !hayArchivosPendientes, !enviando else { return }
        enviando = true
        defer { enviando = false }
        let conflictoRemoto = "Este formulario se actualizó en otro dispositivo. Revisa los cambios y envíalo de nuevo."
        do {
            try await vaciar()
            guard conflictos.isEmpty else { return }
            let antes = respuestas
            var resultado = try await enviarUnaVez()
            if resultado == nil {
                // Solo se reintenta si el 409 no trajo respuestas distintas de las que la persona revisó
                guard conflictos.isEmpty, respuestas == antes, respuestas == base else { return avisar(conflictoRemoto) }
                resultado = try await enviarUnaVez()
            }
            guard let resultado else { return avisar(conflictoRemoto) }
            guard resultado.submitted else { return mostrar(resultado.issues ?? []) }
            temporizador?.cancel()
            sondeo?.cancel()
            servicio.notificarCambio()
            fase = .enviado
        } catch ErrorSolicitudes.validacion(let hallazgos) {
            mostrar(hallazgos)
        } catch ErrorSolicitudes.noEditable {
            manejarNoEditable()
        } catch ErrorSolicitudes.conflictoPendiente {
            avisar("Elige qué versión conservar antes de enviar.")
        } catch {
            if (error as? ErrorAPI)?.estado == 422 {
                // El detalle de un 422 no llega a la app (ver informe): se valida aquí para señalar los campos
                if let definicion { mostrar(MotorFormulario.validar(definicion, respuestas, zona: zona)) }
                avisar("Tu oficina no pudo aceptar el formulario así. Revisa tus respuestas e inténtalo de nuevo.")
            } else {
                avisar("No pudimos enviar este formulario. Inténtalo de nuevo.")
            }
        }
    }

    /// Envío con el RowVersion vigente; ante un 409 adopta lo del servidor y devuelve nil.
    private func enviarUnaVez() async throws -> ResultadoEnvioFormulario? {
        try await enSerie { () async throws -> ResultadoEnvioFormulario? in
            do {
                return try await self.servicio.enviarFormulario(id: self.idSolicitud, rowVersion: self.rowVersion)
            } catch ErrorSolicitudes.conflicto {
                if let remoto = try? await self.servicio.detalleFormulario(id: self.idSolicitud) { self.adoptar(remoto) }
                return nil
            }
        }
    }

    private func mostrar(_ hallazgos: [IncidenciaFormulario]) {
        incidencias = hallazgos.map(\.traducida)
        guard definicion?.esAsistente == true, let primero = hallazgos.first(where: { $0.componentId != nil })?.componentId,
              let indice = self.indice(dePaginaCon: primero) else { return }
        indicePagina = indice
    }

    // MARK: - Copia

    /// Enlace temporal a la copia en PDF del formulario completado.
    func enlaceDeCopia() async -> URL? {
        guard let idArchivo = idArchivoDeCopia else { return nil }
        do {
            return try await servicio.enlaceDeCopia(idArchivo: idArchivo)
        } catch {
            avisar("No pudimos abrir tu copia.")
            return nil
        }
    }

    // MARK: - Textos

    private func avisar(_ texto: String, error: Bool = true) { aviso = Aviso(texto: texto, esError: error) }

    private func componente(_ id: String) -> ComponenteFormulario? {
        definicion?.pages.lazy.flatMap(\.sections).flatMap(\.components).first { $0.id == id }
    }
    private func seccion(_ id: String) -> SeccionFormulario? {
        definicion?.pages.lazy.flatMap(\.sections).first { $0.id == id }
    }

    private func etiqueta(deClave clave: String) -> String {
        componente(clave)?.label?.sNoVacio ?? seccion(clave)?.title?.sNoVacio ?? "Respuesta"
    }

    private func texto(deClave clave: String, _ valor: ValorJSON?) -> String {
        if let componente = componente(clave) {
            return FormatoRespuestas.texto(componente, valor, adjuntos: adjuntos(de: clave, fila: nil))
        }
        if let filas = valor?["rows"]?.fLista {
            return filas.count == 1 ? "1 fila" : "\(filas.count) filas"
        }
        return FormatoRespuestas.sinRespuesta
    }

    /// Etiqueta de una incidencia para la lista de requeridos que faltan: "Nombre (Dependiente 2)".
    func etiqueta(de incidencia: IncidenciaFormulario) -> String {
        guard let id = incidencia.componentId, let definicion,
              let seccion = definicion.pages.lazy.flatMap(\.sections).first(where: { $0.components.contains { $0.id == id } }),
              let componente = seccion.components.first(where: { $0.id == id }) else { return incidencia.message }
        let etiqueta = componente.label?.sNoVacio ?? "Campo sin título"
        guard let fila = incidencia.rowId, let repeticion = seccion.repeat else { return etiqueta }
        let posicion = filas(de: seccion.id).firstIndex { $0.rowId == fila } ?? -1
        return "\(etiqueta) (\(repeticion.rowLabel?.sNoVacio ?? "Fila") \(posicion + 1))"
    }
}

// MARK: - Texto de una respuesta

/// Cómo se lee una respuesta en el paso Revisar y en solo lectura (`dc-answers-view.component.ts`).
enum FormatoRespuestas {
    static let sinRespuesta = "Sin respuesta"

    static func texto(_ componente: ComponenteFormulario, _ valor: ValorJSON?, adjuntos: [AdjuntoFormulario]) -> String {
        guard let valor, !valor.fEsNulo, valor.fTexto != "" else { return sinRespuesta }
        let opciones = componente.opciones
        func etiqueta(_ opcion: String) -> String { opciones.first { $0.value == opcion }?.label ?? opcion }
        switch componente.type {
        case "yesNo", "checkbox":
            return valor.fBool == true ? "Sí" : "No"
        case "select", "radio":
            return valor.fTexto.map(etiqueta) ?? sinRespuesta
        case "checkboxGroup":
            return (valor.fLista ?? []).compactMap(\.fTexto).map(etiqueta).joined(separator: ", ").sNoVacio ?? sinRespuesta
        case "address":
            return ["line1", "line2", "city", "state", "postalCode"].compactMap { valor[$0]?.fTexto?.sNoVacio }
                .joined(separator: ", ").sNoVacio ?? sinRespuesta
        case "taxId":
            guard let ultimos = valor["last4"]?.fTexto, let tipo = valor["kind"]?.fTexto else { return sinRespuesta }
            return MotorFormulario.identificadorEnmascarado(ultimos4: ultimos, tipo: tipo)
        case "file":
            let cantidad = valor.fLista?.count ?? 0
            return adjuntos.map(\.displayName).joined(separator: ", ").sNoVacio
                ?? (cantidad == 1 ? "1 archivo" : "\(cantidad) archivos")
        case "date":
            return FechasSolicitudes.media(valor.fTexto) ?? valor.fTexto ?? sinRespuesta
        default:
            return valor.comoTexto ?? sinRespuesta
        }
    }
}

extension String {
    /// (Solicitudes) nil si el texto está vacío o solo tiene espacios.
    var sNoVacio: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}

extension Array {
    fileprivate subscript(safe indice: Int) -> Element? { indices.contains(indice) ? self[indice] : nil }
}
