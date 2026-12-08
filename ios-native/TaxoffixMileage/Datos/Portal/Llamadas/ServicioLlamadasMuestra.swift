import Foundation
import Observation

/// Llamadas de muestra (vistas previas y `-uiPreviewData`): sin servidor ni socket.
/// Con `-uiLlamadaEntrante YES` arranca con una videollamada entrante de ejemplo.
@MainActor @Observable
final class ServicioLlamadasMuestra: ServicioLlamadas {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var puedeLlamarAudio = true
    private(set) var puedeLlamarVideo = true
    private(set) var llamadas: [LlamadaHistorial] = []
    private(set) var total = 0
    private(set) var cargando = false
    private(set) var cargandoMas = false
    private(set) var errorCarga: String?
    private(set) var soloGrabadas = false
    private(set) var busqueda = ""
    private(set) var perdidasSinVer = 1
    private(set) var entrante: LlamadaEntrante?
    private(set) var ultimoEstado: EstadoLlamadaSenal?
    private(set) var preparador: ContactoOficina? = MuestrasLlamadas.preparadora

    @ObservationIgnored private let todas: [LlamadaHistorial]
    @ObservationIgnored private var filtradas: [LlamadaHistorial] = []
    private static let tamanoPagina = 20

    init() {
        todas = MuestrasLlamadas.historial()
        if UserDefaults.standard.bool(forKey: "uiLlamadaEntrante") { entrante = MuestrasLlamadas.entrante }
    }

    /// Para vistas previas: con o sin llamada entrante y con el acceso que se quiera enseñar.
    init(entrante: LlamadaEntrante?, acceso: AccesoModuloComunicacion = .disponible) {
        todas = MuestrasLlamadas.historial()
        self.entrante = entrante
        self.acceso = acceso
    }

    private func pausa() async { try? await Task.sleep(for: .seconds(0.35)) }

    func refrescarAcceso() async {}

    func cargar(soloGrabadas: Bool, busqueda: String) async {
        let texto = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        self.soloGrabadas = soloGrabadas
        self.busqueda = texto
        cargando = true
        await pausa()
        filtradas = todas.filter { llamada in
            (!soloGrabadas || llamada.vistaGrabacion != .ninguna)
                && (texto.isEmpty || llamada.nombre.localizedCaseInsensitiveContains(texto))
        }
        llamadas = Array(filtradas.prefix(Self.tamanoPagina))
        total = filtradas.count
        cargando = false
    }

    func cargarMas() async {
        guard !cargandoMas, hayMas else { return }
        cargandoMas = true
        await pausa()
        llamadas = Array(filtradas.prefix(llamadas.count + Self.tamanoPagina))
        cargandoMas = false
    }

    func llamada(id: String) async throws -> LlamadaHistorial {
        await pausa()
        guard let llamada = todas.first(where: { $0.id == id }) else { throw ErrorAPI(estado: 404) }
        return llamada
    }

    func grabacion(idLlamada: String) async throws -> DetalleGrabacion {
        await pausa()
        guard let llamada = todas.first(where: { $0.id == idLlamada }) else { throw ErrorAPI(estado: 404) }
        switch llamada.vistaGrabacion {
        case .ver: return MuestrasLlamadas.grabacion(segundos: llamada.durationSeconds ?? 600)
        case .procesando: return DetalleGrabacion(state: "Processing")
        case .conservada: throw ErrorAPI(estado: 403)
        case .ninguna: throw ErrorAPI(estado: 404)
        }
    }

    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion] {
        await pausa()
        return MuestrasLlamadas.transcripcion
    }

    func cargarPreparador() async {}
    func refrescarPerdidas() async {}
    func marcarPerdidasVistas() { perdidasSinVer = 0 }

    func iniciar(a idUsuario: String, tipo: TipoLlamada, idConversacion: String?) async throws -> LlamadaIniciada {
        throw ErrorApp.mensaje("Las llamadas no están disponibles con datos de muestra.")
    }
    func aceptar(idLlamada: String) async throws {
        throw ErrorApp.mensaje("Las llamadas no están disponibles con datos de muestra.")
    }
    func rechazar(idLlamada: String) async throws {
        await pausa()
        if entrante?.callId == idLlamada { entrante = nil }
        ultimoEstado = EstadoLlamadaSenal(callId: idLlamada, status: "Rejected", endReason: "Rejected")
    }
    func cancelar(idLlamada: String) async throws {}
    func terminar(idLlamada: String) async throws {}
    func silenciarEntrante() { entrante = nil }
    func presentar(_ llamada: LlamadaHistorial) {}
}

/// Datos de ejemplo de llamadas.
enum MuestrasLlamadas {
    static let preparadora = ContactoOficina(userId: "usr-marta", displayName: "Marta Peña", isPrimaryPreparer: true)

    static let entrante = LlamadaEntrante(callId: "call-entrante", kind: "Video", callerUserId: "usr-marta",
                                          callerDisplayName: "Marta Peña", callerAvatarFileId: nil,
                                          conversationId: nil, ringingAtUtc: .now)

    private static func hace(dias: Int, hora: Int, minuto: Int) -> Date {
        let calendario = Calendar.current
        let dia = calendario.date(byAdding: .day, value: -dias, to: calendario.startOfDay(for: .now)) ?? .now
        return calendario.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
    }

    private static func llamada(_ id: String, _ tipo: String, _ estado: String, _ direccion: String, _ nombre: String,
                                dias: Int, hora: Int, minuto: Int, minutos: Double? = nil,
                                grabacion: GrabacionLlamada? = nil) -> LlamadaHistorial {
        let inicio = hace(dias: dias, hora: hora, minuto: minuto)
        return LlamadaHistorial(id: id, kind: tipo, status: estado, callerUserId: nil, calleeUserId: nil, conversationId: nil,
                                ringingAtUtc: inicio, endedAtUtc: minutos.map { inicio.addingTimeInterval($0 * 60) },
                                durationSeconds: minutos.map { $0 * 60 }, recordingFileId: nil, endReason: nil,
                                direction: direccion,
                                counterpart: ContraparteLlamada(userId: "usr-\(id)", displayName: nombre, customerId: nil),
                                recording: grabacion)
    }

    static func historial() -> [LlamadaHistorial] {
        [
            llamada("c1", "Video", "Ended", "outgoing", "Marta Peña", dias: 0, hora: 11, minuto: 2, minutos: 18),
            llamada("c2", "Audio", "MissedCall", "incoming", "Marta Peña", dias: 0, hora: 9, minuto: 10),
            llamada("c3", "Audio", "Ended", "incoming", "José Ramírez", dias: 1, hora: 16, minuto: 30, minutos: 6,
                    grabacion: GrabacionLlamada(state: "Processing", transcriptReady: false, viewable: true)),
            llamada("c4", "Audio", "Ended", "outgoing", "", dias: 1, hora: 10, minuto: 2, minutos: 12,
                    grabacion: GrabacionLlamada(state: "Ready", transcriptReady: true, viewable: false)),
            llamada("c5", "Video", "Ended", "incoming", "Marta Peña", dias: 3, hora: 15, minuto: 45, minutos: 24,
                    grabacion: GrabacionLlamada(state: "Ready", transcriptReady: true, viewable: true)),
            llamada("c6", "Audio", "Rejected", "incoming", "José Ramírez", dias: 4, hora: 12, minuto: 5),
            llamada("c7", "Audio", "MissedCall", "outgoing", "Marta Peña", dias: 6, hora: 9, minuto: 40),
            llamada("c8", "Video", "Cancelled", "outgoing", "Marta Peña", dias: 9, hora: 17, minuto: 15),
        ]
    }

    /// Grabación lista. El video es el flujo público de prueba de Apple (solo en modo de muestra).
    static func grabacion(segundos: Double) -> DetalleGrabacion {
        DetalleGrabacion(
            recordingId: "rec-1", sequence: 1, state: "Ready", captureMode: "Server", durationSeconds: segundos,
            format: "mp4",
            playback: URLFirmadaGrabacion(url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8",
                                          expiresAtUtc: Date.now.addingTimeInterval(300)),
            transcript: TranscripcionGrabacion(state: "Ready", language: "es", speakerCount: 2, wordCount: 86))
    }

    static let transcripcion: [FilaTranscripcion] = [
        FilaTranscripcion(startMs: 2_000, endMs: 9_000, speaker: "Marta Peña", text: "Hola, gracias por conectarte. Vamos a revisar tu W-2 de este año."),
        FilaTranscripcion(startMs: 9_500, endMs: 15_000, speaker: "Tú", text: "Perfecto. Ya subí el documento ayer al portal."),
        FilaTranscripcion(startMs: 16_000, endMs: 27_000, speaker: "Marta Peña", text: "Lo tengo. ¿Ves la casilla 12? Ahí aparece la aportación a tu plan de retiro."),
        FilaTranscripcion(startMs: 28_000, endMs: 34_000, speaker: "Tú", text: "Sí, la veo. ¿Eso reduce lo que tengo que pagar?"),
        FilaTranscripcion(startMs: 35_000, endMs: 48_000, speaker: "Marta Peña", text: "Reduce tu ingreso gravable. Con las millas que registraste, tu reembolso estimado mejora."),
        FilaTranscripcion(startMs: 49_000, endMs: 55_000, speaker: "Tú", text: "Excelente. ¿Qué más necesitas de mi parte?"),
        FilaTranscripcion(startMs: 56_000, endMs: 66_000, speaker: "Marta Peña", text: "Solo la firma del formulario 8879. Te lo envío hoy por el portal."),
    ]
}
