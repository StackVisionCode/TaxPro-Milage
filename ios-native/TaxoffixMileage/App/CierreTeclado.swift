import SwiftUI
import UIKit
import WebKit

/// Baja el teclado al tocar fuera del campo, en toda la app (también en hojas y diálogos: comparten ventana).
/// No estorba: el toque sigue llegando a lo que haya debajo. Se ignoran los toques en otro campo y los que caen a
/// la altura del campo activo, donde están sus botones (el ojo de la contraseña, enviar o adjuntar en el chat).
struct CierreTeclado: UIViewRepresentable {
    func makeUIView(context: Context) -> Ancla { Ancla() }
    func updateUIView(_ ancla: Ancla, context: Context) {}

    final class Ancla: UIView, UIGestureRecognizerDelegate {
        private weak var campo: UIView?
        private lazy var toque: UITapGestureRecognizer = {
            let toque = UITapGestureRecognizer(target: self, action: #selector(bajar))
            toque.cancelsTouchesInView = false
            toque.delegate = self
            return toque
        }()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            for nombre in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(empezo(_:)), name: nombre, object: nil)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            toque.view?.removeGestureRecognizer(toque)
            window?.addGestureRecognizer(toque)
        }

        @objc private func empezo(_ aviso: Notification) { campo = aviso.object as? UIView }

        @objc private func bajar() {
            let tocado = campo
            // Después de que el botón tocado haga lo suyo; si el toque pasó el foco a otro campo, se respeta
            DispatchQueue.main.async {
                if let tocado, tocado.isFirstResponder { tocado.resignFirstResponder() }
            }
        }

        func gestureRecognizer(_ gesto: UIGestureRecognizer, shouldReceive toque: UITouch) -> Bool {
            guard let campo, campo.isFirstResponder, campo.window === window else { return false }
            var vista = toque.view
            while let v = vista {
                // El menú de copiar y pegar necesita el campo activo
                if v is UITextField || v is UITextView || v is WKWebView || String(describing: type(of: v)).contains("EditMenu") { return false }
                vista = v.superview
            }
            let franja = campo.convert(campo.bounds, to: nil).insetBy(dx: 0, dy: -14)
            let y = toque.location(in: nil).y
            return y < franja.minY || y > franja.maxY
        }

        func gestureRecognizer(_ gesto: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otro: UIGestureRecognizer) -> Bool { true }
    }
}
