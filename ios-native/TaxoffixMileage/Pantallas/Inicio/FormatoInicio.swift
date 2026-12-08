import Foundation

/// Formatos del inicio, iguales a los de `dashboard.page.ts` y su plantilla.
enum FormatoInicio {
    /// Los pipes `currency` y `number` de la app híbrida usan la configuración regional en-US.
    private static let regionNumeros = Locale(identifier: "en_US")
    private static let regionFechas = Locale(identifier: "es_ES")

    /// `currency:'USD':'symbol':'1.2-2'` → "$1,248.50".
    static func moneda(_ importe: Double) -> String {
        importe.formatted(.currency(code: Entorno.App.moneda).precision(.fractionLength(2)).locale(regionNumeros))
    }

    /// `number:'1.d-d'` → "277.9", "12.48", "1,205".
    static func numero(_ valor: Double, decimales: Int) -> String {
        valor.formatted(.number.precision(.fractionLength(decimales)).locale(regionNumeros))
    }

    /// Millas con unidad: "12.48 mi".
    static func millas(_ valor: Double, decimales: Int) -> String {
        "\(numero(valor, decimales: decimales)) mi"
    }

    private static let formatoFecha: DateFormatter = {
        let formato = DateFormatter()
        formato.locale = regionFechas
        formato.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formato
    }()

    /// `formatDate`: día de la semana corto, día y mes corto → "vie, 20 nov".
    static func fecha(_ fecha: Date) -> String { formatoFecha.string(from: fecha) }

    /// `formatDuration`: "1h 5m" o "24 min".
    static func duracion(_ segundos: Double) -> String {
        let total = Int(max(0, segundos))
        let horas = total / 3600
        let minutos = (total % 3600) / 60
        return horas > 0 ? "\(horas)h \(minutos)m" : "\(minutos) min"
    }

    private static let formatoFechaLarga: DateFormatter = {
        let formato = DateFormatter()
        formato.locale = regionFechas
        formato.dateFormat = "EEEE d MMM"
        return formato
    }()

    private static let formatoMes: DateFormatter = {
        let formato = DateFormatter()
        formato.locale = regionFechas
        formato.dateFormat = "MMM"
        return formato
    }()

    /// Línea de fecha del saludo: "Viernes 20 nov".
    static func fechaLarga(_ fecha: Date = .now) -> String {
        let texto = formatoFechaLarga.string(from: fecha).replacingOccurrences(of: ".", with: "")
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    /// Mes corto en minúsculas, para "Millas en nov".
    static func mesCorto(_ fecha: Date = .now) -> String {
        formatoMes.string(from: fecha).replacingOccurrences(of: ".", with: "")
    }

    /// `getGreeting`.
    static func saludo(_ ahora: Date = .now) -> String {
        let hora = Calendar.current.component(.hour, from: ahora)
        if hora < 12 { return "Buenos días" }
        if hora < 18 { return "Buenas tardes" }
        return "Buenas noches"
    }
}
