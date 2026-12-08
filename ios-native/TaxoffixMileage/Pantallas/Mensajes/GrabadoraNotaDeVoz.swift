import AVFoundation
import Observation
import SwiftUI

/// Nota de voz recién grabada, lista para `ServicioMensajes.enviarNotaDeVoz`.
struct NotaDeVozGrabada {
    var datos: Data
    var duracionMs: Int
    /// Hasta 48 niveles de 0 a 100 (`WAVEFORM_BARS`).
    var onda: [Int]
}

/// Graba una nota de voz con el micrófono del iPhone. Equivale a `voice-note-recorder.service.ts` del portal
/// web: AAC en contenedor MP4 (lo mismo que graba Safari, `audio/mp4`), entre 1 s y 5 min, con un pico de
/// nivel cada 100 ms que al terminar se resume en una onda de 48 barras de 0 a 100.
@MainActor @Observable
final class GrabadoraNotaDeVoz {
    private(set) var grabando = false
    /// Segundos grabados, para el reloj.
    private(set) var segundos = 0.0
    /// Nivel del momento, de 0 a 1 (para el indicador).
    private(set) var nivel = 0.0

    static let duracionMinima = 1.0
    static let duracionMaxima = 300.0
    private static let barras = 48

    @ObservationIgnored private var grabadora: AVAudioRecorder?
    @ObservationIgnored private var picos: [Int] = []
    @ObservationIgnored private var medidor: Task<Void, Never>?
    @ObservationIgnored private var archivo: URL?
    /// Se llama si la grabación llega sola al máximo (5 min).
    @ObservationIgnored var alLlegarAlMaximo: (() -> Void)?

    enum Fallo: LocalizedError {
        case sinPermiso
        case noArranco

        var errorDescription: String? {
            switch self {
            case .sinPermiso: return "Activa el micrófono en Ajustes › TaxOffix para grabar una nota de voz."
            case .noArranco: return "No se pudo empezar a grabar. Inténtalo de nuevo."
            }
        }
    }

    /// Pide el micrófono si hace falta y empieza a grabar.
    func empezar() async throws {
        guard !grabando else { return }
        guard await PermisosMedios.pedir(.audio) else { throw Fallo.sinPermiso }
        let sesion = AVAudioSession.sharedInstance()
        let destino = FileManager.default.temporaryDirectory.appendingPathComponent("nota-de-voz-\(UUID().uuidString).m4a")
        let ajustes: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            try sesion.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try sesion.setActive(true)
            let nueva = try AVAudioRecorder(url: destino, settings: ajustes)
            nueva.isMeteringEnabled = true
            guard nueva.record(forDuration: Self.duracionMaxima) else { throw Fallo.noArranco }
            grabadora = nueva
        } catch {
            try? FileManager.default.removeItem(at: destino)
            throw Fallo.noArranco
        }
        archivo = destino
        picos = []
        segundos = 0
        nivel = 0
        grabando = true
        medidor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, let grabadora = self.grabadora else { return }
                guard grabadora.isRecording else {
                    // `record(forDuration:)` paró sola al llegar al máximo
                    self.alLlegarAlMaximo?()
                    return
                }
                grabadora.updateMeters()
                // Pico en dBFS (−160…0) → amplitud lineal 0…1 → 0…100, como el analizador de la web
                let amplitud = pow(10, Double(grabadora.peakPower(forChannel: 0)) / 20)
                self.nivel = min(1, max(0, amplitud))
                self.picos.append(Int((self.nivel * 100).rounded()))
                self.segundos = grabadora.currentTime
            }
        }
    }

    /// Para y devuelve la nota; nil si duró menos de un segundo o no se pudo leer.
    func terminar() -> NotaDeVozGrabada? {
        guard let grabadora, let archivo else { return nil }
        let duracion = grabadora.isRecording ? grabadora.currentTime : segundos
        detener()
        defer { try? FileManager.default.removeItem(at: archivo) }
        guard duracion >= Self.duracionMinima, let datos = try? Data(contentsOf: archivo), !datos.isEmpty else { return nil }
        return NotaDeVozGrabada(datos: datos, duracionMs: Int((duracion * 1000).rounded()), onda: Self.onda(picos))
    }

    /// Para y descarta lo grabado.
    func cancelar() {
        let archivo = self.archivo
        detener()
        if let archivo { try? FileManager.default.removeItem(at: archivo) }
    }

    private func detener() {
        medidor?.cancel()
        medidor = nil
        grabadora?.stop()
        grabadora = nil
        archivo = nil
        grabando = false
        nivel = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Resume los picos en un tamaño fijo promediando por tramo (`buildWaveform`); con pocos picos van tal cual.
    static func onda(_ picos: [Int]) -> [Int] {
        guard picos.count > barras else { return picos }
        let tramo = Double(picos.count) / Double(barras)
        return (0..<barras).map { i in
            let desde = Int((Double(i) * tramo).rounded(.down))
            let hasta = max(desde + 1, Int((Double(i + 1) * tramo).rounded(.down)))
            let trozo = picos[desde..<min(hasta, picos.count)]
            return trozo.isEmpty ? 0 : Int((Double(trozo.reduce(0, +)) / Double(trozo.count)).rounded())
        }
    }
}
