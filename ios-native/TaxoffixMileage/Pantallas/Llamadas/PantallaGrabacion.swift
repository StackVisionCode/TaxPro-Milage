import AVKit
import Observation
import SwiftUI

/// De dónde sale la grabación.
enum OrigenGrabacion: Hashable {
    case llamada(String)
    case reunion(String)
}

/// Ruta para empujar el reproductor: `.navigationDestination(item:)`.
struct RutaGrabacion: Hashable, Identifiable {
    var origen: OrigenGrabacion
    var titulo: String
    var id: String { "\(origen)" }
}

/// Reproductor con seguimiento del tiempo. La URL firmada vence (~5 min): si la reproducción falla se pide otra
/// y se retoma donde iba (como `onVideoError` del diálogo web), con un máximo de dos reintentos seguidos.
@MainActor @Observable
final class ReproductorGrabacion {
    let reproductor = AVPlayer()
    private(set) var ms: Double = 0
    /// Subió al fallar el elemento actual: la pantalla pide una URL nueva.
    private(set) var fallos = 0

    @ObservationIgnored private var observador: Any?
    @ObservationIgnored private var urlActual: URL?
    @ObservationIgnored private var falloAvisado = false

    init() {
        observador = reproductor.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] tiempo in
            MainActor.assumeIsolated {
                guard let self else { return }
                if tiempo.seconds.isFinite { self.ms = tiempo.seconds * 1000 }
                if self.reproductor.currentItem?.status == .failed, !self.falloAvisado {
                    self.falloAvisado = true
                    self.fallos += 1
                }
            }
        }
    }

    /// Pone la URL. Con `conservarPosicion` vuelve al segundo en que iba y sigue reproduciendo si lo estaba.
    func cargar(_ url: URL?, conservarPosicion: Bool) {
        guard url != urlActual || falloAvisado else { return }
        let segundos = conservarPosicion ? ms / 1000 : 0
        let reproducia = reproductor.timeControlStatus != .paused
        urlActual = url
        falloAvisado = false
        reproductor.replaceCurrentItem(with: url.map { AVPlayerItem(url: $0) })
        if !conservarPosicion { ms = 0 }
        guard url != nil, segundos > 0 else { return }
        reproductor.seek(to: CMTime(seconds: segundos, preferredTimescale: 600))
        if reproducia { reproductor.play() }
    }

    /// Salta a ese momento y reproduce (toque en una fila de la transcripción).
    func saltar(a fila: FilaTranscripcion) {
        ms = fila.startMs
        reproductor.seek(to: CMTime(seconds: fila.segundos, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        reproductor.play()
    }

    func detener() {
        reproductor.pause()
        reproductor.replaceCurrentItem(with: nil)
        if let observador { reproductor.removeTimeObserver(observador) }
        observador = nil
    }
}

/// Grabación de una llamada o de una reunión (`meeting-recording-dialog`): reproductor, descarga y transcripción
/// con hablantes y tiempos, donde cada fila salta a ese momento. Va empujada; quien la empuja le pone
/// `.cubreBarraPestanas()`.
struct PantallaGrabacion: View {
    @Environment(Dependencias.self) private var dependencias

    private let ruta: RutaGrabacion

    @State private var respuesta: DetalleGrabacion?
    @State private var idElegida: String?
    @State private var cargando = true
    @State private var mensajeError: String?
    @State private var errorReproduccion: String?
    @State private var filas: [FilaTranscripcion] = []
    @State private var cargandoTranscripcion = false
    @State private var errorTranscripcion = false
    @State private var reproductor = ReproductorGrabacion()
    @State private var renovaciones = 0
    @State private var descargando = false
    @State private var descargada: ArchivoDescargadoPortal?

    private static let maximoRenovaciones = 2
    private static let margenVencimiento: TimeInterval = 15

    init(_ ruta: RutaGrabacion) { self.ruta = ruta }

    /// La grabación que se ve: la elegida o, por defecto, la última.
    private var detalle: DetalleGrabacion? {
        guard let respuesta else { return nil }
        return respuesta.todas.first { $0.recordingId != nil && $0.recordingId == idElegida } ?? respuesta
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorComunicacion()
                EncabezadoPagina(ruta.titulo, subtitulo: subtitulo)
                contenido
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .task { await cargar() }
        .onChange(of: reproductor.fallos) { _, _ in Task { await renovarTrasFallo() } }
        .onDisappear { reproductor.detener() }
        .sheet(item: $descargada) { HojaCompartirArchivoPortal(url: $0.url) }
    }

    private var subtitulo: String {
        if let duracion = FormatoDuracionComunicacion.duracion(detalle?.durationSeconds) { return "Grabación · \(duracion)" }
        return "Grabación"
    }

    @ViewBuilder private var contenido: some View {
        if cargando {
            Esqueleto(alto: 200)
            Esqueleto(alto: 56)
            Esqueleto(alto: 160)
        } else if let mensajeError {
            Tarjeta {
                EstadoVacio(simbolo: "lock", titulo: "Grabación no disponible", mensaje: mensajeError,
                            tituloAccion: mensajeError == TextosGrabacion.noCompartida ? nil : "Reintentar") {
                    Task { await cargar() }
                }
            }
        } else if let detalle {
            if let respuesta, respuesta.todas.count > 1 { selector(respuesta.todas, actual: detalle) }
            if let pendiente = detalle.textoPendiente {
                Tarjeta {
                    EstadoVacio(simbolo: detalle.state == "Failed" ? "exclamationmark.circle" : "hourglass",
                                titulo: detalle.state == "Failed" ? "No se pudo procesar" : "Procesando…", mensaje: pendiente,
                                tituloAccion: detalle.state == "Failed" ? nil : "Actualizar") { Task { await cargar() } }
                }
            } else if detalle.urlReproduccion != nil {
                video
                if let errorReproduccion { Aviso(errorReproduccion) }
                BotonPrimario("Descargar", simbolo: "arrow.down.to.line", variante: .suave, tamano: .pequeno, cargando: descargando) {
                    Task { await descargar() }
                }
                if let transcripcion = detalle.transcript { seccionTranscripcion(transcripcion) }
            } else {
                Tarjeta {
                    EstadoVacio(simbolo: "play.slash", titulo: "Grabación no disponible",
                                mensaje: "Esta grabación no está disponible en este momento.", tituloAccion: "Reintentar") {
                        Task { await cargar() }
                    }
                }
            }
        }
    }

    private func selector(_ grabaciones: [DetalleGrabacion], actual: DetalleGrabacion) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Medidas.separacionCorta) {
                ForEach(Array(grabaciones.enumerated()), id: \.offset) { indice, grabacion in
                    Chip("Grabación \(grabacion.sequence ?? indice + 1)", seleccionado: grabacion.recordingId == actual.recordingId) {
                        elegir(grabacion)
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
        }
        .padding(.horizontal, -Medidas.margen)
        .accessibilityLabel("Grabaciones de esta reunión")
    }

    private var video: some View {
        VideoPlayer(player: reproductor.reproductor)
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .accessibilityLabel("Reproductor de la grabación")
    }

    @ViewBuilder private func seccionTranscripcion(_ transcripcion: TranscripcionGrabacion) -> some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Transcripción")
            if transcripcion.state == "Processing" {
                Aviso("La transcripción se está preparando…", tipo: .info)
            } else if transcripcion.state == "Failed" || errorTranscripcion {
                Aviso("Transcripción no disponible.", tipo: .info)
            } else if cargandoTranscripcion {
                Esqueleto(alto: 120)
            } else if filas.isEmpty {
                Aviso("No se detectó voz en esta grabación.", tipo: .info)
            } else {
                let activa = LectorTranscripcion.indiceActivo(filas, ms: reproductor.ms)
                ListaTarjeta {
                    ForEach(Array(filas.enumerated()), id: \.offset) { indice, fila in
                        filaTranscripcion(fila, activa: indice == activa)
                    }
                }
            }
        }
    }

    private func filaTranscripcion(_ fila: FilaTranscripcion, activa: Bool) -> some View {
        Button {
            errorReproduccion = nil
            reproductor.saltar(a: fila)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(LectorTranscripcion.tiempo(ms: fila.startMs))
                    .font(.inter(12, .medio, relativa: .caption))
                    .monospacedDigit()
                    .foregroundStyle(activa ? Paleta.primario : Paleta.apagado)
                    .frame(minWidth: 44, alignment: .leading)
                (Text(fila.speaker.map { "\($0): " } ?? "").font(.inter(14, .seminegrita, relativa: .subheadline))
                    + Text(fila.text).font(.inter(14, .regular, relativa: .subheadline)))
                    .foregroundStyle(Paleta.tinta)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(minHeight: Medidas.tactil)
            .background(activa ? Paleta.primarioSuave : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .separadorDeFila()
        .accessibilityLabel("Reproducir desde \(LectorTranscripcion.tiempo(ms: fila.startMs)). \(fila.speaker.map { "\($0): " } ?? "")\(fila.text)")
        .accessibilityAddTraits(activa ? .isSelected : [])
    }

    // MARK: - Datos

    private func pedirDetalle() async throws -> DetalleGrabacion {
        switch ruta.origen {
        case .llamada(let id): return try await dependencias.llamadas.grabacion(idLlamada: id)
        case .reunion(let id): return try await dependencias.reuniones.grabacion(idReunion: id)
        }
    }

    private func cargar() async {
        cargando = true
        mensajeError = nil
        errorReproduccion = nil
        do {
            respuesta = try await pedirDetalle()
            renovaciones = 0
            reproductor.cargar(detalle?.urlReproduccion, conservarPosicion: false)
            cargando = false
            await cargarTranscripcion()
        } catch is CancellationError {
        } catch {
            mensajeError = TextosGrabacion.error(error)
            cargando = false
        }
    }

    private func elegir(_ grabacion: DetalleGrabacion) {
        guard let id = grabacion.recordingId, id != detalle?.recordingId else { return }
        idElegida = id
        filas = []
        errorTranscripcion = false
        errorReproduccion = nil
        renovaciones = 0
        reproductor.cargar(detalle?.urlReproduccion, conservarPosicion: false)
        Task { await cargarTranscripcion() }
    }

    private func cargarTranscripcion() async {
        guard let detalle, detalle.lista, detalle.transcript?.state == "Ready" else { return }
        cargandoTranscripcion = true
        errorTranscripcion = false
        defer { cargandoTranscripcion = false }
        do {
            switch ruta.origen {
            case .llamada: filas = try await dependencias.llamadas.transcripcion(de: detalle)
            case .reunion: filas = try await dependencias.reuniones.transcripcion(de: detalle)
            }
        } catch {
            errorTranscripcion = true
        }
    }

    /// La reproducción falló: lo más probable es la URL vencida. Se pide otra y se retoma donde iba.
    private func renovarTrasFallo() async {
        guard renovaciones < Self.maximoRenovaciones else {
            errorReproduccion = "No pudimos reproducir esta grabación. Prueba a descargarla."
            return
        }
        renovaciones += 1
        do {
            respuesta = try await pedirDetalle()
            reproductor.cargar(detalle?.urlReproduccion, conservarPosicion: true)
        } catch {
            errorReproduccion = "No pudimos reproducir esta grabación. Prueba a descargarla."
        }
    }

    /// Se baja dentro de la app (en Safari se vería el enlace del servidor) y se ofrece guardarla. Si el enlace
    /// está por vencer se pide otro antes.
    private func descargar() async {
        descargando = true
        defer { descargando = false }
        var enlace = detalle?.playback
        let porVencer = enlace?.expiresAtUtc.map { Date.now >= $0.addingTimeInterval(-Self.margenVencimiento) } ?? false
        if enlace == nil || porVencer {
            do {
                let nueva = try await pedirDetalle()
                enlace = (nueva.todas.first { $0.recordingId != nil && $0.recordingId == idElegida } ?? nueva).playback
            } catch {
                errorReproduccion = TextosGrabacion.error(error)
                return
            }
        }
        guard let texto = enlace?.url, let url = URL(string: texto) else { return }
        let tipo = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
        do {
            descargada = ArchivoDescargadoPortal(
                url: try await DescargadorArchivosPortal.descargar(url, nombre: "\(ruta.titulo).\(tipo)", clave: "grabacion"))
        } catch is CancellationError {
            return
        } catch {
            errorReproduccion = "No pudimos descargar esta grabación. Inténtalo de nuevo."
        }
    }
}

#Preview("Grabación") {
    NavigationStack {
        PantallaGrabacion(RutaGrabacion(origen: .llamada("c5"), titulo: "Videollamada con Marta Peña"))
    }
    .conDatosDeMuestra()
}
