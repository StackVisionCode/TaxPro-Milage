import SwiftUI
import UIKit

/// Devuelve el gesto de deslizar desde el borde para volver: sin la barra del sistema, UIKit lo apaga.
/// `alCambiar(true)` al entrar la pantalla y `alCambiar(false)` en cuanto EMPIEZA a salir (no al terminar).
struct GestoAtras: UIViewControllerRepresentable {
    var alCambiar: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> Controlador { Controlador() }
    func updateUIViewController(_ controlador: Controlador, context: Context) { controlador.alCambiar = alCambiar }

    final class Controlador: UIViewController, UIGestureRecognizerDelegate {
        var alCambiar: ((Bool) -> Void)?
        private weak var gesto: UIGestureRecognizer?
        private weak var delegadoOriginal: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            alCambiar?(true)   // también al cancelar a medias el gesto de volver
            // Si otra pieza de la misma pantalla ya lo instaló, basta con esa
            guard let gesto = navigationController?.interactivePopGestureRecognizer, !(gesto.delegate is Controlador) else { return }
            self.gesto = gesto
            delegadoOriginal = gesto.delegate
            gesto.delegate = self
            gesto.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesto, gesto.delegate === self { gesto.delegate = delegadoOriginal }
            gesto = nil
            // Al volver atrás, la pila ya no contiene esta pantalla
            if let pila = navigationController?.viewControllers, !pila.contains(where: { contiene($0) }) { alCambiar?(false) }
        }

        private func contiene(_ pantalla: UIViewController) -> Bool {
            var actual: UIViewController? = self
            while let c = actual {
                if c === pantalla { return true }
                actual = c.parent
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
