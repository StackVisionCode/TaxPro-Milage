import Foundation

// Lógica pura de Solicitudes: filtros, orden, progreso, vencimiento relativo y "paso siguiente".
// Espejo de `customer-requests/requests.logic.ts`, de los cálculos de `customer-requests.component.ts`,
// de `pending-requests-badge.service.ts` y de la parte de solicitudes de `customer-dashboard/home.logic.ts`.

// MARK: - Fechas civiles

/// Fechas de vencimiento: días civiles en la zona de la oficina (`office-time.util.ts`).
enum FechasSolicitudes {
    private static let utc = TimeZone(identifier: "UTC") ?? .gmt
    private static var calendarioUTC: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = utc
        return calendario
    }

    /// `civilKeyOf`: los primeros `YYYY-MM-DD` de una fecha del API (`dueOn`, o `dueAtUtc` en datos antiguos).
    static func claveCivil(_ valor: String?) -> String? {
        guard let valor, let rango = valor.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else { return nil }
        return String(valor[rango])
    }

    /// `YYYY-MM-DD` de hoy en esa zona.
    static func claveDeHoy(zona: String, ahora: Date = .now) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: zona) ?? utc
        let p = calendario.dateComponents([.year, .month, .day], from: ahora)
        return String(format: "%04d-%02d-%02d", p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }

    /// Medianoche UTC de una clave civil; nil si la fecha no existe (30 de febrero).
    static func fecha(deClave clave: String) -> Date? {
        let partes = clave.split(separator: "-").compactMap { Int($0) }
        guard partes.count == 3 else { return nil }
        return calendarioUTC.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2]))
    }

    /// Clave civil de un instante leído en UTC.
    static func clave(_ fecha: Date) -> String {
        let p = calendarioUTC.dateComponents([.year, .month, .day], from: fecha)
        return String(format: "%04d-%02d-%02d", p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }

    /// `dueDaysFromToday`: 0 vence hoy, -1 venció ayer. nil si no hay fecha.
    static func diasHastaVencer(_ vence: String?, zona: String, ahora: Date = .now) -> Int? {
        guard let clave = claveCivil(vence), let hasta = fecha(deClave: clave),
              let desde = fecha(deClave: claveDeHoy(zona: zona, ahora: ahora)) else { return nil }
        return Int((hasta.timeIntervalSince(desde) / 86_400).rounded())
    }

    /// Orden fijo día-mes (el de `es_US` pondría "nov 28").
    private static func formato(_ patron: String) -> DateFormatter {
        let formato = DateFormatter()
        formato.locale = Locale(identifier: "es")
        formato.timeZone = utc
        formato.dateFormat = patron
        return formato
    }
    private static let formatoCorto = formato("d MMM")
    private static let formatoMedio = formato("d MMM yyyy")

    /// "28 nov".
    static func corta(_ valor: String?) -> String? {
        guard let clave = claveCivil(valor), let fecha = fecha(deClave: clave) else { return nil }
        return formatoCorto.string(from: fecha).replacingOccurrences(of: ".", with: "")
    }

    /// "28 nov 2026".
    static func media(_ valor: String?) -> String? {
        guard let clave = claveCivil(valor), let fecha = fecha(deClave: clave) else { return nil }
        return formatoMedio.string(from: fecha).replacingOccurrences(of: ".", with: "")
    }

    static func instante(_ valor: String?) -> Date? { valor.flatMap(FechasAPI.fecha) }
}

// MARK: - Tipos de la lista

enum TonoSolicitud: Equatable { case info, peligro, aviso, exito, neutro }

/// Filtro de la bandeja: `todo` / `submitted` / `all`.
enum FiltroSolicitudes: String, CaseIterable, Identifiable, Hashable {
    case porHacer, enviadas, todas
    var id: String { rawValue }
}

/// Una tarjeta de la bandeja: formulario o solicitud de documento.
enum ElementoSolicitud: Identifiable, Equatable {
    case formulario(ResumenFormulario)
    case documento(SolicitudDocumento)

    var id: String {
        switch self {
        case .formulario(let f): return "form:\(f.id)"
        case .documento(let d): return "documents:\(d.id)"
        }
    }
    var dueAtUtc: String? {
        switch self {
        case .formulario(let f): return f.dueAtUtc
        case .documento(let d): return d.dueAtUtc
        }
    }
}

/// Vencimiento relativo (`dueInfo`) con su fecha corta.
struct VencimientoSolicitud: Equatable {
    var dias: Int
    /// "Vence hoy", "Vence mañana", "Vence en N días" o "Vencida hace N días".
    var etiqueta: String
    /// "28 nov".
    var fecha: String
    var tono: TonoSolicitud
    var vencida: Bool { dias < 0 }
}

/// Números de avance que la app puede mostrar fuera de la pantalla (inicio, insignias).
struct ProgresoSolicitudes: Equatable {
    /// "X de N completas" como en la bandeja web: documentos aceptados + formularios enviados o completados.
    var completas = 0
    /// Todo lo no cancelado.
    var total = 0
    // Segmentos del panel web (`progressSegments`): un formulario enviado cuenta aquí como "en revisión".
    var aceptadas = 0
    var enRevision = 0
    var porHacer = 0
    var noAceptadas = 0

    var fraccion: Double { total > 0 ? Double(completas) / Double(total) : 0 }
}

/// El paso siguiente que el inicio puede proponer, ya ordenado por la regla de prioridad del panel web.
enum PasoSiguienteSolicitudes: Identifiable, Equatable {
    enum Motivo: Equatable { case vencida, conFecha, sinFecha }

    /// Subir el documento de una solicitud pendiente.
    case subir(SolicitudDocumento, Motivo)
    /// Completar un formulario (o revisar los cambios pedidos).
    case formulario(ResumenFormulario, Motivo)
    /// Ver por qué no se aceptó (la solicitud queda cerrada: no admite otra subida).
    case rechazada(SolicitudDocumento)

    var id: String {
        switch self {
        case .subir(let s, _): return "subir:\(s.id)"
        case .formulario(let f, _): return "formulario:\(f.id)"
        case .rechazada(let s): return "rechazada:\(s.id)"
        }
    }
    /// Posición en la regla del panel web (1 reunión en vivo, 2 vencidas, 3 con fecha, 4 reunión en 24 h,
    /// 5 sin fecha, 6 mensajes sin leer, 7 rechazadas): sirve para mezclarlo con pasos de otros módulos.
    var prioridad: Int {
        switch self {
        case .subir(_, let m), .formulario(_, let m): return m == .vencida ? 2 : (m == .conFecha ? 3 : 5)
        case .rechazada: return 7
        }
    }
    var titulo: String {
        switch self {
        case .subir(let s, _): return "Sube \(s.title)"
        case .formulario(let f, _):
            return f.status == .returned ? "Revisa los cambios de \(f.title)" : "Completa \(f.title)"
        case .rechazada(let s): return "Mira por qué no se aceptó \(s.title)"
        }
    }
    var tituloAccion: String {
        switch self {
        case .subir: return "Subir documento"
        case .formulario(let f, _):
            return f.status == .returned ? "Revisar cambios" : (f.progressPercent > 0 ? "Continuar formulario" : "Empezar")
        case .rechazada: return "Ver motivo"
        }
    }
    /// Para `.formulario`: id con el que abrir `PantallaFormulario(idSolicitud:)`. El resto abre `PantallaSolicitudes`.
    var idFormulario: String? {
        if case .formulario(let f, _) = self { return f.id }
        return nil
    }
    /// Fecha de vencimiento del API (`dueOn` o `dueAtUtc`), para armar la etiqueta con `LogicaSolicitudes.vencimiento`.
    var vence: String? {
        switch self {
        case .subir(let s, _): return s.dueOn ?? s.dueAtUtc
        case .formulario(let f, _): return f.dueOn ?? f.dueAtUtc
        case .rechazada: return nil
        }
    }
}

// MARK: - Cálculos

enum LogicaSolicitudes {
    static let tamanoPagina = 10

    /// `dueInfo` + fecha corta. `vence` = `dueOn ?? dueAtUtc`.
    static func vencimiento(_ vence: String?, zona: String, ahora: Date = .now) -> VencimientoSolicitud? {
        guard let dias = FechasSolicitudes.diasHastaVencer(vence, zona: zona, ahora: ahora),
              let fecha = FechasSolicitudes.corta(vence) else { return nil }
        let etiqueta: String
        let tono: TonoSolicitud
        if dias < 0 {
            etiqueta = "Vencida hace \(-dias) \(dias == -1 ? "día" : "días")"
            tono = .peligro
        } else if dias == 0 {
            etiqueta = "Vence hoy"
            tono = .aviso
        } else if dias == 1 {
            etiqueta = "Vence mañana"
            tono = .aviso
        } else {
            etiqueta = "Vence en \(dias) días"
            tono = .neutro
        }
        return VencimientoSolicitud(dias: dias, etiqueta: etiqueta, fecha: fecha, tono: tono)
    }

    /// Estado con el que se muestra una solicitud: recién enviada cuenta como "en revisión" hasta recargar.
    static func estadoEfectivo(_ solicitud: SolicitudDocumento, enviadas: Set<String>) -> EstadoSolicitudDocumento {
        enviadas.contains(solicitud.id) && solicitud.status == .pending ? .submitted : solicitud.status
    }

    private static func coincide(_ formulario: ResumenFormulario, _ filtro: FiltroSolicitudes) -> Bool {
        switch filtro {
        case .todas: return true
        case .enviadas: return formulario.status == .submitted || formulario.status == .completed
        case .porHacer: return formulario.status == .pending || formulario.status == .returned
        }
    }

    private static func coincide(_ estado: EstadoSolicitudDocumento, _ filtro: FiltroSolicitudes) -> Bool {
        switch filtro {
        case .todas: return true
        case .enviadas: return estado == .submitted || estado == .accepted
        case .porHacer: return estado == .pending || estado == .rejected
        }
    }

    /// `visibleRequests`: formularios y documentos del filtro, lo vencido primero y luego por vencimiento.
    static func visibles(solicitudes: [SolicitudDocumento], formularios: [ResumenFormulario], filtro: FiltroSolicitudes,
                         enviadas: Set<String>, zona: String, ahora: Date = .now) -> [ElementoSolicitud] {
        var elementos: [(urgencia: Double, elemento: ElementoSolicitud)] = []
        for formulario in formularios where coincide(formulario, filtro) {
            let urgencia = formulario.isOverdue ? -Double.infinity
                : (FechasSolicitudes.instante(formulario.dueAtUtc)?.timeIntervalSince1970 ?? .infinity)
            elementos.append((urgencia, .formulario(formulario)))
        }
        for solicitud in solicitudes where coincide(estadoEfectivo(solicitud, enviadas: enviadas), filtro) {
            let vencida = solicitud.dueAtUtc != nil
                && (FechasSolicitudes.diasHastaVencer(solicitud.dueOn ?? solicitud.dueAtUtc, zona: zona, ahora: ahora) ?? 0) < 0
            let urgencia = vencida ? -Double.infinity
                : (FechasSolicitudes.instante(solicitud.dueAtUtc)?.timeIntervalSince1970 ?? .infinity)
            elementos.append((urgencia, .documento(solicitud)))
        }
        // Orden estable, como `Array.prototype.sort`
        return elementos.enumerated()
            .sorted { $0.element.urgencia != $1.element.urgencia ? $0.element.urgencia < $1.element.urgencia : $0.offset < $1.offset }
            .map(\.element.elemento)
    }

    /// `combinedProgress` (bandeja) + `progressSegments` (panel).
    static func progreso(solicitudes: [SolicitudDocumento], formularios: [ResumenFormulario]) -> ProgresoSolicitudes {
        var p = ProgresoSolicitudes()
        for solicitud in solicitudes where solicitud.status != .cancelled {
            p.total += 1
            switch solicitud.status {
            case .accepted:
                p.completas += 1
                p.aceptadas += 1
            case .submitted: p.enRevision += 1
            case .rejected: p.noAceptadas += 1
            default: p.porHacer += 1
            }
        }
        for formulario in formularios where formulario.status != .cancelled {
            p.total += 1
            switch formulario.status {
            case .completed:
                p.completas += 1
                p.aceptadas += 1
            case .submitted:
                p.completas += 1
                p.enRevision += 1
            default: p.porHacer += 1
            }
        }
        return p
    }

    /// Conteo del badge: lo mismo que el filtro "Por hacer" (una rechazada también pide acción).
    static func pendientes(solicitudes: [SolicitudDocumento], formularios: [ResumenFormulario]) -> Int {
        solicitudes.filter { $0.status == .pending || $0.status == .rejected }.count
            + formularios.filter { $0.status == .pending || $0.status == .returned }.count
    }

    /// Candidatos de `computeNextStep` que salen de Solicitudes, en su orden: vencidas (la más vencida primero),
    /// con fecha (la más próxima), sin fecha (formularios devueltos, formularios, documentos por antigüedad) y rechazadas.
    static func pasosSiguientes(solicitudes: [SolicitudDocumento], formularios: [ResumenFormulario],
                                ahora: Date = .now) -> [PasoSiguienteSolicitudes] {
        let pendientes = solicitudes.filter { $0.status == .pending }
        let porLlenar = formularios.filter { $0.status == .pending || $0.status == .returned }
        func instante(_ texto: String?) -> Date { FechasSolicitudes.instante(texto) ?? .distantFuture }

        var conFecha: [(Date, Int, (PasoSiguienteSolicitudes.Motivo) -> PasoSiguienteSolicitudes)] = []
        for solicitud in pendientes where solicitud.dueAtUtc != nil {
            conFecha.append((instante(solicitud.dueAtUtc), conFecha.count, { .subir(solicitud, $0) }))
        }
        for formulario in porLlenar where formulario.dueAtUtc != nil {
            conFecha.append((instante(formulario.dueAtUtc), conFecha.count, { .formulario(formulario, $0) }))
        }
        conFecha.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }

        var pasos = conFecha.filter { $0.0 < ahora }.map { $0.2(.vencida) }
        pasos += conFecha.filter { $0.0 >= ahora }.map { $0.2(.conFecha) }
        let sinFecha = porLlenar.filter { $0.dueAtUtc == nil }
        pasos += sinFecha.filter { $0.status == .returned }.map { .formulario($0, .sinFecha) }
        pasos += sinFecha.filter { $0.status != .returned }.map { .formulario($0, .sinFecha) }
        pasos += pendientes.filter { $0.dueAtUtc == nil }
            .enumerated()
            .sorted { instante($0.element.createdAtUtc) != instante($1.element.createdAtUtc)
                ? instante($0.element.createdAtUtc) < instante($1.element.createdAtUtc) : $0.offset < $1.offset }
            .map { .subir($0.element, .sinFecha) }
        pasos += solicitudes.filter { $0.status == .rejected }.map { .rechazada($0) }
        return pasos
    }

    /// `formatBytes`.
    static func tamano(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(Int((Double(bytes) / 1024).rounded())) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }
}
