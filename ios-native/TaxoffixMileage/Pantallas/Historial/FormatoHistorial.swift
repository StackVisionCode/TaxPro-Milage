import Foundation
import SwiftUI

/// Textos del historial y del detalle, con el mismo formato que los ayudantes de `history.page.ts`
/// y `trip-detail.page.ts` de la app híbrida.
enum FormatoHistorial {
    private static let espanol = Locale(identifier: "es")
    private static let ingles = Locale(identifier: "en_US")

    private static func formato(_ patron: String, _ region: Locale) -> DateFormatter {
        let f = DateFormatter()
        f.locale = region
        f.dateFormat = patron
        return f
    }

    private static let fechaLargaFormato = formato("EEEE, d 'de' MMMM yyyy", espanol)
    private static let horaFormato = formato("h:mm a", ingles)
    private static let diaFormato = formato("EEEE, d 'de' MMMM", espanol)
    private static let diaConAnioFormato = formato("EEEE, d 'de' MMMM 'de' yyyy", espanol)

    private static let decimales: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = ingles
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        return f
    }()

    /// `format(fecha, "EEEE, d 'de' MMMM yyyy", { locale: es })`: "jueves, 19 de noviembre 2026".
    static func fechaLarga(_ fecha: Date) -> String { fechaLargaFormato.string(from: fecha) }

    /// `format(fecha, 'h:mm a')`: "8:15 AM".
    static func hora(_ fecha: Date?) -> String {
        guard let fecha else { return "" }
        return horaFormato.string(from: fecha)
    }

    /// Título de un grupo de días: "Hoy", "Ayer" o la fecha ("Miércoles, 18 de noviembre").
    static func tituloDia(_ dia: Date, ahora: Date = .now) -> String {
        let calendario = Calendar.current
        if calendario.isDate(dia, inSameDayAs: ahora) { return "Hoy" }
        if let ayer = calendario.date(byAdding: .day, value: -1, to: ahora), calendario.isDate(dia, inSameDayAs: ayer) { return "Ayer" }
        let mismoAnio = calendario.component(.year, from: dia) == calendario.component(.year, from: ahora)
        let texto = (mismoAnio ? diaFormato : diaConAnioFormato).string(from: dia)
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    /// `formatDuration` del historial: "1h 5m" o "24 min".
    static func duracion(_ segundos: Double) -> String {
        let total = Int(max(0, segundos))
        let horas = total / 3600, minutos = (total % 3600) / 60
        return horas > 0 ? "\(horas)h \(minutos)m" : "\(minutos) min"
    }

    /// `formatDurationShort` del detalle: "1h 5m", "24m" o "0m".
    static func duracionCorta(_ segundos: Double) -> String {
        let total = Int(max(0, segundos))
        let horas = total / 3600, minutos = (total % 3600) / 60
        return horas > 0 ? "\(horas)h \(minutos)m" : "\(minutos)m"
    }

    /// Duración para VoiceOver: "1 hora 5 minutos".
    static func duracionHablada(_ segundos: Double) -> String {
        let total = Int(max(0, segundos))
        let horas = total / 3600, minutos = (total % 3600) / 60
        let textoMinutos = "\(minutos) \(minutos == 1 ? "minuto" : "minutos")"
        return horas > 0 ? "\(horas) \(horas == 1 ? "hora" : "horas") \(textoMinutos)" : textoMinutos
    }

    /// `toFixed(n)`.
    static func fijo(_ valor: Double, _ digitos: Int = 2) -> String { String(format: "%.\(digitos)f", valor) }

    /// Tubería `number:'1.n-n'` de Angular (en-US, con separador de miles).
    static func numero(_ valor: Double, _ digitos: Int = 2) -> String {
        decimales.minimumFractionDigits = digitos
        decimales.maximumFractionDigits = digitos
        return decimales.string(from: NSNumber(value: valor)) ?? fijo(valor, digitos)
    }

    /// `calculateTripDeduction` del historial: "8.36 USD"; nil sin importe ("Sin tarifa").
    static func deduccionFila(_ viaje: Viaje) -> String? {
        guard let importe = viaje.estimatedAmount else { return nil }
        return "\(fijo(importe)) \(viaje.currency ?? "")".trimmingCharacters(in: .whitespaces)
    }

    /// Píldora del detalle: "6.36 USD" o "Sin tarifa".
    static func deduccionDetalle(_ viaje: Viaje) -> String {
        guard let importe = viaje.estimatedAmount else { return sinTarifa }
        return "\(numero(importe)) \(viaje.currency ?? "")".trimmingCharacters(in: .whitespaces)
    }

    /// Total del período: "$33.10" o "Sin estimación".
    static func deduccionTotal(_ total: Double?) -> String {
        total.map { "$" + fijo($0) } ?? sinEstimacion
    }

    static let sinTarifa = "Sin tarifa"
    static let sinEstimacion = "Sin estimación"
    static let esperaSincronizacion = "Espera a que el recorrido se sincronice."

    /// Texto que comparte `shareTrip` del detalle, tal cual.
    static func textoParaCompartir(_ viaje: Viaje) -> String {
        let deduccion = viaje.estimatedAmount.map { "\(fijo($0)) \(viaje.currency ?? "")" } ?? Deducciones.sinTarifa
        return """
        📍 TaxOffix - Resumen de Viaje

        📅 Fecha: \(fechaLarga(viaje.startTime))
        🚗 Distancia: \(fijo(viaje.distanceMiles)) millas
        ⏱️ Duración: \(duracionCorta(viaje.durationSeconds))
        🏷️ Propósito: \(viaje.purpose.etiqueta)
        💰 Deducción estimada: \(deduccion)

        Registrado con TaxOffix
        """
    }

    static let asuntoCompartir = "Resumen de Viaje"
}

extension PropositoViaje {
    /// Tono pastel del propósito en el historial y el detalle.
    var tonoHistorial: TonoPastel {
        switch self {
        case .negocios: return .cielo
        case .medico: return .mantequilla
        case .beneficencia: return .rosa
        case .mudanza: return .lila
        case .personal: return .neutro
        }
    }
}

// MARK: - Compartir

/// Texto listo para la hoja de compartir del sistema.
struct TextoCompartidoViaje: Identifiable {
    let id = UUID()
    let texto: String

    init(_ viaje: Viaje) { texto = FormatoHistorial.textoParaCompartir(viaje) }
}

/// Hoja de compartir del sistema con el resumen del viaje (equivale a `Share.share` de Capacitor).
struct HojaCompartirViaje: UIViewControllerRepresentable {
    let contenido: TextoCompartidoViaje

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [ElementoCompartido(texto: contenido.texto)], applicationActivities: nil)
    }

    func updateUIViewController(_ controlador: UIActivityViewController, context: Context) {}

    /// Lleva el texto y, para el correo, el asunto "Resumen de Viaje".
    private final class ElementoCompartido: NSObject, UIActivityItemSource {
        let texto: String
        init(texto: String) { self.texto = texto }

        func activityViewControllerPlaceholderItem(_ controlador: UIActivityViewController) -> Any { texto }
        func activityViewController(_ controlador: UIActivityViewController, itemForActivityType tipo: UIActivity.ActivityType?) -> Any? { texto }
        func activityViewController(_ controlador: UIActivityViewController, subjectForActivityType tipo: UIActivity.ActivityType?) -> String {
            FormatoHistorial.asuntoCompartir
        }
    }
}

extension View {
    /// Presenta la hoja de compartir cuando `contenido` deja de ser nil.
    func hojaCompartirViaje(_ contenido: Binding<TextoCompartidoViaje?>) -> some View {
        sheet(item: contenido) { elemento in
            HojaCompartirViaje(contenido: elemento)
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }
}
