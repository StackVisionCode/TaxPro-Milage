import CoreLocation
import Foundation
import Observation

/// Tracking GPS de un recorrido. Equivale a `gps-tracking.service.ts`.
/// Las pantallas leen `estado` (observable): millas en `currentDistance`, mph en `currentSpeed`,
/// segundos en `elapsedTime`, ruta en `routePoints`.
@MainActor
protocol ServicioTracking: AnyObject, Observable {
    var estado: EstadoTracking { get }
    /// Se detectó conducción sin recorrido activo: la pantalla puede proponer iniciar uno.
    var conduccionDetectada: Bool { get }
    /// El vehículo lleva un rato sin moverse (corre el contador de auto-stop).
    var vehiculoDetenido: Bool { get }
    /// Segundos que lleva detenido; 0 si se mueve.
    var segundosDetenido: Int { get }
    /// Minutos detenido antes de cerrar el recorrido solo; 0 = solo manual.
    var minutosAutoStop: Int { get }
    var permiso: PermisoUbicacion { get }
    /// El último recorrido cerrado (por la persona o por auto-stop), para mostrar el resumen.
    var ultimoViajeGuardado: Viaje? { get }
    /// true si `ultimoViajeGuardado` lo cerró el auto-stop y no la persona (`AvisosLocales` avisa de esos).
    var ultimoCierreAutomatico: Bool { get }

    func fijarMinutosAutoStop(_ minutos: Int)
    /// Pide el permiso de ubicación si hace falta. Lanza si la persona lo niega.
    @discardableResult func solicitarPermisos() async throws -> Bool
    func posicionActual() async -> PuntoGPS?
    /// Inicia un recorrido. Exige permiso, una posición inicial y un vehículo registrado.
    func iniciar(proposito: PropositoViaje) async throws
    func pausar() async throws
    func reanudar() async throws
    /// Cierra y guarda el recorrido. Devuelve nil si no había uno activo.
    @discardableResult func detener(automatico: Bool) async throws -> Viaje?
    /// Descarta el recorrido en curso.
    func cancelar() async throws
    func iniciarDeteccionConduccion() async
    func detenerDeteccionConduccion()
    /// Antes de cerrar sesión: guarda y pausa el recorrido para retomarlo al volver a entrar.
    func suspenderParaCerrarSesion() async throws
}

extension ServicioTracking {
    func iniciar() async throws { try await iniciar(proposito: .negocios) }
    @discardableResult func detener() async throws -> Viaje? { try await detener(automatico: false) }
    var activo: Bool { estado.isTracking }
}

/// Tracking con CoreLocation y la cola durable de recorridos.
@MainActor @Observable
final class ServicioTrackingGPS: ServicioTracking {
    private(set) var estado = EstadoTracking()
    private(set) var conduccionDetectada = false
    private(set) var vehiculoDetenido = false
    private(set) var segundosDetenido = 0
    private(set) var permiso: PermisoUbicacion
    private(set) var ultimoViajeGuardado: Viaje?
    private(set) var ultimoCierreAutomatico = false
    var minutosAutoStop: Int { preferencias.minutosAutoStop }

    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let cola: ColaViajes
    @ObservationIgnored private let viajes: ServicioViajesAPI
    @ObservationIgnored private let perfil: any ServicioPerfil
    @ObservationIgnored private let almacen: AlmacenLocal
    @ObservationIgnored private let preferencias: Preferencias
    @ObservationIgnored private let ubicacion: ProveedorUbicacion

    @ObservationIgnored private var ambitoCuenta: String?
    @ObservationIgnored private var reloj: Task<Void, Never>?
    @ObservationIgnored private var sincronizacion: Task<Void, Never>?
    @ObservationIgnored private var autoStop: Task<Void, Never>?
    /// El tiempo se mide contra el reloj del sistema: sigue siendo exacto con la app en segundo plano.
    @ObservationIgnored private var segundosBase = 0
    @ObservationIgnored private var inicioTramo: Date?
    @ObservationIgnored private var detenidoDesde: Date?
    @ObservationIgnored private var siguiendoRecorrido = false
    @ObservationIgnored private var detectando = false
    @ObservationIgnored private var puntosConduciendo = 0
    @ObservationIgnored private var inicioConduccion: Date?

    init(sesion: SesionCliente, cola: ColaViajes, viajes: ServicioViajesAPI, perfil: any ServicioPerfil,
         almacen: AlmacenLocal, preferencias: Preferencias, ubicacion: ProveedorUbicacion? = nil) {
        self.sesion = sesion
        self.cola = cola
        self.viajes = viajes
        self.perfil = perfil
        self.almacen = almacen
        self.preferencias = preferencias
        let ubicacion = ubicacion ?? ProveedorUbicacion()
        self.ubicacion = ubicacion
        permiso = ubicacion.permiso
        ubicacion.alRecibir = { [weak self] posicion in self?.recibir(posicion) }
        ubicacion.alCambiarPermiso = { [weak self] permiso in self?.permiso = permiso }
        sesion.alCambiar { [weak self] _ in self?.revisarCuenta() }
        revisarCuenta()
    }

    /// Al cambiar de cuenta se suelta todo y se restaura el recorrido guardado de la cuenta nueva (en pausa).
    private func revisarCuenta() {
        let siguiente = sesion.tokenAcceso == nil ? nil : sesion.ambitoActual
        guard siguiente != ambitoCuenta else { return }
        pararSeguimiento()
        detenerDeteccionConduccion()
        pararReloj()
        pararSincronizacion()
        cancelarAutoStop()
        restablecer()
        ambitoCuenta = siguiente
        if siguiente != nil { restaurar() }
    }

    func fijarMinutosAutoStop(_ minutos: Int) { preferencias.minutosAutoStop = minutos }

    // MARK: Permisos y posición

    @discardableResult
    func solicitarPermisos() async throws -> Bool {
        permiso = await ubicacion.pedirPermiso()
        guard permiso.concedido else { throw ErrorApp.mensaje("Permisos de ubicación denegados") }
        return true
    }

    func posicionActual() async -> PuntoGPS? {
        await ubicacion.posicionUnica().map(PuntoGPS.init)
    }

    // MARK: Control del recorrido

    func iniciar(proposito: PropositoViaje) async throws {
        let ambito = try cola.ambito()
        try await solicitarPermisos()
        detenerDeteccionConduccion()
        guard let inicial = await ubicacion.posicionUnica() else { throw ErrorApp.mensaje("No se pudo obtener la ubicación inicial") }
        let puntoInicial = PuntoGPS(inicial)

        var nuevo = EstadoTracking()
        nuevo.tripId = UUID().uuidString.lowercased()
        nuevo.purpose = proposito
        nuevo.isTracking = true
        nuevo.routePoints = [puntoInicial]
        nuevo.currentPosition = puntoInicial
        nuevo.startTime = puntoInicial.timestamp
        nuevo.currentSpeed = max(0, inicial.speed) * Distancias.mphPorMetroSegundo
        nuevo.lastUpdate = FechasAPI.ms()

        guard let vehiculo = try await perfil.vehiculoPredeterminado(), let idVehiculo = vehiculo.id else {
            throw ErrorApp.mensaje("Registra un vehículo antes de iniciar el recorrido.")
        }
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("el inicio") }
        nuevo.vehicleId = idVehiculo
        try cola.registrar(nuevo)
        estado = nuevo
        guardarEstado()
        detenidoDesde = nil
        vehiculoDetenido = false
        segundosDetenido = 0

        empezarSeguimiento()
        empezarReloj()
        empezarSincronizacion()
    }

    func pausar() async throws {
        guard estado.isTracking, !estado.isPaused else { return }
        actualizarTranscurrido()
        try cola.registrar(estado, accion: .pause)
        estado.isPaused = true
        guardarEstado()
        pararSeguimiento()
        pararReloj()
        pararSincronizacion()
        cancelarAutoStop()
    }

    func reanudar() async throws {
        guard estado.isTracking, estado.isPaused else { return }
        try cola.registrar(estado, accion: .resume)
        estado.isPaused = false
        guardarEstado()
        empezarSeguimiento()
        empezarReloj()
        empezarSincronizacion()
        detenidoDesde = nil
        vehiculoDetenido = false
        segundosDetenido = 0
    }

    @discardableResult
    func detener(automatico: Bool) async throws -> Viaje? {
        guard estado.isTracking else { return nil }
        let ambito = try cola.ambito()
        actualizarTranscurrido()
        let actual = estado
        pararSeguimiento()
        pararReloj()
        pararSincronizacion()
        cancelarAutoStop()

        do {
            let puntoFinal = await ubicacion.posicionUnica().map(PuntoGPS.init) ?? actual.routePoints.last
            guard sesion.ambitoActual == ambito else { return nil }
            var final = actual
            if !actual.isPaused, let puntoFinal, puntoFinal.timestamp > (final.routePoints.last?.timestamp ?? 0) {
                final.routePoints.append(puntoFinal)
            }
            let guardado = try viajes.finalizarTracking(final)
            ultimoCierreAutomatico = automatico
            ultimoViajeGuardado = guardado
            restablecer()
            borrarEstadoGuardado()
            if Entorno.GPS.deteccionConduccionHabilitada, preferencias.deteccionConduccion { await iniciarDeteccionConduccion() }
            return guardado
        } catch {
            guardarEstado()
            throw error
        }
    }

    func cancelar() async throws {
        if estado.isTracking { try cola.registrar(estado, accion: .cancel) }
        pararSeguimiento()
        pararReloj()
        pararSincronizacion()
        cancelarAutoStop()
        restablecer()
        borrarEstadoGuardado()
        if Entorno.GPS.deteccionConduccionHabilitada, preferencias.deteccionConduccion { await iniciarDeteccionConduccion() }
    }

    func suspenderParaCerrarSesion() async throws {
        actualizarTranscurrido()
        if estado.isTracking, !estado.isPaused { try cola.registrar(estado, accion: .pause) }
        if estado.isTracking {
            estado.isPaused = true
            guardarEstado()
        }
        pararSeguimiento()
        detenerDeteccionConduccion()
        pararReloj()
        pararSincronizacion()
        cancelarAutoStop()
        restablecer()
    }

    // MARK: Posiciones

    private func recibir(_ posicion: CLLocation) {
        if siguiendoRecorrido { procesar(posicion) } else if detectando { revisarConduccion(posicion) }
    }

    /// Solo se agregan puntos a la ruta cuando hay movimiento real; detenido, corre el auto-stop.
    private func procesar(_ posicion: CLLocation) {
        guard estado.isTracking, !estado.isPaused, posicion.horizontalAccuracy >= 0 else { return }
        let punto = PuntoGPS(posicion)
        // Posiciones poco precisas se ignoran
        if let precision = punto.accuracy, precision > Entorno.GPS.precisionMinima { return }
        guard let ultimo = estado.routePoints.last else { return }

        let mph = max(0, posicion.speed) * Distancias.mphPorMetroSegundo
        let millasDesdeUltimo = Distancias.millas(ultimo, punto)
        let pies = millasDesdeUltimo * 5280
        // Conduciendo: 5 mph o más, o más de 50 pies desde el último punto
        let conduciendo = mph >= 5 || pies > 50
        // Movimiento leve (tráfico lento, estacionando): 2 mph o más, o más de 30 pies
        let seMueve = mph >= 2 || pies > 30
        let ahora = FechasAPI.ms()

        if conduciendo {
            if vehiculoDetenido {
                vehiculoDetenido = false
                detenidoDesde = nil
                segundosDetenido = 0
                cancelarAutoStop()
            }
            if pies >= Entorno.GPS.distanciaMinima * 3.281 {
                estado.routePoints.append(punto)
                estado.currentDistance += millasDesdeUltimo
                estado.currentPosition = punto
                estado.currentSpeed = mph
                estado.lastUpdate = ahora
                guardarEstado()
            } else {
                estado.currentPosition = punto
                estado.currentSpeed = mph
                estado.lastUpdate = ahora
            }
        } else if seMueve {
            estado.currentPosition = punto
            estado.currentSpeed = mph
            estado.lastUpdate = ahora
        } else {
            if !vehiculoDetenido {
                vehiculoDetenido = true
                detenidoDesde = .now
                programarAutoStop()
            } else if minutosAutoStop > 0, let desde = detenidoDesde,
                      Date.now.timeIntervalSince(desde) >= Double(minutosAutoStop) * 60 {
                // Respaldo por si el temporizador no corrió con la app suspendida
                ejecutarAutoStop()
            }
            if estado.currentSpeed != 0 {
                estado.currentSpeed = 0
                estado.lastUpdate = ahora
            }
        }
    }

    // MARK: Auto-stop

    private func programarAutoStop() {
        cancelarAutoStop()
        let minutos = minutosAutoStop
        guard minutos > 0 else { return }   // modo manual
        autoStop = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(minutos * 60))
            guard !Task.isCancelled, let self, self.vehiculoDetenido else { return }
            self.ejecutarAutoStop()
        }
    }

    private func cancelarAutoStop() {
        autoStop?.cancel()
        autoStop = nil
    }

    private func ejecutarAutoStop() {
        guard estado.isTracking else { return }
        autoStop = nil
        Task { @MainActor [weak self] in _ = try? await self?.detener(automatico: true) }
    }

    // MARK: Reloj y sincronización periódica

    private func empezarReloj() {
        pararReloj()
        segundosBase = estado.elapsedTime
        inicioTramo = .now
        reloj = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.actualizarTranscurrido()
                if let desde = self.detenidoDesde, self.vehiculoDetenido {
                    self.segundosDetenido = Int(Date.now.timeIntervalSince(desde))
                }
            }
        }
    }

    private func actualizarTranscurrido() {
        guard estado.isTracking, !estado.isPaused, let inicio = inicioTramo else { return }
        let total = segundosBase + Int(Date.now.timeIntervalSince(inicio))
        if total != estado.elapsedTime { estado.elapsedTime = total }
    }

    private func pararReloj() {
        reloj?.cancel()
        reloj = nil
        inicioTramo = nil
    }

    /// Cada 30 s el avance pasa a la cola, que lo envía al servidor cuando hay conexión.
    private func empezarSincronizacion() {
        pararSincronizacion()
        sincronizacion = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Entorno.GPS.intervaloSincronizacion))
                guard !Task.isCancelled, let self else { return }
                if self.estado.isTracking, !self.estado.isPaused, !self.estado.routePoints.isEmpty {
                    try? self.cola.registrar(self.estado)
                    self.guardarEstado()
                }
            }
        }
    }

    private func pararSincronizacion() {
        sincronizacion?.cancel()
        sincronizacion = nil
    }

    private func empezarSeguimiento() {
        siguiendoRecorrido = true
        ubicacion.seguir(enFondo: true)
    }

    private func pararSeguimiento() {
        guard siguiendoRecorrido else { return }
        siguiendoRecorrido = false
        if !detectando { ubicacion.parar() }
    }

    // MARK: Detección de conducción

    /// Vigila la velocidad sin recorrido activo y avisa cuando parece que la persona conduce.
    /// Funciona con la app abierta: sin recorrido en curso no se pide ubicación en segundo plano.
    func iniciarDeteccionConduccion() async {
        guard !detectando, Entorno.GPS.deteccionConduccionHabilitada, !estado.isTracking else { return }
        guard (try? await solicitarPermisos()) == true else { return }
        guard !estado.registrando else { return }
        detectando = true
        if !siguiendoRecorrido { ubicacion.seguir(enFondo: false) }
    }

    func detenerDeteccionConduccion() {
        guard detectando else { return }
        detectando = false
        conduccionDetectada = false
        puntosConduciendo = 0
        inicioConduccion = nil
        if !siguiendoRecorrido { ubicacion.parar() }
    }

    private func revisarConduccion(_ posicion: CLLocation) {
        let velocidad = max(0, posicion.speed)
        if velocidad >= Entorno.GPS.velocidadDeteccionConduccion {
            puntosConduciendo += 1
            if puntosConduciendo == 1 { inicioConduccion = .now }
            if let inicio = inicioConduccion, Date.now.timeIntervalSince(inicio) >= Entorno.GPS.tiempoDeteccionConduccion,
               !conduccionDetectada {
                // `AvisosLocales` observa este estado y publica el aviso si la app no está al frente
                conduccionDetectada = true
            }
        } else {
            puntosConduciendo = 0
            inicioConduccion = nil
            if conduccionDetectada { conduccionDetectada = false }
        }
    }

    // MARK: Persistencia

    private func guardarEstado() {
        guard let clave = try? cola.claveTracking(),
              let texto = String(data: (try? JSONEncoder.api.encode(estado)) ?? Data(), encoding: .utf8), !texto.isEmpty else { return }
        almacen.escribir(clave, texto)
    }

    private func borrarEstadoGuardado() {
        if let clave = try? cola.claveTracking() { almacen.eliminar(clave) }
    }

    /// Un recorrido que quedó a medias (app cerrada, sesión cerrada) vuelve en pausa para que la persona decida.
    private func restaurar() {
        guard let clave = try? cola.claveTracking(), let texto = almacen.leer(clave),
              var guardado = try? JSONDecoder.api.decode(EstadoTracking.self, from: Data(texto.utf8)) else { return }
        if let id = guardado.tripId, let planeado = try? cola.estadoPlaneado(id), planeado.esTerminal {
            almacen.eliminar(clave)
            return
        }
        guard guardado.isTracking else { return }
        if !guardado.isPaused { try? cola.registrar(guardado, accion: .pause) }
        guardado.isPaused = true
        estado = guardado
    }

    private func restablecer() {
        estado = EstadoTracking()
        vehiculoDetenido = false
        detenidoDesde = nil
        segundosDetenido = 0
    }
}
