import XCTest

/// Pruebas de humo: la app abre en el login sin sesión y, con sesión, muestra las cinco pestañas del diseño.
final class HumoTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAbreEnElLogin() {
        let app = XCUIApplication()
        // Datos de muestra en memoria (sin servidor ni llavero) y arranque sin sesión
        app.launchArguments = ["-uiPreviewData", "-uiSinSesion"]
        app.launch()
        XCTAssertTrue(app.buttons["login.submit"].waitForExistence(timeout: 10))
    }

    func testMuestraLasCincoPestanas() {
        let app = XCUIApplication()
        // Datos de muestra con sesión: la app abre en el contenedor principal
        app.launchArguments = ["-uiPreviewData"]
        app.launch()

        // Cada pestaña es un botón con el identificador de su icono y su etiqueta visible
        let pestanas = [
            ("tab-inicio", "Inicio"),
            ("tab-historial", "Historial"),
            ("tab-tracking", "Tracking"),
            ("tab-chat", "Chat"),
            ("tab-mas", "Más"),
        ]
        XCTAssertTrue(app.buttons["tab-inicio"].waitForExistence(timeout: 10))
        for (identificador, etiqueta) in pestanas {
            let boton = app.buttons[identificador]
            XCTAssertTrue(boton.exists, "Falta la pestaña \(etiqueta)")
            XCTAssertEqual(boton.label, etiqueta)
        }
    }
}
