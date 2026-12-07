import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Piezas compartidas de Documentos (y del selector de archivos, que también usa Finanzas).

// MARK: - Navegación interna

/// Carpeta en el camino de migas.
struct MigaDocumentos: Hashable {
    var id: String?
    var nombre: String
}

/// A dónde se navega dentro del módulo. Se empuja con `navigationDestination(item:)` para no depender
/// del tipo de ruta del `NavigationStack` anfitrión.
enum DestinoDocumentos: Hashable {
    case coleccion(ColeccionDocumentos, AnioDocumentos, buscar: Bool)
    case carpetas
    case carpeta(CarpetaDocumentos, migas: [MigaDocumentos])
    case archivo(ArchivoDocumentos)
}

extension View {
    /// Destinos del módulo. `alSaltar(i)` vuelve a la miga `i` (0 = quien empujó la primera carpeta).
    func destinosDocumentos(_ destino: Binding<DestinoDocumentos?>, alSaltar: @escaping (Int) -> Void = { _ in }) -> some View {
        navigationDestination(item: destino) { valor in
            Group {
                switch valor {
                case .coleccion(let coleccion, let anio, let buscar):
                    PantallaListaDocumentos(modo: .coleccion(coleccion, anio), enfocarBusqueda: buscar)
                case .carpetas:
                    PantallaListaDocumentos(modo: .carpetas)
                case .carpeta(let carpeta, let migas):
                    PantallaListaDocumentos(modo: .carpeta(carpeta, migas: migas), alSaltar: alSaltar)
                case .archivo(let archivo):
                    PantallaDetalleArchivo(archivo: archivo)
                }
            }
            .cubreBarraPestanas()
        }
    }
}

// MARK: - Barra superior

/// Barra flotante de las pantallas empujadas: volver, título centrado y un hueco a la derecha.
struct BarraSuperiorDocumentos<Final: View>: View {
    @Environment(\.dismiss) private var cerrar
    private let titulo: String
    private let final: Final

    init(_ titulo: String, @ViewBuilder final: () -> Final) {
        self.titulo = titulo
        self.final = final()
    }

    var body: some View {
        HStack(spacing: 12) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { cerrar() }
            Text(titulo)
                .font(.inter(20, .medio, relativa: .title3))
                .tracking(-0.4)
                .foregroundStyle(Paleta.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            final.frame(minWidth: Medidas.tactil)
        }
    }
}

extension BarraSuperiorDocumentos where Final == Color {
    init(_ titulo: String) {
        self.init(titulo) { Color.clear }
    }
}

// MARK: - Fila de archivo

extension TonoEstadoDocumentos {
    var color: Color {
        switch self {
        case .info: return Paleta.primario
        case .aviso: return Paleta.mantequillaTinta
        case .peligro: return Paleta.rojo
        case .exito: return Paleta.verde
        }
    }
    var pastel: TonoPastel {
        switch self {
        case .info: return .cielo
        case .aviso: return .mantequilla
        case .peligro: return .rosa
        case .exito: return .menta
        }
    }
}

/// Fila de la lista: mosaico redondo neutro, nombre, "PDF · 412 KB · Para: W-2", y a la derecha la fecha con el estado debajo.
struct FilaArchivoDocumentos: View {
    let archivo: ArchivoDocumentos
    /// Solicitud a la que se envió, si la hay.
    var solicitud: SolicitudVinculadaDocumentos? = nil
    /// Muestra la ubicación (no hace falta dentro de una carpeta).
    var conUbicacion = false
    let accion: () -> Void

    private var estado: EstadoVisibleDocumentos? { LogicaDocumentos.estadoVisible(archivo) }

    private var detalle: String {
        var partes = [FormatoDocumentos.tipo(archivo.originalName), LogicaDocumentos.formatoBytes(archivo.sizeBytes)]
        if let solicitud { partes.append("Para: \(solicitud.title)") } else if conUbicacion { partes.append(LogicaDocumentos.ubicacion(archivo)) }
        return partes.joined(separator: " · ")
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Mosaico(simbolo: LogicaDocumentos.categoria(archivo.originalName).simbolo, tono: .neutro, forma: .circular)
                VStack(alignment: .leading, spacing: 2) {
                    Text(archivo.originalName)
                        .font(.cuerpoFuerte)
                        .foregroundStyle(Paleta.tinta)
                        .lineLimit(2)
                    Text(detalle)
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(FormatoDocumentos.corta(archivo.createdAtUtc))
                        .font(.detalle)
                        .monospacedDigit()
                        .foregroundStyle(Paleta.apagado)
                    if let estado {
                        Text(estado.corto)
                            .font(.inter(12, .seminegrita, relativa: .caption))
                            .foregroundStyle(estado.tono.color)
                    } else if archivo.descargaDenegada {
                        Image(systemName: "lock")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Paleta.apagado)
                            .accessibilityLabel("Descarga desactivada")
                    }
                }
                .layoutPriority(1)
            }
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .separadorDeFila()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre el detalle del archivo")
    }
}

/// Módulo no disponible o acción bloqueada, con el texto según el motivo.
struct EstadoNoDisponibleDocumentos: View {
    let motivo: MotivoNoDisponibleArchivos
    let modulo: String

    var body: some View {
        EstadoVacio(
            simbolo: "lock",
            titulo: "\(modulo) no está disponible",
            mensaje: motivo == .plan
                ? "\(modulo) no está disponible para tu cuenta. Contacta a tu oficina si lo necesitas."
                : "Tu oficina no te ha dado acceso a \(modulo.lowercased()).")
    }
}

// MARK: - Elegir archivos (cámara, fotos, Archivos)

/// Copia lo elegido a una carpeta temporal de la app y lo describe como `ArchivoLocalPortal`.
enum ImportadorArchivosPortal {
    private static func carpeta() -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("envios-portal", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Archivo de la app Archivos (URL con permiso temporal).
    static func copiar(_ url: URL) -> ArchivoLocalPortal? {
        let conPermiso = url.startAccessingSecurityScopedResource()
        defer { if conPermiso { url.stopAccessingSecurityScopedResource() } }
        let destino = carpeta().appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: destino)
        } catch {
            return nil
        }
        let tamano = ((try? FileManager.default.attributesOfItem(atPath: destino.path)[.size]) as? NSNumber)?.intValue ?? 0
        return ArchivoLocalPortal(nombre: url.lastPathComponent, tipo: LogicaDocumentos.tipoMIME(nombre: url.lastPathComponent),
                                  tamano: tamano, url: destino)
    }

    static func guardar(_ datos: Data, nombre: String) -> ArchivoLocalPortal? {
        let destino = carpeta().appendingPathComponent(nombre)
        do {
            try datos.write(to: destino)
        } catch {
            return nil
        }
        return ArchivoLocalPortal(nombre: nombre, tipo: LogicaDocumentos.tipoMIME(nombre: nombre), tamano: datos.count, url: destino)
    }

    /// Foto de la cámara o de la fototeca: JPEG y PNG pasan tal cual; lo demás (HEIC…) se convierte a JPEG,
    /// que es lo que aceptan las oficinas.
    static func foto(_ datos: Data, tipo: UTType?, numero: Int) -> ArchivoLocalPortal? {
        let marca = Self.marca.string(from: .now)
        let base = "Foto \(marca)\(numero > 1 ? " (\(numero))" : "")"
        if tipo?.conforms(to: .png) == true { return guardar(datos, nombre: base + ".png") }
        if tipo?.conforms(to: .jpeg) == true { return guardar(datos, nombre: base + ".jpg") }
        guard let jpeg = UIImage(data: datos)?.jpegData(compressionQuality: 0.85) else { return nil }
        return guardar(jpeg, nombre: base + ".jpg")
    }

    private static let marca: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()
}

/// Menú "Tomar foto / Elegir fotos / Elegir archivos". Entrega los archivos ya copiados a la app.
struct MenuElegirArchivosPortal<Etiqueta: View>: View {
    /// Tipos que ofrece la app Archivos.
    var tipos: [UTType] = [.item]
    var desactivado = false
    let alElegir: ([ArchivoLocalPortal]) -> Void
    @ViewBuilder let etiqueta: () -> Etiqueta

    @State private var camaraAbierta = false
    @State private var fotosAbiertas = false
    @State private var archivosAbiertos = false
    @State private var fotos: [PhotosPickerItem] = []
    @State private var aviso: String?

    private var hayCamara: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    var body: some View {
        Menu {
            if hayCamara {
                Button { camaraAbierta = true } label: { Label("Tomar foto", systemImage: "camera") }
            }
            Button { fotosAbiertas = true } label: { Label("Elegir fotos", systemImage: "photo.on.rectangle") }
            Button { archivosAbiertos = true } label: { Label("Elegir archivos", systemImage: "folder") }
        } label: {
            etiqueta()
        }
        .disabled(desactivado)
        .photosPicker(isPresented: $fotosAbiertas, selection: $fotos, maxSelectionCount: 20, matching: .images)
        .onChange(of: fotos) { _, elegidas in
            guard !elegidas.isEmpty else { return }
            fotos = []
            Task { await cargar(elegidas) }
        }
        .fileImporter(isPresented: $archivosAbiertos, allowedContentTypes: tipos, allowsMultipleSelection: true) { resultado in
            switch resultado {
            case .success(let urls):
                let copiados = urls.compactMap(ImportadorArchivosPortal.copiar)
                if copiados.count < urls.count { aviso = "No pudimos leer algunos archivos. Elígelos de nuevo." }
                if !copiados.isEmpty { alElegir(copiados) }
            case .failure:
                aviso = "No pudimos abrir los archivos. Inténtalo de nuevo."
            }
        }
        .fullScreenCover(isPresented: $camaraAbierta) {
            CamaraArchivosPortal { datos in
                camaraAbierta = false
                guard let datos else { return }
                if let foto = ImportadorArchivosPortal.foto(datos, tipo: .jpeg, numero: 1) { alElegir([foto]) }
            }
            .ignoresSafeArea()
        }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) {
            Button("Aceptar", role: .cancel) {}
        }
    }

    private func cargar(_ elegidas: [PhotosPickerItem]) async {
        var archivos: [ArchivoLocalPortal] = []
        for (indice, elemento) in elegidas.enumerated() {
            guard let datos = try? await elemento.loadTransferable(type: Data.self),
                  let foto = ImportadorArchivosPortal.foto(datos, tipo: elemento.supportedContentTypes.first, numero: indice + 1)
            else { continue }
            archivos.append(foto)
        }
        if archivos.count < elegidas.count { aviso = "No pudimos leer algunas fotos. Elígelas de nuevo." }
        if !archivos.isEmpty { alElegir(archivos) }
    }
}

/// La cámara del sistema (SwiftUI no tiene una propia). Devuelve el JPEG, o nil si se cancela.
private struct CamaraArchivosPortal: UIViewControllerRepresentable {
    let alTerminar: (Data?) -> Void

    func makeCoordinator() -> Coordinador { Coordinador(alTerminar: alTerminar) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camara = UIImagePickerController()
        camara.sourceType = .camera
        camara.delegate = context.coordinator
        return camara
    }

    func updateUIViewController(_ controlador: UIImagePickerController, context: Context) {}

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let alTerminar: (Data?) -> Void

        init(alTerminar: @escaping (Data?) -> Void) {
            self.alTerminar = alTerminar
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            alTerminar((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.85))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            alTerminar(nil)
        }
    }
}

// MARK: - Compartir y ver sin descargar

/// Hoja de compartir del sistema para un archivo ya descargado.
struct HojaCompartirArchivoPortal: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controlador: UIActivityViewController, context: Context) {}
}

/// URL identificable para `sheet(item:)`.
struct ArchivoDescargadoPortal: Identifiable, Equatable {
    let url: URL
    var id: URL { url }
}

/// Visor sin compartir ni guardar, para archivos que la oficina deja ver pero no descargar.
/// Solo PDF e imágenes: Vista rápida siempre ofrece compartir, así que no sirve para este caso.
struct VisorSoloLecturaDocumentos: View {
    @Environment(\.dismiss) private var cerrar
    let url: URL
    let titulo: String

    static func admite(_ nombre: String) -> Bool {
        let ext = LogicaDocumentos.extensionDe(nombre)
        return ext == "pdf" || ["jpg", "jpeg", "png", "gif", "bmp", "webp", "heic"].contains(ext)
    }

    var body: some View {
        NavigationStack {
            Group {
                if url.pathExtension.lowercased() == "pdf" {
                    PDFSoloLecturaDocumentos(url: url)
                } else if let imagen = UIImage(contentsOfFile: url.path) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: imagen)
                            .resizable()
                            .scaledToFit()
                            .containerRelativeFrame(.horizontal)
                            .accessibilityLabel(titulo)
                    }
                } else {
                    EstadoVacio(simbolo: "eye.slash", titulo: "Sin vista previa", mensaje: MensajesDocumentos.vistaPreviaFallida)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Paleta.fondo)
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { cerrar() }
                }
            }
        }
    }
}

private struct PDFSoloLecturaDocumentos: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let vista = PDFView()
        vista.autoScales = true
        vista.document = PDFDocument(url: url)
        return vista
    }

    func updateUIView(_ vista: PDFView, context: Context) {}
}
