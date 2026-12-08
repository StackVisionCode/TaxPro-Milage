import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExtensionRecorrido: WidgetBundle {
    var body: some Widget { ActividadRecorridoWidget() }
}

private enum Tono {
    static let azul = Color(red: 0x14 / 255, green: 0x66 / 255, blue: 0xFF / 255)
    static let celeste = Color(red: 0x7C / 255, green: 0xC8 / 255, blue: 1)
    static let mantequilla = Color(red: 0xFB / 255, green: 0xD8 / 255, blue: 0x6B / 255)
}

/// El recorrido en curso en la isla dinámica y en la pantalla de bloqueo.
struct ActividadRecorridoWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AtributosRecorrido.self) { contexto in
            TarjetaBloqueoRecorrido(contexto: contexto)
                .activityBackgroundTint(contexto.state.enPausa ? Color.black.opacity(0.85) : Tono.azul)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { contexto in
            let estado = contexto.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(contexto.attributes.proposito).font(.subheadline.weight(.semibold))
                    } icon: {
                        Image(systemName: contexto.attributes.simbolo).foregroundStyle(Tono.celeste)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Cronometro(estado: estado)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(estado.enPausa ? Tono.mantequilla : .white)
                        .frame(maxWidth: 76, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .lastTextBaseline) {
                        Text(Millas.texto(estado.millas))
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("mi").font(.headline).foregroundStyle(.secondary)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(estado.enPausa ? "En pausa" : "\(Int(estado.velocidad.rounded())) mph")
                                .font(.headline)
                                .foregroundStyle(estado.enPausa ? Tono.mantequilla : Tono.celeste)
                            Text("Taxoffix Client").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: estado.enPausa ? "pause.fill" : "location.fill")
                    .foregroundStyle(estado.enPausa ? Tono.mantequilla : Tono.celeste)
            } compactTrailing: {
                Text("\(Millas.texto(estado.millas)) mi")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
            } minimal: {
                Image(systemName: estado.enPausa ? "pause.fill" : "location.fill")
                    .foregroundStyle(estado.enPausa ? Tono.mantequilla : Tono.celeste)
            }
            .keylineTint(Tono.azul)
        }
    }
}

private enum Millas {
    static func texto(_ millas: Double) -> String { String(format: "%.2f", millas) }
}

/// Corre solo mientras el recorrido avanza; en pausa muestra el tiempo fijo.
private struct Cronometro: View {
    let estado: AtributosRecorrido.ContentState

    var body: some View {
        if estado.enPausa {
            Text(fijo(estado.segundos)).monospacedDigit()
        } else {
            Text(timerInterval: estado.referencia...Date.distantFuture, countsDown: false)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }

    private func fijo(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct TarjetaBloqueoRecorrido: View {
    let contexto: ActivityViewContext<AtributosRecorrido>

    var body: some View {
        let estado = contexto.state
        HStack(spacing: 14) {
            Image(systemName: estado.enPausa ? "pause.fill" : contexto.attributes.simbolo)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(estado.enPausa ? "Recorrido en pausa" : "Recorrido en curso")
                    .font(.headline)
                    .foregroundStyle(.white)
                HStack(spacing: 4) {
                    Text(contexto.attributes.proposito)
                    Text("·")
                    Cronometro(estado: estado)
                }
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.85))
            }
            Spacer(minLength: 8)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(Millas.texto(estado.millas))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("mi").font(.subheadline)
            }
            .foregroundStyle(.white)
        }
        .padding(16)
    }
}
