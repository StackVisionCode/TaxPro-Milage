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
    /// Detenido los minutos elegidos: el recorrido sigue abierto y continúa solo si vuelve a arrancar.
    var vehiculoDetenido: Bool { get }
    /// Segundos desde el último movimiento mientras `vehiculoDetenido`; si no, 0.
    var segundosDetenido: Int { get }
    /// Minutos detenido antes de preguntar si ya llegó (cierra solo a los 30 o más); 0 = solo manual.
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
    /// El tiempo se mide contra el reloj del sistema: sigue siendo exacto con la app en segundo plano.
    @ObservationIgnored private var segundosBase = 0
    @ObservationIgnored private var inicioTramo: Date?
    @ObservationIgnored private var detector = DetectorParada(desde: .now)
    /// Posiciones recibidas con el vehículo detenido: cuentan si el viaje sigue y se descartan si terminó.
    @ObservationIgnored private var retenidos: [PuntoGPS] = []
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

        let idVehiculo = try await vehiculoParaIniciar(ambito)
        guard sesion.ambitoActual == ambito else { throw ErrorApp.cuentaCambio("el inicio") }
        nuevo.vehicleId = idVehiculo
        try cola.registrar(nuevo)
        estado = nuevo
        guardarEstado()

        empezarSeguimiento()
        empezarReloj()
        empezarSincronizacion()
    }

    /// El vehículo predeterminado; sin respuesta del servidor, el último que se usó en esta cuenta.
    private func vehiculoParaIniciar(_ ambito: String) async throws -> String {
        let clave = ClavesAlmacen.vehiculo(ambito)
        do {
            guard let id = try await perfil.vehiculoPredeterminado()?.id else {
                throw ErrorApp.mensaje("Registra un vehículo antes de iniciar el recorrido.")
            }
            almacen.escribir(clave, id)
            return id
        } catch let error as ErrorAPI where error.transitorio {
            guard let guardado = almacen.leer(clave) else { throw error }
            return guardado
        }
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
    }

    func reanudar() async throws {
        guard estado.isTracking, estado.isPaused else { return }
        try cola.registrar(estado, accion: .resume)
        estado.isPaused = false
        estado.resumed = true
        guardarEstado()
        empezarSeguimiento()
        empezarReloj()
        empezarSincronizacion()
    }

    @discardableResult
    func detener(automatico: Bool) async throws -> Viaje? {
        guard estado.isTracking else { return nil }
        let ambito = try cola.ambito()
        actualizarTranscurrido()
        var cierre = estado
        // Cerrado solo: el viaje acabó la última vez que el vehículo se movió, no al vencer la espera
        let fin = automatico ? detector.ultimoMovimiento : nil
        if let fin, let inicio = inicioTramo { cierre.elapsedTime = segundosBase + max(0, Int(fin.timeIntervalSince(inicio))) }
        pararSeguimiento()
        pararReloj()
        pararSincronizacion()

        do {
            let posicionFinal = automatico || cierre.isPaused ? nil : await ubicacion.posicionUnica()
            guard sesion.ambitoActual == ambito else { return nil }
            if let posicionFinal { _ = cierre.avanzar(PuntoGPS(posicionFinal)) }
            let guardado = try viajes.finalizarTracking(cierre, en: fin ?? .now)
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
        restablecer()
    }

    // MARK: Posiciones

    private func recibir(_ posicion: CLLocation) {
        if siguiendoRecorrido { procesar(posicion) } else if detectando { revisarConduccion(posicion) }
    }

    /// Solo se agregan puntos a la ruta cuando hay movimiento real; detenido los minutos elegidos, se retienen.
    private func procesar(_ posicion: CLLocation) {
        guard estado.registrando, posicion.horizontalAccuracy >= 0 else { return }
        let punto = PuntoGPS(posicion)
        detector.registrar(punto)
        var nuevo = estado
        var avanza = false
        retenidos.append(punto)
        if !detector.enEspera {
            for retenido in retenidos {
                if nuevo.avanzar(retenido) { avanza = true }
            }
            retenidos = []
        }
        // Una posición poco precisa que no alarga la ruta se ignora
        if avanza || posicion.horizontalAccuracy <= Entorno.GPS.precisionMinima {
            nuevo.currentPosition = punto
            nuevo.currentSpeed = max(0, posicion.speed) * Distancias.mphPorMetroSegundo
            nuevo.lastUpdate = FechasAPI.ms()
            estado = nuevo
            if avanza { guardarEstado() }
        }
        revisarParada()
    }

    // MARK: Auto-stop

    /// Tope de seguridad: nadie conduce un día entero sin cerrar el viaje.
    private static let topeRecorrido: TimeInterval = 24 * 3600

    /// Marca la espera al cumplirse los minutos elegidos y cierra el recorrido si el vehículo no volvió a arrancar.
    private func revisarParada() {
        guard estado.registrando, let inicio = inicioTramo else { return }
        detector.minutos = minutosAutoStop
        if vehiculoDetenido != detector.enEspera { vehiculoDetenido = detector.enEspera }
        let ahora = Date.now
        let segundos = vehiculoDetenido ? max(0, Int(ahora.timeIntervalSince(detector.ultimoMovimiento))) : 0
        if segundosDetenido != segundos { segundosDetenido = segundos }
        guard detector.termino(ahora) || ahora.timeIntervalSince(inicio) >= Self.topeRecorrido else { return }
        Task { @MainActor [weak self] in
            guard let self, self.estado.registrando else { return }
            _ = try? await self.detener(automatico: true)
        }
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
                self.revisarParada()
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
        detector = DetectorParada(desde: .now)
        detector.minutos = minutosAutoStop
        ubicacion.seguir(enFondo: true)
    }

    private func pararSeguimiento() {
        guard siguiendoRecorrido else { return }
        siguiendoRecorrido = false
        vehiculoDetenido = false
        segundosDetenido = 0
        retenidos = []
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
        // El tiempo con la app cerrada no cuenta: la pausa es a la última hora conocida
        if !guardado.isPaused { try? cola.registrar(guardado, accion: .pause, en: guardado.lastUpdate) }
        guardado.isPaused = true
        estado = guardado
    }

    private func restablecer() {
        estado = EstadoTracking()
    }
}

/// Decide cuándo un recorrido terminó solo. Mismas reglas que `DetectorParada.java`: al cumplirse los minutos
/// elegidos no lo cierra, espera hasta media hora por si era un tapón o una parada corta.
struct DetectorParada {
    static let velocidadConduciendo: Double = 2.2
    static let desplazamiento: Double = 30
    /// Desde que se detuvo, lo que puede seguir abierto el viaje por si vuelve a arrancar.
    static let espera: TimeInterval = 30 * 60
    /// En espera, caminar no reabre el viaje: hace falta velocidad de vehículo o alejarse de verdad.
    static let velocidadReanudar: Double = 4.2
    static let alejarse: Double = 300
    /// Un túnel o un estacionamiento no cierran el viaje; dos horas sin señal, sí.
    static let sinSenal: TimeInterval = 2 * 3600

    /// Minutos detenido antes de esperar; 0 = solo manual.
    var minutos = 0
    /// Última vez que el vehículo se movió: ahí acaba el viaje, no al vencer la espera.
    private(set) var ultimoMovimiento: Date
    private var ultimaSenal: Date
    private var ancla: PuntoGPS?
    private var rapidas = 0

    init(desde ahora: Date) {
        ultimoMovimiento = ahora
        ultimaSenal = ahora
    }

    private var limite: TimeInterval { Double(minutos) * 60 }

    /// Detenido los minutos elegidos: el viaje sigue abierto por si vuelve a arrancar.
    var enEspera: Bool { minutos > 0 && ultimaSenal.timeIntervalSince(ultimoMovimiento) >= limite }

    mutating func registrar(_ punto: PuntoGPS) {
        let precision = punto.accuracy ?? 0
        guard precision <= Entorno.GPS.precisionMinima else { return }
        let esperaba = enEspera
        let cuando = FechasAPI.fecha(ms: punto.timestamp)
        ultimaSenal = max(ultimaSenal, cuando)
        // Dos seguidas: una sola puede ser un salto del GPS
        let velocidad = punto.speed ?? 0
        rapidas = velocidad >= Self.velocidadReanudar ? rapidas + 1 : 0
        if let ancla {
            let metros = Distancias.metros(ancla, punto)
            let seMueve = esperaba
                ? rapidas >= 2 || metros > Self.alejarse
                : velocidad >= Self.velocidadConduciendo || metros > max(Self.desplazamiento, precision)
            guard seMueve else { return }
        }
        ancla = punto
        ultimoMovimiento = max(ultimoMovimiento, cuando)
    }

    func termino(_ ahora: Date) -> Bool {
        guard minutos > 0 else { return false }
        // Ya detenido, cuenta el reloj: dentro de un edificio puede no llegar otra señal
        let detenido = (enEspera ? ahora : ultimaSenal).timeIntervalSince(ultimoMovimiento)
        return detenido >= max(limite, Self.espera) || ahora.timeIntervalSince(ultimaSenal) >= max(limite, Self.sinSenal)
    }
}
