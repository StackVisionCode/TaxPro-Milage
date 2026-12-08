import Foundation
import Observation

/// Solicitudes en memoria con datos de ejemplo: sin servidor. La usan las vistas previas y `-uiPreviewData`.
/// Las subidas avanzan solas y los adjuntos de formulario pasan de "escaneando" a "listo" a los dos segundos.
@MainActor @Observable
final class ServicioSolicitudesMuestra: ServicioSolicitudes {
    private(set) var disponibilidad: DisponibilidadSolicitudes
    private(set) var subidaDisponible: DisponibilidadSolicitudes
    private(set) var estado: EstadoCargaSolicitudes = .cargando
    private(set) var solicitudes: [SolicitudDocumento] = []
    private(set) var formularios: [ResumenFormulario] = []
    private(set) var errorDocumentos = false
    private(set) var errorFormularios = false
    private(set) var subidas: [String: SubidaSolicitud] = [:]
    private(set) var enviadasRecientes: Set<String> = []
    let zonaHoraria = TimeZone.current.identifier
    let politicaSubida: PoliticaSubidaSolicitudes? = MuestrasSolicitudes.politica

    @ObservationIgnored private var detalles: [String: DetalleFormulario] = [:]
    @ObservationIgnored private var version = 1
    @ObservationIgnored private let vacia: Bool
    @ObservationIgnored private var sembrada = false

    /// `vacia`: bandeja sin solicitudes ("Estás al día"). Las disponibilidades permiten previsualizar los bloqueos.
    init(disponibilidad: DisponibilidadSolicitudes = .disponible, subidaDisponible: DisponibilidadSolicitudes = .disponible,
         vacia: Bool = false) {
        self.disponibilidad = disponibilidad
        self.subidaDisponible = subidaDisponible
        self.vacia = vacia
    }

    var porHacer: Int { LogicaSolicitudes.pendientes(solicitudes: solicitudes, formularios: formularios) }
    var progreso: ProgresoSolicitudes { LogicaSolicitudes.progreso(solicitudes: solicitudes, formularios: formularios) }
    var pasosSiguientes: [PasoSiguienteSolicitudes] {
        LogicaSolicitudes.pasosSiguientes(solicitudes: solicitudes.filter { !enviadasRecientes.contains($0.id) },
                                          formularios: formularios)
    }
    var siguientePaso: PasoSiguienteSolicitudes? { pasosSiguientes.first }

    private func pausa(_ segundos: Double = 0.35) async { try? await Task.sleep(for: .seconds(segundos)) }
    private func nuevaVersion() -> String {
        version += 1
        return "v\(version)"
    }

    func cargar(silencioso: Bool) async {
        if !silencioso { estado = .cargando }
        await pausa()
        guard disponibilidad.estaDisponible else {
            estado = .sinAcceso
            return
        }
        if !sembrada, !vacia {
            sembrada = true
            solicitudes = MuestrasSolicitudes.solicitudes()
            formularios = MuestrasSolicitudes.formularios()
            if detalles.isEmpty { detalles = MuestrasSolicitudes.detalles() }
        }
        // Como el servidor: al recargar, lo recién enviado ya aparece "en revisión"
        for id in enviadasRecientes {
            if let posicion = solicitudes.firstIndex(where: { $0.id == id }) { solicitudes[posicion].status = .submitted }
        }
        enviadasRecientes = []
        estado = .lista
    }

    @discardableResult
    func subir(_ archivo: ArchivoSolicitud, aSolicitud id: String) async -> ResultadoSubidaSolicitud {
        guard subidas[id] == nil else { return .fallo("Ya hay una subida en curso para esta solicitud.") }
        guard subidaDisponible.estaDisponible else {
            return .fallo("Tu oficina no ha habilitado las subidas para ti. Comunícate con ella para enviar esto.")
        }
        if let rechazo = TextosSubidaSolicitudes.rechazo(archivo, politica: politicaSubida) { return .fallo(rechazo) }
        defer { subidas[id] = nil }
        for porcentaje in stride(from: 0, through: 99, by: 11) {
            subidas[id] = SubidaSolicitud(nombreArchivo: archivo.nombre, fase: .subiendo, porcentaje: porcentaje)
            await pausa(0.12)
        }
        subidas[id] = SubidaSolicitud(nombreArchivo: archivo.nombre, fase: .revisando, porcentaje: 100)
        await pausa(1.2)
        if let posicion = solicitudes.firstIndex(where: { $0.id == id }) {
            solicitudes[posicion].documents.append(DocumentoSolicitud(
                id: UUID().uuidString, fileId: UUID().uuidString, displayName: archivo.nombre, contentType: archivo.tipo,
                sizeBytes: archivo.tamano, status: .available, uploadedAtUtc: FechasAPI.texto(.now)))
        }
        enviadasRecientes.insert(id)
        return .enviado("\(archivo.nombre) enviado. Tu oficina lo revisará.")
    }

    func notificarCambio() {
        Task { await self.cargar(silencioso: true) }
    }

    // MARK: Formularios

    private func detalle(_ id: String) throws -> DetalleFormulario {
        // Una vista previa puede abrir un formulario sin pasar por la bandeja
        if detalles.isEmpty, !vacia { detalles = MuestrasSolicitudes.detalles() }
        guard let detalle = detalles[id] else { throw ErrorAPI(estado: 404) }
        return detalle
    }

    func detalleFormulario(id: String) async throws -> DetalleFormulario {
        await pausa()
        return try detalle(id)
    }

    func abrirFormulario(id: String) async throws -> String {
        try detalle(id).rowVersion
    }

    func guardarBorrador(id: String, respuestas: RespuestasFormulario, rowVersion: String) async throws -> ResultadoGuardadoBorrador {
        await pausa(0.5)
        var actual = try detalle(id)
        guard !actual.readOnly else { throw ErrorSolicitudes.noEditable }
        guard actual.rowVersion == rowVersion else { throw ErrorSolicitudes.conflicto }
        actual.answers = respuestas
        actual.rowVersion = nuevaVersion()
        detalles[id] = actual
        if let posicion = formularios.firstIndex(where: { $0.id == id }) {
            formularios[posicion].progressPercent = max(formularios[posicion].progressPercent, 70)
        }
        return ResultadoGuardadoBorrador(saved: true, rowVersion: actual.rowVersion, savedAtUtc: FechasAPI.texto(.now),
                                         progress: nil, issues: [])
    }

    func aceptarConsentimiento(id: String, idComponente: String) async throws -> ConsentimientoRegistrado {
        await pausa()
        var actual = try detalle(id)
        let ahora = FechasAPI.texto(.now)
        if let posicion = actual.consents.firstIndex(where: { $0.componentId == idComponente }) {
            actual.consents[posicion].evidence = .init(
                outcome: actual.consents[posicion].esAceptacion ? "Accepted" : "Presented", recordedAtUtc: ahora)
        }
        detalles[id] = actual
        return ConsentimientoRegistrado(recordId: UUID().uuidString, acceptedAtUtc: ahora)
    }

    func prepararAdjunto(_ archivo: ArchivoSolicitud, progreso: @escaping (Int) -> Void) async throws -> String {
        if let rechazo = TextosSubidaSolicitudes.rechazo(archivo, politica: politicaSubida) {
            throw ErrorSolicitudes.archivoRechazado(rechazo)
        }
        for porcentaje in stride(from: 0, through: 99, by: 11) {
            progreso(porcentaje)
            await pausa(0.1)
        }
        return UUID().uuidString.lowercased()
    }

    func registrarAdjunto(id: String, idComponente: String, idFila: String?, idArchivo: String,
                          archivo: ArchivoSolicitud) async throws -> AdjuntoFormularioRegistrado {
        var actual = try detalle(id)
        let adjunto = AdjuntoFormulario(id: UUID().uuidString, fileId: idArchivo, componentId: idComponente, rowId: idFila,
                                        displayName: archivo.nombre, status: .pending, rejectionCode: nil)
        actual.attachments.append(adjunto)
        actual.rowVersion = nuevaVersion()
        detalles[id] = actual
        // El "antivirus" de muestra aprueba a los dos segundos
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, var posterior = self.detalles[id],
                  let posicion = posterior.attachments.firstIndex(where: { $0.id == adjunto.id }) else { return }
            posterior.attachments[posicion].status = .available
            self.detalles[id] = posterior
        }
        return AdjuntoFormularioRegistrado(id: adjunto.id, fileId: idArchivo, componentId: idComponente, rowId: idFila,
                                           displayName: archivo.nombre, status: .pending, rejectionCode: nil,
                                           rowVersion: actual.rowVersion)
    }

    func completarAdjunto(idArchivo: String) async throws {}

    func quitarAdjunto(id: String, idAdjunto: String) async throws -> String {
        await pausa()
        var actual = try detalle(id)
        actual.attachments.removeAll { $0.id == idAdjunto }
        actual.rowVersion = nuevaVersion()
        detalles[id] = actual
        return actual.rowVersion
    }

    func asegurarIdentificador(id: String, idComponente: String, idFila: String?, tipo: String,
                               valor: String) async throws -> IdentificadorAsegurado {
        await pausa()
        guard let normalizado = MotorFormulario.identificadorNormalizado(valor, tipo: tipo.lowercased()) else {
            throw ErrorAPI(estado: 422)
        }
        var actual = try detalle(id)
        actual.rowVersion = nuevaVersion()
        detalles[id] = actual
        return IdentificadorAsegurado(sensitiveRef: UUID().uuidString.lowercased(), last4: String(normalizado.suffix(4)),
                                      kind: tipo, rowVersion: actual.rowVersion)
    }

    func enviarFormulario(id: String, rowVersion: String) async throws -> ResultadoEnvioFormulario {
        await pausa(1)
        var actual = try detalle(id)
        guard actual.rowVersion == rowVersion else { throw ErrorSolicitudes.conflicto }
        let hallazgos = MotorFormulario.validar(actual.definition, actual.answers)
        guard hallazgos.isEmpty else {
            return ResultadoEnvioFormulario(submitted: false, status: nil, revisionNumber: nil, rowVersion: nil, issues: hallazgos)
        }
        actual.status = .submitted
        actual.readOnly = true
        actual.rowVersion = nuevaVersion()
        detalles[id] = actual
        if let posicion = formularios.firstIndex(where: { $0.id == id }) {
            formularios[posicion].status = .submitted
            formularios[posicion].progressPercent = 100
        }
        return ResultadoEnvioFormulario(submitted: true, status: .submitted, revisionNumber: 1, rowVersion: actual.rowVersion,
                                        issues: [])
    }

    func enlaceDeCopia(idArchivo: String) async throws -> URL {
        throw ErrorApp.mensaje("Los datos de muestra no incluyen la copia en PDF.")
    }
}

// MARK: - Datos de ejemplo

enum MuestrasSolicitudes {
    static let politica = PoliticaSubidaSolicitudes(
        folderType: "Documents", maxFileSizeBytes: 25 * 1024 * 1024,
        allowedExtensions: [".pdf", ".jpg", ".jpeg", ".png", ".heic", ".docx", ".xlsx", ".csv"],
        allowedContentTypes: [
            "application/pdf", "image/jpeg", "image/png", "image/heic",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "text/csv",
        ],
        accept: ".pdf,.jpg,.jpeg,.png,.heic,.docx,.xlsx,.csv")

    /// Clave civil a `dias` de hoy.
    private static func dia(_ dias: Int) -> String {
        FechasSolicitudes.claveDeHoy(zona: TimeZone.current.identifier, ahora: Date.now.addingTimeInterval(Double(dias) * 86_400))
    }
    private static func vence(_ dias: Int) -> String { "\(dia(dias))T23:59:59Z" }

    static func solicitudes() -> [SolicitudDocumento] {
        [
            SolicitudDocumento(
                id: "sol-w2", title: "W-2 de 2025",
                details: "De cada empleador que tuviste en 2025. Sirve una foto clara de las dos páginas.",
                status: .pending, dueAtUtc: vence(8), dueOn: dia(8), createdAtUtc: vence(-6)),
            SolicitudDocumento(
                id: "sol-1099", title: "1099-INT", details: "El que te envió tu banco por los intereses de 2025.",
                status: .rejected, dueAtUtc: vence(3), dueOn: dia(3), createdAtUtc: vence(-12),
                resolutionNote: "La foto está borrosa y no se lee el número de cuenta.",
                documents: [DocumentoSolicitud(id: "doc-1099", fileId: "f-1099", displayName: "1099-int.jpg", contentType: "image/jpeg",
                                               sizeBytes: 1_840_000, status: .available, uploadedAtUtc: vence(-4))]),
            SolicitudDocumento(
                id: "sol-banco", title: "Estado de cuenta de diciembre", details: nil,
                status: .submitted, dueAtUtc: vence(5), dueOn: dia(5), createdAtUtc: vence(-9),
                documents: [
                    DocumentoSolicitud(id: "doc-banco", fileId: "f-banco", displayName: "estado-diciembre.pdf",
                                       contentType: "application/pdf", sizeBytes: 482_000, status: .available, uploadedAtUtc: vence(-1)),
                    DocumentoSolicitud(id: "doc-banco2", fileId: "f-banco2", displayName: "anexo.pdf",
                                       contentType: "application/pdf", sizeBytes: 96_000, status: .pending, uploadedAtUtc: vence(-1)),
                ]),
            SolicitudDocumento(
                id: "sol-licencia", title: "Licencia de conducir", details: "Frente y reverso.",
                status: .accepted, createdAtUtc: vence(-20), resolutionNote: "Recibida, gracias.",
                documents: [DocumentoSolicitud(id: "doc-lic", fileId: "f-lic", displayName: "licencia.jpg", contentType: "image/jpeg",
                                               sizeBytes: 2_310_000, status: .available, uploadedAtUtc: vence(-18))]),
            SolicitudDocumento(
                id: "sol-1098", title: "Formulario 1098 de la hipoteca", details: nil,
                status: .cancelled, createdAtUtc: vence(-25)),
        ]
    }

    static func formularios() -> [ResumenFormulario] {
        [
            ResumenFormulario(id: "form-organizador", title: "Organizador fiscal 2025", status: .pending,
                              dueAtUtc: vence(15), dueOn: dia(15), isOverdue: false, progressPercent: 65),
            ResumenFormulario(id: "form-cambios", title: "Datos de tu negocio", status: .returned,
                              dueAtUtc: vence(2), dueOn: dia(2), isOverdue: false, progressPercent: 90, hasReviewMessage: true),
        ]
    }

    static func detalles() -> [String: DetalleFormulario] {
        let definicion = (try? JSONDecoder().decode(DefinicionFormulario.self, from: Data(definicionJSON.utf8)))
            ?? DefinicionFormulario(pages: [])
        let aviso = TextoEnriquecido(blocks: [
            BloqueTexto(type: "paragraph", children: [
                TrozoTexto(type: "text", text: "Usaremos la información de este formulario solo para preparar tu declaración de impuestos de 2025."),
            ]),
            BloqueTexto(type: "bulletList", items: [
                [TrozoTexto(type: "text", text: "No la compartimos con terceros sin tu permiso.")],
                [TrozoTexto(type: "text", text: "Puedes pedir una copia cuando quieras.", marks: ["bold"])],
            ]),
        ])
        let consentimiento = ConsentimientoFormulario(
            componentId: "c_consentimiento", noticeKey: "uso-de-datos", noticeVersionNumber: 2, mode: "acceptance",
            timing: "beforeSubmit", acceptanceText: "Acepto el uso de mis datos para preparar mi declaración.",
            blocking: true, language: "es", body: aviso, contentHash: nil, evidence: nil)
        let respuestas = RespuestasFormulario(values: [
            "c_nombre": .texto("Ana Rivera"),
            "c_correo": .texto("ana.rivera@ejemplo.com"),
            "c_telefono": .texto("+13055550142"),
            "c_estado_civil": .texto("married"),
            "c_propio": .booleano(false),
            "s_dependientes": .objeto(["rows": .lista([
                .objeto(["rowId": .texto("rw_a1b2c3d4e5"), "values": .objeto([
                    "c_dep_nombre": .texto("Lucía Rivera"), "c_dep_parentesco": .texto("child"),
                ])]),
            ])]),
        ])
        let organizador = DetalleFormulario(
            id: "form-organizador", title: "Organizador fiscal 2025",
            messageToClient: "Complétalo con calma: se guarda solo y puedes volver cuando quieras.",
            status: .pending, readOnly: false, dueAtUtc: vence(15), dueOn: dia(15), taxYear: 2025,
            definition: definicion, answers: respuestas, rowVersion: "v1", attachments: [], consents: [consentimiento],
            review: nil, summary: nil, prefilledComponentIds: ["c_nombre", "c_correo"],
            officeTimeZoneId: TimeZone.current.identifier)
        var devuelto = organizador
        devuelto.id = "form-cambios"
        devuelto.title = "Datos de tu negocio"
        devuelto.status = .returned
        devuelto.messageToClient = nil
        devuelto.dueAtUtc = vence(2)
        devuelto.dueOn = dia(2)
        devuelto.review = .init(message: "Casi listo. Revisa los dos campos marcados.", fieldComments: [
            ComentarioCampoFormulario(componentId: "c_telefono", rowId: nil, comment: "Este número no nos contesta. ¿Tienes otro?"),
            ComentarioCampoFormulario(componentId: "c_estado_civil", rowId: nil, comment: "Confirma tu estado civil al 31 de diciembre."),
        ])
        return [organizador.id: organizador, devuelto.id: devuelto]
    }

    /// Un asistente de tres pasos con todos los tipos de campo del esquema v1.
    private static let definicionJSON = #"""
    {
      "schemaVersion": 1, "title": "Organizador fiscal 2025", "purpose": "clientIntake", "presentation": "wizard",
      "settings": { "showProgress": true },
      "pages": [
        { "id": "p_datos", "title": "Tus datos",
          "description": { "type": "doc", "blocks": [ { "type": "paragraph", "children": [ { "type": "text", "text": "Confirma cómo te contactamos." } ] } ] },
          "sections": [
            { "id": "s_contacto", "title": "Contacto", "components": [
              { "id": "c_nombre", "type": "text", "label": "Nombre completo", "required": true, "props": { "maxLength": 120 } },
              { "id": "c_correo", "type": "email", "label": "Correo electrónico", "required": true },
              { "id": "c_telefono", "type": "phone", "label": "Teléfono", "props": { "defaultCountry": "US" } },
              { "id": "c_nacimiento", "type": "date", "label": "Fecha de nacimiento", "props": { "max": "today" } },
              { "id": "c_ssn", "type": "taxId", "label": "Número de Seguro Social o ITIN", "required": true, "props": { "kinds": ["ssn", "itin"] } },
              { "id": "c_direccion", "type": "address", "label": "Dirección de tu casa" }
            ] }
          ] },
        { "id": "p_ingresos", "title": "Ingresos y familia", "sections": [
            { "id": "s_ingresos", "title": "Ingresos", "components": [
              { "id": "c_aviso", "type": "callout", "props": { "tone": "info", "title": "Ten a mano tus formularios", "text": "W-2, 1099 y cualquier otro comprobante de ingresos de 2025." } },
              { "id": "c_estado_civil", "type": "select", "label": "Estado civil al 31 de diciembre", "required": true,
                "props": { "placeholder": "Elige una opción", "options": [ { "value": "single", "label": "Soltero(a)" }, { "value": "married", "label": "Casado(a)" }, { "value": "head", "label": "Cabeza de familia" } ] } },
              { "id": "c_propio", "type": "yesNo", "label": "¿Tuviste ingresos por cuenta propia?", "required": true, "props": { "yesLabel": "Sí", "noLabel": "No" } },
              { "id": "c_bruto", "type": "currency", "label": "Ingresos brutos por cuenta propia", "required": true,
                "visibleWhen": { "field": "c_propio", "op": "isTrue" }, "props": { "currency": "USD" } },
              { "id": "c_recibidos", "type": "checkboxGroup", "label": "¿Qué formularios recibiste?",
                "props": { "options": [ { "value": "w2", "label": "W-2" }, { "value": "1099nec", "label": "1099-NEC" }, { "value": "1099int", "label": "1099-INT" }, { "value": "1095a", "label": "1095-A" } ] } },
              { "id": "c_meses", "type": "number", "label": "Meses con seguro médico", "props": { "min": 0, "max": 12, "decimals": 0, "unitLabel": "meses" } }
            ] },
            { "id": "s_dependientes", "title": "Dependientes",
              "repeat": { "minRows": 0, "maxRows": 6, "addLabel": "Agregar dependiente", "rowLabel": "Dependiente" },
              "components": [
                { "id": "c_dep_nombre", "type": "text", "label": "Nombre", "required": true },
                { "id": "c_dep_nacimiento", "type": "date", "label": "Fecha de nacimiento", "props": { "max": "today" } },
                { "id": "c_dep_parentesco", "type": "radio", "label": "Parentesco",
                  "props": { "options": [ { "value": "child", "label": "Hijo(a)" }, { "value": "parent", "label": "Padre o madre" }, { "value": "other", "label": "Otro" } ] } }
              ] }
          ] },
        { "id": "p_cierre", "title": "Documentos y cierre", "sections": [
            { "id": "s_cierre", "title": "Para terminar", "components": [
              { "id": "c_titulo", "type": "heading", "props": { "text": "Comprobantes", "level": 3 } },
              { "id": "c_parrafo", "type": "paragraph", "props": { "text": "Adjunta lo que tengas; lo demás te lo pedimos después." } },
              { "id": "c_archivos", "type": "file", "label": "Comprobantes de ingresos", "props": { "maxFiles": 5, "instructions": "Fotos o PDF, hasta 5 archivos" } },
              { "id": "c_linea", "type": "divider" },
              { "id": "c_notas", "type": "textarea", "label": "¿Algo más que debamos saber?", "props": { "maxLength": 1000 } },
              { "id": "c_espacio", "type": "spacer", "props": { "size": 2 } },
              { "id": "c_consentimiento", "type": "consent", "label": "Uso de tus datos",
                "props": { "noticeKey": "uso-de-datos", "noticeVersionNumber": 2, "mode": "acceptance", "timing": "beforeSubmit", "acceptanceText": "Acepto el uso de mis datos para preparar mi declaración.", "blocking": true } },
              { "id": "c_confirmo", "type": "checkbox", "label": "Confirmación", "required": true, "props": { "text": "Confirmo que la información es correcta." } },
              { "id": "c_firma", "type": "signatureStep", "label": "Firma electrónica", "props": { "instructions": "Te llegará por correo cuando tu declaración esté lista." } }
            ] }
          ] }
      ]
    }
    """#
}
