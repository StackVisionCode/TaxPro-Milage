import Foundation
import Observation

/// Preferencias de la persona en este iPhone, con las mismas claves que guarda la app híbrida
/// (pantallas de perfil y de configuración). El cierre de sesión las borra, igual que allá.
@MainActor @Observable
final class Preferencias {
    enum TamanoLetra: String, CaseIterable { case pequena = "small", mediana = "medium", grande = "large" }

    @ObservationIgnored private let almacen: AlmacenLocal

    /// Minutos detenido antes de cerrar el recorrido solo. 0 = solo manual.
    var minutosAutoStop: Int { didSet { almacen.escribir(ClavesAlmacen.minutosAutoStop, String(minutosAutoStop)) } }
    var deteccionConduccion: Bool { didSet { almacen.escribir(ClavesAlmacen.deteccionConduccion, String(deteccionConduccion)) } }
    var propositoPorDefecto: PropositoViaje { didSet { almacen.escribir(ClavesAlmacen.propositoPorDefecto, propositoPorDefecto.rawValue) } }
    var modoOscuro: Bool { didSet { almacen.escribir(ClavesAlmacen.modoOscuro, String(modoOscuro)) } }
    var notificaciones: Bool { didSet { almacen.escribir(ClavesAlmacen.notificaciones, String(notificaciones)) } }
    var idioma: String { didSet { almacen.escribir(ClavesAlmacen.idioma, idioma) } }
    var tamanoLetra: TamanoLetra { didSet { almacen.escribir(ClavesAlmacen.tamanoLetra, tamanoLetra.rawValue) } }

    /// Opciones de auto-stop que ofrece el perfil.
    static let opcionesAutoStop = [0, 5, 10, 15, 20, 30]

    init(almacen: AlmacenLocal) {
        self.almacen = almacen
        minutosAutoStop = almacen.leer(ClavesAlmacen.minutosAutoStop).flatMap { Int($0) } ?? 5
        deteccionConduccion = almacen.leer(ClavesAlmacen.deteccionConduccion) != "false"
        propositoPorDefecto = almacen.leer(ClavesAlmacen.propositoPorDefecto).flatMap(PropositoViaje.init(rawValue:)) ?? .negocios
        modoOscuro = almacen.leer(ClavesAlmacen.modoOscuro) == "true"
        notificaciones = almacen.leer(ClavesAlmacen.notificaciones) != "false"
        idioma = almacen.leer(ClavesAlmacen.idioma) ?? "es"
        tamanoLetra = almacen.leer(ClavesAlmacen.tamanoLetra).flatMap(TamanoLetra.init(rawValue:)) ?? .mediana
    }

    /// Vuelve a leer del almacén (después de que el cierre de sesión lo limpia).
    func recargar() {
        let nuevo = Preferencias(almacen: almacen)
        let (a, d, p, o, n, i, t) = (nuevo.minutosAutoStop, nuevo.deteccionConduccion, nuevo.propositoPorDefecto,
                                     nuevo.modoOscuro, nuevo.notificaciones, nuevo.idioma, nuevo.tamanoLetra)
        let claves = Set(almacen.claves())
        minutosAutoStop = a; deteccionConduccion = d; propositoPorDefecto = p
        modoOscuro = o; notificaciones = n; idioma = i; tamanoLetra = t
        // Asignar dispara didSet: lo que no estaba guardado no debe quedar escrito
        for clave in [ClavesAlmacen.minutosAutoStop, ClavesAlmacen.deteccionConduccion, ClavesAlmacen.propositoPorDefecto,
                      ClavesAlmacen.modoOscuro, ClavesAlmacen.notificaciones, ClavesAlmacen.idioma, ClavesAlmacen.tamanoLetra]
        where !claves.contains(clave) { almacen.eliminar(clave) }
    }

    var ajustesTracking: AjustesTracking {
        AjustesTracking(autoStopEnabled: minutosAutoStop > 0, autoStopTimeout: minutosAutoStop, defaultPurpose: propositoPorDefecto,
                        showNotifications: notificaciones, keepScreenOn: false, highAccuracyMode: true,
                        drivingDetectionEnabled: deteccionConduccion)
    }
}
