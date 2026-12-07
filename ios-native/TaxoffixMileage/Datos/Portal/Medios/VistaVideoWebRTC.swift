import SwiftUI
import UIKit
import WebRTC

/// Pinta una pista de video de WebRTC (la cámara propia o el video de un par) con `RTCMTLVideoView`.
/// SwiftUI no tiene una vista para esto, por eso es UIKit. Sin pista se queda en negro.
struct VistaVideoWebRTC: UIViewRepresentable {
    let pista: RTCVideoTrack?
    /// Imagen en espejo (cámara frontal propia).
    var espejo = false
    /// true = rellena el recuadro recortando; false = se ve entera con bandas (pantalla compartida).
    var rellena = true

    func makeCoordinator() -> Coordinador { Coordinador() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let vista = RTCMTLVideoView(frame: .zero)
        vista.backgroundColor = .black
        vista.clipsToBounds = true
        return vista
    }

    func updateUIView(_ vista: RTCMTLVideoView, context: Context) {
        vista.videoContentMode = rellena ? .scaleAspectFill : .scaleAspectFit
        vista.transform = espejo ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        context.coordinator.conectar(pista, a: vista)
    }

    static func dismantleUIView(_ vista: RTCMTLVideoView, coordinator: Coordinador) {
        coordinator.conectar(nil, a: vista)
    }

    /// Recuerda a qué pista está enganchada la vista para soltarla al cambiar o al desaparecer.
    final class Coordinador {
        private var actual: RTCVideoTrack?

        func conectar(_ pista: RTCVideoTrack?, a vista: RTCMTLVideoView) {
            guard pista !== actual else { return }
            actual?.remove(vista)
            actual = pista
            pista?.add(vista)
        }
    }
}
