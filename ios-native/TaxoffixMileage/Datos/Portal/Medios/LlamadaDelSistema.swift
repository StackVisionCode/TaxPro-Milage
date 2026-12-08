import AVFoundation
import CallKit
import UIKit
import WebRTC

/// La llamada 1:1 en curso, dada de alta en iOS con CallKit para que SIGA al salir de la app o bloquear el
/// iPhone. Sin esto, si la oficina contesta con la app en segundo plano, iOS no deja abrir el micrófono y
/// suspende la app. También la enseña en la isla dinámica y en la pantalla de bloqueo, donde se puede colgar.
///
/// Con CallKit el audio lo activa el sistema (`didActivate`) y WebRTC espera ese aviso (audio manual). Si CallKit
/// no está disponible o no avisa, la app activa el audio por su cuenta y la llamada funciona igual en pantalla.
///
/// También hace sonar las entrantes que trae un push VoIP (`TimbreLlamadas`). Una llamada entrante usa siempre el
/// id del servidor: si el push llega después de contestar en la app, iOS ve que es la misma y no suena otra vez.
@MainActor
final class LlamadaDelSistema: NSObject {
    static let compartida = LlamadaDelSistema()

    /// Se colgó desde la isla dinámica, la pantalla de bloqueo o los audífonos. iOS espera a que termine.
    var alColgar: (() -> Void)?
    /// Se silenció (true) o se reactivó el micrófono desde el sistema.
    var alSilenciar: ((Bool) -> Void)?
    /// Se contestó la que sonaba. `desdeLaApp`: con el botón de la app, que ya la está contestando.
    var alContestar: ((_ id: UUID, _ desdeLaApp: Bool) -> Void)?
    /// Se rechazó la que sonaba, o se colgó antes de que la app terminara de contestarla.
    var alRechazar: ((UUID) -> Void)?

    /// Lo que dice la pantalla de bloqueo en una llamada entrante: la oficina, nunca la persona. El nombre lo guarda
    /// la app al cargar el perfil; el push no lo lleva.
    static var nombreSinPersona: String { UserDefaults.standard.string(forKey: claveOficina) ?? "Tu oficina" }
    private static let claveOficina = "timbre.nombreOficina"

    static func guardarOficina(_ nombre: String?) {
        let limpio = nombre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        UserDefaults.standard.set(limpio.isEmpty ? nil : limpio, forKey: claveOficina)
    }

    /// Llamada que suena en iOS. Se queda aquí hasta que la app la toma (`empezar`) o deja de sonar.
    private struct Entrante {
        let id: UUID
        let conVideo: Bool
        var contestada = false
    }
    private var entrante: Entrante?
    /// La que se contesta con el botón de la app: iOS la confirma, pero la app ya está en ello.
    private var contestandoEnLaApp: UUID?
    /// `actual` la hizo sonar iOS: si la retira es que alguien colgó, aunque se esté dando de alta.
    private var actualEntrante = false

    private let proveedor: CXProvider
    private let control = CXCallController()
    private var actual: UUID?
    /// Llamada que se está dando de alta. Si iOS la retira en ese momento es que CallKit no está disponible (pasa
    /// siempre en el simulador), no que alguien colgó: la llamada sigue con el audio de la app.
    private var empezando: UUID?
    /// iOS avisó que activó el audio y falta su aviso de que lo soltó (WebRTC lleva la cuenta).
    private var audioDelSistema = false
    /// Cambios de micrófono pedidos por la app: su confirmación no debe volver a la app como si fuera un toque.
    private var silenciosPropios: Set<UUID> = []

    private override init() {
        let configuracion = CXProviderConfiguration()
        configuracion.supportsVideo = true
        configuracion.maximumCallGroups = 1
        configuracion.maximumCallsPerCallGroup = 1
        configuracion.supportedHandleTypes = [.generic]
        // El historial de llamadas es el de la app, no el del teléfono
        configuracion.includesCallsInRecents = false
        proveedor = CXProvider(configuration: configuracion)
        super.init()
        proveedor.setDelegate(self, queue: nil)
    }

    // MARK: Entrantes por push

    /// Hace sonar el iPhone. `alInformar` recibe false si iOS no la dejó sonar (modo No molestar).
    func sonar(_ id: UUID, conVideo: Bool, alInformar: @escaping @MainActor (Bool) -> Void) {
        entrante = Entrante(id: id, conVideo: conVideo)
        proveedor.reportNewIncomingCall(with: id, update: Self.datos(nombre: Self.nombreSinPersona, conVideo: conVideo)) { error in
            Task { @MainActor in
                if error != nil, self.entrante?.id == id { self.entrante = nil }
                alInformar(error == nil)
            }
        }
    }

    /// iOS exige informar una llamada por cada push, también la que ya no debe sonar: se retira al momento.
    /// Si es una que iOS ya tiene, la rechaza por repetida y la de verdad sigue igual.
    func informarSinSonar(_ id: UUID, alInformar: @escaping () -> Void) {
        let proveedor = self.proveedor
        proveedor.reportNewIncomingCall(with: id, update: Self.datos(nombre: "Tu oficina", conVideo: false)) { error in
            if error == nil { proveedor.reportCall(with: id, endedAt: nil, reason: .remoteEnded) }
            alInformar()
        }
    }

    /// Retira la que suena. No toca la llamada en curso.
    func dejarDeSonar(_ id: UUID, motivo: CXCallEndedReason) {
        guard entrante?.id == id else { return }
        entrante = nil
        proveedor.reportCall(with: id, endedAt: nil, reason: motivo)
    }

    /// La entrante sigue en iOS (sonando, o contestada y esperando a la app).
    func sigue(_ id: UUID) -> Bool { entrante?.id == id }

    private static func datos(nombre: String, conVideo: Bool) -> CXCallUpdate {
        let datos = CXCallUpdate()
        datos.remoteHandle = CXHandle(type: .generic, value: nombre)
        datos.localizedCallerName = nombre
        datos.hasVideo = conVideo
        datos.supportsHolding = false
        datos.supportsGrouping = false
        datos.supportsUngrouping = false
        datos.supportsDTMF = false
        return datos
    }

    // MARK: Llamada en curso

    /// Da de alta la llamada y vuelve cuando el audio está listo. `idLlamada`: el del servidor, solo en las entrantes;
    /// si iOS ya la está haciendo sonar, se contesta esa misma. Las salientes se llaman con la app a la vista.
    func empezar(idLlamada: String? = nil, nombre: String, conVideo: Bool) async {
        terminar()
        let id = idLlamada.flatMap(UUID.init(uuidString:)) ?? UUID()
        let delSistema = entrante?.id == id
        let contestada = delSistema && entrante?.contestada == true
        actual = id
        actualEntrante = contestada
        empezando = id
        let audio = RTCAudioSession.sharedInstance()
        audio.useManualAudio = true
        audio.isAudioEnabled = contestada && audioDelSistema
        if contestada {
            entrante = nil
        } else {
            AudioDeSesion.preparar(conVideo: conVideo)
            AudioDeSesion.aplicar()
            let accion: CXCallAction
            if delSistema {
                contestandoEnLaApp = id
                accion = CXAnswerCallAction(call: id)
            } else {
                let inicio = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: nombre))
                inicio.isVideo = conVideo
                accion = inicio
            }
            do {
                try await control.request(CXTransaction(action: accion))
            } catch {
                print("[LlamadaDelSistema] CallKit no disponible: \(error)")
                if delSistema { dejarDeSonar(id, motivo: .failed) }
                contestandoEnLaApp = nil
                if actual == id, !actualEntrante { actual = nil }
            }
        }
        guard empezando == id else {
            // Colgó mientras iOS la daba de alta
            proveedor.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
            return
        }
        if actual == id { proveedor.reportCall(with: id, updated: Self.datos(nombre: nombre, conVideo: conVideo)) }
        // Normalmente tarda milisegundos
        for _ in 0..<30 where empezando == id && actual == id && !audioDelSistema { try? await Task.sleep(for: .milliseconds(50)) }
        guard empezando == id else { return }
        empezando = nil
        if !audioDelSistema { audioPorCuentaPropia() }
    }

    /// La otra persona ya está en línea: arranca el reloj del sistema.
    func conectada() {
        if let actual, !actualEntrante { proveedor.reportOutgoingCall(with: actual, connectedAt: nil) }
    }

    /// Lleva al sistema el botón de micrófono de la app.
    func silenciar(_ silencio: Bool) {
        guard let actual else { return }
        let accion = CXSetMutedCallAction(call: actual, muted: silencio)
        silenciosPropios.insert(accion.uuid)
        control.request(CXTransaction(action: accion)) { _ in }
    }

    /// Retira la llamada del sistema (colgó cualquiera de los dos o falló). Se puede llamar sin llamada.
    func terminar() {
        empezando = nil
        if let id = actual {
            actual = nil
            if entrante?.id == id { entrante = nil }
            proveedor.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
        }
        actualEntrante = false
        contestandoEnLaApp = nil
        silenciosPropios.removeAll()
        // Las reuniones usan el audio automático de WebRTC
        RTCAudioSession.sharedInstance().useManualAudio = false
    }

    private func retiradaPorElSistema() {
        actual = nil
        if empezando == nil || actualEntrante { alColgar?() }
    }

    /// iOS o la app contestaron la que sonaba. El audio se prepara antes de confirmar: iOS lo activa enseguida.
    private func contestar(_ id: UUID) -> Bool {
        // Aceptada a la vez en la app y en iOS: ya está contestada
        if actual == id, actualEntrante { return true }
        guard var llamada = entrante, llamada.id == id else { return false }
        let desdeLaApp = contestandoEnLaApp == id
        contestandoEnLaApp = nil
        let audio = RTCAudioSession.sharedInstance()
        audio.useManualAudio = true
        AudioDeSesion.preparar(conVideo: llamada.conVideo)
        AudioDeSesion.aplicar()
        if desdeLaApp {
            entrante = nil
            if actual == id { actualEntrante = true }
        } else {
            llamada.contestada = true
            entrante = llamada
        }
        alContestar?(id, desdeLaApp)
        return true
    }

    private func audioPorCuentaPropia() {
        AudioDeSesion.activar()
        RTCAudioSession.sharedInstance().isAudioEnabled = true
    }
}

// CallKit avisa en el hilo principal (`queue: nil`)
extension LlamadaDelSistema: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated {
            entrante = nil
            guard actual != nil else { return }
            retiradaPorElSistema()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        action.fulfill()
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        let contestada = MainActor.assumeIsolated { contestar(action.callUUID) }
        if contestada { action.fulfill() } else { action.fail() }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        MainActor.assumeIsolated {
            if actual == action.callUUID {
                retiradaPorElSistema()
            } else if entrante?.id == action.callUUID {
                entrante = nil
                alRechazar?(action.callUUID)
            }
        }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        MainActor.assumeIsolated {
            if silenciosPropios.remove(action.uuid) == nil, actual == action.callUUID { alSilenciar?(action.isMuted) }
        }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            let audio = RTCAudioSession.sharedInstance()
            if !audioDelSistema { audio.audioSessionDidActivate(audioSession) }
            audioDelSistema = true
            audio.isAudioEnabled = true
        }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            guard audioDelSistema else { return }
            audioDelSistema = false
            RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
        }
    }
}

/// Tiempo extra de iOS para los huecos sin sonido de una llamada en segundo plano: entre que la oficina contesta
/// y se arma el enlace, o para avisar al servidor al colgar.
@MainActor
final class TiempoExtra {
    private var id = UIBackgroundTaskIdentifier.invalid

    func pedir() {
        let anterior = id
        id = UIApplication.shared.beginBackgroundTask(withName: "llamada") { [weak self] in
            MainActor.assumeIsolated { self?.soltar() }
        }
        if anterior != .invalid { UIApplication.shared.endBackgroundTask(anterior) }
    }

    func soltar() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
