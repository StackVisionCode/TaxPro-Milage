import ActivityKit
import Foundation
import Observation

/// Lleva el recorrido en curso a la isla dinámica y a la pantalla de bloqueo (Live Activity).
/// Observa el estado del `ServicioTracking` directamente, sin pasar por ninguna vista, para que siga
/// actualizando con la app en segundo plano mientras el GPS la mantiene viva.
@MainActor
final class ActividadRecorrido {
    static let compartida = ActividadRecorrido()

    private var actividad: Activity<AtributosRecorrido>?
    private weak var servicio: (any ServicioTracking)?
    private var ultimo: AtributosRecorrido.ContentState?
    private var ultimoEnvio = Date.distantPast

    private init() {}

    /// Empieza a seguir al servicio. Llamarlo otra vez con el mismo servicio no hace nada.
    func observar(_ servicio: any ServicioTracking) {
        guard self.servicio !== servicio else { return }
        self.servicio = servicio
        // Una actividad que quedó de una ejecución anterior (app cerrada a la fuerza) se retoma o se cierra
        actividad = Activity<AtributosRecorrido>.activities.first
        seguir()
    }

    private func seguir() {
        guard let servicio else { return }
        let estado = withObservationTracking { servicio.estado } onChange: { [weak self] in
            Task { @MainActor in self?.seguir() }
        }
        aplicar(estado)
    }

    private func aplicar(_ estado: EstadoTracking) {
        guard estado.isTracking else {
            terminar()
            return
        }
        let contenido = AtributosRecorrido.ContentState(
            millas: estado.currentDistance,
            velocidad: estado.isPaused ? 0 : estado.currentSpeed,
            enPausa: estado.isPaused,
            segundos: estado.elapsedTime,
            referencia: Date.now.addingTimeInterval(-Double(estado.elapsedTime)))

        guard let actividad else {
            iniciar(estado, contenido)
            return
        }
        // El cronómetro corre solo: basta con avisar de la pausa, de cada centésima de milla o de un cambio
        // de velocidad, y no más de una vez cada 2 segundos
        let cambioDePausa = ultimo?.enPausa != contenido.enPausa
        let cambioDeCifras = abs((ultimo?.millas ?? -1) - contenido.millas) >= 0.01
            || abs((ultimo?.velocidad ?? -1) - contenido.velocidad) >= 1
        guard cambioDePausa || (cambioDeCifras && Date.now.timeIntervalSince(ultimoEnvio) >= 2) else { return }
        ultimo = contenido
        ultimoEnvio = .now
        Task { await actividad.update(ActivityContent(state: contenido, staleDate: nil)) }
    }

    private func iniciar(_ estado: EstadoTracking, _ contenido: AtributosRecorrido.ContentState) {
        // La persona puede tener apagadas las actividades en vivo en Ajustes: el recorrido sigue igual sin ellas
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let proposito = estado.purpose ?? .personal
        let atributos = AtributosRecorrido(proposito: proposito.etiqueta, simbolo: proposito.simboloTracking)
        actividad = try? Activity.request(attributes: atributos, content: ActivityContent(state: contenido, staleDate: nil))
        ultimo = contenido
        ultimoEnvio = .now
    }

    private func terminar() {
        ultimo = nil
        let pendientes = Activity<AtributosRecorrido>.activities
        actividad = nil
        guard !pendientes.isEmpty else { return }
        Task {
            for actividad in pendientes { await actividad.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
