import UIKit

/// Pregunta "¿Deseas usar Face ID para iniciar sesión más rápido?" que sigue a un login con contraseña.
///
/// Va con UIKit a propósito: en cuanto el login termina, `ServicioAutenticacion.estado` pasa a `.conSesion`
/// y la raíz quita la pantalla de acceso, así que una alerta de SwiftUI colgada de esa pantalla se cerraría sola.
/// Presentada sobre la ventana, la pregunta queda encima de la app ya abierta.
@MainActor
enum OfertaBiometria {
    static func presentar(tipo: TipoBiometria, auth: any ServicioAutenticacion) {
        let pregunta = UIAlertController(
            title: "Login rápido",
            message: "¿Deseas usar \(tipo.nombre) para iniciar sesión más rápido?",
            preferredStyle: .alert)
        pregunta.addAction(UIAlertAction(title: "No, gracias", style: .cancel))
        let activar = UIAlertAction(title: "Sí, activar", style: .default) { _ in
            Task { @MainActor in
                guard auth.estado == .conSesion else { return }
                do {
                    try await auth.activarLoginBiometrico(true)
                } catch is CancellationError {
                    // Canceló la verificación: se queda sin activar, sin aviso de error
                } catch {
                    let aviso = UIAlertController(
                        title: nil,
                        message: "No se pudo activar \(tipo.nombre). Puedes reintentarlo desde Mi Perfil.",
                        preferredStyle: .alert)
                    aviso.addAction(UIAlertAction(title: "Entendido", style: .cancel))
                    await mostrar(aviso, espera: 0)
                }
            }
        }
        pregunta.addAction(activar)
        pregunta.preferredAction = activar
        Task { @MainActor in
            // Deja que la raíz termine de fundir hacia la app
            await mostrar(pregunta, espera: 0.4)
        }
    }

    private static func mostrar(_ alerta: UIAlertController, espera: Double) async {
        if espera > 0 { try? await Task.sleep(for: .seconds(espera)) }
        // Si otra alerta se está cerrando en ese momento, se reintenta un poco después
        for _ in 0..<15 {
            if let controlador = controladorVisible() {
                controlador.present(alerta, animated: true)
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// El controlador más alto de la ventana activa, o nil si hay una presentación a medio cerrar.
    private static func controladorVisible() -> UIViewController? {
        let escenas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let escena = escenas.first { $0.activationState == .foregroundActive } ?? escenas.first
        guard var controlador = (escena?.keyWindow ?? escena?.windows.first)?.rootViewController else { return nil }
        while let presentado = controlador.presentedViewController {
            if presentado.isBeingDismissed || presentado.isBeingPresented { return nil }
            controlador = presentado
        }
        return controlador
    }
}
