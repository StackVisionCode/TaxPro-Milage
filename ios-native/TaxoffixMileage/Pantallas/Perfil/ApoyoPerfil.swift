import AVFoundation
import SwiftUI
import UIKit

// Piezas de apoyo de las pantallas de perfil y ajustes: aviso flotante (el "toast" de la app híbrida),
// capa de carga, compresión de fotos y cámara.

// MARK: - Aviso flotante

/// Mensaje breve que aparece abajo y se va solo, como los toasts de la app híbrida.
struct AvisoFlotantePerfil: Equatable, Identifiable {
    enum Tono {
        case exito, neutro, advertencia, peligro

        var simbolo: String {
            switch self {
            case .exito: return "checkmark.circle.fill"
            case .neutro: return "info.circle.fill"
            case .advertencia: return "exclamationmark.triangle.fill"
            case .peligro: return "xmark.octagon.fill"
            }
        }
        var color: Color {
            switch self {
            case .exito: return Paleta.verdeVivo
            case .neutro: return Paleta.primarioClaro
            case .advertencia: return Paleta.mantequilla
            case .peligro: return Paleta.rosa
            }
        }
    }

    let id = UUID()
    var texto: String
    var tono: Tono = .exito

    init(_ texto: String, tono: Tono = .exito) {
        self.texto = texto
        self.tono = tono
    }
}

private struct ModificadorAvisoFlotante: ViewModifier {
    @Binding var aviso: AvisoFlotantePerfil?
    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let aviso {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: aviso.tono.simbolo)
                            .font(.detalleFuerte)
                            .foregroundStyle(aviso.tono.color)
                            .accessibilityHidden(true)
                        Text(aviso.texto)
                            .font(.detalleFuerte)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(minHeight: Medidas.tactil)
                    .background(Paleta.tinta, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                    .shadow(color: Paleta.sombra, radius: 12, y: 6)
                    .padding(.horizontal, Medidas.margen)
                    .padding(.bottom, 12)
                    .transition(reducirMovimiento ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { self.aviso = nil }
                    .accessibilityAddTraits(.isStaticText)
                    .id(aviso.id)
                }
            }
            .animation(.easeOut(duration: 0.25), value: aviso)
            .task(id: aviso?.id) {
                guard let actual = aviso else { return }
                AccessibilityNotification.Announcement(actual.texto).post()
                // Los textos largos se quedan un poco más
                let segundos = min(6, max(2.5, Double(actual.texto.count) / 18))
                try? await Task.sleep(for: .seconds(segundos))
                if !Task.isCancelled, aviso?.id == actual.id { aviso = nil }
            }
    }
}

private struct ModificadorCargaBloqueante: ViewModifier {
    let mensaje: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let mensaje {
                    ZStack {
                        Paleta.tinta.opacity(0.35).ignoresSafeArea()
                        VStack(spacing: 14) {
                            CargadorInfinito(tamano: 56, etiqueta: mensaje)
                            Text(mensaje)
                                .font(.detalleFuerte)
                                .foregroundStyle(Paleta.tinta)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                        }
                        .padding(24)
                        .frame(maxWidth: 280)
                        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
                        .padding(Medidas.margen)
                    }
                    .transition(.opacity)
                    .accessibilityAddTraits(.isModal)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: mensaje)
    }
}

extension View {
    /// Muestra el aviso abajo y lo quita solo a los pocos segundos.
    func avisoFlotantePerfil(_ aviso: Binding<AvisoFlotantePerfil?>) -> some View {
        modifier(ModificadorAvisoFlotante(aviso: aviso))
    }

    /// Con un mensaje, tapa la pantalla con el cargador y bloquea los toques (subidas de fotos).
    func cargaBloqueantePerfil(_ mensaje: String?) -> some View {
        modifier(ModificadorCargaBloqueante(mensaje: mensaje))
    }
}

// MARK: - Fotos

enum FotosPerfil {
    /// JPEG para subir: la app híbrida manda la foto con calidad 80; aquí además se limita el lado mayor.
    static func jpeg(de imagen: UIImage, ladoMaximo: CGFloat = 1280, calidad: CGFloat = 0.8) -> Data? {
        let ancho = imagen.size.width * imagen.scale
        let alto = imagen.size.height * imagen.scale
        guard ancho > 0, alto > 0 else { return nil }
        let escala = min(1, ladoMaximo / max(ancho, alto))
        let tamano = CGSize(width: max(1, (ancho * escala).rounded()), height: max(1, (alto * escala).rounded()))
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = true
        return UIGraphicsImageRenderer(size: tamano, format: formato).jpegData(withCompressionQuality: calidad) { contexto in
            UIColor.white.setFill()
            contexto.fill(CGRect(origin: .zero, size: tamano))
            imagen.draw(in: CGRect(origin: .zero, size: tamano))   // respeta la orientación
        }
    }

    /// Lo mismo a partir de los datos que entrega `PhotosPicker` (HEIC, PNG…).
    static func jpeg(de datos: Data, ladoMaximo: CGFloat = 1280) -> Data? {
        UIImage(data: datos).flatMap { jpeg(de: $0, ladoMaximo: ladoMaximo) }
    }

    enum EstadoCamara { case lista, sinCamara, sinPermiso }

    /// Comprueba que haya cámara y pide el permiso si aún no se decidió.
    @MainActor static func prepararCamara() async -> EstadoCamara {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return .sinCamara }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .lista
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video) ? .lista : .sinPermiso
        default: return .sinPermiso
        }
    }
}

/// Cámara del sistema (con el recorte de iOS, como `allowEditing` en la app híbrida).
/// Entrega la foto, o nil si la persona cancela. Quien la presenta la cierra en `alTerminar`.
struct CamaraPerfil: UIViewControllerRepresentable {
    let alTerminar: (UIImage?) -> Void

    func makeCoordinator() -> Coordinador { Coordinador(alTerminar: alTerminar) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camara = UIImagePickerController()
        camara.sourceType = .camera
        camara.allowsEditing = true
        camara.delegate = context.coordinator
        return camara
    }

    func updateUIViewController(_ controlador: UIImagePickerController, context: Context) {}

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let alTerminar: (UIImage?) -> Void
        init(alTerminar: @escaping (UIImage?) -> Void) { self.alTerminar = alTerminar }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            alTerminar((info[.editedImage] ?? info[.originalImage]) as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { alTerminar(nil) }
    }
}

// MARK: - Datos de la app

enum InfoAppPerfil {
    /// Versión del paquete (`CFBundleShortVersionString`).
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }
}

// MARK: - Menú de valor

/// Extremo derecho de una `FilaAjuste` con un valor que se elige en un menú ("5 min ›").
struct MenuValorPerfil<Valor: Hashable>: View {
    private let etiqueta: String
    @Binding private var seleccion: Valor
    private let opciones: [Valor]
    private let corto: (Valor) -> String
    private let largo: (Valor) -> String

    /// - Parameters:
    ///   - etiqueta: nombre del ajuste para VoiceOver.
    ///   - corto: texto que se ve en la fila.
    ///   - largo: texto de cada opción dentro del menú.
    init(_ etiqueta: String, seleccion: Binding<Valor>, opciones: [Valor],
         corto: @escaping (Valor) -> String, largo: @escaping (Valor) -> String) {
        self.etiqueta = etiqueta
        self._seleccion = seleccion
        self.opciones = opciones
        self.corto = corto
        self.largo = largo
    }

    var body: some View {
        Menu {
            Picker(etiqueta, selection: $seleccion) {
                ForEach(opciones, id: \.self) { opcion in
                    Text(largo(opcion)).tag(opcion)
                }
            }
        } label: {
            ValorAjuste(corto(seleccion))
                .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(etiqueta)
        .accessibilityValue(largo(seleccion))
    }
}
