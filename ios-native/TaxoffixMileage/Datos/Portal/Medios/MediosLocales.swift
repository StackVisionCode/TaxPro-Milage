import AVFoundation
import UIKit
import WebRTC

// Captura local de UNA sesión (llamada o reunión) y lo que la rodea en el iPhone: la fábrica de WebRTC,
// los permisos de micrófono y cámara y la sesión de audio. Equivale a `local-media-session.ts` del portal
// web, sin lo que en iPhone no aplica (compartir pantalla, elegir dispositivo, liberar el micrófono).

/// Fábrica única de WebRTC (hilos, códecs y módulo de audio). Se crea la primera vez que hace falta.
enum FabricaWebRTC {
    static let compartida: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()
}

// MARK: - Permisos

/// Fallos de audio/video que la pantalla explica con un botón a Ajustes.
enum ErrorMedios: LocalizedError, Equatable {
    case microfonoDenegado
    case camaraDenegada

    var errorDescription: String? {
        switch self {
        case .microfonoDenegado: return "Activa el micrófono en Ajustes para poder hablar con tu oficina."
        case .camaraDenegada: return "Activa la cámara en Ajustes para que tu oficina pueda verte."
        }
    }
}

enum PermisosMedios {
    static var microfonoDenegado: Bool { AVCaptureDevice.authorizationStatus(for: .audio).esNegado }
    static var camaraDenegada: Bool { AVCaptureDevice.authorizationStatus(for: .video).esNegado }

    /// Pide el permiso si aún no se decidió. true = concedido.
    static func pedir(_ medio: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: medio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: medio)
        default: return false
        }
    }

    /// Abre la página de la app en Ajustes (ahí se activan el micrófono y la cámara).
    @MainActor
    static func abrirAjustes() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private extension AVAuthorizationStatus {
    var esNegado: Bool { self == .denied || self == .restricted }
}

// MARK: - Sesión de audio

/// Sesión de audio del iPhone durante una llamada o reunión. WebRTC la activa y la suelta solo cuando empieza
/// y termina el audio; aquí se decide con qué categoría y por dónde suena (auricular o altavoz).
@MainActor
enum AudioDeSesion {
    /// La app activó el audio por su cuenta (tono, o llamada sin CallKit) y le toca soltarlo al terminar.
    private static var activadoAqui = false

    /// Antes de crear las pistas: `.playAndRecord`; con video el modo ya saca el sonido por el altavoz.
    static func preparar(conVideo: Bool) {
        let configuracion = RTCAudioSessionConfiguration.webRTC()
        configuracion.category = AVAudioSession.Category.playAndRecord.rawValue
        configuracion.mode = (conVideo ? AVAudioSession.Mode.videoChat : AVAudioSession.Mode.voiceChat).rawValue
        configuracion.categoryOptions = [.allowBluetooth, .allowBluetoothA2DP]
        RTCAudioSessionConfiguration.setWebRTC(configuracion)
    }

    /// Pone ya en el iPhone la categoría de `preparar`, sin activar el audio (con CallKit lo activa el sistema).
    static func aplicar() {
        let sesion = RTCAudioSession.sharedInstance()
        sesion.lockForConfiguration()
        try? sesion.setConfiguration(.webRTC())
        sesion.unlockForConfiguration()
    }

    /// Activa el audio sin esperar a WebRTC y lo mantiene hasta `soltar()`.
    static func activar() {
        activadoAqui = true
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Fuerza el altavoz o vuelve a la ruta normal (auricular, o los audífonos si hay). Con audífonos o
    /// Bluetooth conectados no se fuerza nada: el sonido se queda donde la persona lo tiene.
    static func usarAltavoz(_ altavoz: Bool) {
        let sesion = RTCAudioSession.sharedInstance()
        let salidas = sesion.currentRoute.outputs.map(\.portType)
        let propias: Set<AVAudioSession.Port> = [.builtInReceiver, .builtInSpeaker]
        guard salidas.allSatisfy({ propias.contains($0) }) else { return }
        sesion.lockForConfiguration()
        try? sesion.overrideOutputAudioPort(altavoz ? .speaker : .none)
        sesion.unlockForConfiguration()
    }

    /// Al terminar: la categoría de WebRTC vuelve a la de fábrica y la app deja de pedir el audio.
    static func soltar() {
        let sesion = RTCAudioSession.sharedInstance()
        sesion.lockForConfiguration()
        try? sesion.overrideOutputAudioPort(.none)
        sesion.unlockForConfiguration()
        if activadoAqui {
            activadoAqui = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

// MARK: - Pistas locales

/// Micrófono y cámara del iPhone como pistas de WebRTC, más las dos pistas "de relleno" que mantienen en su
/// sitio las líneas de pantalla compartida: la web arma cada enlace con cuatro emisores en orden fijo
/// (micrófono, cámara, pantalla, audio de pantalla) y los empareja por posición.
@MainActor
final class MediosLocales {
    let pistaMicrofono: RTCAudioTrack
    /// Siempre existe; sin captura no manda imagen (como el marcador negro de la web con la cámara apagada).
    let pistaCamara: RTCVideoTrack
    /// Relleno de la 2ª línea de video (el iPhone no comparte pantalla).
    let pistaPantalla: RTCVideoTrack
    /// Relleno de la 2ª línea de audio, siempre apagada.
    let pistaAudioPantalla: RTCAudioTrack

    private let fuenteCamara: RTCVideoSource
    private var capturador: RTCCameraVideoCapturer?
    private let perfil: PoliticaMedios.PerfilVideo?
    private var soltado = false

    private(set) var camaraEncendida = false
    private(set) var camaraFrontal = true

    var microfonoActivo: Bool {
        get { pistaMicrofono.isEnabled }
        set { pistaMicrofono.isEnabled = newValue }
    }

    /// El simulador no tiene cámara: se entra solo con audio.
    static var hayCamara: Bool { !RTCCameraVideoCapturer.captureDevices().isEmpty }

    /// `perfil`: tope de resolución y cuadros de la política de medios (`video.camera` o `video.meshCamera`).
    init(perfil: PoliticaMedios.PerfilVideo?) {
        self.perfil = perfil
        let fabrica = FabricaWebRTC.compartida
        let id = UUID().uuidString.lowercased()
        pistaMicrofono = fabrica.audioTrack(with: fabrica.audioSource(with: nil), trackId: "microfono-\(id)")
        fuenteCamara = fabrica.videoSource()
        pistaCamara = fabrica.videoTrack(with: fuenteCamara, trackId: "camara-\(id)")
        pistaCamara.isEnabled = false
        pistaPantalla = fabrica.videoTrack(with: fabrica.videoSource(), trackId: "pantalla-\(id)")
        pistaPantalla.isEnabled = false
        pistaAudioPantalla = fabrica.audioTrack(with: fabrica.audioSource(with: nil), trackId: "audio-pantalla-\(id)")
        pistaAudioPantalla.isEnabled = false
    }

    /// Enciende la cámara y empieza a mandar imagen. false si no hay cámara o no arrancó.
    func encenderCamara() async -> Bool {
        guard !soltado else { return false }
        if camaraEncendida { return true }
        guard await arrancarCaptura(frontal: camaraFrontal) else { return false }
        guard !soltado else {
            detenerCaptura()
            return false
        }
        pistaCamara.isEnabled = true
        camaraEncendida = true
        return true
    }

    /// Apaga la cámara de verdad (se apaga el indicador verde) y deja de mandar imagen.
    func apagarCamara() {
        camaraEncendida = false
        pistaCamara.isEnabled = false
        detenerCaptura()
    }

    /// Cambia entre la cámara frontal y la trasera. Si la otra no arranca se queda con la que estaba.
    func voltearCamara() async {
        guard camaraEncendida, !soltado else {
            camaraFrontal.toggle()
            return
        }
        let anterior = camaraFrontal
        if await arrancarCaptura(frontal: !anterior) {
            camaraFrontal = !anterior
        } else {
            _ = await arrancarCaptura(frontal: anterior)
        }
    }

    /// Suelta micrófono y cámara. No se puede volver a usar.
    func soltar() {
        soltado = true
        camaraEncendida = false
        pistaMicrofono.isEnabled = false
        pistaCamara.isEnabled = false
        detenerCaptura()
    }

    // MARK: Captura

    private func arrancarCaptura(frontal: Bool) async -> Bool {
        let dispositivos = RTCCameraVideoCapturer.captureDevices()
        guard let dispositivo = dispositivos.first(where: { $0.position == (frontal ? .front : .back) }) ?? dispositivos.first,
              let formato = Self.formato(para: dispositivo, perfil: perfil) else { return false }
        let capturador = self.capturador ?? RTCCameraVideoCapturer(delegate: fuenteCamara)
        self.capturador = capturador
        let tope = perfil?.maxFps.flatMap { $0 > 0 ? $0 : nil } ?? 30
        let maximo = formato.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30
        let cuadros = Int(min(tope, maximo))
        return await withCheckedContinuation { continuacion in
            capturador.startCapture(with: dispositivo, format: formato, fps: max(cuadros, 1)) { error in
                continuacion.resume(returning: error == nil)
            }
        }
    }

    private func detenerCaptura() {
        capturador?.stopCapture()
    }

    /// El formato que más se acerca al tope de la política sin pasarse (por defecto 1280×720).
    private static func formato(para dispositivo: AVCaptureDevice, perfil: PoliticaMedios.PerfilVideo?) -> AVCaptureDevice.Format? {
        let ancho = Int32(perfil?.maxWidth.flatMap { $0 > 0 ? $0 : nil } ?? 1280)
        let alto = Int32(perfil?.maxHeight.flatMap { $0 > 0 ? $0 : nil } ?? 720)
        let formatos = RTCCameraVideoCapturer.supportedFormats(for: dispositivo)
        func medidas(_ formato: AVCaptureDevice.Format) -> CMVideoDimensions {
            CMVideoFormatDescriptionGetDimensions(formato.formatDescription)
        }
        let dentro = formatos.filter { medidas($0).width <= ancho && medidas($0).height <= alto }
        if let mejor = dentro.max(by: { Int(medidas($0).width) * Int(medidas($0).height) < Int(medidas($1).width) * Int(medidas($1).height) }) {
            return mejor
        }
        // Ninguno cabe en el tope: el más pequeño que haya
        return formatos.min { Int(medidas($0).width) * Int(medidas($0).height) < Int(medidas($1).width) * Int(medidas($1).height) }
    }
}

// MARK: - Tonos

/// Tonos de llamada sin archivos: se sintetizan en memoria. El de la llamada entrante respeta el interruptor
/// de silencio (categoría `.ambient`) y vibra; el de la saliente es el tono de espera clásico.
@MainActor
final class SonidosLlamada {
    static let compartidos = SonidosLlamada()

    enum Clase { case entrante, saliente }

    private var reproductor: AVAudioPlayer?
    private var vibracion: Task<Void, Never>?
    private var sonando: Clase?

    /// Timbre + vibración mientras suena una llamada entrante. `soloVibrar`: hay una sesión de audio en
    /// curso (una reunión) y no se le puede quitar el audio para tocar el timbre.
    func sonarEntrante(soloVibrar: Bool) {
        guard sonando == nil else { return }
        sonando = .entrante
        if !soloVibrar {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            reproducir(Self.tono(frecuencias: [587.33, 739.99], pulsos: [(0.35, 0.15), (0.35, 0.15), (0.35, 1.9)]), volumen: 0.8)
        }
        vibracion = Task {
            while !Task.isCancelled {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Tono de espera mientras suena el teléfono de la oficina. El audio ya lo dejó activo `LlamadaDelSistema`.
    func sonarSaliente() {
        detener()
        sonando = .saliente
        reproducir(Self.tono(frecuencias: [440, 480], pulsos: [(2, 4)]), volumen: 0.5)
    }

    /// Calla lo que suene. Con `clase`, solo si lo que suena es de esa clase.
    func detener(_ clase: Clase? = nil) {
        if let clase, clase != sonando { return }
        vibracion?.cancel()
        vibracion = nil
        let callada = sonando
        sonando = nil
        guard let anterior = reproductor else { return }
        anterior.stop()
        reproductor = nil
        // El timbre activó el audio por su cuenta: se devuelve. El de espera NO: la llamada sigue, y con la app en
        // segundo plano iOS no dejaría volver a abrir el micrófono.
        guard callada == .entrante else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func reproducir(_ wav: Data, volumen: Float) {
        guard let nuevo = try? AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue) else { return }
        nuevo.numberOfLoops = -1
        nuevo.volume = volumen
        nuevo.play()
        reproductor = nuevo
    }

    /// WAV mono de 16 bits: la suma de las frecuencias en cada pulso (segundos sonando, segundos en silencio).
    private static func tono(frecuencias: [Double], pulsos: [(Double, Double)]) -> Data {
        let tasa = 16_000.0
        var muestras: [Int16] = []
        for (sonando, callado) in pulsos {
            let n = Int(sonando * tasa)
            for i in 0..<n {
                let t = Double(i) / tasa
                // Entrada y salida suaves para que no chasquee
                let rampa = min(1, Double(min(i, n - i)) / (0.02 * tasa))
                let suma = frecuencias.reduce(0) { $0 + sin(2 * .pi * $1 * t) } / Double(max(frecuencias.count, 1))
                muestras.append(Int16(suma * rampa * 0.6 * Double(Int16.max)))
            }
            muestras.append(contentsOf: [Int16](repeating: 0, count: Int(callado * tasa)))
        }
        var datos = Data()
        func texto(_ s: String) { datos.append(contentsOf: Array(s.utf8)) }
        func entero32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { datos.append(contentsOf: $0) } }
        func entero16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { datos.append(contentsOf: $0) } }
        let bytes = UInt32(muestras.count * 2)
        texto("RIFF"); entero32(36 + bytes); texto("WAVE")
        texto("fmt "); entero32(16); entero16(1); entero16(1); entero32(UInt32(tasa)); entero32(UInt32(tasa) * 2); entero16(2); entero16(16)
        texto("data"); entero32(bytes)
        for muestra in muestras { withUnsafeBytes(of: muestra.littleEndian) { datos.append(contentsOf: $0) } }
        return datos
    }
}
