import AVFoundation
import Observation
import SwiftUI
import UIKit

/// Cámara frontal del iPhone para la vista previa de la antesala. Es real (AVFoundation) y solo local:
/// nada de lo que capta sale del teléfono. No pide el micrófono (hoy no hay `NSMicrophoneUsageDescription`).
@MainActor @Observable
final class ModeloCamaraLocal {
    enum Estado: Equatable {
        case apagada
        case encendiendo
        case activa
        /// La persona negó el permiso de cámara.
        case denegada
        /// El dispositivo no tiene cámara utilizable (simulador).
        case noDisponible
    }

    private(set) var estado: Estado = .apagada

    @ObservationIgnored let sesion = AVCaptureSession()
    @ObservationIgnored private let cola = DispatchQueue(label: "com.taxoffix.mileage.camara-antesala")
    @ObservationIgnored private var configurada = false

    /// Pide permiso si hace falta y arranca la vista previa.
    func encender() async {
        guard estado != .activa, estado != .encendiendo else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            estado = .encendiendo
            guard await AVCaptureDevice.requestAccess(for: .video) else { estado = .denegada; return }
        default:
            estado = .denegada
            return
        }
        estado = .encendiendo
        let sesion = self.sesion
        let yaConfigurada = configurada
        let lista: Bool = await withCheckedContinuation { continuacion in
            cola.async {
                if !yaConfigurada {
                    guard let camara = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                            ?? AVCaptureDevice.default(for: .video),
                          let entrada = try? AVCaptureDeviceInput(device: camara), sesion.canAddInput(entrada) else {
                        continuacion.resume(returning: false)
                        return
                    }
                    sesion.beginConfiguration()
                    sesion.sessionPreset = .high
                    sesion.addInput(entrada)
                    sesion.commitConfiguration()
                }
                if !sesion.isRunning { sesion.startRunning() }
                continuacion.resume(returning: sesion.isRunning)
            }
        }
        if lista { configurada = true }
        // Pudo apagarse mientras arrancaba
        guard estado == .encendiendo else {
            if lista { detener() }
            return
        }
        estado = lista ? .activa : .noDisponible
    }

    func apagar() {
        guard estado == .activa || estado == .encendiendo else { return }
        estado = .apagada
        detener()
    }

    func alternar() async {
        if estado == .activa || estado == .encendiendo { apagar() } else { await encender() }
    }

    private func detener() {
        let sesion = self.sesion
        cola.async { if sesion.isRunning { sesion.stopRunning() } }
    }
}

/// Capa de vista previa de la cámara. SwiftUI no tiene una vista para `AVCaptureVideoPreviewLayer`.
struct VistaCamaraLocal: UIViewRepresentable {
    let sesion: AVCaptureSession

    func makeUIView(context: Context) -> Lienzo {
        let vista = Lienzo()
        vista.capa.session = sesion
        vista.capa.videoGravity = .resizeAspectFill
        return vista
    }

    func updateUIView(_ vista: Lienzo, context: Context) {
        if vista.capa.session !== sesion { vista.capa.session = sesion }
    }

    final class Lienzo: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var capa: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// Recuadro redondeado con la cámara propia y la etiqueta "Tú · nombre" (antesala de reunión y de llamada).
struct RecuadroCamaraPropia: View {
    let camara: ModeloCamaraLocal
    let nombre: String

    var body: some View {
        ZStack {
            Color(hex: 0x1C2029)
            switch camara.estado {
            case .activa:
                VistaCamaraLocal(sesion: camara.sesion)
                    .accessibilityLabel("Vista previa de tu cámara")
            case .encendiendo:
                CargadorInfinito(tamano: 56, claro: true, etiqueta: "Encendiendo la cámara")
            case .apagada:
                sinVideo(simbolo: "video.slash", texto: "Cámara apagada")
            case .denegada:
                sinVideo(simbolo: "video.slash", texto: "Sin permiso de cámara. Actívalo en Ajustes › TaxOffix para verte aquí.")
            case .noDisponible:
                sinVideo(simbolo: "video.slash", texto: "Este dispositivo no tiene cámara disponible.")
            }
        }
        .overlay(alignment: .topLeading) {
            Text("Tú · \(nombre)")
                .font(.inter(12, .medio, relativa: .caption))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous))
    }

    private func sinVideo(simbolo: String, texto: String) -> some View {
        VStack(spacing: 12) {
            Text(Mosaico.iniciales(de: nombre))
                .font(.inter(30, .seminegrita, relativa: .largeTitle))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .background(.white.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Label(texto, systemImage: simbolo)
                .font(.detalleFuerte)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}
