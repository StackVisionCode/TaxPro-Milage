import MapKit
import SwiftUI

/// Mapa a pantalla completa de la pantalla de tracking: ruta en azul, marcador de inicio (y de fin
/// al terminar) y el punto de la posición actual. No tiene lógica: dibuja lo que le pasan.
struct MapaTracking: View {
    @Binding var camara: MapCameraPosition
    /// Puntos de la ruta, en orden.
    let ruta: [CLLocationCoordinate2D]
    let inicio: CLLocationCoordinate2D?
    let fin: CLLocationCoordinate2D?
    /// Posición conocida por el servicio de tracking.
    let posicion: CLLocationCoordinate2D?
    /// true: el punto lo mueve MapKit con la ubicación del sistema (sin recorrido registrándose).
    let puntoDelSistema: Bool

    var body: some View {
        Map(position: $camara, interactionModes: [.pan, .zoom, .rotate]) {
            if ruta.count > 1 {
                MapPolyline(coordinates: ruta)
                    .stroke(Paleta.primario, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let inicio {
                Annotation("Inicio del recorrido", coordinate: inicio, anchor: .bottom) {
                    MarcadorRutaTracking(simbolo: "flag", etiqueta: "Inicio del recorrido")
                }
                .annotationTitles(.hidden)
            }
            if let fin {
                Annotation("Fin del recorrido", coordinate: fin, anchor: .bottom) {
                    MarcadorRutaTracking(simbolo: "flag.checkered", etiqueta: "Fin del recorrido")
                }
                .annotationTitles(.hidden)
            }
            if puntoDelSistema {
                UserAnnotation(anchor: .center) { _ in PuntoPosicionTracking() }
            } else if let posicion {
                Annotation("Tu posición", coordinate: posicion, anchor: .center) {
                    PuntoPosicionTracking()
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(.hidden)
    }
}

/// Mosaico blanco de radio 14 con un símbolo: inicio o fin de la ruta.
private struct MarcadorRutaTracking: View {
    let simbolo: String
    let etiqueta: String

    var body: some View {
        Image(systemName: simbolo)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Paleta.tinta)
            .frame(width: Medidas.ladoMosaico, height: Medidas.ladoMosaico)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioMosaico, style: .continuous))
            .shadow(color: Paleta.sombra, radius: 8, x: 0, y: 4)
            .padding(.bottom, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(etiqueta)
    }
}

/// Punto azul con borde blanco y halo: la posición actual.
private struct PuntoPosicionTracking: View {
    var body: some View {
        Circle()
            .fill(Paleta.primario)
            .frame(width: 18, height: 18)
            .overlay { Circle().strokeBorder(Color.white, lineWidth: 3) }
            .shadow(color: Paleta.sombra, radius: 4, x: 0, y: 2)
            .padding(11)
            .background(Paleta.primarioSuave, in: Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tu posición")
    }
}
