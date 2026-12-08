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
/// Aquí solo se registran llamadas hechas o contestadas DENTRO de la app: sonar con la app cerrada
/// necesita además PushKit y push VoIP del servidor.
@MainActor
final class LlamadaDelSistema: NSObject {
    static let compartida = LlamadaDelSistema()

    /// Se colgó desde la isla dinámica, la pantalla de bloqueo o los audífonos. iOS espera a que termine.
    var alColgar: (() -> Void)?
    /// Se silenció (true) o se reactivó el micrófono desde el sistema.
    var alSilenciar: ((Bool) -> Void)?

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

    /// Da de alta la llamada y vuelve cuando el audio está listo. Se llama con la app a la vista.
    func empezar(nombre: String, conVideo: Bool) async {
        terminar()
        let id = UUID()
        actual = id
        empezando = id
        let audio = RTCAudioSession.sharedInstance()
        audio.useManualAudio = true
        audio.isAudioEnabled = false
        AudioDeSesion.preparar(conVideo: conVideo)
        AudioDeSesion.aplicar()

        let accion = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: nombre))
        accion.isVideo = conVideo
        do {
            try await control.request(CXTransaction(action: accion))
        } catch {
            print("[LlamadaDelSistema] CallKit no disponible: \(error)")
            if actual == id { actual = nil }
        }
        guard empezando == id else {
            // Colgó mientras iOS la daba de alta
            proveedor.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
            return
        }
        let datos = CXCallUpdate()
        datos.localizedCallerName = nombre
        datos.hasVideo = conVideo
        datos.supportsHolding = false
        datos.supportsGrouping = false
        datos.supportsUngrouping = false
        datos.supportsDTMF = false
        if actual == id { proveedor.reportCall(with: id, updated: datos) }
        // Normalmente tarda milisegundos
        for _ in 0..<30 where empezando == id && actual == id && !audioDelSistema { try? await Task.sleep(for: .milliseconds(50)) }
        guard empezando == id else { return }
        empezando = nil
        if !audioDelSistema { audioPorCuentaPropia() }
    }

    /// La otra persona ya está en línea: arranca el reloj del sistema.
    func conectada() {
        if let actual { proveedor.reportOutgoingCall(with: actual, connectedAt: nil) }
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
            proveedor.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
        }
        silenciosPropios.removeAll()
        // Las reuniones usan el audio automático de WebRTC
        RTCAudioSession.sharedInstance().useManualAudio = false
    }

    private func retiradaPorElSistema() {
        actual = nil
        if empezando == nil { alColgar?() }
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
            guard actual != nil else { return }
            retiradaPorElSistema()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        action.fulfill()
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        MainActor.assumeIsolated {
            if actual == action.callUUID {
                retiradaPorElSistema()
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
