import AVFoundation
import Observation

/// Reproduce UNA nota de voz a la vez. El archivo se descarga por el flujo de adjuntos del chat y se reproduce
/// con `AVAudioPlayer`: sirve para audio que iOS entiende (m4a/mp4, mp3, wav). Las notas grabadas en el
/// portal web o en Android llegan en WebM/Opus, que iOS no abre: esas se convierten antes a WAV con
/// `ConversorWebM` y se reproducen igual.
@MainActor @Observable
final class ReproductorNotaDeVoz {
    private(set) var idMensaje: String?
    private(set) var cargando = false
    private(set) var sonando = false
    /// 0…1
    private(set) var progreso: Double = 0
    private(set) var transcurrido: Double = 0
    private(set) var error: String?

    @ObservationIgnored private var reproductor: AVAudioPlayer?
    @ObservationIgnored private var seguimiento: Task<Void, Never>?
    @ObservationIgnored private var archivos: [String: URL] = [:]

    /// Reproduce o pausa la nota de ese mensaje. `descargar` trae el archivo la primera vez.
    func alternar(_ mensaje: Mensaje, descargar: @escaping () async throws -> URL) {
        if idMensaje == mensaje.id, let reproductor {
            if reproductor.isPlaying {
                reproductor.pause()
                sonando = false
            } else {
                reproductor.play()
                sonando = true
                seguir()
            }
            return
        }
        detener()
        idMensaje = mensaje.id
        cargando = true
        Task {
            do {
                let url: URL
                if let guardado = archivos[mensaje.id] { url = guardado } else {
                    url = try await descargar()
                    archivos[mensaje.id] = url
                }
                guard idMensaje == mensaje.id else { return }
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try? AVAudioSession.sharedInstance().setActive(true)
                let nuevo: AVAudioPlayer
                if let directo = try? AVAudioPlayer(contentsOf: url) {
                    nuevo = directo
                } else {
                    // WebM/Opus (web y Android): se convierte una vez y se guarda la copia reproducible
                    let convertido = try await Task.detached(priority: .userInitiated) {
                        try ConversorWebM.convertir(url)
                    }.value
                    guard idMensaje == mensaje.id else { return }
                    archivos[mensaje.id] = convertido
                    nuevo = try AVAudioPlayer(contentsOf: convertido)
                }
                guard nuevo.prepareToPlay(), nuevo.play() else { throw CocoaError(.fileReadCorruptFile) }
                reproductor = nuevo
                cargando = false
                sonando = true
                seguir()
            } catch {
                guard idMensaje == mensaje.id else { return }
                cargando = false
                sonando = false
                if let propio = error as? ErrorApp {
                    self.error = propio.errorDescription
                } else if let api = error as? ErrorAPI, api.sinConexion {
                    self.error = ErrorAPI.mensajeSinConexion
                } else {
                    self.error = "Esta nota de voz no se puede reproducir en el iPhone."
                }
            }
        }
    }

    func detener() {
        seguimiento?.cancel()
        seguimiento = nil
        reproductor?.stop()
        reproductor = nil
        idMensaje = nil
        cargando = false
        sonando = false
        progreso = 0
        transcurrido = 0
        error = nil
    }

    private func seguir() {
        seguimiento?.cancel()
        seguimiento = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let r = self.reproductor else { return }
                if r.isPlaying {
                    self.transcurrido = r.currentTime
                    self.progreso = r.duration > 0 ? min(1, r.currentTime / r.duration) : 0
                } else if self.sonando {
                    // Terminó sola
                    self.sonando = false
                    self.progreso = 0
                    self.transcurrido = 0
                    r.currentTime = 0
                    return
                } else {
                    return
                }
            }
        }
    }
}
