import Foundation
import Observation

/// Calendario del portal del cliente (`/client/calendar` y `/client/calendar/book`): citas con la oficina,
/// reuniones y vencimientos, y la reserva en línea. Todo en la zona horaria de la oficina.
///
/// Uso típico de una pantalla:
/// ```swift
/// let calendario = dependencias.calendario
/// await calendario.preparar()                       // acceso + zona (una vez por sesión)
/// try await calendario.cargar(desde: "2026-11-15", hasta: "2026-11-21")
/// calendario.entradas                               // citas + reuniones + vencimientos, en orden
/// ```
@MainActor
protocol ServicioCalendario: AnyObject, Observable {
    // MARK: Acceso y zona

    /// `preparar()` ya terminó al menos una vez para la sesión actual.
    var accesoListo: Bool { get }
    /// ¿El módulo está disponible para este cliente? Si no, por qué (plan de la oficina o permiso).
    var disponibilidad: DisponibilidadModulo { get }
    /// Tiene el permiso de reservar, cancelar y mover sus citas (`calendar.portal.book` + módulo `planner`).
    var puedeReservar: Bool { get }
    /// Puede entrar a reuniones (módulo `meetings` + `communication.meeting.join`).
    var puedeUsarReuniones: Bool { get }
    /// Zona IANA de la oficina (`tenant.defaultTimeZoneId`); `Etc/UTC` si falta o no es válida.
    var zonaHoraria: String { get }

    // MARK: Rango cargado

    /// Citas del último rango pedido con `cargar(desde:hasta:)`.
    var citas: [CitaPortal] { get }
    /// Citas + reuniones + vencimientos, con la misma mezcla y el mismo orden que el portal web.
    var entradas: [EntradaCalendario] { get }
    var cargando: Bool { get }

    // MARK: Reserva

    /// Opciones de reserva (tipos, preparadores, aprobación); nil hasta que se cargan o si fallaron.
    var opcionesReserva: OpcionesReserva? { get }
    /// Enlace de reserva externo del perfil de la oficina (`bookingUrl`), ya validado como http(s).
    var urlReservaDeLaOficina: URL? { get }

    // MARK: Resumen para el inicio

    /// Lo próximo del calendario (título + cuándo); nil si no hay nada en los próximos 30 días.
    var proximo: ProximoEvento? { get }
    /// Hay una cita, reunión o vencimiento hoy (día de la oficina) que todavía no pasó.
    var hayAlgoHoy: Bool { get }

    // MARK: Operaciones

    /// Carga el acceso (permisos y módulos), la zona de la oficina y su enlace de reserva. No lanza:
    /// si algo falla queda el respaldo (sin bloquear la pantalla) y se reintenta en la siguiente llamada.
    func preparar() async
    /// Carga las entradas entre dos días (claves "YYYY-MM-DD" de la oficina, ambos incluidos; máx. 62 días).
    func cargar(desde: String, hasta: String) async throws
    /// Recalcula `proximo` y `hayAlgoHoy` (hoy + 30 días). No lanza: ante un error conserva lo último conocido.
    func refrescarResumen() async
    /// Busca solo entre mis citas (título y lugar). Usa `LogicaCalendario.puedeBuscar` antes de llamar.
    func buscar(texto: String, estado: EstadoBusquedaCitas) async throws -> ResultadoBusquedaCitas
    func cita(id: String) async throws -> CitaPortal
    /// RSVP: Aceptar / Quizás / Rechazar. Devuelve la cita con `myResponse` al día.
    @discardableResult func responder(_ cita: CitaPortal, con respuesta: RespuestaAsistente) async throws -> CitaPortal
    /// Cancela la cita o retira la solicitud (`status == Requested`). El motivo es opcional (máx. 500).
    @discardableResult func cancelar(_ cita: CitaPortal, motivo: String?) async throws -> CitaPortal
    /// Mueve la cita a un hueco de `huecos(…, citaAMover:)`.
    @discardableResult func mover(_ cita: CitaPortal, a inicioUtc: String) async throws -> CitaPortal
    @discardableResult func cargarOpcionesReserva() async throws -> OpcionesReserva
    /// Huecos libres de 7 días desde `desde` (clave de día). `preparador` nil = "Cualquiera disponible".
    /// Con `citaAMover`, la propia cita no cuenta como ocupada.
    func huecos(tipo: String, preparador: String?, desde: String, citaAMover: String?) async throws -> [HuecoReserva]
    /// Reserva (o envía la solicitud, si la oficina aprueba cada reserva: la cita vuelve `Requested`).
    /// La misma `claveIdempotencia` en un reintento devuelve la misma cita.
    func reservar(tipo: String, preparador: String?, inicioUtc: String, claveIdempotencia: String) async throws -> CitaPortal
}

extension ServicioCalendario {
    /// Textos de fecha y hora en la zona de la oficina.
    var formato: FormatoCalendario { FormatoCalendario(zona: zonaHoraria) }

    /// La oficina reserva en línea desde el portal y este cliente puede hacerlo.
    var reservaInterna: Bool { puedeReservar && opcionesReserva?.enabled == true }

    /// Enlace externo de reserva: solo cuando no hay reserva interna.
    var urlReservaExterna: URL? { reservaInterna ? nil : urlReservaDeLaOficina }

    /// La oficina reserva en línea pero nadie tiene horario para este cliente: se dice ("Escribe a tu
    /// oficina"), no se esconde.
    var reservaSinAbrir: Bool {
        puedeReservar && opcionesReserva?.faltaPreparador == true && urlReservaExterna == nil
    }

    /// Una cita con sala a la que se puede entrar ahora: virtual, confirmada, con sala, sin terminar.
    func sePuedeUnir(_ cita: CitaPortal, ahora: Date = .now) -> Bool {
        cita.isVirtual && cita.meetingId != nil && puedeUsarReuniones && !cita.cancelada && !cita.pendiente
            && !cita.yaPaso(ahora: ahora)
    }
}

/// Clave para `reservar` (UUID v4). Nace al entrar al paso de confirmar y se reutiliza en los reintentos.
enum ClaveIdempotencia {
    static func nueva() -> String { UUID().uuidString.lowercased() }
}
