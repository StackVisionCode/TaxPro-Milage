import MapKit
import SwiftUI

/// Mapa del detalle con la ruta completa: línea azul de 5 pt y marcadores de inicio y fin.
/// Sustituye al mapa de Mapbox de `trip-detail.page.ts`.
struct MapaRutaViaje: View {
    private let coordenadas: [CLLocationCoordinate2D]
    private let tramos: [RutaViaje.Tramo]
    @State private var posicion: MapCameraPosition

    /// - Parameters:
    ///   - ruta: puntos del recorrido, en orden.
    ///   - margenArriba: alto que tapan la barra flotante y el cielo.
    ///   - margenAbajo: alto que tapa el resumen que se monta sobre el mapa.
    init(ruta: [PuntoGPS], margenArriba: CGFloat = 0, margenAbajo: CGFloat = 0) {
        coordenadas = ruta.map(\.coordenada)
        tramos = RutaViaje.tramos(ruta)
        self.margenArriba = margenArriba
        self.margenAbajo = margenAbajo
        _posicion = State(initialValue: .rect(Self.encuadre(ruta)))
    }

    private let margenArriba: CGFloat
    private let margenAbajo: CGFloat

    var body: some View {
        Map(position: $posicion, interactionModes: [.pan, .zoom]) {
            // Un tramo sin señal va punteado: es una recta, no el camino real
            ForEach(tramos.indices, id: \.self) { i in
                MapPolyline(coordinates: tramos[i].puntos.map(\.coordenada))
                    .stroke(tramos[i].hueco ? Paleta.apagado : Paleta.primario,
                            style: StrokeStyle(lineWidth: tramos[i].hueco ? 3 : 5, lineCap: .round, lineJoin: .round,
                                               dash: tramos[i].hueco ? [4, 8] : []))
            }
            if let inicio = coordenadas.first {
                Annotation("Inicio", coordinate: inicio, anchor: .center) {
                    MarcadorRutaViaje(simbolo: "building.2.fill", color: Paleta.primario, etiqueta: "Inicio del viaje")
                }
                .annotationTitles(.hidden)
            }
            if coordenadas.count > 1, let fin = coordenadas.last {
                Annotation("Fin", coordinate: fin, anchor: .center) {
                    MarcadorRutaViaje(simbolo: "flag.fill", color: Paleta.rojo, etiqueta: "Fin del viaje")
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        // El encuadre y la atribución de Mapas respetan lo que tapan la barra y el resumen.
        .safeAreaPadding(.top, margenArriba)
        .safeAreaPadding(.bottom, margenAbajo)
        .accessibilityLabel("Mapa con la ruta del viaje")
    }

    /// Rectángulo que contiene toda la ruta con aire alrededor (como `fitBounds` con relleno).
    static func encuadre(_ ruta: [PuntoGPS]) -> MKMapRect {
        guard let primero = ruta.first else { return .world }
        var rect = MKMapRect.null
        for punto in ruta {
            rect = rect.union(MKMapRect(origin: MKMapPoint(punto.coordenada), size: MKMapSize(width: 0, height: 0)))
        }
        // Al menos unos 400 m de lado, para que un recorrido corto no quede con el zoom al máximo.
        let minimo = MKMapPointsPerMeterAtLatitude(primero.latitude) * 400
        let margenX = max(rect.size.width * 0.18, (minimo - rect.size.width) / 2)
        let margenY = max(rect.size.height * 0.18, (minimo - rect.size.height) / 2)
        return rect.insetBy(dx: -margenX, dy: -margenY)
    }
}

/// Marcador de inicio o fin: mosaico blanco de radio 16 con el símbolo en color.
private struct MarcadorRutaViaje: View {
    let simbolo: String
    let color: Color
    let etiqueta: String

    var body: some View {
        Image(systemName: simbolo)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Paleta.sombra, radius: 8, x: 0, y: 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(etiqueta)
    }
}

#Preview("Mapa de la ruta") {
    MapaRutaViaje(ruta: DatosMuestra.viajes[0].route, margenArriba: 60, margenAbajo: 90)
        .frame(height: 380)
}
