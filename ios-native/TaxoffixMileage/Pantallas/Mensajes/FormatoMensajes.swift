import SwiftUI

/// Fechas y tonos del chat (lista y hilo).
enum FormatoMensajes {
    static let region = Locale(identifier: "es_US")

    /// "2:14 PM"
    static func hora(_ fecha: Date) -> String {
        fecha.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(region))
    }

    /// Columna derecha de la lista: la hora si es de hoy, "Ayer" o "14 nov".
    static func enLista(_ fecha: Date?, calendario: Calendar = .current) -> String {
        guard let fecha else { return "" }
        if calendario.isDateInToday(fecha) { return hora(fecha) }
        if calendario.isDateInYesterday(fecha) { return "Ayer" }
        return fecha.formatted(Date.FormatStyle().day().month(.abbreviated).locale(region)).replacingOccurrences(of: ".", with: "")
    }

    /// Píldora de día del hilo: "Hoy", "Ayer", "lunes" (última semana) o "lun, 22 sep".
    static func dia(_ fecha: Date, calendario: Calendar = .current) -> String {
        if calendario.isDateInToday(fecha) { return "Hoy" }
        if calendario.isDateInYesterday(fecha) { return "Ayer" }
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: fecha), to: calendario.startOfDay(for: .now)).day ?? 99
        if dias < 7 {
            return fecha.formatted(Date.FormatStyle().weekday(.wide).locale(region)).capitalized(with: region)
        }
        return fecha.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).locale(region))
            .replacingOccurrences(of: ".", with: "")
    }

    /// "0:18"
    static func duracion(segundos: Double) -> String {
        let s = max(0, Int(segundos.rounded()))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// Tono pastel estable para una persona o conversación (mismo id, mismo color).
    static func tono(_ clave: String) -> TonoPastel {
        let tonos: [TonoPastel] = [.cielo, .menta, .lila, .mantequilla, .rosa]
        let suma = clave.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) % 9973 }
        return tonos[suma % tonos.count]
    }
}

/// Mosaico redondo con iniciales (o icono de grupo) y el punto de presencia.
struct AvatarChat: View {
    let nombre: String
    let clave: String
    var esGrupo = false
    var presencia: PresenciaChat?
    var lado: CGFloat = Medidas.ladoMosaico

    var body: some View {
        Group {
            if esGrupo {
                Mosaico(simbolo: "building.2", tono: FormatoMensajes.tono(clave), forma: .circular, lado: lado)
            } else {
                Mosaico(iniciales: Mosaico.iniciales(de: nombre), tono: FormatoMensajes.tono(clave), forma: .circular, lado: lado)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let presencia {
                Circle()
                    .fill(presencia.enLinea ? Paleta.verdeVivo : presencia.ocupado ? Paleta.mantequillaTinta : Paleta.flecha)
                    .frame(width: 11, height: 11)
                    .overlay { Circle().stroke(Paleta.tarjeta, lineWidth: 2) }
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Pantalla completa para cuando el módulo no está disponible (plan o permiso).
struct MensajesNoDisponible: View {
    let motivo: MotivoMensajesNoDisponible

    var body: some View {
        Tarjeta {
            EstadoVacio(simbolo: "lock", titulo: motivo.titulo, mensaje: motivo.mensaje)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        }
    }
}
