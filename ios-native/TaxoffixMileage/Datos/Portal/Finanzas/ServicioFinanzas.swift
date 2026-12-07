import Foundation
import Observation

/// Finanzas del cliente (`customer-financial.component.ts` + `portal-financial.service.ts`): sus envíos de
/// estados de cuenta, el detalle de uno y el envío de uno nuevo.
@MainActor
protocol ServicioFinanzas: AnyObject, Observable {
    /// El módulo está disponible (`financial_insights` + `documents`, `financial.portal.import` y
    /// `cloudstorage.file.upload`). `.noDisponible(.permiso)` es el estado bloqueado: la oficina no
    /// habilitó el envío de estados de cuenta para este cliente.
    var disponibilidad: DisponibilidadArchivosPortal { get }
    /// Puede enviar estados de cuenta.
    var puedeEnviar: Bool { get }

    /// Página actual de envíos.
    var envios: [ResumenEnvioFinanzas] { get }
    /// Página actual, desde 1.
    var pagina: Int { get }
    var totalPaginas: Int { get }
    var cargandoLista: Bool { get }
    var errorLista: String? { get }

    /// Estados de cuenta elegidos para el próximo envío.
    var elegidos: [EstadoDeCuentaElegido] { get }
    /// Hay un envío en curso.
    var enviando: Bool { get }
    /// Error de validación o del envío.
    var errorEnvio: String? { get }

    /// Carga el acceso y la página actual. `silencioso` no muestra el estado de carga.
    func cargar(silencioso: Bool) async
    func irAPagina(_ pagina: Int) async
    /// Detalle de un envío.
    func envio(id: String) async throws -> EnvioFinanzas
    /// Añade archivos validando tipo, tamaño y cantidad (deja el mensaje en `errorEnvio` si no entran).
    func agregar(_ archivos: [ArchivoLocalPortal])
    func quitar(id: UUID)
    func descartarError()
    /// Sube lo que falte y crea el envío. Devuelve el envío creado, o nil si falló (ver `errorEnvio`).
    func enviar() async -> EnvioFinanzas?
}

extension ServicioFinanzas {
    func cargar() async { await cargar(silencioso: false) }
    /// Total de envíos de la página para el contenedor principal.
    var hayEnviosEnCurso: Bool { envios.contains { $0.documentCounts.hayPendientes } }
}

// MARK: - API

@MainActor @Observable
final class ServicioFinanzasAPI: ServicioFinanzas {
    private static let ruta = "/financial/portal/import-batches"

    private(set) var disponibilidad: DisponibilidadArchivosPortal = .disponible
    private(set) var puedeEnviar = true
    private(set) var envios: [ResumenEnvioFinanzas] = []
    private(set) var pagina = 1
    private(set) var totalPaginas = 1
    private(set) var cargandoLista = false
    private(set) var errorLista: String?
    private(set) var elegidos: [EstadoDeCuentaElegido] = []
    private(set) var enviando = false
    private(set) var errorEnvio: String?

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let acceso: AccesoArchivosPortal
    @ObservationIgnored private let subidor: SubidorArchivosPortal
    @ObservationIgnored private var cuenta: String?

    init(api: ClienteAPI, sesion: SesionCliente) {
        self.api = api
        self.sesion = sesion
        acceso = AccesoArchivosPortal(api: api)
        subidor = SubidorArchivosPortal(api: api, sesion: sesion)
    }

    func cargar(silencioso: Bool) async {
        if cuenta != sesion.identidad {
            cuenta = sesion.identidad
            envios = []
            elegidos = []
            pagina = 1
            totalPaginas = 1
            errorEnvio = nil
        }
        let reglas = await acceso.cargar()
        disponibilidad = reglas.estado(.finanzas)
        puedeEnviar = reglas.puede("financial.portal.import") && reglas.puede("cloudstorage.file.upload")
        guard disponibilidad.estaDisponible else { return }
        await cargarPagina(silencioso: silencioso)
    }

    func irAPagina(_ nueva: Int) async {
        guard nueva >= 1, nueva <= totalPaginas, nueva != pagina else { return }
        pagina = nueva
        await cargarPagina(silencioso: false)
    }

    func envio(id: String) async throws -> EnvioFinanzas {
        let codificado = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await api.pedir(.get, Self.ruta + "/\(codificado)")
    }

    func agregar(_ archivos: [ArchivoLocalPortal]) {
        guard !enviando, !archivos.isEmpty else { return }
        if let rechazo = ReglasFinanzas.rechazo(nuevos: archivos, yaElegidos: elegidos.count) {
            errorEnvio = rechazo
            return
        }
        errorEnvio = nil
        elegidos += archivos.map { EstadoDeCuentaElegido(archivo: $0) }
    }

    func quitar(id: UUID) {
        guard !enviando else { return }
        elegidos.removeAll { $0.id == id }
    }

    func descartarError() { errorEnvio = nil }

    func enviar() async -> EnvioFinanzas? {
        guard puedeEnviar, !enviando, !elegidos.isEmpty else { return nil }
        enviando = true
        errorEnvio = nil
        defer { enviando = false }
        do {
            for elegido in elegidos where elegido.idArchivo == nil {
                marcar(elegido.id, estado: .subiendo)
                do {
                    let idArchivo = try await subidor.subir(elegido.archivo, tipoContenido: ReglasFinanzas.tipoContenido(elegido.archivo.nombre))
                    marcar(elegido.id, estado: .subido, idArchivo: idArchivo)
                } catch {
                    marcar(elegido.id, estado: .listo)
                    throw error
                }
            }
            let creado: EnvioFinanzas = try await api.pedir(.post, Self.ruta, cuerpo: NuevoEnvioFinanzas(fileIds: elegidos.compactMap(\.idArchivo)))
            elegidos = []
            pagina = 1
            await cargarPagina(silencioso: true)
            return creado
        } catch {
            if !(error is CancellationError) { errorEnvio = MensajesFinanzas.deError(error) }
            return nil
        }
    }

    // MARK: Interior

    private func marcar(_ id: UUID, estado: EstadoArchivoFinanzas, idArchivo: String? = nil) {
        guard let indice = elegidos.firstIndex(where: { $0.id == id }) else { return }
        elegidos[indice].estado = estado
        if let idArchivo { elegidos[indice].idArchivo = idArchivo }
    }

    private func cargarPagina(silencioso: Bool) async {
        if !silencioso { cargandoLista = true }
        defer { cargandoLista = false }
        let pedida = pagina
        do {
            let resultado: PaginaEnviosFinanzas = try await api.pedir(
                .get, Self.ruta, consulta: ["page": String(pedida), "pageSize": String(ReglasFinanzas.tamanoPagina)])
            guard pedida == pagina else { return }
            envios = resultado.items
            totalPaginas = max(1, resultado.totalPages ?? 1)
            errorLista = nil
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            // Un refresco silencioso que falla no tapa la lista que ya se ve.
            if !silencioso || envios.isEmpty { errorLista = MensajesFinanzas.deError(error) }
        }
    }
}

// MARK: - Muestra

@MainActor @Observable
final class ServicioFinanzasMuestra: ServicioFinanzas {
    private(set) var disponibilidad: DisponibilidadArchivosPortal = .disponible
    private(set) var puedeEnviar = true
    private(set) var envios: [ResumenEnvioFinanzas] = []
    private(set) var pagina = 1
    private(set) var totalPaginas = 2
    private(set) var cargandoLista = false
    private(set) var errorLista: String?
    private(set) var elegidos: [EstadoDeCuentaElegido] = []
    private(set) var enviando = false
    private(set) var errorEnvio: String?

    @ObservationIgnored private var todos: [EnvioFinanzas] = ServicioFinanzasMuestra.envioDeMuestra

    init() {}

    private static func documento(_ id: String, _ estado: EstadoImportacionFinanzas, motivo: String? = nil) -> DocumentoImportacionFinanzas {
        DocumentoImportacionFinanzas(id: id, fileId: "arch-\(id)", status: estado, failureReason: motivo)
    }

    private static var envioDeMuestra: [EnvioFinanzas] {
        func hace(_ dias: Double) -> Date { Date.now.addingTimeInterval(-dias * 86_400) }
        return [
            EnvioFinanzas(id: "env-1", createdAtUtc: hace(3), documents: [
                documento("1a", .processing), documento("1b", .awaitingScan), documento("1c", .completed)]),
            EnvioFinanzas(id: "env-2", createdAtUtc: hace(49), documents: [
                documento("2a", .completed), documento("2b", .failed, motivo: "InvalidPdf")]),
            EnvioFinanzas(id: "env-3", createdAtUtc: hace(98), documents: [
                documento("3a", .completed), documento("3b", .needsReview), documento("3c", .completed), documento("3d", .completed)]),
        ] + (4...12).map { n in
            EnvioFinanzas(id: "env-\(n)", createdAtUtc: hace(Double(n) * 40), documents: [documento("\(n)a", .completed)])
        }
    }

    private static func resumen(_ envio: EnvioFinanzas) -> ResumenEnvioFinanzas {
        var conteos = ConteosEnvioFinanzas(total: envio.documents.count)
        for documento in envio.documents {
            switch documento.status {
            case .awaitingScan: conteos.awaitingScan += 1
            case .ready: conteos.ready += 1
            case .processing: conteos.processing += 1
            case .completed: conteos.completed += 1
            case .needsReview: conteos.needsReview += 1
            case .rejected: conteos.rejected += 1
            case .failed: conteos.failed += 1
            }
        }
        return ResumenEnvioFinanzas(id: envio.id, createdAtUtc: envio.createdAtUtc, documentCounts: conteos)
    }

    private func paginar() {
        let tamano = ReglasFinanzas.tamanoPagina
        totalPaginas = max(1, Int((Double(todos.count) / Double(tamano)).rounded(.up)))
        pagina = min(pagina, totalPaginas)
        envios = todos.dropFirst((pagina - 1) * tamano).prefix(tamano).map(Self.resumen)
    }

    func cargar(silencioso: Bool) async {
        if !silencioso && envios.isEmpty { cargandoLista = true }
        try? await Task.sleep(for: .seconds(0.35))
        paginar()
        cargandoLista = false
    }

    func irAPagina(_ nueva: Int) async {
        guard nueva >= 1, nueva <= totalPaginas, nueva != pagina else { return }
        pagina = nueva
        paginar()
    }

    func envio(id: String) async throws -> EnvioFinanzas {
        try? await Task.sleep(for: .seconds(0.3))
        guard let envio = todos.first(where: { $0.id == id }) else { throw ErrorAPI(estado: 404, codigo: "Import.BatchNotFound") }
        return envio
    }

    func agregar(_ archivos: [ArchivoLocalPortal]) {
        guard !enviando, !archivos.isEmpty else { return }
        if let rechazo = ReglasFinanzas.rechazo(nuevos: archivos, yaElegidos: elegidos.count) {
            errorEnvio = rechazo
            return
        }
        errorEnvio = nil
        elegidos += archivos.map { EstadoDeCuentaElegido(archivo: $0) }
    }

    func quitar(id: UUID) {
        guard !enviando else { return }
        elegidos.removeAll { $0.id == id }
    }

    func descartarError() { errorEnvio = nil }

    func enviar() async -> EnvioFinanzas? {
        guard !enviando, !elegidos.isEmpty else { return nil }
        enviando = true
        defer { enviando = false }
        for indice in elegidos.indices {
            elegidos[indice].estado = .subiendo
            try? await Task.sleep(for: .seconds(0.5))
            elegidos[indice].estado = .subido
            elegidos[indice].idArchivo = UUID().uuidString
        }
        let nuevo = EnvioFinanzas(id: "env-\(UUID().uuidString.prefix(8))", createdAtUtc: .now,
                                  documents: elegidos.indices.map { Self.documento("n\($0)", .awaitingScan) })
        todos.insert(nuevo, at: 0)
        elegidos = []
        pagina = 1
        paginar()
        return nuevo
    }
}
