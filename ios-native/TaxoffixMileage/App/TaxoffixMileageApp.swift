import SwiftUI

@main
struct TaxoffixMileageApp: App {
    @State private var estadoApp: EstadoApp

    init() {
        let estadoApp = EstadoApp(dependencias: .segunArranque())
        _estadoApp = State(initialValue: estadoApp)
        // Antes de que termine el lanzamiento: así el toque sobre un aviso que abre la app en frío llega al delegado
        estadoApp.dependencias.avisos.instalar(estadoApp: estadoApp)
        // Una llamada puede ser lo que abrió la app
        estadoApp.dependencias.timbre?.instalar()
    }

    var body: some Scene {
        WindowGroup {
            RaizApp()
                .background { CierreTeclado() }
                // El diseño es solo claro: con el iPhone en modo oscuro, el vidrio salía gris
                .preferredColorScheme(.light)
                .environment(estadoApp)
                .environment(estadoApp.dependencias)
                // Audio y video en vivo (WebRTC); nil con `-uiPreviewData`
                .environment(\.proveedorMedios, estadoApp.dependencias.medios)
                .environment(\.locale, Locale(identifier: "es_US"))   // fechas y selectores en español
                // El recorrido en curso se lleva a la isla dinámica y a la pantalla de bloqueo
                .task { ActividadRecorrido.compartida.observar(estadoApp.dependencias.tracking) }
                #if DEBUG
                // `-uiPruebaWebRTC YES`: autoprueba del enlace WebRTC sin servidor (ver `PruebaEnlaceWebRTC`)
                .task { if UserDefaults.standard.bool(forKey: "uiPruebaWebRTC") { await PruebaEnlaceWebRTC.correr() } }
                #endif
        }
    }
}
