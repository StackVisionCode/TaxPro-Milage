import Foundation

/// Días de calendario en una zona IANA, como claves "YYYY-MM-DD" (`core/calendar/calendar-date.ts` y
/// `shared/utils/office-time.util.ts`). La aritmética de días se hace sobre la clave y solo se pasa a un
/// instante al pedir datos: así el iPhone no mete su propia zona.
enum FechasCalendario {
    static let zonaPorDefecto = "Etc/UTC"

    /// Instante del backend; un texto sin zona se toma como UTC (`parseUtcDate`).
    static func instante(_ texto: String?) -> Date? {
        guard let texto, !texto.isEmpty else { return nil }
        return FechasAPI.fecha(texto)
    }

    /// Zona IANA de la oficina, o `Etc/UTC` si falta o no es válida (`resolveTimeZone`).
    static func zonaValida(_ candidata: String?) -> String {
        guard let limpia = candidata?.trimmingCharacters(in: .whitespaces), !limpia.isEmpty,
              TimeZone(identifier: limpia) != nil else { return zonaPorDefecto }
        return limpia
    }

    static func zonaHoraria(_ id: String) -> TimeZone { TimeZone(identifier: id) ?? TimeZone(identifier: "UTC")! }

    private static func calendario(_ zona: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zonaHoraria(zona)
        return c
    }
    private static let calendarioUTC = calendario("UTC")

    // MARK: Claves de día

    /// "YYYY-MM-DD" del instante en la zona dada.
    static func claveDia(_ fecha: Date, zona: String) -> String {
        let p = calendario(zona).dateComponents([.year, .month, .day], from: fecha)
        return clave(p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }

    /// "YYYY-MM-DD" de hoy en la zona.
    static func hoy(zona: String, ahora: Date = .now) -> String { claveDia(ahora, zona: zona) }

    /// "YYYY-MM-DD" de una fecha civil ("YYYY-MM-DD" o su medianoche UTC del backend); "" si no hay (`civilKeyOf`).
    static func claveCivil(_ texto: String?) -> String {
        guard let texto, let r = texto.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else { return "" }
        return String(texto[r])
    }

    private static func clave(_ anio: Int, _ mes: Int, _ dia: Int) -> String {
        String(format: "%04d-%02d-%02d", anio, mes, dia)
    }

    private static func partes(_ clave: String) -> (anio: Int, mes: Int, dia: Int) {
        let p = clave.split(separator: "-").compactMap { Int($0) }
        return (p.count > 0 ? p[0] : 1970, p.count > 1 ? p[1] : 1, p.count > 2 ? p[2] : 1)
    }

    /// Mediodía UTC del día: sirve para rotular la clave sin que ninguna zona la corra.
    static func mediodiaUTC(_ clave: String) -> Date {
        let p = partes(clave)
        return calendarioUTC.date(from: DateComponents(year: p.anio, month: p.mes, day: p.dia, hour: 12)) ?? .distantPast
    }

    private static func medianocheUTC(_ clave: String) -> Date {
        let p = partes(clave)
        return calendarioUTC.date(from: DateComponents(year: p.anio, month: p.mes, day: p.dia)) ?? .distantPast
    }

    /// Instante UTC de la medianoche local de `clave` en la zona (respeta el cambio de hora).
    static func inicioUTC(_ clave: String, zona: String) -> Date {
        let p = partes(clave)
        return calendario(zona).date(from: DateComponents(year: p.anio, month: p.mes, day: p.dia)) ?? medianocheUTC(clave)
    }

    static func sumar(_ clave: String, dias: Int) -> String {
        claveDia(medianocheUTC(clave).addingTimeInterval(Double(dias) * 86_400), zona: "UTC")
    }

    /// Días civiles de `desde` a `hasta` (negativo si `hasta` es anterior).
    static func diasEntre(_ desde: String, _ hasta: String) -> Int {
        Int((medianocheUTC(hasta).timeIntervalSince(medianocheUTC(desde)) / 86_400).rounded())
    }

    /// 0 = domingo.
    static func diaDeLaSemana(_ clave: String) -> Int {
        (calendarioUTC.component(.weekday, from: medianocheUTC(clave)) + 6) % 7
    }

    /// Domingo de la semana de `clave` (convención de EE. UU., la misma del portal).
    static func inicioDeSemana(_ clave: String) -> String { sumar(clave, dias: -diaDeLaSemana(clave)) }

    /// `cuantos` claves consecutivas desde `inicio`.
    static func dias(desde inicio: String, cuantos: Int) -> [String] {
        (0..<max(0, cuantos)).map { sumar(inicio, dias: $0) }
    }

    /// Semanas completas (domingo–sábado) que cubren el mes de `clave`.
    static func rejillaDelMes(_ clave: String) -> [String] {
        let primero = String(clave.prefix(7)) + "-01"
        let inicio = inicioDeSemana(primero)
        let ultimo = sumar(moverMes(primero, meses: 1), dias: -1)
        let fin = sumar(inicioDeSemana(ultimo), dias: 6)
        return dias(desde: inicio, cuantos: diasEntre(inicio, fin) + 1)
    }

    /// Primer día del mes siguiente (o anterior) a `clave`.
    static func moverMes(_ clave: String, meses: Int) -> String {
        let p = partes(clave)
        let total = p.anio * 12 + (p.mes - 1) + meses
        return self.clave(Int((Double(total) / 12).rounded(.down)), ((total % 12) + 12) % 12 + 1, 1)
    }

    /// Rango [medianoche de `primero`, medianoche del día después de `ultimo`) en ISO UTC.
    static func rango(primero: String, ultimo: String, zona: String) -> (from: String, to: String) {
        (FechasAPI.texto(inicioUTC(primero, zona: zona)), FechasAPI.texto(inicioUTC(sumar(ultimo, dias: 1), zona: zona)))
    }

    /// Hora del día (0–23) en la zona.
    static func horaDelDia(_ fecha: Date, zona: String) -> Int { calendario(zona).component(.hour, from: fecha) }
}

// MARK: - Textos

/// Textos de fecha y hora del calendario, en español y en la zona de la oficina (`DateFormatterService`).
struct FormatoCalendario: Equatable {
    /// Zona IANA de la oficina.
    let zona: String

    init(zona: String) { self.zona = FechasCalendario.zonaValida(zona) }

    private static let idioma = Locale(identifier: "es_US")
    private static let candado = NSLock()
    private static var formateadores: [String: DateFormatter] = [:]

    private static func formateador(_ patron: String, zona: String) -> DateFormatter {
        let llave = "\(patron)|\(zona)"
        candado.lock(); defer { candado.unlock() }
        if let f = formateadores[llave] { return f }
        let f = DateFormatter()
        f.locale = idioma
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = FechasCalendario.zonaHoraria(zona)
        f.dateFormat = patron
        f.amSymbol = "a. m."
        f.pmSymbol = "p. m."
        formateadores[llave] = f
        return f
    }

    private func texto(_ fecha: Date, _ patron: String) -> String { Self.formateador(patron, zona: zona).string(from: fecha) }
    private static func textoClave(_ clave: String, _ patron: String) -> String {
        formateador(patron, zona: "UTC").string(from: FechasCalendario.mediodiaUTC(clave))
    }
    private static func mayuscula(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private static func sinPunto(_ s: String) -> String { s.replacingOccurrences(of: ".", with: "") }

    // MARK: Zona

    /// "hora del este (ET)"; si el sistema no conoce el nombre, el id IANA tal cual (como el portal web).
    var nombreZona: String {
        let tz = FechasCalendario.zonaHoraria(zona)
        guard zona != FechasCalendario.zonaPorDefecto,
              let nombre = tz.localizedName(for: .generic, locale: Self.idioma), !nombre.isEmpty else {
            return zona == FechasCalendario.zonaPorDefecto ? "UTC" : zona
        }
        if let corto = tz.localizedName(for: .shortGeneric, locale: Locale(identifier: "en_US")),
           !corto.isEmpty, !corto.hasPrefix("GMT"), corto.count <= 5 {
            return "\(nombre) (\(corto))"
        }
        return nombre
    }

    /// "Horas en hora del este (ET)" — el "Times in {zone}" del portal.
    var leyendaZona: String { "Horas en \(nombreZona)" }

    // MARK: Instantes

    func claveDia(_ fecha: Date) -> String { FechasCalendario.claveDia(fecha, zona: zona) }
    func hoy(ahora: Date = .now) -> String { FechasCalendario.hoy(zona: zona, ahora: ahora) }

    /// "3:00 p. m."
    func hora(_ fecha: Date?) -> String { fecha.map { texto($0, "h:mm a") } ?? "" }
    /// "3:00" (la franja Mañana / Tarde / Noche o el sufijo ya dicen el resto).
    func horaCorta(_ fecha: Date?) -> String { fecha.map { texto($0, "h:mm") } ?? "" }
    /// "a. m." / "p. m."
    func sufijoHora(_ fecha: Date?) -> String { fecha.map { texto($0, "a") } ?? "" }
    func horaDelDia(_ fecha: Date) -> Int { FechasCalendario.horaDelDia(fecha, zona: zona) }

    /// "viernes, 20 de noviembre"
    func diaLargo(_ fecha: Date?) -> String { fecha.map { texto($0, "EEEE, d 'de' MMMM") } ?? "" }
    /// "vie, 20 nov" (con el año si no es el actual).
    func diaCorto(_ fecha: Date?, ahora: Date = .now) -> String {
        guard let fecha else { return "" }
        let mismoAnio = claveDia(fecha).prefix(4) == claveDia(ahora).prefix(4)
        return Self.sinPunto(texto(fecha, mismoAnio ? "EEE, d MMM" : "EEE, d MMM yyyy"))
    }
    /// "mar 24, 11:00 a. m." — para el botón "Continuar · …".
    func diaYHora(_ fecha: Date?) -> String {
        guard let fecha else { return "" }
        return "\(Self.sinPunto(texto(fecha, "EEE d"))), \(hora(fecha))"
    }
    /// "viernes, 20 de noviembre · 3:00 p. m. – 4:00 p. m."
    func cuando(inicio: Date?, fin: Date?) -> String {
        guard let inicio else { return "" }
        let dia = Self.mayuscula(diaLargo(inicio))
        guard let fin else { return "\(dia) · \(hora(inicio))" }
        return "\(dia) · \(hora(inicio)) – \(hora(fin))"
    }

    // MARK: Claves de día (no dependen de la zona)

    /// "Lun"
    static func diaSemanaCorto(_ clave: String) -> String { mayuscula(sinPunto(textoClave(clave, "EEE"))) }
    /// "20"
    static func numeroDia(_ clave: String) -> String { String(Int(clave.suffix(2)) ?? 0) }
    /// "Viernes 20"
    static func diaSemanaYNumero(_ clave: String) -> String { mayuscula(textoClave(clave, "EEEE d")) }
    /// "Viernes, 20 nov"
    static func diaConMes(_ clave: String) -> String { mayuscula(sinPunto(textoClave(clave, "EEEE, d MMM"))) }
    /// "viernes, 20 de noviembre" (VoiceOver).
    static func diaCompleto(_ clave: String) -> String { textoClave(clave, "EEEE, d 'de' MMMM") }
    /// "Noviembre 2026"
    static func mesYAnio(_ clave: String) -> String { mayuscula(textoClave(clave, "LLLL yyyy")) }
    /// "20 nov"
    static func diaYMes(_ clave: String) -> String { sinPunto(textoClave(clave, "d MMM")) }

    /// "16 – 22 nov, 2026" / "30 nov – 6 dic, 2026" (el `rangeLabel` del portal).
    static func rango(primero: String, ultimo: String) -> String {
        let mismoMes = primero.prefix(7) == ultimo.prefix(7)
        let inicio = mismoMes ? numeroDia(primero) : diaYMes(primero)
        return "\(inicio) – \(diaYMes(ultimo)), \(ultimo.prefix(4))"
    }

    // MARK: Duración y vencimientos

    /// "30 min", "1 h", "1 h 30 min" (`durationLabel`).
    static func duracion(_ minutos: Int) -> String {
        if minutos < 60 { return "\(minutos) min" }
        let horas = minutos / 60, resto = minutos % 60
        return resto == 0 ? "\(horas) h" : "\(horas) h \(resto) min"
    }

    /// Para un vencimiento: "hoy", "mañana", "ayer", "en 3 días", "hace 2 días".
    func vencimientoRelativo(_ claveDelDia: String, ahora: Date = .now) -> String {
        let dias = FechasCalendario.diasEntre(hoy(ahora: ahora), claveDelDia)
        switch dias {
        case 0: return "hoy"
        case 1: return "mañana"
        case -1: return "ayer"
        case let n where n > 1: return "en \(n) días"
        default: return "hace \(-dias) días"
        }
    }
}
