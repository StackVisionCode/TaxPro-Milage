import Foundation

/// Fechas de la API: texto ISO 8601 (el backend .NET manda hasta 7 decimales de segundo).
enum FechasAPI {
    private static let conFraccion: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Igual que `Date.toISOString()` de JavaScript: UTC con milisegundos.
    static func texto(_ fecha: Date) -> String { conFraccion.string(from: fecha) }
    static func texto(ms: Double) -> String { texto(fecha(ms: ms)) }
    static func fecha(ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
    /// Milisegundos desde 1970, como `Date.now()` de JavaScript.
    static func ms(_ fecha: Date = .now) -> Double { (fecha.timeIntervalSince1970 * 1000).rounded(.down) }

    static func fecha(_ texto: String) -> Date? {
        var s = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("T") { s += "T00:00:00" }
        // Zona horaria: Z, ±hh:mm o ±hhmm; si falta, se toma UTC
        var zona = "Z"
        if s.hasSuffix("Z") || s.hasSuffix("z") {
            s = String(s.dropLast())
        } else if let r = s.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) {
            zona = String(s[r])
            if !zona.contains(":") { zona.insert(":", at: zona.index(zona.startIndex, offsetBy: 3)) }
            s = String(s[..<r.lowerBound])
        }
        // Fracción de segundo: exactamente 3 dígitos
        var milis = "000"
        if let punto = s.firstIndex(of: ".") {
            let digitos = s[s.index(after: punto)...].prefix(3)
            milis = String(digitos).padding(toLength: 3, withPad: "0", startingAt: 0)
            s = String(s[..<punto])
        }
        if s.count == 16 { s += ":00" }   // sin segundos: 2026-11-19T10:30
        return conFraccion.date(from: "\(s).\(milis)\(zona)")
    }
}

extension JSONDecoder {
    /// Decodificador de la API: fechas ISO tolerantes (texto vacío o inválido = 1970, para no tumbar toda la respuesta).
    static let api: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let ms = try? c.decode(Double.self) { return FechasAPI.fecha(ms: ms) }
            let texto = try c.decode(String.self)
            return FechasAPI.fecha(texto) ?? Date(timeIntervalSince1970: 0)
        }
        return d
    }()
}

extension JSONEncoder {
    /// Codificador de la API: fechas como `toISOString()` y claves ordenadas (contenido estable entre reintentos).
    static let api: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { fecha, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(FechasAPI.texto(fecha))
        }
        return e
    }()
}

/// Valor JSON cualquiera. La cola de recorridos guarda el cuerpo exacto de cada petición para repetirlo idéntico.
enum ValorJSON: Codable, Equatable {
    case nulo
    case booleano(Bool)
    case numero(Double)
    case texto(String)
    case lista([ValorJSON])
    case objeto([String: ValorJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let b = try? c.decode(Bool.self) { self = .booleano(b) }
        else if let n = try? c.decode(Double.self) { self = .numero(n) }
        else if let t = try? c.decode(String.self) { self = .texto(t) }
        else if let l = try? c.decode([ValorJSON].self) { self = .lista(l) }
        else { self = .objeto(try c.decode([String: ValorJSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nulo: try c.encodeNil()
        case .booleano(let b): try c.encode(b)
        case .numero(let n):
            // Los enteros (secuencias) viajan sin decimales
            if n.rounded() == n, abs(n) < 9_007_199_254_740_992 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .texto(let t): try c.encode(t)
        case .lista(let l): try c.encode(l)
        case .objeto(let o): try c.encode(o)
        }
    }

    subscript(_ clave: String) -> ValorJSON? {
        if case .objeto(let o) = self { return o[clave] }
        return nil
    }
    var comoTexto: String? {
        switch self {
        case .texto(let t): return t
        case .numero(let n): return n.rounded() == n ? String(Int64(n)) : String(n)
        default: return nil
        }
    }
    static func entero(_ n: Int) -> ValorJSON { .numero(Double(n)) }
}

/// Envoltura de respuesta antigua (`IApiResponse` / `ApiResponse<T>`). Los endpoints `/mobile` devuelven el DTO directo.
struct RespuestaAPI<T: Decodable>: Decodable {
    var success: Bool?
    var message: String?
    var data: T?
    var errors: [String]?
}

/// Respuesta sin cuerpo (204).
struct Vacio: Codable, Equatable { init() {} }
