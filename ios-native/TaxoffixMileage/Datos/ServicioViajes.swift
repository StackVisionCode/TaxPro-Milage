import Foundation
import Observation

/// Recorridos, estadísticas y tasa del IRS. Equivale a `trip.service.ts`.
/// Las pantallas leen `viajes`, `estadisticas`, `cargando`, `operacionesPendientes` y `errorSincronizacion` (observables).
@MainActor
protocol ServicioViajes: AnyObject, Observable {
    /// Último listado cargado (más recientes primero), con los pendientes de confirmar al inicio.
    var viajes: [Viaje] { get }
    /// Últimas estadísticas cargadas; nil hasta la primera carga o al cambiar de cuenta.
    var estadisticas: EstadisticasUsuario? { get }
    var cargando: Bool { get }
    /// Operaciones de recorridos que el servidor aún no confirma.
    var operacionesPendientes: Int { get }
    var errorSincronizacion: String? { get }
    /// Viajes guardados en el iPhone que faltan por sincronizar.
    var viajesSinSincronizar: Int { get }
    /// Los 10 más recientes del último listado.
    var viajesRecientes: [Viaje] { get }

    /// Lista los recorridos. Sin `page` recorre todas las páginas; sin conexión devuelve la última copia guardada.
    @discardableResult func cargarViajes(_ filtros: FiltrosViaje) async throws -> [Viaje]
    /// Detalle con la ruta completa. Un recorrido pendiente se devuelve desde el iPhone.
    func viaje(id: String) async throws -> Viaje?
    /// Cambia el propósito y/o las notas de un recorrido ya confirmado.
    func actualizarViaje(id: String, proposito: PropositoViaje?, notas: String?) async throws -> Viaje
    func eliminarViaje(id: String) async throws
    /// Tasa del IRS para un propósito. Sin tasa publicada, `mileageRate` es nil.
    func configuracionMillaje(proposito: PropositoViaje) async throws -> ConfiguracionMillaje
    @discardableResult func cargarEstadisticas() async throws -> EstadisticasUsuario
    /// Millas por día de los últimos 7 días (gráfico del panel).
    func millajeUltimosSieteDias() async throws -> [MillajeDiario]
    /// Fuerza el envío de lo pendiente.
    func sincronizarPendientes() async throws
    /// CSV con lo pendiente de una cuenta (nil = la activa); nil si no hay nada. No borra nada.
    func exportarPendientes(ambito: String?) throws -> URL?
    func limpiarCache()
}

extension ServicioViajes {
    @discardableResult func cargarViajes() async throws -> [Viaje] { try await cargarViajes(FiltrosViaje()) }
    func viajes(desde: Date, hasta: Date) async throws -> [Viaje] {
        try await cargarViajes(FiltrosViaje(startDate: desde, endDate: hasta))
    }
    func configuracionMillaje() async throws -> ConfiguracionMillaje { try await configuracionMillaje(proposito: .negocios) }
    /// Las estadísticas ya cargadas o, si no hay, las pide.
    func estadisticasGuardadas() async throws -> EstadisticasUsuario {
        if let estadisticas { return estadisticas }
        return try await cargarEstadisticas()
    }
}

/// Suma de deducciones y recorridos deducibles que aún no tienen importe.
struct TotalDeduccion: Equatable {
    var importe = 0.0
    var sinCalculo = 0
}

/// Deducción estimada con la tasa del IRS. El importe lo calcula el servidor. Equivale a `trip-deduction.ts`.
enum Deducciones {
    static let avisoMudanza = "La mudanza solo es deducible para militares en servicio activo y personal de la comunidad de inteligencia."

    /// Sin respuesta del servidor el cálculo está pendiente.
    static func estado(_ viaje: Viaje) -> EstadoDeduccion {
        if viaje.status == .cancelado { return .cancelado }
        if viaje.purpose == .personal { return .noDeducible }
        if viaje.pendiente { return .pendiente }
        if let deduccion = viaje.deduction { return deduccion.status }
        return viaje.estimatedAmount == nil ? .pendiente : .calculada
    }

    static func importe(_ viaje: Viaje) -> Double? {
        guard estado(viaje) == .calculada else { return nil }
        if let deduccion = viaje.deduction { return deduccion.amount }
        return viaje.estimatedAmount
    }

    /// "$8.36" o el motivo por el que no hay importe.
    static func texto(_ viaje: Viaje) -> String {
        importe(viaje).map(dolares) ?? motivo(estado(viaje))
    }

    static func motivo(_ estado: EstadoDeduccion) -> String {
        switch estado {
        case .calculada, .pendiente: return "Cálculo pendiente"
        case .noDeducible: return "Personal, no deducible"
        case .faltaTasa: return "Falta la tasa del IRS para esta fecha"
        case .cancelado: return "Viaje cancelado"
        }
    }

    static func total(_ viajes: [Viaje]) -> TotalDeduccion {
        let deducibles = viajes.filter { $0.status == .completado && $0.purpose != .personal }
        let importes = deducibles.compactMap { importe($0) }
        return TotalDeduccion(importe: importes.reduce(0, +), sinCalculo: deducibles.count - importes.count)
    }

    static func total(importes: [ImporteEstimado]) -> Double {
        importes.filter { $0.currency == Entorno.App.moneda }.reduce(0) { $0 + $1.amount }
    }

    /// Tasa y vigencia con que se calculó, más el aviso de mudanza.
    static func notas(_ viaje: Viaje) -> [String] {
        var notas: [String] = []
        if estado(viaje) == .calculada, let deduccion = viaje.deduction, let tasa = deduccion.ratePerMile {
            notas.append("Tasa del IRS: \(textoTasa(tasa)) por milla\(vigencia(deduccion)).")
        }
        if viaje.purpose == .mudanza { notas.append(avisoMudanza) }
        return notas
    }

    /// Recorrido en curso: "$8.36" o el motivo por el que aún no se puede estimar.
    static func textoEnCurso(proposito: PropositoViaje?, millas: Double, tasa: Double?) -> String {
        if proposito == .personal { return motivo(.noDeducible) }
        return tasa.map { dolares(millas * $0) } ?? motivo(.pendiente)
    }

    static func dolares(_ importe: Double) -> String {
        importe.formatted(.currency(code: "USD").precision(.fractionLength(2)).locale(Locale(identifier: "en_US")))
    }

    /// Las tasas del IRS pueden llevar medio centavo: "$0.725".
    static func textoTasa(_ tasa: Double) -> String {
        tasa.formatted(.currency(code: "USD").precision(.fractionLength(2...4)).locale(Locale(identifier: "en_US")))
    }

    private static func vigencia(_ deduccion: DeduccionViaje) -> String {
        guard let desde = deduccion.effectiveFrom.flatMap(fechaCalendario),
              let hasta = deduccion.effectiveTo.flatMap(fechaCalendario) else { return "" }
        return ", vigente del \(desde) al \(hasta)"
    }

    /// "2026-01-01" → "1 ene 2026", sin pasar por la zona horaria.
    private static func fechaCalendario(_ texto: String) -> String? {
        let meses = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        let partes = texto.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard partes.count == 3, (1...12).contains(partes[1]) else { return nil }
        return "\(partes[2]) \(meses[partes[1] - 1]) \(partes[0])"
    }
}

/// Filtros del historial. Se aplican en el iPhone sobre el listado completo, igual que `history.page.ts`.
struct FiltroHistorial: Equatable {
    enum Rapido: String, CaseIterable, Identifiable {
        case hoy = "today", semana = "week", mes = "month", todo = "all"
        var id: String { rawValue }
        var etiqueta: String {
            switch self {
            case .hoy: return "Hoy"
            case .semana: return "Semana"
            case .mes: return "Mes"
            case .todo: return "Todo"
            }
        }
    }

    var busqueda = ""
    /// nil = todos los propósitos.
    var proposito: PropositoViaje? = nil
    var desde: Date? = nil
    var hasta: Date? = nil
    /// nil cuando las fechas se eligieron a mano.
    var rapido: Rapido? = nil

    /// Arranca en "mes", como la app híbrida.
    init(rapido: Rapido = .mes, ahora: Date = .now) { aplicar(rapido, ahora: ahora) }

    mutating func aplicar(_ filtro: Rapido, ahora: Date = .now) {
        let calendario = Calendar.current
        rapido = filtro
        hasta = ahora
        switch filtro {
        case .hoy: desde = calendario.startOfDay(for: ahora)
        case .semana: desde = calendario.date(byAdding: .day, value: -7, to: ahora)
        case .mes:
            let mes = calendario.dateInterval(of: .month, for: ahora)
            desde = mes?.start
            hasta = mes.map { $0.end.addingTimeInterval(-1) } ?? ahora
        case .todo: desde = FechasAPI.fecha("2020-01-01")
        }
    }

    mutating func fijarFechas(desde: Date?, hasta: Date?) {
        self.desde = desde
        self.hasta = hasta
        rapido = nil
    }

    mutating func restablecer() {
        busqueda = ""
        proposito = nil
        aplicar(.mes)
    }

    func aplicar(a viajes: [Viaje]) -> [Viaje] {
        var resultado = viajes
        let consulta = busqueda.trimmingCharacters(in: .whitespaces).lowercased()
        if !consulta.isEmpty {
            resultado = resultado.filter {
                $0.purpose.rawValue.contains(consulta) || $0.purpose.etiqueta.lowercased().contains(consulta)
                    || Self.fechaTexto($0.startTime).lowercased().contains(consulta)
            }
        }
        if let proposito { resultado = resultado.filter { $0.purpose == proposito } }
        if let desde, let hasta {
            // El día final cuenta completo
            let inicioFin = Calendar.current.startOfDay(for: hasta)
            let fin = Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: inicioFin) ?? hasta
            resultado = resultado.filter { $0.startTime >= desde && $0.startTime <= fin }
        }
        return resultado
    }

    func totalMillas(_ viajes: [Viaje]) -> Double { aplicar(a: viajes).reduce(0) { $0 + $1.distanceMiles } }
    func deduccionTotal(_ viajes: [Viaje]) -> TotalDeduccion { Deducciones.total(aplicar(a: viajes)) }

    private static func fechaTexto(_ fecha: Date) -> String {
        fecha.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().locale(Locale(identifier: "es")))
    }
}

/// Recorridos contra la API /mobile.
@MainActor @Observable
final class ServicioViajesAPI: ServicioViajes {
    private(set) var viajes: [Viaje] = []
    private(set) var estadisticas: EstadisticasUsuario?
    private(set) var cargando = false
    var operacionesPendientes: Int { cola.pendientes }
    var errorSincronizacion: String? { cola.error }
    var viajesSinSincronizar: Int { cola.viajesSinSincronizar }
    func exportarPendientes(ambito: String?) throws -> URL? { try ExportadorViajes.archivo(cola.porExportar(ambito: ambito)) }
    var viajesRecientes: [Viaje] { Array(viajes.prefix(10)) }

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let cola: ColaViajes
    @ObservationIgnored private let almacen: AlmacenLocal
    private let ruta = Entorno.Rutas.viajes

    init(api: ClienteAPI, sesion: SesionCliente, cola: ColaViajes, almacen: AlmacenLocal) {
        self.api = api
        self.sesion = sesion
        self.cola = cola
        self.almacen = almacen
        var cuenta = sesion.identidad
        sesion.alCambiar { [weak self] _ in
            // La app híbrida vacía la caché con cada token; aquí solo al cambiar de cuenta, para que una
            // renovación de sesión no deje las pantallas en blanco.
            guard let self, self.sesion.identidad != cuenta else { return }
            cuenta = self.sesion.identidad
            self.limpiarCache()
        }
        cola.alConfirmar { [weak self] dto in
            guard let self else { return }
            let anterior = self.viajes.first { $0.id == dto.id || $0.id == dto.clientTripId }
            self.insertar(Viaje(movil: dto, ruta: anterior?.route ?? []))
        }
    }

    private func consulta(_ filtros: FiltrosViaje, pagina: Int) -> [String: String] {
        var valores = [
            "page": String(pagina),
            "size": String(filtros.limit ?? 100),
            "sortBy": (filtros.sortBy ?? .fecha).rawValue,
            "sortOrder": (filtros.sortOrder ?? .descendente).rawValue,
        ]
        if let inicio = filtros.startDate { valores["startDate"] = FechasAPI.texto(inicio) }
        if let fin = filtros.endDate { valores["endDate"] = FechasAPI.texto(fin) }
        if let proposito = filtros.purpose { valores["purpose"] = proposito.rawValue }
        if let estado = filtros.status { valores["status"] = estado.rawValue }
        if let minimo = filtros.minDistance { valores["minDistanceMiles"] = Self.numero(minimo) }
        if let maximo = filtros.maxDistance { valores["maxDistanceMiles"] = Self.numero(maximo) }
        return valores
    }

    @discardableResult
    func cargarViajes(_ filtros: FiltrosViaje) async throws -> [Viaje] {
        cargando = true
        defer { cargando = false }
        return try await traerViajes(filtros, publicar: true)
    }

    /// `publicar`: deja el resultado en `viajes`. El estimado del mes consulta sin pisar el listado de las pantallas.
    private func traerViajes(_ filtros: FiltrosViaje, publicar: Bool) async throws -> [Viaje] {
        let ambito = try cola.ambito()
        var filas: [Viaje] = []
        do {
            var todos: [ViajeMovil] = []
            var pagina = filtros.page ?? 1
            while true {
                let resultado: PaginaMovil<ViajeMovil> = try await api.pedir(.get, ruta, consulta: consulta(filtros, pagina: pagina))
                todos += resultado.items
                guard filtros.page == nil, resultado.hasMore else { break }
                pagina = resultado.page + 1
            }
            guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la consulta") }
            let pendientes = try cola.viajesPendientes()
            let confirmados = todos.map { Viaje(movil: $0) }.filter { v in !pendientes.contains { $0.clientTripId == v.clientTripId } }
            filas = (pendientes + confirmados).sorted { $0.startTime > $1.startTime }
            if publicar, filtros.page == nil, let texto = String(data: try JSONEncoder.api.encode(filas), encoding: .utf8) {
                almacen.escribir(ClavesAlmacen.cacheViajes(ambito), texto)
            }
        } catch let error as ErrorAPI where error.sinConexion {
            filas = try viajesSinConexion(ambito)
        }
        if publicar, sesion.ambitoActual == ambito { viajes = filas }
        return filas
    }

    func viaje(id: String) async throws -> Viaje? {
        let ambito = try cola.ambito()
        if let pendiente = try cola.viajesPendientes().first(where: { $0.id == id || $0.clientTripId == id }) { return pendiente }
        let rutaViaje = "\(ruta)/\(ColaViajes.segmento(id))"
        let dto: ViajeMovil = try await api.pedir(.get, rutaViaje)
        var puntos: [PuntoGPS] = []
        var despues = -1
        var hayMas = true
        while hayMas {
            let pagina: PaginaPuntos = try await api.pedir(.get, "\(rutaViaje)/points", consulta: ["after": String(despues), "size": "512"])
            puntos += pagina.items.map(\.puntoGPS)
            hayMas = pagina.hasMore
            if hayMas && pagina.nextAfter <= despues { throw ErrorApp.mensaje("El cursor de la ruta no avanzó.") }
            despues = pagina.nextAfter
        }
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la consulta") }
        let viaje = Viaje(movil: dto, ruta: puntos)
        insertar(viaje)
        return viaje
    }

    func actualizarViaje(id: String, proposito: PropositoViaje?, notas: String?) async throws -> Viaje {
        let ambito = try cola.ambito()
        try await cola.vaciar()
        let actual: ViajeMovil = try await api.pedir(.get, "\(ruta)/\(ColaViajes.segmento(id))")
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la edición") }
        let notasFinales = notas ?? actual.notes
        let dto = try await cola.mutar(actual, tipo: .edit, campos: [
            "purpose": .texto((proposito ?? actual.purpose).rawValue),
            "notes": notasFinales.map { .texto($0) } ?? .nulo,
        ])
        guard let dto else { throw ErrorApp.mensaje("No se confirmó el cambio.") }
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la edición") }
        let viaje = Viaje(movil: dto, ruta: viajes.first { $0.id == id }?.route ?? [])
        insertar(viaje)
        return viaje
    }

    func eliminarViaje(id: String) async throws {
        let ambito = try cola.ambito()
        try await cola.vaciar()
        let actual: ViajeMovil = try await api.pedir(.get, "\(ruta)/\(ColaViajes.segmento(id))")
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("el borrado") }
        _ = try await cola.mutar(actual, tipo: .delete)
        guard sesion.ambitoActual == ambito else { return }
        viajes.removeAll { $0.id == id }
    }

    /// Cierra el recorrido en la cola y devuelve cómo mostrarlo: confirmado si el servidor ya respondió,
    /// pendiente (`syncState == .pendiente`, sin importe) si no. Lo usa `ServicioTracking`.
    /// `en`: cuándo terminó el viaje.
    func finalizarTracking(_ estado: EstadoTracking, en fin: Date) throws -> Viaje {
        let ambito = try cola.ambito()
        try cola.registrar(estado, accion: .complete, en: FechasAPI.ms(fin))
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("el guardado") }
        guard let idViaje = estado.tripId, let primero = estado.routePoints.first else {
            throw ErrorApp.mensaje("El recorrido necesita un vehículo y un punto inicial.")
        }
        let viaje: Viaje
        // Una confirmación anterior "en curso" no se puede mostrar como cierre confirmado
        if let dto = try cola.ultimo(idViaje), dto.status == .completado {
            viaje = Viaje(movil: dto, ruta: estado.routePoints)
        } else {
            let inicio = FechasAPI.fecha(ms: estado.startTime ?? primero.timestamp)
            viaje = Viaje(id: idViaje, clientTripId: idViaje, estimatedAmount: nil, syncState: .pendiente,
                          vehicleId: estado.vehicleId, startTime: inicio, endTime: fin, status: .completado,
                          purpose: estado.purpose ?? .negocios, startLocation: primero, endLocation: estado.routePoints.last,
                          route: estado.routePoints, distanceMiles: estado.currentDistance,
                          distanceKm: estado.currentDistance * 1.609344, durationSeconds: Double(estado.elapsedTime),
                          createdAt: inicio, updatedAt: .now)
        }
        insertar(viaje)
        return viaje
    }

    func configuracionMillaje(proposito: PropositoViaje) async throws -> ConfiguracionMillaje {
        try await api.pedir(.get, Entorno.Rutas.configuracionMillaje, consulta: ["purpose": proposito.rawValue])
    }

    @discardableResult
    func cargarEstadisticas() async throws -> EstadisticasUsuario {
        let ambito = try cola.ambito()
        let dto: EstadisticasMovil = try await api.pedir(.get, Entorno.Rutas.estadisticas, consulta: ["timeZone": sesion.zonaHoraria])
        let resultado = Self.estadisticas(dto)
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la consulta") }
        estadisticas = resultado
        return resultado
    }

    static func estadisticas(_ dto: EstadisticasMovil) -> EstadisticasUsuario {
        let importes = dto.estimatedAmounts ?? []
        var porProposito: [PropositoViaje: Double] = [:]
        for proposito in PropositoViaje.allCases { porProposito[proposito] = 0 }
        for fila in dto.milesByPurpose ?? [] { porProposito[fila.purpose] = fila.miles }
        return EstadisticasUsuario(
            totalTrips: dto.totalTrips ?? 0, totalMiles: dto.totalMiles ?? 0, totalKilometers: dto.totalKilometers ?? 0,
            totalDurationSeconds: dto.totalDurationSeconds ?? 0,
            totalDeductionAmount: Deducciones.total(importes: importes),
            deductionThisMonth: dto.deductionThisMonth ?? 0, deductionThisYear: dto.deductionThisYear ?? 0,
            estimatedAmounts: importes, tripsWithoutRate: dto.tripsWithoutRate ?? 0,
            tripsThisWeek: dto.tripsThisWeek ?? 0, milesThisWeek: dto.milesThisWeek ?? 0,
            tripsThisMonth: dto.tripsThisMonth ?? 0, milesThisMonth: dto.milesThisMonth ?? 0,
            tripsThisYear: dto.tripsThisYear ?? 0, milesThisYear: dto.milesThisYear ?? 0,
            averageTripMiles: dto.averageTripMiles ?? 0, averageTripDuration: dto.averageTripDuration ?? 0,
            averageTripsPerWeek: 0, milesByPurpose: porProposito, timeZone: dto.timeZone)
    }

    func millajeUltimosSieteDias() async throws -> [MillajeDiario] {
        try await api.pedir(.get, Entorno.Rutas.estadisticasDiarias, consulta: ["days": "7", "timeZone": sesion.zonaHoraria])
    }

    func sincronizarPendientes() async throws { try await cola.vaciar() }

    func limpiarCache() {
        viajes = []
        estadisticas = nil
        cargando = false
    }

    private func viajesSinConexion(_ ambito: String) throws -> [Viaje] {
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("la consulta") }
        var guardados: [Viaje] = []
        if let texto = almacen.leer(ClavesAlmacen.cacheViajes(ambito)) {
            guardados = (try? JSONDecoder.api.decode([Viaje].self, from: Data(texto.utf8))) ?? []
        }
        let pendientes = try cola.viajesPendientes()
        return pendientes + guardados.filter { v in !pendientes.contains { $0.clientTripId == v.clientTripId } }
    }

    private func insertar(_ viaje: Viaje) {
        viajes = [viaje] + viajes.filter { $0.id != viaje.id && ($0.clientTripId == nil || $0.clientTripId != viaje.clientTripId) }
    }

    private static func numero(_ valor: Double) -> String {
        valor.rounded() == valor ? String(Int(valor)) : String(valor)
    }
}
