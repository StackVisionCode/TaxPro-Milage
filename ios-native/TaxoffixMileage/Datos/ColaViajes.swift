import Foundation
import Network
import Observation
import UIKit

/// Acción que cambia el estado de un recorrido en el servidor.
enum AccionCola: String, Codable {
    case tracking, pause, resume, complete, cancel
}

/// Cola durable de recorridos por cuenta. Equivale a `mobile-trip-sync.service.ts` y guarda el mismo JSON
/// (`mobile_sync_v1:<oficina>:<cliente>:<usuario>`), así que lo pendiente de la app híbrida se sigue enviando.
///
/// - Cada operación conserva su secuencia, su fecha y su contenido en todos los reintentos: el servidor
///   las reconoce por `clientTripId` + `sequence` y no las aplica dos veces.
/// - La confirmación del servidor se guarda antes de retirar la operación.
/// - Sin conexión nada se pierde: se reintenta al recuperar la red, al volver al primer plano y al renovar la sesión.
/// - La cola de una cuenta nunca se envía con la sesión de otra.
@MainActor @Observable
final class ColaViajes {
    enum TipoOperacion: String, Codable { case start, tracking, pause, resume, complete, cancel, edit, delete }

    struct Operacion: Codable, Equatable {
        var kind: TipoOperacion
        var body: ValorJSON
    }

    struct ViajeEnCola: Codable {
        var clientTripId: String
        var serverId: String?
        var vehicleId: String
        var revision: Int
        var pointSequence: Int
        var routeCount: Int
        var observedAt: Double
        var status: EstadoViaje
        var operations: [Operacion]
        var ack: ViajeMovil?
        var local: Viaje?
        /// Rechazo comercial de Mobile: la operación se conserva y la cola sigue con los demás viajes.
        var held: RechazoAcceso? = nil
    }

    struct Diario: Codable {
        var version = 1
        var trips: [String: ViajeEnCola] = [:]
    }

    /// Operaciones que faltan por confirmar en la cuenta activa.
    private(set) var pendientes = 0
    /// Viajes con algo por confirmar en la cuenta activa.
    private(set) var viajesSinSincronizar = 0
    /// Último error de sincronización; nil cuando la cola quedó vacía.
    private(set) var error: String?

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let almacen: AlmacenLocal
    @ObservationIgnored private var vuelos: [String: Task<Void, Error>] = [:]
    @ObservationIgnored private var confirmaciones: [(ViajeMovil) -> Void] = []
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var conectado = true

    init(api: ClienteAPI, sesion: SesionCliente, almacen: AlmacenLocal) {
        self.api = api
        self.sesion = sesion
        self.almacen = almacen
        sesion.alCambiar { [weak self] token in
            if token != nil {
                self?.programar()
            } else {
                self?.pendientes = 0
                self?.viajesSinSincronizar = 0
                self?.error = nil
            }
        }
        // Al recuperar la red
        monitor.pathUpdateHandler = { [weak self] camino in
            let hayRed = camino.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let antes = self.conectado
                self.conectado = hayRed
                if hayRed && !antes { self.programar() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.taxoffix.mileage.red"))
        // Al volver al primer plano
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.programar() }
        }
        if sesion.tokenAcceso != nil { programar() }
    }

    /// Avisa cada vez que el servidor confirma una operación (equivale a `acknowledged$`).
    func alConfirmar(_ bloque: @escaping (ViajeMovil) -> Void) { confirmaciones.append(bloque) }

    // MARK: Ámbito y almacenamiento

    func ambito() throws -> String { try sesion.ambito() }
    func claveTracking() throws -> String { ClavesAlmacen.tracking(try ambito()) }

    private func mismaCuenta(_ ambito: String) -> Bool { sesion.ambitoActual == ambito }

    private func leer(_ ambito: String) throws -> Diario {
        guard let texto = almacen.leer(ClavesAlmacen.cola(ambito)) else { return Diario() }
        guard let diario = try? JSONDecoder.api.decode(Diario.self, from: Data(texto.utf8)), diario.version == 1 else {
            throw ErrorApp.mensaje("No se puede leer la cola de recorridos.")
        }
        return diario
    }

    private func guardar(_ ambito: String, _ diario: Diario) throws {
        guard let texto = String(data: try JSONEncoder.api.encode(diario), encoding: .utf8) else {
            throw ErrorApp.mensaje("No se pudo guardar la cola de recorridos.")
        }
        almacen.escribir(ClavesAlmacen.cola(ambito), texto)
        if mismaCuenta(ambito) {
            pendientes = diario.trips.values.reduce(0) { $0 + $1.operations.count }
            viajesSinSincronizar = diario.trips.values.filter { !$0.operations.isEmpty }.count
        }
    }

    private func programar() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do { try await self.vaciar() }
            catch is CancellationError {}
            catch {
                self.error = (error as? ErrorAPI)?.mensajeServidor ?? (error as? LocalizedError)?.errorDescription ?? "Sincronización pendiente."
            }
        }
    }

    private func punto(_ p: PuntoGPS, _ secuencia: Int) -> ValorJSON {
        var o: [String: ValorJSON] = [
            "sequence": .entero(secuencia),
            "observedAt": .texto(FechasAPI.texto(ms: p.timestamp)),
            "latitude": .numero(p.latitude),
            "longitude": .numero(p.longitude),
            "accuracyMeters": .numero(p.accuracy ?? 0),
        ]
        if let velocidad = p.speed, velocidad >= 0 { o["speedMetersPerSecond"] = .numero(velocidad) }
        if let altitud = p.altitude { o["altitudeMeters"] = .numero(altitud) }
        if let rumbo = p.heading, rumbo >= 0 { o["heading"] = .numero(rumbo) }
        return .objeto(o)
    }

    // MARK: Registrar

    /// Deja la petición guardada de forma durable; estar sin conexión no borra el recorrido.
    /// Con `.tracking` solo agrega los puntos nuevos (en bloques de hasta 256).
    /// `en`: cuándo ocurrió la acción (ms), si no es ahora.
    func registrar(_ estado: EstadoTracking, accion: AccionCola = .tracking, en momento: Double? = nil) throws {
        let ambito = try ambito()
        defer { programar() }
        var diario = try leer(ambito)
        guard let idViaje = estado.tripId, let idVehiculo = estado.vehicleId, let primero = estado.routePoints.first else {
            throw ErrorApp.mensaje("El recorrido necesita un vehículo y un punto inicial.")
        }
        var viaje = diario.trips[idViaje] ?? ViajeEnCola(
            clientTripId: idViaje, serverId: nil, vehicleId: idVehiculo, revision: 1, pointSequence: 0, routeCount: 1,
            observedAt: primero.timestamp, status: .enCurso,
            operations: [Operacion(kind: .start, body: .objeto([
                "clientTripId": .texto(idViaje),
                "vehicleId": .texto(idVehiculo),
                "purpose": .texto((estado.purpose ?? .negocios).rawValue),
                "startedAt": .texto(FechasAPI.texto(ms: primero.timestamp)),
                "startPoint": punto(primero, 0),
            ]))],
            ack: nil, local: nil)
        // Los estados terminales no se reabren
        if viaje.status.esTerminal { return }

        if viaje.status == .enCurso {
            var ultimo = viaje.observedAt
            let nuevos = estado.routePoints.dropFirst(viaje.routeCount).filter { p in
                if p.timestamp < ultimo { return false }
                ultimo = p.timestamp
                return true
            }
            var desde = 0
            while desde < nuevos.count {
                let bloque = nuevos[desde..<min(desde + 256, nuevos.count)]
                var puntos: [ValorJSON] = []
                for p in bloque {
                    viaje.pointSequence += 1
                    puntos.append(punto(p, viaje.pointSequence))
                }
                viaje.observedAt = bloque.last?.timestamp ?? viaje.observedAt
                viaje.revision += 1
                viaje.operations.append(Operacion(kind: .tracking, body: .objeto([
                    "sequence": .entero(viaje.revision),
                    "observedAt": .texto(FechasAPI.texto(ms: viaje.observedAt)),
                    "points": .lista(puntos),
                ])))
                desde += 256
            }
        }
        viaje.routeCount = estado.routePoints.count

        if accion != .tracking {
            if (accion == .pause && viaje.status == .pausado) || (accion == .resume && viaje.status == .enCurso) {
                diario.trips[idViaje] = viaje
                try guardar(ambito, diario)
                return
            }
            viaje.observedAt = max(momento ?? FechasAPI.ms(), viaje.observedAt)
            viaje.revision += 1
            var cuerpo: [String: ValorJSON] = [
                "sequence": .entero(viaje.revision),
                "observedAt": .texto(FechasAPI.texto(ms: viaje.observedAt)),
            ]
            if accion == .complete { cuerpo["points"] = .lista([]) }
            viaje.operations.append(Operacion(kind: TipoOperacion(rawValue: accion.rawValue) ?? .tracking, body: .objeto(cuerpo)))
            switch accion {
            case .pause: viaje.status = .pausado
            case .resume: viaje.status = .enCurso
            case .complete: viaje.status = .completado
            case .cancel: viaje.status = .cancelado
            case .tracking: break
            }
        }

        if accion == .complete, let ultimoPunto = estado.routePoints.last {
            let inicio = FechasAPI.fecha(ms: estado.startTime ?? primero.timestamp)
            viaje.local = Viaje(
                id: viaje.serverId ?? idViaje, clientTripId: idViaje, estimatedAmount: nil, syncState: .pendiente,
                vehicleId: idVehiculo, startTime: inicio, endTime: FechasAPI.fecha(ms: viaje.observedAt),
                status: .completado, purpose: estado.purpose ?? .negocios,
                startLocation: primero, endLocation: ultimoPunto, route: estado.routePoints,
                distanceMiles: estado.currentDistance, distanceKm: estado.currentDistance * 1.609344,
                durationSeconds: Double(estado.elapsedTime), createdAt: inicio, updatedAt: .now)
        }
        diario.trips[idViaje] = viaje
        try guardar(ambito, diario)
    }

    /// Edición o borrado de un recorrido ya confirmado. También conserva secuencia y fecha entre reintentos.
    func mutar(_ dto: ViajeMovil, tipo: TipoOperacion, campos: [String: ValorJSON] = [:]) async throws -> ViajeMovil? {
        let ambito = try ambito()
        var diario = try leer(ambito)
        var viaje = diario.trips[dto.clientTripId] ?? ViajeEnCola(
            clientTripId: dto.clientTripId, serverId: dto.id, vehicleId: dto.vehicleId, revision: dto.revision,
            pointSequence: dto.lastAcceptedPointSequence, routeCount: 0,
            observedAt: FechasAPI.ms(dto.updatedAt ?? .now), status: dto.status, operations: [], ack: dto, local: nil)
        guard viaje.operations.isEmpty else { throw ErrorApp.mensaje("Sincroniza los cambios pendientes antes de editar.") }
        viaje.revision = dto.revision + 1
        var cuerpo = campos
        cuerpo["sequence"] = .entero(viaje.revision)
        cuerpo["observedAt"] = .texto(FechasAPI.texto(.now))
        viaje.operations.append(Operacion(kind: tipo, body: .objeto(cuerpo)))
        diario.trips[dto.clientTripId] = viaje
        try guardar(ambito, diario)
        try await vaciar()
        // Apartado por falta de acceso: el cambio sigue en cola, no está hecho
        if let apartado = try leer(ambito).trips[dto.clientTripId], !apartado.operations.isEmpty {
            throw ErrorApp.mensaje(apartado.held?.mensaje ?? Self.cambioNoAceptado)
        }
        return try ultimo(dto.clientTripId)
    }

    /// Última confirmación del servidor para un recorrido.
    func ultimo(_ idViajeCliente: String) throws -> ViajeMovil? {
        try leer(try ambito()).trips[idViajeCliente]?.ack
    }

    /// Recorridos terminados en el iPhone que el servidor aún no confirma.
    func viajesPendientes() throws -> [Viaje] {
        try leer(try ambito()).trips.values.filter { !$0.operations.isEmpty }.compactMap(\.local)
    }

    /// Lo pendiente de una cuenta (la activa por defecto), para exportar. Solo lee.
    func porExportar(ambito: String? = nil) throws -> [ViajePorExportar] {
        guard let ambito = ambito ?? sesion.ambitoActual else { return [] }
        return try leer(ambito).trips.values.filter { !$0.operations.isEmpty }.map { v in
            let inicio = v.operations.first { $0.kind == .start }?.body
            let proposito = v.local?.purpose ?? v.ack?.purpose ?? inicio?["purpose"]?.comoTexto.flatMap(PropositoViaje.init(rawValue:))
            return ViajePorExportar(
                inicio: v.local?.startTime ?? v.ack?.startTime ?? inicio?["startedAt"]?.comoTexto.flatMap { FechasAPI.fecha($0) }
                    ?? FechasAPI.fecha(ms: v.observedAt),
                vehiculo: v.ack?.vehiclePlate ?? v.vehicleId, proposito: proposito?.etiqueta ?? "",
                millas: v.local?.distanceMiles ?? v.ack?.distanceMiles, notas: v.local?.notes ?? v.ack?.notes ?? "")
        }.sorted { $0.inicio < $1.inicio }
    }

    /// Estado al que llegará el recorrido cuando se vacíe la cola.
    func estadoPlaneado(_ idViajeCliente: String) throws -> EstadoViaje? {
        try leer(try ambito()).trips[idViajeCliente]?.status
    }

    // MARK: Enviar

    /// Envía lo pendiente de la cuenta activa, en orden. Un solo envío en vuelo por cuenta.
    func vaciar() async throws {
        guard let ambito = sesion.ambitoActual else { return }
        if let enVuelo = vuelos[ambito] { return try await enVuelo.value }
        let tarea = Task { @MainActor [weak self] () throws -> Void in
            guard let self else { return }
            defer { self.vuelos[ambito] = nil }
            try await self.drenar(ambito)
        }
        vuelos[ambito] = tarea
        try await tarea.value
    }

    private static let viajeNoAceptado =
        "Un recorrido no se pudo sincronizar. Sigue guardado en tu teléfono y lo intentaremos de nuevo."
    private static let cambioNoAceptado = "El servidor no aceptó el cambio. Actualiza la lista e inténtalo de nuevo."

    private func drenar(_ ambito: String) async throws {
        // Viajes apartados en esta pasada; se reintentan en la siguiente (reconexión, regreso a la app, sesión nueva)
        var apartados: Set<String> = []
        var rechazo: RechazoAcceso?
        var noAceptado = false
        while mismaCuenta(ambito) {
            let diario = try leer(ambito)
            try guardar(ambito, diario)
            // El diccionario no tiene orden: se toma primero el recorrido más antiguo
            guard let viaje = diario.trips.values.filter({ !$0.operations.isEmpty && !apartados.contains($0.clientTripId) })
                .min(by: { ($0.observedAt, $0.clientTripId) < ($1.observedAt, $1.clientTripId) }),
                  let op = viaje.operations.first else {
                error = rechazo?.mensaje ?? (noAceptado ? Self.viajeNoAceptado : nil)
                return
            }
            guard mismaCuenta(ambito) else { return }

            let respuesta: ViajeMovil?
            do {
                respuesta = try await mandar(viaje, op)
            } catch {
                guard let rechazado = RechazoAcceso(error) else {
                    // El servidor no acepta esta operación: no debe frenar a los demás viajes
                    guard let api = error as? ErrorAPI, [400, 404, 409, 422].contains(api.estado) else { throw error }
                    noAceptado = true
                    apartados.insert(viaje.clientTripId)
                    continue
                }
                rechazo = rechazado
                apartados.insert(viaje.clientTripId)
                var actual = try leer(ambito)
                if actual.trips[viaje.clientTripId]?.operations.first == op {
                    actual.trips[viaje.clientTripId]?.held = rechazado
                    try guardar(ambito, actual)
                }
                continue
            }

            // Aunque la sesión se haya cerrado durante la petición, la confirmación va a la cola de la cuenta original
            var actual = try leer(ambito)
            guard var enCola = actual.trips[viaje.clientTripId], enCola.operations.first == op else {
                throw ErrorApp.mensaje("La cola cambió inesperadamente.")
            }
            if let respuesta {
                enCola.serverId = respuesta.id
                enCola.ack = respuesta
            }
            enCola.held = nil
            enCola.operations.removeFirst()
            if enCola.operations.isEmpty { enCola.local = nil }
            actual.trips[viaje.clientTripId] = op.kind == .delete ? nil : enCola
            try guardar(ambito, actual)
            if let respuesta, mismaCuenta(ambito) { for bloque in confirmaciones { bloque(respuesta) } }
        }
    }

    private func mandar(_ viaje: ViajeEnCola, _ op: Operacion) async throws -> ViajeMovil? {
        if op.kind == .start { return try await api.pedir(.post, Entorno.Rutas.viajes, cuerpo: op.body) as ViajeMovil }
        guard let idServidor = viaje.serverId else { throw ErrorApp.mensaje("El servidor no confirmó el inicio del recorrido.") }
        let ruta = "\(Entorno.Rutas.viajes)/\(Self.segmento(idServidor))"
        switch op.kind {
        case .delete:
            try await api.enviar(.delete, ruta, consulta: [
                "sequence": op.body["sequence"]?.comoTexto ?? "",
                "observedAt": op.body["observedAt"]?.comoTexto ?? "",
            ])
            return nil
        case .edit: return try await api.pedir(.patch, ruta, cuerpo: op.body) as ViajeMovil
        case .tracking: return try await api.pedir(.put, "\(ruta)/tracking", cuerpo: op.body) as ViajeMovil
        default: return try await api.pedir(.post, "\(ruta)/\(op.kind.rawValue)", cuerpo: op.body) as ViajeMovil
        }
    }

    static func segmento(_ texto: String) -> String {
        var permitidos = CharacterSet.alphanumerics
        permitidos.insert(charactersIn: "-_.~")
        return texto.addingPercentEncoding(withAllowedCharacters: permitidos) ?? texto
    }
}
