import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Piezas compartidas por `PantallaSolicitudes` y `PantallaFormulario`: tonos, barra de avance,
// aviso flotante, gesto de volver y la hoja para tomar una foto o elegir un archivo.

// MARK: - Tonos

extension TonoSolicitud {
    var pastel: TonoPastel {
        switch self {
        case .info: return .cielo
        case .peligro: return .rosa
        case .aviso: return .mantequilla
        case .exito: return .menta
        case .neutro: return .neutro
        }
    }
    /// Color del texto suelto con ese tono.
    var color: Color {
        switch self {
        case .info: return Paleta.cieloTinta
        case .peligro: return Paleta.rosaTinta
        case .aviso: return Paleta.mantequillaTinta
        case .exito: return Paleta.mentaTinta
        case .neutro: return Paleta.apagado
        }
    }
}

// MARK: - Barra de avance

/// Barra de avance en cápsula (progreso general, de un formulario o de una subida).
struct BarraAvanceSolicitud: View {
    var fraccion: Double
    var color: Color = Paleta.primario
    var pista: Color = Paleta.linea
    var alto: CGFloat = 8

    var body: some View {
        GeometryReader { geometria in
            ZStack(alignment: .leading) {
                Capsule().fill(pista)
                Capsule().fill(color)
                    .frame(width: max(0, min(1, fraccion)) * geometria.size.width)
            }
        }
        .frame(height: alto)
        .animation(.easeOut(duration: 0.25), value: fraccion)
        .accessibilityHidden(true)
    }
}

// MARK: - Aviso flotante

/// Mensaje pasajero al pie de la pantalla (el "toast" del portal web).
struct AvisoFlotanteSolicitudes: Identifiable, Equatable {
    let id = UUID()
    var texto: String
    var esError: Bool
}

private struct CapaAvisoFlotanteSolicitudes: ViewModifier {
    @Binding var aviso: AvisoFlotanteSolicitudes?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let aviso {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: aviso.esError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(aviso.esError ? Paleta.rojo : Paleta.verdeVivo)
                            .accessibilityHidden(true)
                        Text(aviso.texto)
                            .font(.detalleFuerte)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Paleta.tinta.opacity(0.94), in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                    .padding(.horizontal, Medidas.margen)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { self.aviso = nil }
                    .accessibilityAddTraits(.isStaticText)
                    .task(id: aviso.id) {
                        AccessibilityNotification.Announcement(aviso.texto).post()
                        try? await Task.sleep(for: .seconds(aviso.esError ? 5 : 4))
                        if !Task.isCancelled, self.aviso?.id == aviso.id { self.aviso = nil }
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: aviso)
    }
}

extension View {
    func avisoFlotanteSolicitudes(_ aviso: Binding<AvisoFlotanteSolicitudes?>) -> some View {
        modifier(CapaAvisoFlotanteSolicitudes(aviso: aviso))
    }
}

// MARK: - Gesto de volver

/// Mantiene el gesto de deslizar desde el borde para volver aunque la barra de navegación esté oculta.
struct GestoAtrasSolicitudes: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controlador { Controlador() }
    func updateUIViewController(_ controlador: Controlador, context: Context) {}

    final class Controlador: UIViewController, UIGestureRecognizerDelegate {
        private weak var gesto: UIGestureRecognizer?
        private weak var delegadoOriginal: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesto = navigationController?.interactivePopGestureRecognizer, gesto.delegate !== self else { return }
            self.gesto = gesto
            delegadoOriginal = gesto.delegate
            gesto.delegate = self
            gesto.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesto, gesto.delegate === self { gesto.delegate = delegadoOriginal }
            gesto = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

// MARK: - Módulo o acción no disponible

enum TextosAccesoSolicitudes {
    static func moduloNoDisponible(_ disponibilidad: DisponibilidadSolicitudes) -> String {
        switch disponibilidad {
        case .noDisponible(.plan):
            return "Tu oficina no tiene habilitada esta sección. Comunícate con tu oficina de impuestos."
        default:
            return "Tu cuenta todavía no tiene habilitada esta sección. Comunícate con tu oficina de impuestos."
        }
    }
    static let subidaNoDisponible = "Tu oficina no ha habilitado las subidas para ti. Comunícate con ella para enviar esto."
}

// MARK: - Hoja para tomar una foto o elegir un archivo

/// Hoja inferior con "Tomar foto", "Elegir de fotos" y "Elegir de archivos". Entrega los archivos ya leídos.
/// Con `subida` muestra el avance en lugar de las opciones (subida a una solicitud de documento).
struct HojaElegirArchivoSolicitud: View {
    let titulo: String
    var pista: String? = nil
    /// Permite elegir varios a la vez (campos de archivo con `maxFiles` > 1).
    var varios = false
    /// Tipos que ofrece el selector de Archivos; vacío = cualquiera.
    var tipos: [UTType] = []
    var subida: SubidaSolicitud? = nil
    var error: String? = nil
    var nota: String? = nil
    let alElegir: ([ArchivoSolicitud]) -> Void

    @Environment(\.dismiss) private var cerrar
    @State private var camaraAbierta = false
    @State private var fotosAbiertas = false
    @State private var archivosAbiertos = false
    @State private var fotosElegidas: [PhotosPickerItem] = []
    @State private var leyendo = false
    @State private var errorLocal: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Text(titulo)
                    .estiloTituloHoja()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { cerrar() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Paleta.apagado)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                        .background(Paleta.fondo, in: Circle())
                }
                .accessibilityLabel("Cerrar")
            }
            if let mensaje = errorLocal ?? error { Aviso(mensaje) }
            if let subida {
                avance(subida)
            } else if leyendo {
                HStack(spacing: 12) {
                    CargadorInfinito(tamano: 28)
                    Text("Preparando el archivo…").font(.detalleFuerte).foregroundStyle(Paleta.sub)
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            } else {
                VStack(spacing: Medidas.separacionCorta) {
                    opcion("Tomar foto", simbolo: "camera", tono: .cielo) { Task { await abrirCamara() } }
                    opcion("Elegir de fotos", simbolo: "photo.on.rectangle", tono: .lila) { fotosAbiertas = true }
                    opcion("Elegir de archivos", simbolo: "folder", tono: .neutro) { archivosAbiertos = true }
                }
            }
            if let pista {
                Text(pista).font(.etiqueta).foregroundStyle(Paleta.apagado)
            }
            if let nota {
                Text(nota).font(.detalle).foregroundStyle(Paleta.apagado)
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Paleta.tarjeta)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Medidas.radioHoja)
        .interactiveDismissDisabled(subida != nil)
        .fullScreenCover(isPresented: $camaraAbierta) {
            CamaraSolicitud { imagen in
                camaraAbierta = false
                guard let imagen, let datos = imagen.jpegData(compressionQuality: 0.85) else { return }
                alElegir([ArchivoSolicitud(nombre: Self.nombreDeFoto(), tipo: "image/jpeg", datos: datos)])
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $fotosAbiertas, selection: $fotosElegidas, maxSelectionCount: varios ? 10 : 1, matching: .images)
        .onChange(of: fotosElegidas) { _, elegidas in
            guard !elegidas.isEmpty else { return }
            fotosElegidas = []
            Task { await leer(fotos: elegidas) }
        }
        .fileImporter(isPresented: $archivosAbiertos, allowedContentTypes: tipos.isEmpty ? [.item] : tipos,
                      allowsMultipleSelection: varios) { resultado in
            guard case .success(let direcciones) = resultado, !direcciones.isEmpty else { return }
            Task { await leer(archivos: direcciones) }
        }
    }

    private func avance(_ subida: SubidaSolicitud) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(subida.nombreArchivo)
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(subida.etiqueta)
                    .font(.etiqueta)
                    .foregroundStyle(Paleta.apagado)
                    .monospacedDigit()
            }
            BarraAvanceSolicitud(fraccion: subida.fraccion)
        }
        .padding(14)
        .background(Paleta.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func opcion(_ texto: String, simbolo: String, tono: TonoPastel, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Mosaico(simbolo: simbolo, tono: tono, lado: Medidas.ladoMosaicoAjuste)
                Text(texto).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Paleta.flecha)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 60)
            .background(Paleta.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
        }
        .buttonStyle(EstiloPresionable())
    }

    // MARK: Lectura

    private static func nombreDeFoto(_ indice: Int? = nil) -> String {
        let formato = DateFormatter()
        formato.locale = Locale(identifier: "en_US_POSIX")
        formato.dateFormat = "yyyyMMdd-HHmmss"
        return "Foto-\(formato.string(from: .now))\(indice.map { "-\($0 + 1)" } ?? "").jpg"
    }

    private func abrirCamara() async {
        errorLocal = nil
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorLocal = "Este dispositivo no tiene cámara. Elige una foto o un archivo."
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            camaraAbierta = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { camaraAbierta = true } else { errorLocal = Self.sinPermisoDeCamara }
        default:
            errorLocal = Self.sinPermisoDeCamara
        }
    }
    private static let sinPermisoDeCamara = "Permite el acceso a la cámara en Ajustes para tomar la foto."

    private func leer(fotos: [PhotosPickerItem]) async {
        errorLocal = nil
        leyendo = true
        defer { leyendo = false }
        var archivos: [ArchivoSolicitud] = []
        for (indice, foto) in fotos.enumerated() {
            guard let datos = try? await foto.loadTransferable(type: Data.self) else { continue }
            let tipo = foto.supportedContentTypes.first
            // JPEG y PNG viajan tal cual; lo demás (HEIC…) se convierte a JPEG, que toda oficina admite
            if tipo?.conforms(to: .jpeg) == true {
                archivos.append(ArchivoSolicitud(nombre: Self.nombreDeFoto(fotos.count > 1 ? indice : nil), tipo: "image/jpeg", datos: datos))
            } else if tipo?.conforms(to: .png) == true {
                let nombre = Self.nombreDeFoto(fotos.count > 1 ? indice : nil).replacingOccurrences(of: ".jpg", with: ".png")
                archivos.append(ArchivoSolicitud(nombre: nombre, tipo: "image/png", datos: datos))
            } else if let jpeg = UIImage(data: datos)?.jpegData(compressionQuality: 0.85) {
                archivos.append(ArchivoSolicitud(nombre: Self.nombreDeFoto(fotos.count > 1 ? indice : nil), tipo: "image/jpeg", datos: jpeg))
            }
        }
        guard !archivos.isEmpty else {
            errorLocal = "No pudimos leer esa foto. Prueba con otra."
            return
        }
        alElegir(archivos)
    }

    private func leer(archivos direcciones: [URL]) async {
        errorLocal = nil
        leyendo = true
        defer { leyendo = false }
        var archivos: [ArchivoSolicitud] = []
        for direccion in direcciones {
            let conAcceso = direccion.startAccessingSecurityScopedResource()
            defer { if conAcceso { direccion.stopAccessingSecurityScopedResource() } }
            guard let datos = try? Data(contentsOf: direccion) else { continue }
            let tipo = UTType(filenameExtension: direccion.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            archivos.append(ArchivoSolicitud(nombre: direccion.lastPathComponent, tipo: tipo, datos: datos))
        }
        guard !archivos.isEmpty else {
            errorLocal = "No pudimos leer ese archivo. Prueba con otro."
            return
        }
        alElegir(archivos)
    }
}

/// Cámara del sistema (SwiftUI no tiene una propia).
private struct CamaraSolicitud: UIViewControllerRepresentable {
    let alTerminar: (UIImage?) -> Void

    func makeCoordinator() -> Coordinador { Coordinador(alTerminar: alTerminar) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camara = UIImagePickerController()
        camara.sourceType = .camera
        camara.cameraCaptureMode = .photo
        camara.delegate = context.coordinator
        return camara
    }

    func updateUIViewController(_ controlador: UIImagePickerController, context: Context) {}

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let alTerminar: (UIImage?) -> Void
        init(alTerminar: @escaping (UIImage?) -> Void) { self.alTerminar = alTerminar }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            alTerminar(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { alTerminar(nil) }
    }
}
