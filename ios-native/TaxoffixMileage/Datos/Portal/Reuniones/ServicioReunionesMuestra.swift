import Foundation
import Observation

/// Reuniones de muestra (vistas previas y `-uiPreviewData`): sin servidor ni socket.
/// Códigos de ejemplo: `ABC123XYZ` (en vivo) y `FIRMA2026` (agendada, pide código de acceso).
@MainActor @Observable
final class ServicioReunionesMuestra: ServicioReuniones {
    private(set) var acceso: AccesoModuloComunicacion = .disponible
    private(set) var proximas: [ReunionResumen]
    private(set) var pasadas: [ReunionResumen]
    private(set) var cargando: AmbitoReuniones?
    private(set) var errorProximas: String?
    private(set) var errorPasadas: String?
    private(set) var proximasCargadas = true
    private(set) var pasadasCargadas = true

    init() {
        proximas = MuestrasReuniones.proximas()
        pasadas = MuestrasReuniones.pasadas()
    }

    /// Para vistas previas del estado "módulo no disponible".
    init(acceso: AccesoModuloComunicacion) {
        proximas = MuestrasReuniones.proximas()
        pasadas = MuestrasReuniones.pasadas()
        self.acceso = acceso
    }

    private func pausa() async { try? await Task.sleep(for: .seconds(0.35)) }

    func refrescarAcceso() async {}

    func cargar(_ ambito: AmbitoReuniones, silencioso: Bool) async {
        guard !silencioso else { return }
        cargando = ambito
        await pausa()
        cargando = nil
    }

    func buscarPorCodigo(_ codigo: String) async throws -> ReunionPorCodigo {
        await pausa()
        let limpio = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reunion = proximas.first(where: { $0.shortCode?.caseInsensitiveCompare(limpio) == .orderedSame }) else {
            throw ErrorApp.mensaje(TextosReuniones.codigoNoEncontrado)
        }
        return ReunionPorCodigo(title: reunion.title, host: nombreAnfitrion(de: reunion),
                                requiresPasscode: reunion.programada, requiresInvitation: false)
    }

    func comprobar(_ destino: DestinoReunion) async -> ComprobacionReunion {
        await pausa()
        switch destino {
        case .codigo(let codigo):
            guard let reunion = proximas.first(where: { $0.shortCode?.caseInsensitiveCompare(codigo) == .orderedSame }) else {
                return ComprobacionReunion(destino: destino, titulo: "Reunión", estado: .noEncontrada)
            }
            var base = comprobacion(de: reunion, destino: destino)
            base.requiereCodigoAcceso = reunion.programada
            return base
        case .id(let id), .invitacion(let id, _):
            guard let reunion = (proximas + pasadas).first(where: { $0.id == id }) else {
                return ComprobacionReunion(destino: destino, titulo: "Reunión", estado: .noEncontrada)
            }
            return comprobacion(de: reunion, destino: destino)
        }
    }

    func ficha(id: String) async throws -> FichaReunion {
        await pausa()
        guard let reunion = pasadas.first(where: { $0.id == id }), reunion.tieneFicha else { throw ErrorAPI(estado: 403) }
        return MuestrasReuniones.ficha(de: reunion)
    }

    func chat(id: String, antes: String?) async throws -> PaginaChatReunion {
        await pausa()
        return PaginaChatReunion(conversationId: "conv-\(id)", isArchived: true,
                                 items: antes == nil ? MuestrasReuniones.chat(idReunion: id) : [], nextBeforeUtc: nil)
    }

    func grabacion(idReunion: String) async throws -> DetalleGrabacion {
        await pausa()
        guard let reunion = pasadas.first(where: { $0.id == idReunion }), reunion.tieneGrabacion else { throw ErrorAPI(estado: 404) }
        return MuestrasLlamadas.grabacion(segundos: reunion.durationSeconds ?? 1800)
    }

    func transcripcion(de grabacion: DetalleGrabacion) async throws -> [FilaTranscripcion] {
        await pausa()
        return MuestrasLlamadas.transcripcion
    }

    func nombreAnfitrion(de reunion: ReunionResumen) -> String? {
        reunion.hostUserId == MuestrasLlamadas.preparadora.userId ? MuestrasLlamadas.preparadora.displayName : nil
    }

    func unirsePorSenalizacion(_ destino: DestinoReunion, codigoAcceso: String?, microfono: Bool, camara: Bool)
        async throws -> (resultado: ResultadoUnionReunion, respuesta: RespuestaUnionReunion?) {
        throw ErrorApp.mensaje("Las reuniones no están disponibles con datos de muestra.")
    }

    func salirPorSenalizacion(idReunion: String) async throws {}
}

/// Datos de ejemplo de reuniones.
enum MuestrasReuniones {
    private static func fecha(dias: Int, hora: Int, minuto: Int) -> Date {
        let calendario = Calendar.current
        let dia = calendario.date(byAdding: .day, value: dias, to: calendario.startOfDay(for: .now)) ?? .now
        return calendario.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
    }

    private static func reunion(_ id: String, _ titulo: String, _ estado: String, codigo: String, programada: Date?,
                                inicio: Date? = nil, minutos: Double? = nil, duracion: Double? = nil,
                                participantes: Int = 0, motivo: String? = nil, grabacion: String? = nil) -> ReunionResumen {
        ReunionResumen(id: id, title: titulo, status: estado, shortCode: codigo, strategy: "Mesh",
                       hostUserId: MuestrasLlamadas.preparadora.userId, scheduledForUtc: programada, startedAtUtc: inicio,
                       endedAtUtc: inicio.flatMap { i in duracion.map { i.addingTimeInterval($0) } },
                       scheduledDurationMinutes: minutos, maxDurationMinutes: 60, endsAtUtc: nil, endReason: motivo,
                       durationSeconds: duracion, continuationOfMeetingId: nil, joinedParticipantsCount: participantes,
                       transcriptFileId: nil, recordingState: grabacion)
    }

    static func proximas() -> [ReunionResumen] {
        [
            reunion("m-vivo", "Revisión rápida de tu W-2", "Live", codigo: "ABC123XYZ", programada: Date.now.addingTimeInterval(-600),
                    inicio: Date.now.addingTimeInterval(-540), minutos: 30, participantes: 2),
            reunion("m-declaracion", "Revisión de tu declaración", "Scheduled", codigo: "DECL2026A",
                    programada: fecha(dias: 0, hora: 23, minuto: 30), minutos: 30),
            reunion("m-firma", "Firma de tu declaración", "Scheduled", codigo: "FIRMA2026",
                    programada: fecha(dias: 13, hora: 16, minuto: 30), minutos: 30),
        ]
    }

    static func pasadas() -> [ReunionResumen] {
        [
            reunion("m-p1", "Planificación de impuestos 2026", "Ended", codigo: "PLAN2026A", programada: fecha(dias: -6, hora: 10, minuto: 0),
                    inicio: fecha(dias: -6, hora: 10, minuto: 2), minutos: 45, duracion: 2_640, participantes: 2, motivo: "Host",
                    grabacion: "Ready"),
            reunion("m-p2", "Dudas sobre deducciones de millaje", "Ended", codigo: "MILLAS001", programada: fecha(dias: -15, hora: 15, minuto: 30),
                    inicio: fecha(dias: -15, hora: 15, minuto: 31), minutos: 30, duracion: 3_600, participantes: 3,
                    motivo: "MaxDurationReached"),
            reunion("m-p3", "Bienvenida al portal", "Cancelled", codigo: "BIENV0001", programada: fecha(dias: -30, hora: 9, minuto: 0)),
        ]
    }

    static func ficha(de reunion: ReunionResumen) -> FichaReunion {
        let inicio = reunion.startedAtUtc ?? .now
        let duracion = reunion.durationSeconds ?? 1800
        return FichaReunion(
            meeting: ReunionDeFicha(id: reunion.id, title: reunion.title, status: reunion.status, shortCode: reunion.shortCode,
                                    hostUserId: reunion.hostUserId, hostName: "Marta Peña", scheduledForUtc: reunion.scheduledForUtc,
                                    startedAtUtc: inicio, endedAtUtc: inicio.addingTimeInterval(duracion), durationSeconds: duracion,
                                    endReason: reunion.endReason, transcriptFileId: nil, recordingState: reunion.recordingState),
            participants: [
                ParticipanteReunion(userId: "usr-marta", displayName: "Marta Peña", avatarFileId: nil, role: "Host",
                                    actorType: "TenantEmployee", firstJoinedAtUtc: inicio, lastLeftAtUtc: inicio.addingTimeInterval(duracion),
                                    attendedSeconds: duracion, sessions: 1),
                ParticipanteReunion(userId: "usr-0001", displayName: "María Fernández", avatarFileId: nil, role: "Attendee",
                                    actorType: "CustomerPortal", firstJoinedAtUtc: inicio.addingTimeInterval(95),
                                    lastLeftAtUtc: inicio.addingTimeInterval(duracion), attendedSeconds: duracion - 140, sessions: 2),
            ],
            totals: TotalesReunion(attendees: 2, peakConcurrent: 2, screenShares: 1, handsRaised: 0, reactions: 3))
    }

    static func chat(idReunion: String) -> [MensajeHiloComunicacion] {
        func mensaje(_ id: String, _ quien: String, _ nombre: String, _ texto: String, _ haceMinutos: Double) -> MensajeHiloComunicacion {
            MensajeHiloComunicacion(id: id, conversationId: "conv-\(idReunion)", senderId: quien, senderDisplayName: nombre,
                                    conversationKind: "Meeting", kind: "Text", body: texto, attachmentFileId: nil,
                                    isEdited: false, isDeleted: false, createdAtUtc: Date.now.addingTimeInterval(-haceMinutos * 60))
        }
        // Más nuevo primero, como el API
        return [
            mensaje("mc3", "usr-marta", "Marta Peña", "Te envío el resumen por el portal al terminar.", 8_700),
            mensaje("mc2", "usr-0001", "María Fernández", "Sí, ya la veo. Gracias.", 8_702),
            mensaje("mc1", "usr-marta", "Marta Peña", "¿Ves la línea 12 del formulario?", 8_703),
        ]
    }
}
