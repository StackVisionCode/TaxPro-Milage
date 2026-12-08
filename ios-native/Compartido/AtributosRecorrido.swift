import ActivityKit
import Foundation

/// Datos del recorrido que se ven fuera de la app (isla dinámica y pantalla de bloqueo).
/// Lo comparten la app, que inicia y actualiza la actividad, y la extensión, que la dibuja.
struct AtributosRecorrido: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Millas recorridas hasta ahora.
        var millas: Double
        /// Velocidad actual en millas por hora.
        var velocidad: Double
        var enPausa: Bool
        /// Segundos en movimiento al momento de la actualización (se muestra fijo mientras está en pausa).
        var segundos: Int
        /// Instante desde el que corre el cronómetro: ahora menos los segundos ya contados.
        var referencia: Date
    }

    /// "Negocios", "Médico"…
    var proposito: String
    /// Símbolo SF del propósito.
    var simbolo: String
}
