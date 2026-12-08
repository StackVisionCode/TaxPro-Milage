import SwiftUI

// Cómo se enruta el botón "Abrir" de una notificación.
//
// `Notificacion.destino` devuelve un `DestinoNotificacion` (un caso por sección del portal, con sus ids):
// nunca una URL. Quien conoce la navegación de la app instala UNA vez el manejador, por ejemplo en el
// contenedor principal:
//
//     ContenedorPrincipal()
//         .alAbrirDestinoNotificacion { destino in
//             switch destino {
//             case .conversacion(let id):
//                 dependencias.mensajes.conversacionPorAbrir = id   // PantallaMensajes la abre
//                 estadoApp.pestana = .chat
//             case .solicitud(let id): …   // empujar PantallaSolicitudes, etc.
//             …
//             }
//         }
//
// Si nadie lo instala, las notificaciones siguen funcionando: una conversación se abre en la pestaña Chat y
// para el resto se le dice a la persona en qué sección está (no hay botón muerto).

private struct ClaveAbrirDestinoNotificacion: EnvironmentKey {
    static let defaultValue: (@MainActor (DestinoNotificacion) -> Void)? = nil
}

extension EnvironmentValues {
    /// Manejador que lleva a la pantalla de un `DestinoNotificacion`; nil si nadie lo instaló.
    var abrirDestinoNotificacion: (@MainActor (DestinoNotificacion) -> Void)? {
        get { self[ClaveAbrirDestinoNotificacion.self] }
        set { self[ClaveAbrirDestinoNotificacion.self] = newValue }
    }
}

extension View {
    /// Instala el manejador de los enlaces "Abrir" de las notificaciones para todo lo que cuelga de esta vista.
    func alAbrirDestinoNotificacion(_ manejador: @escaping @MainActor (DestinoNotificacion) -> Void) -> some View {
        environment(\.abrirDestinoNotificacion, manejador)
    }
}

/// Textos y tonos de las notificaciones en pantalla.
enum FormatoNotificaciones {
    static let region = Locale(identifier: "es_US")

    /// "ahora", "hace 5 min", "hace 2 h", "Ayer", "hace 3 d" o "14 nov".
    static func relativo(_ fecha: Date, ahora: Date = .now, calendario: Calendar = .current) -> String {
        let minutos = Int(ahora.timeIntervalSince(fecha) / 60)
        if minutos < 1 { return "ahora" }
        if minutos < 60 { return "hace \(minutos) min" }
        if calendario.isDate(fecha, inSameDayAs: ahora) || minutos < 60 * 6 { return "hace \(minutos / 60) h" }
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: fecha), to: calendario.startOfDay(for: ahora)).day ?? 0
        if dias <= 1 { return "Ayer" }
        if dias < 7 { return "hace \(dias) d" }
        return fecha.formatted(Date.FormatStyle().day().month(.abbreviated).locale(region)).replacingOccurrences(of: ".", with: "")
    }

    /// "20 nov 2026, 10:00 a. m."
    static func absoluto(_ fecha: Date) -> String {
        fecha.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(region))
    }

    /// Grupo de la lista: Hoy, Ayer, Esta semana, Anteriores.
    static func grupo(_ fecha: Date, ahora: Date = .now, calendario: Calendar = .current) -> String {
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: fecha), to: calendario.startOfDay(for: ahora)).day ?? 0
        if dias <= 0 { return "Hoy" }
        if dias == 1 { return "Ayer" }
        return dias <= 6 ? "Esta semana" : "Anteriores"
    }

    static func tono(_ tono: VistaTipoNotificacion.Tono) -> TonoPastel {
        switch tono {
        case .cielo: return .cielo
        case .menta: return .menta
        case .lila: return .lila
        case .mantequilla: return .mantequilla
        case .rosa: return .rosa
        case .neutro: return .neutro
        }
    }
}

/// Notificaciones de un mismo grupo de fecha, en el orden en que llegaron.
struct GrupoNotificaciones: Identifiable {
    let titulo: String
    var notificaciones: [Notificacion]
    var id: String { titulo }

    static func agrupar(_ lista: [Notificacion], ahora: Date = .now) -> [GrupoNotificaciones] {
        var grupos: [GrupoNotificaciones] = []
        for notificacion in lista {
            let titulo = FormatoNotificaciones.grupo(notificacion.createdAtUtc, ahora: ahora)
            if let i = grupos.firstIndex(where: { $0.titulo == titulo }) {
                grupos[i].notificaciones.append(notificacion)
            } else {
                grupos.append(GrupoNotificaciones(titulo: titulo, notificaciones: [notificacion]))
            }
        }
        return grupos
    }
}
