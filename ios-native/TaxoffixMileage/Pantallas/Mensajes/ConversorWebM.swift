import AVFoundation

/// Convierte una nota de voz WebM/Opus (las que graban el portal web y la app de Android con
/// `MediaRecorder`) a un WAV que `AVAudioPlayer` sí reproduce. iOS no abre el contenedor WebM, pero
/// AudioToolbox sí decodifica Opus: aquí se extraen los paquetes del WebM y se decodifican a PCM.
enum ConversorWebM {
    enum Fallo: Error { case noEsWebMOpus, sinAudio, decodificacion }

    /// true si los datos empiezan con la cabecera EBML de un WebM/Matroska.
    static func esWebM(_ datos: Data) -> Bool {
        datos.count > 4 && datos.prefix(4).elementsEqual([0x1A, 0x45, 0xDF, 0xA3])
    }

    /// Convierte el archivo y devuelve la URL del WAV (junto al original, con extensión `.wav`).
    static func convertir(_ origen: URL) throws -> URL {
        let datos = try Data(contentsOf: origen, options: .mappedIfSafe)
        guard esWebM(datos) else { throw Fallo.noEsWebMOpus }
        let pista = try extraer(datos)
        let pcm = try decodificar(pista)
        let destino = origen.deletingPathExtension().appendingPathExtension("wav")
        try? FileManager.default.removeItem(at: destino)
        let archivo = try AVAudioFile(forWriting: destino, settings: pcm.format.settings,
                                      commonFormat: .pcmFormatInt16, interleaved: true)
        try archivo.write(from: pcm)
        return destino
    }

    // MARK: - WebM (EBML)

    struct PistaOpus {
        var canales = 1
        /// Muestras a descartar al inicio (pre-skip del OpusHead), a 48 kHz.
        var descarte = 0
        var paquetes: [Data] = []
    }

    private enum ID {
        static let segmento: UInt32 = 0x1853_8067, pistas: UInt32 = 0x1654_AE6B, pista: UInt32 = 0xAE
        static let codec: UInt32 = 0x86, privado: UInt32 = 0x63A2, numero: UInt32 = 0xD7
        static let audio: UInt32 = 0xE1, canales: UInt32 = 0x9F
        static let cluster: UInt32 = 0x1F43_B675, bloqueSimple: UInt32 = 0xA3
        static let grupo: UInt32 = 0xA0, bloque: UInt32 = 0xA1
        /// Elementos contenedores: se entra en ellos sin fiarse de su tamaño (MediaRecorder escribe el
        /// segmento y los clusters con tamaño "desconocido").
        static let contenedores: Set<UInt32> = [segmento, pistas, pista, audio, cluster, grupo]
    }

    static func extraer(_ datos: Data) throws -> PistaOpus {
        let bytes = [UInt8](datos)
        var i = 0
        var pista = PistaOpus()
        var numeroOpus: UInt64?
        // Datos de la TrackEntry que se está leyendo
        var numeroActual: UInt64?
        var codecActual: String?
        var privadoActual: [UInt8]?
        var canalesActual: Int?

        func cerrarPista() {
            if codecActual == "A_OPUS", numeroOpus == nil, let n = numeroActual {
                numeroOpus = n
                if let c = canalesActual { pista.canales = max(1, min(2, c)) }
                if let p = privadoActual, p.count >= 12, p.prefix(8).elementsEqual(Array("OpusHead".utf8)) {
                    pista.canales = max(1, min(2, Int(p[9])))
                    pista.descarte = Int(p[10]) | (Int(p[11]) << 8)
                }
            }
            numeroActual = nil; codecActual = nil; privadoActual = nil; canalesActual = nil
        }

        /// Entero de longitud variable. `conMarca`: conserva el bit de longitud (así van los IDs).
        func vint(conMarca: Bool) -> (valor: UInt64, desconocido: Bool)? {
            guard i < bytes.count else { return nil }
            let primero = bytes[i]
            guard primero != 0 else { return nil }
            let largo = primero.leadingZeroBitCount + 1
            guard largo <= 8, i + largo <= bytes.count else { return nil }
            var valor = UInt64(conMarca ? primero : primero & (0xFF >> UInt8(largo)))
            var todosUnos = (primero & (0xFF >> UInt8(largo))) == (0xFF >> UInt8(largo))
            for k in 1..<largo {
                valor = (valor << 8) | UInt64(bytes[i + k])
                if bytes[i + k] != 0xFF { todosUnos = false }
            }
            i += largo
            return (valor, todosUnos)
        }

        func leerBloque(_ inicio: Int, _ fin: Int) {
            let guardado = i
            defer { i = guardado }
            i = inicio
            guard let n = vint(conMarca: false), i + 3 <= fin else { return }
            let banderas = bytes[i + 2]
            i += 3
            // Solo bloques sin "lacing" (un paquete por bloque), que es lo que escribe MediaRecorder
            guard n.valor == numeroOpus, banderas & 0x06 == 0, i < fin else { return }
            pista.paquetes.append(Data(bytes[i..<fin]))
        }

        while i < bytes.count {
            guard let id = vint(conMarca: true), let tamano = vint(conMarca: false) else { break }
            let clave = UInt32(truncatingIfNeeded: id.valor)
            if ID.contenedores.contains(clave) {
                if clave == ID.pista { cerrarPista() }
                if clave == ID.cluster { cerrarPista() }
                continue
            }
            guard !tamano.desconocido, tamano.valor <= UInt64(bytes.count - i) else { break }
            let inicio = i, fin = i + Int(tamano.valor)
            switch clave {
            case ID.numero: numeroActual = bytes[inicio..<fin].reduce(0) { ($0 << 8) | UInt64($1) }
            case ID.codec: codecActual = String(decoding: bytes[inicio..<fin], as: UTF8.self)
            case ID.privado: privadoActual = Array(bytes[inicio..<fin])
            case ID.canales: canalesActual = Int(bytes[inicio..<fin].reduce(0) { ($0 << 8) | UInt64($1) })
            case ID.bloqueSimple, ID.bloque: leerBloque(inicio, fin)
            default: break
            }
            i = fin
        }
        cerrarPista()
        guard numeroOpus != nil else { throw Fallo.noEsWebMOpus }
        guard !pista.paquetes.isEmpty else { throw Fallo.sinAudio }
        return pista
    }

    // MARK: - Opus → PCM

    /// Muestras (a 48 kHz) que trae un paquete Opus, según su byte TOC (RFC 6716, sección 3.1).
    static func muestras(enPaquete paquete: Data) -> Int {
        guard let toc = paquete.first else { return 960 }
        let config = Int(toc >> 3)
        let porCuadro: Int
        switch config {
        case 0...11: porCuadro = [480, 960, 1920, 2880][config % 4]      // SILK: 10, 20, 40, 60 ms
        case 12...15: porCuadro = [480, 960][config % 2]                  // híbrido: 10, 20 ms
        default: porCuadro = [120, 240, 480, 960][config % 4]             // CELT: 2.5, 5, 10, 20 ms
        }
        let cuadros: Int
        switch toc & 0x03 {
        case 0: cuadros = 1
        case 1, 2: cuadros = 2
        default: cuadros = paquete.count > 1 ? Int(paquete[paquete.startIndex + 1] & 0x3F) : 1
        }
        return porCuadro * max(1, cuadros)
    }

    static func decodificar(_ pista: PistaOpus) throws -> AVAudioPCMBuffer {
        let porPaquete = muestras(enPaquete: pista.paquetes[0])
        var descripcion = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(porPaquete), mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(pista.canales), mBitsPerChannel: 0, mReserved: 0)
        guard let entrada = AVAudioFormat(streamDescription: &descripcion),
              let salida = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000,
                                         channels: AVAudioChannelCount(pista.canales), interleaved: true),
              let conversor = AVAudioConverter(from: entrada, to: salida) else { throw Fallo.decodificacion }

        let total = pista.paquetes.reduce(0) { $0 + muestras(enPaquete: $1) }
        guard let resultado = AVAudioPCMBuffer(pcmFormat: salida, frameCapacity: AVAudioFrameCount(total + 48_000)),
              let tramo = AVAudioPCMBuffer(pcmFormat: salida, frameCapacity: 5_760 * 4) else { throw Fallo.decodificacion }
        let mayor = pista.paquetes.map(\.count).max() ?? 0
        var indice = 0

        while true {
            var fallo: NSError?
            tramo.frameLength = 0
            let estado = conversor.convert(to: tramo, error: &fallo) { _, estadoEntrada in
                guard indice < pista.paquetes.count else {
                    estadoEntrada.pointee = .endOfStream
                    return nil
                }
                let paquete = pista.paquetes[indice]
                indice += 1
                let compacto = AVAudioCompressedBuffer(format: entrada, packetCapacity: 1, maximumPacketSize: max(1, mayor))
                paquete.withUnsafeBytes { compacto.data.copyMemory(from: $0.baseAddress!, byteCount: paquete.count) }
                compacto.byteLength = UInt32(paquete.count)
                compacto.packetCount = 1
                compacto.packetDescriptions?.pointee = AudioStreamPacketDescription(
                    mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(paquete.count))
                estadoEntrada.pointee = .haveData
                return compacto
            }
            if estado == .error { throw fallo ?? Fallo.decodificacion }
            anexar(tramo, a: resultado)
            if estado == .endOfStream || (estado == .inputRanDry && indice >= pista.paquetes.count) { break }
            if tramo.frameLength == 0, indice >= pista.paquetes.count { break }
        }
        guard resultado.frameLength > 0 else { throw Fallo.sinAudio }
        recortarInicio(resultado, muestras: pista.descarte)
        return resultado
    }

    private static func anexar(_ tramo: AVAudioPCMBuffer, a destino: AVAudioPCMBuffer) {
        let libres = Int(destino.frameCapacity - destino.frameLength)
        let n = min(Int(tramo.frameLength), libres)
        guard n > 0, let origen = tramo.int16ChannelData, let fin = destino.int16ChannelData else { return }
        let canales = Int(destino.format.channelCount)
        fin[0].advanced(by: Int(destino.frameLength) * canales).update(from: origen[0], count: n * canales)
        destino.frameLength += AVAudioFrameCount(n)
    }

    private static func recortarInicio(_ buffer: AVAudioPCMBuffer, muestras: Int) {
        let n = min(muestras, Int(buffer.frameLength) - 1)
        guard n > 0, let datos = buffer.int16ChannelData else { return }
        let canales = Int(buffer.format.channelCount)
        let restantes = Int(buffer.frameLength) - n
        datos[0].update(from: datos[0].advanced(by: n * canales), count: restantes * canales)
        buffer.frameLength = AVAudioFrameCount(restantes)
    }
}
