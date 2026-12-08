import Foundation
import WebRTC

/// Un `RTCPeerConnection` gestionado contra UN par: equivale a `PeerLink` de `peer-connection-factory.ts`.
///
/// - Cuatro emisores en orden fijo (micrófono, cámara, pantalla, audio de pantalla), igual que la web: las
///   líneas de medios se emparejan por posición y así se distingue la cámara del par de su pantalla.
/// - Negociación "perfecta" (patrón MDN): quien cede (`cedo`) deshace su oferta ante una colisión; el otro
///   ignora la oferta entrante. `puedeOfertar` limita quién oferta (llamadas: solo quien llama).
/// - Recuperación ICE con `PoliticaRecuperacionICE`: `failed` reinicia ya, `disconnected` espera la gracia,
///   y agotados los reintentos el enlace se declara caído.
/// - Opus (FEC/DTX/bitrate de la política) se ajusta en el SDP que se manda.
@MainActor
final class EnlacePar {
    struct Opciones {
        var servidores: [ServidorICE]
        /// Este lado cede en una colisión de ofertas (el servidor puede cambiarlo: por eso es un cierre).
        var cedo: () -> Bool
        /// Este lado puede crear ofertas.
        var puedeOfertar: () -> Bool
        var opus: OpcionesOpus?
        /// Manda una señal al par (`call.signal` / `meeting.signal`).
        var senal: (ClaseSenal, ValorJSON) -> Void
        var alConectar: () -> Void = {}
        var alCambiarEstado: (EstadoEnlaceMedios) -> Void = { _ in }
        /// El otro lado cerró la conexión.
        var alCerrar: () -> Void = {}
        /// Llegó o cambió el video del par.
        var alCambiarVideo: () -> Void = {}
    }

    private(set) var estado: EstadoEnlaceMedios = .bien
    /// Cámara del par (puede no traer imagen si la tiene apagada).
    private(set) var videoCamara: RTCVideoTrack?
    /// Pantalla que comparte el par.
    private(set) var videoPantalla: RTCVideoTrack?
    /// `mid` de las líneas de medios por las que llegan la cámara y la pantalla del par (para diagnóstico).
    private(set) var midCamara: String?
    private(set) var midPantalla: String?
    var conectado: Bool { conexion.connectionState == .connected }
    /// La conexión murió (falló o se cerró): hay que rearmarla.
    var muerto: Bool { cerrado || conexion.connectionState == .failed || conexion.connectionState == .closed }

    private let opciones: Opciones
    private let conexion: RTCPeerConnection
    private let delegado: Delegado
    private let recuperacion = PoliticaRecuperacionICE()
    private var idEmisorCamara: String?
    private var idEmisorPantalla: String?
    private var haciendoOferta = false
    private var ignorandoOferta = false
    private var fijandoRespuestaRemota = false
    private var reiniciosICE = 0
    private var gracia: Task<Void, Never>?
    private var cerrado = false

    /// nil si WebRTC no pudo crear la conexión.
    init?(opciones: Opciones, locales: MediosLocales) {
        let configuracion = RTCConfiguration()
        configuracion.sdpSemantics = .unifiedPlan
        configuracion.continualGatheringPolicy = .gatherContinually
        // Quien cede acepta la oferta del otro aunque tenga la suya pendiente (la deshace solo)
        configuracion.enableImplicitRollback = true
        configuracion.iceServers = opciones.servidores.filter { !$0.urls.isEmpty }.map {
            RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential)
        }
        let delegado = Delegado()
        let restricciones = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let conexion = FabricaWebRTC.compartida.peerConnection(with: configuracion, constraints: restricciones, delegate: delegado) else {
            return nil
        }
        self.opciones = opciones
        self.conexion = conexion
        self.delegado = delegado
        delegado.alRecibir = { [weak self] evento in self?.recibir(evento) }

        // Orden determinista en AMBOS lados: micrófono, cámara, pantalla, audio de pantalla
        _ = conexion.add(locales.pistaMicrofono, streamIds: ["medios"])
        idEmisorCamara = conexion.add(locales.pistaCamara, streamIds: ["medios"])?.senderId
        idEmisorPantalla = conexion.add(locales.pistaPantalla, streamIds: ["pantalla"])?.senderId
        _ = conexion.add(locales.pistaAudioPantalla, streamIds: ["pantalla"])
    }

    // MARK: Señales entrantes

    /// Señal del par (offer / answer / ice) con negociación perfecta.
    func recibir(_ clase: ClaseSenal, _ datos: ValorJSON) async {
        guard !cerrado else { return }
        switch clase {
        case .offer, .answer:
            guard let descripcion = DescripcionSenal(datos), descripcion.tipo == clase else { return }
            let listoParaOferta = !haciendoOferta && (conexion.signalingState == .stable || fijandoRespuestaRemota)
            let colision = clase == .offer && !listoParaOferta
            ignorandoOferta = !opciones.cedo() && colision
            if ignorandoOferta { return }
            // Una respuesta solo vale si hay una oferta propia pendiente: una repetida rompería la negociación
            if clase == .answer, conexion.signalingState != .haveLocalOffer { return }
            fijandoRespuestaRemota = clase == .answer
            let remota = RTCSessionDescription(type: clase == .offer ? .offer : .answer, sdp: descripcion.sdp)
            let fijada = await fijarRemota(remota)
            fijandoRespuestaRemota = false
            guard fijada, !cerrado else { return }
            actualizarVideoRemoto()
            if clase == .offer, await fijarLocal() { mandarDescripcionLocal() }
        case .ice:
            guard let candidato = CandidatoSenal(datos) else { return }
            // Un candidato de una oferta ignorada o anterior a la descripción remota falla sin consecuencias
            let nativo = RTCIceCandidate(sdp: candidato.candidate, sdpMLineIndex: Int32(candidato.sdpMLineIndex ?? 0), sdpMid: candidato.sdpMid)
            await withCheckedContinuation { (continuacion: CheckedContinuation<Void, Never>) in
                conexion.add(nativo) { _ in continuacion.resume() }
            }
        }
    }

    /// Reintento manual: vuelve a contar los reinicios.
    func reiniciarICE() {
        reiniciosICE = 0
        hacerReinicioICE()
    }

    func cerrar() {
        guard !cerrado else { return }
        cerrado = true
        gracia?.cancel()
        gracia = nil
        delegado.alRecibir = nil
        conexion.delegate = nil
        conexion.close()
        videoCamara = nil
        videoPantalla = nil
    }

    // MARK: Negociación

    private func negociar() async {
        guard !cerrado, opciones.puedeOfertar() else { return }
        haciendoOferta = true
        defer { haciendoOferta = false }
        if await fijarLocal() { mandarDescripcionLocal() }
    }

    /// Crea la oferta o la respuesta que toque según el estado y la fija como descripción local.
    private func fijarLocal() async -> Bool {
        await withCheckedContinuation { continuacion in
            conexion.setLocalDescriptionWithCompletionHandler { error in continuacion.resume(returning: error == nil) }
        }
    }

    private func fijarRemota(_ descripcion: RTCSessionDescription) async -> Bool {
        await withCheckedContinuation { continuacion in
            conexion.setRemoteDescription(descripcion) { error in continuacion.resume(returning: error == nil) }
        }
    }

    private func mandarDescripcionLocal() {
        guard !cerrado, let local = conexion.localDescription else { return }
        let clase: ClaseSenal
        switch local.type {
        case .offer: clase = .offer
        case .answer, .prAnswer: clase = .answer
        default: return
        }
        let sdp = opciones.opus.map { SDPOpus.aplicar(local.sdp, $0) } ?? local.sdp
        opciones.senal(clase, DescripcionSenal(tipo: clase, sdp: sdp).json)
    }

    // MARK: Eventos de la conexión

    private func recibir(_ evento: Delegado.Evento) {
        guard !cerrado else { return }
        switch evento {
        case .negociar:
            Task { await negociar() }
        case .candidato(let candidato):
            let senal = CandidatoSenal(candidate: candidato.sdp, sdpMid: candidato.sdpMid, sdpMLineIndex: Int(candidato.sdpMLineIndex))
            opciones.senal(.ice, senal.json)
        case .estadoICE:
            revisarEnlace()
        case .estadoConexion(let nuevo):
            if nuevo == .connected {
                opciones.alConectar()
            } else if nuevo == .closed {
                opciones.alCerrar()
                return
            }
            revisarEnlace()
        case .pistas:
            actualizarVideoRemoto()
        }
    }

    /// La cámara del par llega por la línea emparejada con mi emisor de cámara; su pantalla, por la del de pantalla.
    private func actualizarVideoRemoto() {
        guard !cerrado else { return }
        var camara: (pista: RTCVideoTrack, mid: String)?
        var pantalla: (pista: RTCVideoTrack, mid: String)?
        var otro: (pista: RTCVideoTrack, mid: String)?
        for transceptor in conexion.transceivers where transceptor.mediaType == .video {
            guard let pista = transceptor.receiver.track as? RTCVideoTrack else { continue }
            let emisor = transceptor.sender.senderId
            if let idEmisorPantalla, emisor == idEmisorPantalla {
                pantalla = (pista, transceptor.mid)
            } else if let idEmisorCamara, emisor == idEmisorCamara {
                camara = (pista, transceptor.mid)
            } else if otro == nil {
                otro = (pista, transceptor.mid)
            }
        }
        let nuevaCamara = camara ?? otro
        midCamara = nuevaCamara?.mid
        midPantalla = pantalla?.mid
        guard nuevaCamara?.pista.trackId != videoCamara?.trackId || pantalla?.pista.trackId != videoPantalla?.trackId else { return }
        videoCamara = nuevaCamara?.pista
        videoPantalla = pantalla?.pista
        opciones.alCambiarVideo()
    }

    // MARK: Recuperación ICE

    private func revisarEnlace() {
        let estadoICE = conexion.connectionState == .failed ? "failed" : Self.nombre(conexion.iceConnectionState)
        gracia?.cancel()
        gracia = nil
        switch recuperacion.decidir(estado: estadoICE, reiniciosHechos: reiniciosICE) {
        case .recuperado:
            reiniciosICE = 0
            fijar(.bien)
        case .reiniciarYa:
            hacerReinicioICE()
        case .reiniciarTrasGracia:
            fijar(.reconectando)
            gracia = Task { [weak self] in
                try? await Task.sleep(for: .seconds(self?.recuperacion.graciaDesconectado ?? 4))
                guard !Task.isCancelled, let self, !self.cerrado else { return }
                self.gracia = nil
                if self.conexion.iceConnectionState == .disconnected { self.hacerReinicioICE() }
            }
        case .rendirse:
            fijar(.caido)
        case .nada:
            break
        }
    }

    private func hacerReinicioICE() {
        guard !cerrado else { return }
        reiniciosICE += 1
        fijar(.reconectando)
        // Si este lado no oferta, el reinicio lo hace el otro; aquí solo se espera
        guard opciones.puedeOfertar() else { return }
        conexion.restartIce()   // la oferta con reinicio ICE sale por `peerConnectionShouldNegotiate`
    }

    private func fijar(_ nuevo: EstadoEnlaceMedios) {
        guard estado != nuevo else { return }
        estado = nuevo
        opciones.alCambiarEstado(nuevo)
    }

    private static func nombre(_ estado: RTCIceConnectionState) -> String {
        switch estado {
        case .new: return "new"
        case .checking: return "checking"
        case .connected: return "connected"
        case .completed: return "completed"
        case .failed: return "failed"
        case .disconnected: return "disconnected"
        case .closed: return "closed"
        default: return "new"
        }
    }
}

/// WebRTC avisa en su propio hilo: este delegado solo traduce cada aviso a un evento y lo pasa, en orden, al hilo principal.
private final class Delegado: NSObject, RTCPeerConnectionDelegate {
    enum Evento {
        case negociar
        case candidato(RTCIceCandidate)
        case estadoICE
        case estadoConexion(RTCPeerConnectionState)
        case pistas
    }

    /// Solo se toca desde el hilo principal.
    var alRecibir: ((Evento) -> Void)?

    private func avisar(_ evento: Evento) {
        DispatchQueue.main.async { [weak self] in self?.alRecibir?(evento) }
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) { avisar(.negociar) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) { avisar(.candidato(candidate)) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) { avisar(.estadoICE) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) { avisar(.estadoConexion(newState)) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) { avisar(.pistas) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) { avisar(.pistas) }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
