import AVFoundation
import CallKit
import Foundation
import Observation
import PushKit
import UIKit

/// El push `call.incoming`. No trae nombres: la persona que llama se pide al servidor.
struct AvisoLlamada: Equatable {
    var id: UUID
    var conVideo: Bool
    var vence: Date
    var oficina: String
    var usuario: String

    /// El id como lo escribe el servidor.
    var idLlamada: String { id.uuidString.lowercased() }

    init?(_ datos: [AnyHashable: Any]) {
        func texto(_ clave: String) -> String? { datos[clave] as? String }
        guard texto("type") == "call.incoming", let id = texto("callId").flatMap(UUID.init(uuidString:)),
              let vence = texto("ringExpiresAtUtc").flatMap({ FechasAPI.fecha($0) }),
              let oficina = texto("tenantId"), let usuario = texto("recipientUserId") else { return nil }
        self.id = id
        self.vence = vence
        self.oficina = oficina
        self.usuario = usuario
        conVideo = texto("kind") == "Video"
    }

    func esPara(_ cuenta: ClaimsToken?) -> Bool {
        guard let cuenta, cuenta.esPortalCliente else { return false }
        return cuenta.tenantId?.lowercased() == oficina.lowercased() && cuenta.sub.lowercased() == usuario.lowercased()
    }
}

/// Hace sonar el iPhone con la app cerrada, en segundo plano o abierta: recibe el push VoIP (PushKit), lo enseña
/// con la pantalla de llamadas de iOS (`LlamadaDelSistema`) y lleva la respuesta a la llamada de siempre.
///
/// - iOS obliga a informar una llamada por CADA push VoIP; si no, cierra la app y deja de entregarlos. Las que ya no
///   deben sonar (vencida, de otra cuenta, repetida o con otra sesión en curso) se informan y se retiran al momento.
/// - iPhone no recibe un push cuando la llamada deja de sonar: mientras suena se pregunta al servidor.
/// - La pantalla de bloqueo dice el nombre de la oficina; el de la persona solo se ve dentro de la app.
@MainActor @Observable
final class TimbreLlamadas: NSObject {
    /// La llamada que está sonando con el timbre de iOS: la app no toca el suyo encima.
    private(set) var idSonando: String?
    /// Contestada en la pantalla de iOS y pasando a la app: el tono de la app no debe tocar el audio.
    private(set) var contestando = false
    /// La última que enseñó iOS: no necesita además un aviso local.
    private(set) var ultimaDelSistema: String?

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let sesion: SesionCliente
    @ObservationIgnored private let llamadas: any ServicioLlamadas
    @ObservationIgnored private let medios: any ProveedorMedios
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private var registro: PKPushRegistry?
    @ObservationIgnored private var alta: (clave: String, fecha: Date)?
    @ObservationIgnored private var dandoDeAlta = false
    @ObservationIgnored private var cuentaVista: String?
    /// Llamadas contestadas, rechazadas o vencidas en este iPhone: un push repetido no las revive.
    @ObservationIgnored private var resueltas: Set<String> = []
    /// La pantalla de la app ya enseñó la que suena: si la quita, es que se rechazó o se cerró ahí.
    @ObservationIgnored private var vistaEnLaApp = false
    @ObservationIgnored private var vigilancia: Task<Void, Never>?
    @ObservationIgnored private let tiempoExtra = TiempoExtra()

    private var sistema: LlamadaDelSistema { .compartida }
    private static let cadaCuantoPregunta: TimeInterval = 3
    private static let vigenciaDelAlta: TimeInterval = 12 * 3600

    init(api: ClienteAPI, sesion: SesionCliente, llamadas: any ServicioLlamadas, medios: any ProveedorMedios) {
        self.api = api
        self.sesion = sesion
        self.llamadas = llamadas
        self.medios = medios
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        super.init()
    }

    /// Se llama UNA vez al arrancar, antes de que termine el lanzamiento: un push puede ser lo que abrió la app.
    func instalar() {
        guard registro == nil else { return }
        sistema.alContestar = { [weak self] id, desdeLaApp in self?.contestada(id, desdeLaApp: desdeLaApp) }
        sistema.alRechazar = { [weak self] id in self?.rechazada(id) }
        let nuevo = PKPushRegistry(queue: .main)
        nuevo.delegate = self
        registro = nuevo
        cuentaVista = sesion.identidad
        // Siempre encendido al arrancar: recién reiniciado el iPhone, el llavero aún no deja leer la sesión
        nuevo.desiredPushTypes = [.voIP]
        sesion.alCambiar { [weak self] _ in self?.seguirCuenta() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.seguirCuenta() }
        }
        seguirApp()
    }

    // MARK: Alta del iPhone

    /// Con sesión pide los push de llamadas; sin sesión los apaga y Apple deja de entregarlos.
    private func seguirCuenta() {
        let cuenta = sesion.identidad
        if cuenta != cuentaVista {
            // Otra cuenta: su oficina se guarda al cargar el perfil
            if cuentaVista != nil { LlamadaDelSistema.guardarOficina(nil) }
            cuentaVista = cuenta
            if let id = idSonando { retirar(id, motivo: .remoteEnded) }
        }
        let quiere: Set<PKPushType> = sesion.ambitoActual == nil ? [] : [.voIP]
        if registro?.desiredPushTypes ?? [] != quiere { registro?.desiredPushTypes = quiere }
        if quiere.isEmpty { alta = nil } else { Task { await darDeAlta() } }
    }

    private struct Alta: Encodable {
        var platform = "ApnsVoip"
        var token: String
        var deviceId: String?
        var ringsCalls = true
    }

    /// Guarda este iPhone en el servidor. Se repite al cambiar de sesión o de token y cada 12 horas de uso.
    private func darDeAlta() async {
        guard !dandoDeAlta, let token = registro?.pushToken(for: .voIP), let ambito = sesion.ambitoActual else { return }
        let hex = token.map { String(format: "%02x", $0) }.joined()
        let clave = "\(ambito)|\(sesion.claims?.sid ?? "")|\(hex)"
        if let alta, alta.clave == clave, Date.now.timeIntervalSince(alta.fecha) < Self.vigenciaDelAlta { return }
        dandoDeAlta = true
        defer { dandoDeAlta = false }
        do {
            try await api.enviar(.post, "/notifications/push/devices",
                                 cuerpo: Alta(token: hex, deviceId: UIDevice.current.identifierForVendor?.uuidString))
            alta = (clave, .now)
        } catch {
            // Se reintenta al volver a la app o al renovar la sesión
            print("[TimbreLlamadas] No se pudo registrar el iPhone: \(error)")
        }
    }

    // MARK: Suena

    private func recibir(_ aviso: AvisoLlamada?, alInformar: @escaping () -> Void) {
        // Si la app arrancó antes del primer desbloqueo, la sesión aún no se había podido leer
        sesion.releerSiFalta()
        guard let aviso, aviso.esPara(sesion.claims), aviso.vence > .now, idSonando == nil, libre,
              !resueltas.contains(aviso.idLlamada) else {
            sistema.informarSinSonar(aviso?.id ?? UUID(), alInformar: alInformar)
            return
        }
        let id = aviso.idLlamada
        idSonando = id
        ultimaDelSistema = id
        vistaEnLaApp = false
        SonidosLlamada.compartidos.detener(.entrante)
        sistema.sonar(aviso.id, conVideo: aviso.conVideo) { [weak self] suena in
            alInformar()
            // iOS no la dejó sonar (modo No molestar): queda el aviso local
            if !suena, let self, self.idSonando == id {
                self.soltar()
                self.ultimaDelSistema = nil
            }
        }
        tiempoExtra.pedir()
        tiempoReal.despertar()
        vigilancia = Task { await vigilar(aviso) }
        revisarApp()
    }

    /// Sin otra llamada ni reunión en este iPhone.
    private var libre: Bool {
        guard let actual = medios.sesion else { return true }
        if case .terminada = actual.fase { return true }
        return false
    }

    /// Mientras suena: retira la llamada si venció, la cancelaron o se contestó en otro equipo.
    private func vigilar(_ aviso: AvisoLlamada) async {
        let id = aviso.idLlamada
        while !Task.isCancelled, idSonando == id {
            if aviso.vence <= .now {
                retirar(id, motivo: .unanswered)
                return
            }
            let detalle = try? await llamadas.llamada(id: id)
            guard !Task.isCancelled, idSonando == id else { return }
            if let detalle {
                guard detalle.status == "Ringing" else {
                    let contestada = ["Accepted", "Active", "Ended"].contains(detalle.status)
                    retirar(id, motivo: contestada ? .answeredElsewhere : .remoteEnded)
                    return
                }
                llamadas.presentar(detalle)
            }
            let espera = min(Self.cadaCuantoPregunta, max(0.1, aviso.vence.timeIntervalSinceNow))
            try? await Task.sleep(for: .seconds(espera))
        }
    }

    /// Sigue lo que pasa dentro de la app con la llamada que suena.
    private func seguirApp() {
        withObservationTracking {
            _ = (llamadas.entrante, llamadas.ultimoEstado)
        } onChange: { [weak self] in
            Task { @MainActor in self?.seguirApp() }
        }
        revisarApp()
    }

    private func revisarApp() {
        guard let id = idSonando else { return }
        if let estado = llamadas.ultimoEstado, estado.callId.lowercased() == id, !estado.sonando {
            retirar(id, motivo: .remoteEnded)
        } else if llamadas.entrante?.callId.lowercased() == id {
            vistaEnLaApp = true
        } else if vistaEnLaApp {
            retirar(id, motivo: .remoteEnded)
        }
    }

    /// Deja de sonar sin que nadie haya respondido en este iPhone.
    private func retirar(_ id: String, motivo: CXCallEndedReason) {
        guard idSonando == id else { return }
        resueltas.insert(id)
        soltar()
        quitarDeLaApp(id)
        if let uuid = UUID(uuidString: id) { sistema.dejarDeSonar(uuid, motivo: motivo) }
    }

    private func soltar() {
        idSonando = nil
        vistaEnLaApp = false
        vigilancia?.cancel()
        vigilancia = nil
        tiempoExtra.soltar()
    }

    private func quitarDeLaApp(_ id: String) {
        if llamadas.entrante?.callId.lowercased() == id { llamadas.silenciarEntrante() }
    }

    // MARK: Respuesta

    private func contestada(_ uuid: UUID, desdeLaApp: Bool) {
        let id = uuid.uuidString.lowercased()
        resueltas.insert(id)
        contestando = !desdeLaApp
        soltar()
        guard !desdeLaApp else { return }
        Task {
            defer { contestando = false }
            let extra = TiempoExtra()
            extra.pedir()
            defer { extra.soltar() }
            guard await microfonoListo() else {
                sistema.dejarDeSonar(uuid, motivo: .failed)
                // Sigue sonando para la oficina: el aviso local invita a abrir la app, que pide el micrófono
                ultimaDelSistema = nil
                return
            }
            guard let entrante = await datos(de: uuid) else {
                sistema.dejarDeSonar(uuid, motivo: .failed)
                return
            }
            do {
                try await medios.aceptarLlamada(entrante)
            } catch {
                print("[TimbreLlamadas] No se pudo contestar: \(error)")
                sistema.dejarDeSonar(uuid, motivo: .failed)
            }
        }
    }

    private func rechazada(_ uuid: UUID) {
        let id = uuid.uuidString.lowercased()
        resueltas.insert(id)
        soltar()
        quitarDeLaApp(id)
        Task {
            let extra = TiempoExtra()
            extra.pedir()
            defer { extra.soltar() }
            // Con la app recién despierta la conexión puede tardar
            for _ in 0..<2 {
                do {
                    try await llamadas.rechazar(idLlamada: id)
                    return
                } catch let error as ErrorTiempoReal where error.esDeConexion {
                    continue
                } catch {
                    return
                }
            }
        }
    }

    /// Con el iPhone bloqueado iOS no puede preguntar por el micrófono; desbloqueado, contestar abre la app.
    private func microfonoListo() async -> Bool {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(200)) }
            guard UIApplication.shared.applicationState == .active else { return false }
        }
        return await PermisosMedios.pedir(.audio)
    }

    /// Quién llama. Hasta 10 segundos: la red puede estar despertando. nil si ya no suena o se colgó.
    private func datos(de uuid: UUID) async -> LlamadaEntrante? {
        let id = uuid.uuidString.lowercased()
        let limite = Date.now.addingTimeInterval(10)
        while Date.now < limite, sistema.sigue(uuid) {
            if let entrante = llamadas.entrante, entrante.callId.lowercased() == id { return entrante }
            if let detalle = try? await llamadas.llamada(id: id) {
                guard detalle.status == "Ringing" else { return nil }
                llamadas.presentar(detalle)
                if let entrante = llamadas.entrante, entrante.callId.lowercased() == id, sistema.sigue(uuid) { return entrante }
            }
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }
}

// PushKit avisa en la cola principal (`queue: .main`)
extension TimbreLlamadas: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        Task { @MainActor in await darDeAlta() }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        Task { @MainActor in alta = nil }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType,
                                  completion: @escaping () -> Void) {
        let aviso = AvisoLlamada(payload.dictionaryPayload)
        // Sin esperas: iOS exige la llamada informada antes de salir de aquí
        MainActor.assumeIsolated { recibir(aviso, alInformar: completion) }
    }
}
