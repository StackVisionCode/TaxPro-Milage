import Foundation
import Observation

// Servicios en memoria con datos de ejemplo: sin servidor, sin llavero y sin GPS.
// Los usan las vistas previas y la app cuando se lanza con `-uiPreviewData`.

private func pausaDeMuestra(_ segundos: Double = 0.35) async {
    try? await Task.sleep(for: .seconds(segundos))
}

/// Acceso de muestra. Cualquier correo con una clave de 6 o más caracteres entra.
/// Correos especiales: el que contiene "oficinas" pide elegir oficina (la segunda exige MFA, código 123456);
/// "ocupada" simula una sesión activa en otro dispositivo; "error" falla con credenciales incorrectas.
@MainActor @Observable
final class ServicioAutenticacionMuestra: ServicioAutenticacion {
    private(set) var estado: EstadoSesion
    private(set) var cliente: PerfilCliente?
    private(set) var avisoDeCierre: String?
    private(set) var accesoTerminado: AccesoTerminado?
    var acceso: AccesoAplicacion?
    var sesionVence: Date?
    var subdominioOficina: String?
    private(set) var loginBiometricoActivo = false
    /// Biometría que "tiene" el dispositivo de muestra.
    var biometria: TipoBiometria? = .faceID

    init(conSesion: Bool = true) {
        estado = conSesion ? .conSesion : .sinSesion
        cliente = conSesion ? DatosMuestra.cliente : nil
    }

    func restaurarSesion() async {
        if estado == .comprobando { estado = .sinSesion }
    }

    private func entrar() {
        cliente = DatosMuestra.cliente
        avisoDeCierre = nil
        estado = .conSesion
    }

    func iniciarSesion(correo: String, clave: String) async throws -> ResultadoLogin {
        await pausaDeMuestra()
        let correo = correo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if correo.contains("error") || clave.count < 6 { throw ErrorAPI(estado: 401, codigo: "Auth.Invalid") }
        if correo.contains("oficinas") { return .elegirOficina(referencia: "ref-muestra", oficinas: DatosMuestra.oficinas) }
        if correo.contains("ocupada") { return .sesionActivaEnOtroDispositivo(ticket: "ticket-muestra") }
        entrar()
        return .sesionIniciada
    }

    func elegirOficina(_ oficina: OficinaCliente, referencia: String, codigoMFA: String?) async throws -> ResultadoLogin {
        await pausaDeMuestra()
        if oficina.mfaRequired, codigoMFA != "123456" { throw ErrorAPI(estado: 401, codigo: "Auth.MfaInvalid") }
        entrar()
        return .sesionIniciada
    }

    func tomarSesion(ticket: String) async throws {
        await pausaDeMuestra()
        entrar()
    }

    @discardableResult
    func cargarPerfil() async throws -> PerfilCliente? { cliente }

    func cerrarSesion() async throws {
        cliente = nil
        loginBiometricoActivo = false
        avisoDeCierre = nil
        estado = .sinSesion
    }

    func descartarAvisoDeCierre() {
        avisoDeCierre = nil
        accesoTerminado = nil
    }

    /// Simula que la oficina quitó el acceso a la app (para probar el aviso del login).
    func simularCierreForzado() {
        cliente = nil
        avisoDeCierre = TextosAccesoApp.terminado
        accesoTerminado = AccesoTerminado(ambito: nil, portal: true)
        estado = .sinSesion
    }

    func biometriaDisponible() -> TipoBiometria? { biometria }
    func activarLoginBiometrico(_ activo: Bool) async throws {
        if activo, biometria == nil { throw ErrorApp.mensaje("No hay biometría disponible en este dispositivo.") }
        loginBiometricoActivo = activo
    }
    func iniciarSesionConBiometria() async throws -> Bool {
        guard loginBiometricoActivo else { return false }
        await pausaDeMuestra()
        entrar()
        return true
    }
}

/// Recorridos de muestra.
@MainActor @Observable
final class ServicioViajesMuestra: ServicioViajes {
    private(set) var viajes: [Viaje]
    private(set) var estadisticas: EstadisticasUsuario?
    private(set) var cargando = false
    var operacionesPendientes = 0
    var errorSincronizacion: String?
    var viajesSinSincronizar = 0
    func exportarPendientes(ambito: String?) throws -> URL? {
        try ExportadorViajes.archivo(todos.prefix(viajesSinSincronizar).map {
            ViajePorExportar(inicio: $0.startTime, vehiculo: $0.vehiclePlate ?? "", proposito: $0.purpose.etiqueta,
                             millas: $0.distanceMiles, notas: $0.notes ?? "")
        })
    }
    var viajesRecientes: [Viaje] { Array(viajes.prefix(10)) }
    @ObservationIgnored private var todos: [Viaje]

    init(viajes: [Viaje] = DatosMuestra.viajes) {
        todos = viajes
        self.viajes = viajes
        estadisticas = DatosMuestra.estadisticas(viajes)
    }

    @discardableResult
    func cargarViajes(_ filtros: FiltrosViaje) async throws -> [Viaje] {
        cargando = true
        defer { cargando = false }
        await pausaDeMuestra()
        let filas = filtrar(filtros)
        viajes = filas
        return filas
    }

    private func filtrar(_ filtros: FiltrosViaje) -> [Viaje] {
        todos.filter { v in
            if let inicio = filtros.startDate, v.startTime < inicio { return false }
            if let fin = filtros.endDate, v.startTime > fin { return false }
            if let proposito = filtros.purpose, v.purpose != proposito { return false }
            if let estado = filtros.status, v.status != estado { return false }
            if let minimo = filtros.minDistance, v.distanceMiles < minimo { return false }
            if let maximo = filtros.maxDistance, v.distanceMiles > maximo { return false }
            return true
        }.sorted { $0.startTime > $1.startTime }
    }

    func viaje(id: String) async throws -> Viaje? {
        await pausaDeMuestra(0.2)
        return todos.first { $0.id == id || $0.clientTripId == id }
    }

    func actualizarViaje(id: String, proposito: PropositoViaje?, notas: String?) async throws -> Viaje {
        await pausaDeMuestra()
        guard let i = todos.firstIndex(where: { $0.id == id }) else { throw ErrorApp.mensaje("No se confirmó el cambio.") }
        if let proposito { todos[i].purpose = proposito }
        if let notas { todos[i].notes = notas }
        todos[i].updatedAt = .now
        publicar()
        return todos[i]
    }

    func eliminarViaje(id: String) async throws {
        await pausaDeMuestra()
        todos.removeAll { $0.id == id }
        publicar()
    }

    func configuracionMillaje(proposito: PropositoViaje) async throws -> ConfiguracionMillaje {
        var tarifa = DatosMuestra.tarifa
        tarifa.purpose = proposito
        if proposito == .personal { tarifa.mileageRate = nil; tarifa.isConfigured = false; tarifa.rateId = nil }
        return tarifa
    }

    @discardableResult
    func cargarEstadisticas() async throws -> EstadisticasUsuario {
        await pausaDeMuestra(0.2)
        let resultado = DatosMuestra.estadisticas(todos)
        estadisticas = resultado
        return resultado
    }

    func millajeUltimosSieteDias() async throws -> [MillajeDiario] { DatosMuestra.millajeDiario(todos) }

    func estimadoDelMes() async throws -> Double? {
        let inicio = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
        return Deducciones.total(todos.filter { $0.startTime >= inicio })
    }

    func sincronizarPendientes() async throws {}

    func limpiarCache() {
        viajes = []
        estadisticas = nil
    }

    /// Agrega un recorrido terminado (lo usa el tracking de muestra).
    func agregar(_ viaje: Viaje) {
        todos.insert(viaje, at: 0)
        publicar()
    }

    private func publicar() {
        viajes = todos.sorted { $0.startTime > $1.startTime }
        estadisticas = DatosMuestra.estadisticas(todos)
    }
}

/// Perfil de muestra.
@MainActor @Observable
final class ServicioPerfilMuestra: ServicioPerfil {
    private(set) var vehiculos: [Vehiculo]
    private(set) var urlFotoPerfil: URL?
    let preferencias: Preferencias
    @ObservationIgnored private var fotos: [String: Data] = [:]
    @ObservationIgnored private var fotoPendiente: [String: Data] = [:]

    init(vehiculos: [Vehiculo] = DatosMuestra.vehiculos, preferencias: Preferencias? = nil) {
        self.vehiculos = vehiculos
        self.preferencias = preferencias ?? Preferencias(almacen: AlmacenEnMemoria())
    }

    func contacto() async throws -> ContactoCliente { DatosMuestra.contacto }
    func refrescarFotoPerfil() async {}
    func subirFotoPerfil(_ jpeg: Data) async throws -> ResultadoFotoPerfil {
        await pausaDeMuestra(1)
        return .pendiente
    }

    @discardableResult
    func cargarVehiculos() async throws -> [Vehiculo] {
        await pausaDeMuestra(0.2)
        return vehiculos
    }

    func vehiculo(id: String) async throws -> Vehiculo {
        guard let vehiculo = vehiculos.first(where: { $0.id == id }) else { throw ErrorAPI(estado: 404) }
        return vehiculo
    }

    private func aplicar(_ datos: DatosVehiculo, a vehiculo: inout Vehiculo) {
        vehiculo.plate = datos.plate; vehiculo.make = datos.make; vehiculo.model = datos.model; vehiculo.year = datos.year
        vehiculo.color = datos.color; vehiculo.currentMileage = datos.currentMileage
        vehiculo.isDefault = datos.isDefault; vehiculo.updatedAt = .now
    }

    @discardableResult
    func crearVehiculo(_ datos: DatosVehiculo) async throws -> Vehiculo {
        await pausaDeMuestra()
        var nuevo = Vehiculo(id: "veh-\(UUID().uuidString.prefix(6))", plate: datos.plate)
        aplicar(datos, a: &nuevo)
        if nuevo.isDefault { for i in vehiculos.indices { vehiculos[i].isDefault = false } }
        vehiculos.append(nuevo)
        return nuevo
    }

    @discardableResult
    func actualizarVehiculo(id: String, _ datos: DatosVehiculo) async throws -> Vehiculo {
        await pausaDeMuestra()
        guard let i = vehiculos.firstIndex(where: { $0.id == id }) else { throw ErrorAPI(estado: 404) }
        if datos.isDefault { for j in vehiculos.indices { vehiculos[j].isDefault = false } }
        aplicar(datos, a: &vehiculos[i])
        return vehiculos[i]
    }

    func eliminarVehiculo(id: String) async throws {
        await pausaDeMuestra()
        vehiculos.removeAll { $0.id == id }
    }

    func vehiculoPredeterminado() async throws -> Vehiculo? { vehiculos.first(where: \.isDefault) ?? vehiculos.first }

    /// La foto subida queda lista en la siguiente consulta, como si el antivirus la aprobara.
    func subirFotoVehiculo(_ jpeg: Data, id: String) async throws {
        await pausaDeMuestra(1)
        guard let i = vehiculos.firstIndex(where: { $0.id == id }) else { throw ErrorAPI(estado: 404) }
        fotoPendiente[id] = jpeg
        vehiculos[i].vehiclePhoto = EstadoFotoVehiculo(fileId: vehiculos[i].vehiclePhoto?.fileId, status: EstadoFotoVehiculo.procesando)
    }

    func quitarFotoVehiculo(id: String) async throws {
        await pausaDeMuestra()
        fotoPendiente[id] = nil
        if let i = vehiculos.firstIndex(where: { $0.id == id }) { vehiculos[i].vehiclePhoto = EstadoFotoVehiculo() }
    }

    func refrescarVehiculo(id: String) async throws -> Vehiculo {
        if let jpeg = fotoPendiente.removeValue(forKey: id), let i = vehiculos.firstIndex(where: { $0.id == id }) {
            let archivo = UUID().uuidString
            fotos[archivo] = jpeg
            vehiculos[i].vehiclePhoto = EstadoFotoVehiculo(fileId: archivo, status: EstadoFotoVehiculo.lista)
        }
        return try await vehiculo(id: id)
    }

    func fotoVehiculo(_ vehiculo: Vehiculo) async throws -> Data? { vehiculo.claveFoto.flatMap { fotos[$0] } }
}

/// Tracking de muestra: simula un recorrido por Miami (un punto por segundo, a unas 30 mph), sin GPS.
@MainActor @Observable
final class ServicioTrackingMuestra: ServicioTracking {
    private(set) var estado: EstadoTracking
    private(set) var conduccionDetectada = false
    private(set) var vehiculoDetenido = false
    private(set) var segundosDetenido = 0
    private(set) var permiso: PermisoUbicacion = .enUso
    private(set) var ultimoViajeGuardado: Viaje?
    private(set) var ultimoCierreAutomatico = false
    var minutosAutoStop: Int { preferencias.minutosAutoStop }

    @ObservationIgnored private let viajes: ServicioViajesMuestra?
    @ObservationIgnored private let preferencias: Preferencias
    @ObservationIgnored private var simulacion: Task<Void, Never>?
    private let origen = PuntoGPS(latitude: 25.7602, longitude: -80.1918, accuracy: 5, timestamp: 0)

    init(estado: EstadoTracking = EstadoTracking(), viajes: ServicioViajesMuestra? = nil, preferencias: Preferencias? = nil) {
        self.estado = estado
        self.viajes = viajes
        self.preferencias = preferencias ?? Preferencias(almacen: AlmacenEnMemoria())
    }

    func fijarMinutosAutoStop(_ minutos: Int) { preferencias.minutosAutoStop = minutos }
    @discardableResult func solicitarPermisos() async throws -> Bool { true }
    func posicionActual() async -> PuntoGPS? {
        var punto = estado.currentPosition ?? origen
        punto.timestamp = FechasAPI.ms()
        return punto
    }

    func iniciar(proposito: PropositoViaje) async throws {
        await pausaDeMuestra()
        var inicio = origen
        inicio.timestamp = FechasAPI.ms()
        var nuevo = EstadoTracking()
        nuevo.tripId = UUID().uuidString.lowercased()
        nuevo.vehicleId = "veh-1"
        nuevo.purpose = proposito
        nuevo.isTracking = true
        nuevo.routePoints = [inicio]
        nuevo.currentPosition = inicio
        nuevo.startTime = inicio.timestamp
        nuevo.lastUpdate = inicio.timestamp
        estado = nuevo
        simular()
    }

    func pausar() async throws {
        guard estado.registrando else { return }
        estado.isPaused = true
        estado.currentSpeed = 0
        simulacion?.cancel()
    }

    func reanudar() async throws {
        guard estado.isTracking, estado.isPaused else { return }
        estado.isPaused = false
        simular()
    }

    @discardableResult
    func detener(automatico: Bool) async throws -> Viaje? {
        guard estado.isTracking, let primero = estado.routePoints.first else { return nil }
        simulacion?.cancel()
        let final = estado
        let inicio = final.fechaInicio ?? .now
        let viaje = Viaje(
            id: final.tripId ?? UUID().uuidString, clientTripId: final.tripId,
            estimatedAmount: (final.currentDistance * 0.70 * 100).rounded() / 100, currency: "USD", ratePerMile: 0.70,
            syncState: .sincronizado, vehicleId: final.vehicleId, vehiclePlate: "KLM4821", startTime: inicio, endTime: .now,
            status: .completado, purpose: final.purpose ?? .negocios, startLocation: primero, endLocation: final.routePoints.last,
            route: final.routePoints, distanceMiles: final.currentDistance, distanceKm: final.currentDistance * Distancias.kmPorMilla,
            durationSeconds: Double(final.elapsedTime),
            averageSpeedMph: Distancias.velocidadMedia(millas: final.currentDistance, segundos: Double(final.elapsedTime)),
            maxSpeedMph: Distancias.velocidadMaxima(final.routePoints), createdAt: inicio, updatedAt: .now)
        viajes?.agregar(viaje)
        ultimoCierreAutomatico = automatico
        ultimoViajeGuardado = viaje
        estado = EstadoTracking()
        return viaje
    }

    func cancelar() async throws {
        simulacion?.cancel()
        estado = EstadoTracking()
    }

    func iniciarDeteccionConduccion() async {}
    func detenerDeteccionConduccion() { conduccionDetectada = false }
    func suspenderParaCerrarSesion() async throws {
        simulacion?.cancel()
        estado = EstadoTracking()
    }

    private func simular() {
        simulacion?.cancel()
        simulacion = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.estado.registrando, let ultimo = self.estado.routePoints.last else { return }
                let paso = Double(self.estado.routePoints.count)
                // Unos 13 m por segundo hacia el noroeste, con una curva suave
                var punto = ultimo
                punto.latitude += 0.00009 + sin(paso / 9) * 0.00003
                punto.longitude -= 0.00008 + cos(paso / 7) * 0.00003
                punto.speed = 13.4
                punto.timestamp = FechasAPI.ms()
                self.estado.currentDistance += Distancias.millas(ultimo, punto)
                self.estado.routePoints.append(punto)
                self.estado.currentPosition = punto
                self.estado.currentSpeed = 13.4 * Distancias.mphPorMetroSegundo
                self.estado.elapsedTime += 1
                self.estado.lastUpdate = punto.timestamp
            }
        }
    }
}
