import QuickLook
import SwiftUI

/// Detalle de un archivo: datos (año fiscal, ubicación, fecha, revisión de seguridad, solicitud vinculada)
/// y las acciones Abrir, Descargar y Compartir, con sus bloqueos cuando la oficina los desactiva.
struct PantallaDetalleArchivo: View {
    @Environment(Dependencias.self) private var dependencias

    private let inicial: ArchivoDocumentos

    private enum Accion: Equatable { case abrir, descargar, compartir }

    @State private var enCurso: Accion?
    @State private var aviso: String?
    /// Copia local ya descargada (con permiso de descarga).
    @State private var local: URL?
    @State private var vistaRapida: URL?
    @State private var soloLectura: ArchivoDescargadoPortal?
    @State private var compartido: ArchivoDescargadoPortal?
    @State private var guardando = false

    init(archivo: ArchivoDocumentos) {
        inicial = archivo
    }

    private var servicio: any ServicioDocumentos { dependencias.documentos }
    /// La versión más reciente (el servicio la actualiza mientras el antivirus trabaja).
    private var archivo: ArchivoDocumentos { servicio.archivos.first { $0.id == inicial.id } ?? inicial }

    var body: some View {
        let archivo = archivo
        let estado = LogicaDocumentos.estadoVisible(archivo)
        let solicitud = servicio.vinculos[archivo.id]

        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorDocumentos("Detalle del archivo")
                    .padding(.top, 8)

                Tarjeta {
                    VStack(spacing: 12) {
                        Mosaico(simbolo: LogicaDocumentos.categoria(archivo.originalName).simbolo, tono: .neutro, forma: .circular, lado: 64)
                        Text(archivo.originalName)
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.tinta)
                            .multilineTextAlignment(.center)
                        Text("\(FormatoDocumentos.tipo(archivo.originalName)) · \(LogicaDocumentos.formatoBytes(archivo.sizeBytes)) · \(LogicaDocumentos.ubicacion(archivo))")
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                            .multilineTextAlignment(.center)
                        if let estado {
                            Insignia(estado.texto, tono: estado.tono.pastel)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                acciones(archivo)

                ListaTarjeta {
                    FilaLista("Año fiscal", valor: archivo.taxYear.map(String.init) ?? "Ninguno")
                    FilaLista("Ubicación", valor: LogicaDocumentos.ubicacion(archivo))
                    FilaLista("Agregado", valor: FormatoDocumentos.larga(archivo.createdAtUtc))
                    FilaLista("Revisión de seguridad",
                              valor: archivo.estaDisponible
                                ? "Aprobada" + (archivo.scannedAtUtc.map { " · " + FormatoDocumentos.corta($0) } ?? "")
                                : (estado?.texto ?? "Pendiente"))
                    FilaLista("Solicitud vinculada", valor: solicitud?.title ?? "Ninguna")
                }

                Text("Los archivos vienen de tu oficina y de ti.")
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
                    .padding(.horizontal, Medidas.sangriaTitulo)
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 24)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .quickLookPreview($vistaRapida)
        .sheet(item: $soloLectura) { VisorSoloLecturaDocumentos(url: $0.url, titulo: archivo.originalName) }
        .sheet(item: $compartido) { HojaCompartirArchivoPortal(url: $0.url) }
        .fileMover(isPresented: $guardando, file: local) { resultado in
            // El archivo se movió a donde eligió la persona: la copia temporal ya no existe.
            if case .success = resultado {
                local = nil
                AccessibilityNotification.Announcement("Archivo guardado").post()
            }
        }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) {
            Button("Aceptar", role: .cancel) {}
        }
    }

    // MARK: - Acciones

    @ViewBuilder
    private func acciones(_ archivo: ArchivoDocumentos) -> some View {
        let sinVista = servicio.motivoSinVistaPrevia(archivo)
        let sinDescarga = servicio.motivoSinDescarga(archivo)

        VStack(alignment: .leading, spacing: Medidas.separacionCorta) {
            BotonPrimario("Abrir", simbolo: sinVista == nil ? "arrow.up.left.and.arrow.down.right" : "lock",
                          cargando: enCurso == .abrir) {
                Task { await abrir(archivo) }
            }
            .disabled(sinVista != nil || enCurso != nil)

            HStack(spacing: Medidas.separacionCorta) {
                BotonPrimario("Descargar", simbolo: sinDescarga == nil ? "arrow.down.to.line" : "lock", variante: .fantasma,
                              tamano: .pequeno, cargando: enCurso == .descargar) {
                    Task { await conCopiaLocal(archivo, .descargar) { _ in guardando = true } }
                }
                BotonPrimario("Compartir", simbolo: sinDescarga == nil ? "square.and.arrow.up" : "lock", variante: .fantasma,
                              tamano: .pequeno, cargando: enCurso == .compartir) {
                    Task { await conCopiaLocal(archivo, .compartir) { compartido = ArchivoDescargadoPortal(url: $0) } }
                }
            }
            .disabled(sinDescarga != nil || enCurso != nil)

            // El motivo del bloqueo, a la vista (en el portal web es el texto del botón desactivado).
            if let motivo = sinVista ?? sinDescarga {
                Label(motivo, systemImage: archivo.estaDisponible ? "lock" : "clock")
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
                    .padding(.horizontal, Medidas.sangriaTitulo)
                    .padding(.top, 4)
            }
        }
    }

    /// Con permiso de descarga se abre en Vista rápida; si la oficina solo deja ver, en un visor sin compartir.
    private func abrir(_ archivo: ArchivoDocumentos) async {
        guard servicio.puedeVer(archivo) else { return }
        if servicio.puedeBajar(archivo) {
            await conCopiaLocal(archivo, .abrir) { vistaRapida = $0 }
            return
        }
        guard VisorSoloLecturaDocumentos.admite(archivo.originalName) else {
            aviso = "Tu oficina solo permite ver este archivo, y en iPhone la vista sin descarga funciona con PDF e imágenes. Ábrelo desde el portal web."
            return
        }
        enCurso = .abrir
        defer { enCurso = nil }
        do {
            // Enlace de visor: el servidor lo juzga con el permiso de vista previa, no con el de descarga.
            soloLectura = ArchivoDescargadoPortal(url: try await servicio.descargar(archivo, proposito: .vistaPrevia))
        } catch {
            if !(error is CancellationError) { aviso = MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.vistaPreviaFallida) }
        }
    }

    private func conCopiaLocal(_ archivo: ArchivoDocumentos, _ accion: Accion, entonces: (URL) -> Void) async {
        guard servicio.puedeBajar(archivo) else {
            aviso = servicio.motivoSinDescarga(archivo) ?? MensajesDocumentos.descargaDesactivada
            return
        }
        if let local, FileManager.default.fileExists(atPath: local.path) {
            entonces(local)
            return
        }
        enCurso = accion
        defer { enCurso = nil }
        do {
            let url = try await servicio.descargar(archivo, proposito: .descarga)
            local = url
            entonces(url)
        } catch {
            if !(error is CancellationError) { aviso = MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.descargaFallida) }
        }
    }
}

#Preview("Detalle de archivo") {
    NavigationStack {
        PantallaDetalleArchivo(archivo: MuestrasDocumentos.archivos[2])
    }
    .conDatosDeMuestra()
}
