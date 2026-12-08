import SwiftUI

// Piezas visuales de la pantalla de tracking. Ninguna toca los servicios: reciben valores y cierres.

// MARK: - Textos y formato

/// Textos de la pantalla (los mismos de `tracking.page.ts` / `.html`).
enum TextosTracking {
    static let cargandoMapa = "Cargando mapa…"
    static let errorUbicacion = "No se pudo obtener tu ubicación. Verifica los permisos de GPS."
    static let sinProposito = "Selecciona un propósito para el viaje"
    static let iniciado = "¡Tracking iniciado! Buen viaje"
    static let errorIniciar = "Error al iniciar el tracking"
    static let pausado = "Tracking pausado"
    static let errorPausar = "No se pudo guardar la pausa"
    static let reanudado = "Tracking reanudado"
    static let errorReanudar = "No se pudo guardar la reanudación"
    static let guardadoPendiente = "Recorrido guardado en el dispositivo. Sincronización pendiente."
    static let guardadoSincronizado = "Recorrido sincronizado correctamente."
    static let errorFinalizar = "Error al finalizar el recorrido"
    static let tituloFinalizar = "Finalizar Recorrido"
    static let mensajeFinalizar = "¿Estás seguro de que deseas finalizar este recorrido? Los datos se guardarán automáticamente."
    static let tituloConduccion = "¡Movimiento Detectado!"
    static let mensajeConduccion = "Parece que estás conduciendo. ¿Deseas iniciar el tracking de millas?"
    static let tituloProposito = "Selecciona el Propósito"
    static let mensajeProposito = "¿Cuál es el propósito de este viaje?"
}

/// Formato de las cifras del recorrido (`formatDistance`, `formatTime`, `formatSpeed`).
enum FormatoTracking {
    static func millas(_ millas: Double) -> String { String(format: "%.2f", millas) }
    static func velocidad(_ mph: Double) -> String { String(format: "%.0f mph", mph) }

    /// "m:ss", o "h:mm:ss" a partir de una hora.
    static func tiempo(_ segundos: Int) -> String {
        let horas = segundos / 3600, minutos = (segundos % 3600) / 60, resto = segundos % 60
        return horas > 0 ? String(format: "%d:%02d:%02d", horas, minutos, resto) : String(format: "%d:%02d", minutos, resto)
    }

    /// El tiempo dicho en palabras, para VoiceOver.
    static func tiempoHablado(_ segundos: Int) -> String {
        Duration.seconds(segundos).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

/// Los cinco propósitos que acepta el servidor, en el orden de la app híbrida (`trip-purposes.ts`).
extension PropositoViaje {
    static let deTracking: [PropositoViaje] = [.negocios, .medico, .mudanza, .beneficencia, .personal]

    /// Para qué sirve cada propósito.
    var indicacion: String {
        switch self {
        case .negocios: return "Viajes de trabajo o de tu negocio"
        case .medico: return "Citas y tratamientos médicos"
        case .mudanza: return "Deducible solo para militares e inteligencia"
        case .beneficencia: return "Voluntariado con una organización benéfica"
        case .personal: return "Se registra, pero no es deducible"
        }
    }

    /// El símbolo del propósito en trazo (sin relleno), como las tarjetas del diseño.
    var simboloTracking: String { simbolo.replacingOccurrences(of: ".fill", with: "") }

    /// Color de la etiqueta de propósito (`getPurposeColor`).
    var colorTracking: Color {
        switch self {
        case .negocios: return Paleta.primario
        case .medico: return Paleta.rosaTinta
        case .mudanza: return Paleta.mentaTinta
        case .beneficencia: return Paleta.lilaTinta
        case .personal: return Paleta.sub
        }
    }
}

// MARK: - Aviso flotante (el toast de la app híbrida)

struct AvisoFlotanteTracking: Equatable, Identifiable {
    enum Tono { case exito, advertencia, error }

    let id = UUID()
    let mensaje: String
    let tono: Tono

    var pastel: TonoPastel {
        switch tono {
        case .exito: return .menta
        case .advertencia: return .mantequilla
        case .error: return .rosa
        }
    }

    var simbolo: String {
        switch tono {
        case .exito: return "checkmark.circle"
        case .advertencia: return "exclamationmark.triangle"
        case .error: return "exclamationmark.circle"
        }
    }
}

struct VistaAvisoFlotanteTracking: View {
    let aviso: AvisoFlotanteTracking
    let cerrar: () -> Void

    var body: some View {
        Button(action: cerrar) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: aviso.simbolo)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
                Text(aviso.mensaje)
                    .font(.inter(14, .seminegrita, relativa: .subheadline))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(aviso.pastel.tinta)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .background(aviso.pastel.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
            .shadow(color: Paleta.sombra, radius: 16, x: 0, y: 8)
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel((aviso.tono == .error ? "Error: " : "") + aviso.mensaje)
        .accessibilityHint("Toca para cerrar")
    }
}

// MARK: - Mapa cargando o con error

struct CapaCargaMapaTracking: View {
    var body: some View {
        VStack(spacing: 14) {
            CargadorInfinito(etiqueta: TextosTracking.cargandoMapa)
            Text(TextosTracking.cargandoMapa)
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Paleta.cieloMedio.opacity(0.92).ignoresSafeArea() }
    }
}

struct CapaErrorMapaTracking: View {
    let mensaje: String
    /// Con el permiso denegado solo se arregla desde Ajustes.
    let ofrecerAjustes: Bool
    let reintentar: () -> Void
    let abrirAjustes: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Paleta.mantequillaTinta)
                .accessibilityHidden(true)
            Text(mensaje)
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.tinta)
                .multilineTextAlignment(.center)
            BotonPrimario("Reintentar", simbolo: "arrow.clockwise", tamano: .pequeno, accion: reintentar)
                .padding(.top, 4)
            if ofrecerAjustes {
                BotonPrimario("Abrir Ajustes", simbolo: "gearshape", variante: .suave, tamano: .pequeno, accion: abrirAjustes)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: 320)
        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        .shadow(color: Paleta.sombra, radius: 20, x: 0, y: 16)
        .padding(.horizontal, Medidas.margen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Paleta.cieloMedio.opacity(0.92).ignoresSafeArea() }
    }
}

// MARK: - Botón flotante del mapa

/// Botón redondo blanco que flota sobre el mapa (centrar), como los de una app de mapas.
struct BotonFlotanteMapa: View {
    let simbolo: String
    let etiqueta: String
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Paleta.primario)
                .frame(width: 52, height: 52)
                .background(Paleta.tarjeta, in: Circle())
                .shadow(color: Paleta.tinta.opacity(0.16), radius: 10, x: 0, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiqueta)
    }
}

// MARK: - Estado inicial: hoja compacta

/// Hoja inferior compacta: los cinco propósitos a la vista (tres y dos) y el botón de inicio.
struct HojaInicioTracking: View {
    @Binding var proposito: PropositoViaje?
    let iniciando: Bool
    let iniciar: () -> Void
    @Environment(\.dynamicTypeSize) private var tamanoTexto

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(Paleta.agarre).frame(width: 40, height: 4).frame(maxWidth: .infinity)
            Text(proposito?.indicacion ?? "Propósito del viaje")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Medidas.margen)
            propositos
                .disabled(iniciando)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Propósito del viaje")

            BotonPrimario(proposito == nil ? "Elige un propósito" : "Iniciar recorrido",
                          simbolo: "location.north.fill", cargando: iniciando, accion: iniciar)
                .disabled(proposito == nil)
                .padding(.horizontal, Medidas.margen)
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Paleta.tarjeta)
                .shadow(color: Paleta.tinta.opacity(0.12), radius: 16, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder
    private var propositos: some View {
        if tamanoTexto.isAccessibilitySize {
            // Con letra muy grande no caben tres por fila: una sola que se desliza, sin cortar nombres
            ScrollView(.horizontal, showsIndicators: false) {
                fila(PropositoViaje.deTracking, ancha: false).padding(.horizontal, Medidas.margen)
            }
            // El contenedor reserva margen inferior para la barra en todo contenido desplazable: aquí no aplica
            .contentMargins(.bottom, 0, for: .scrollContent)
        } else {
            VStack(spacing: Medidas.separacionCorta) {
                fila(Array(PropositoViaje.deTracking.prefix(3)), ancha: true)
                fila(Array(PropositoViaje.deTracking.dropFirst(3)), ancha: true)
            }
            .padding(.horizontal, Medidas.margen)
        }
    }

    private func fila(_ opciones: [PropositoViaje], ancha: Bool) -> some View {
        HStack(spacing: Medidas.separacionCorta) {
            ForEach(opciones) { opcion in
                PildoraPropositoTracking(proposito: opcion, seleccionado: proposito == opcion, ancha: ancha) { proposito = opcion }
            }
        }
    }
}

private struct PildoraPropositoTracking: View {
    let proposito: PropositoViaje
    let seleccionado: Bool
    /// Ocupa su parte de la fila en vez de medir lo que pide el nombre.
    let ancha: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack(spacing: ancha ? 5 : 7) {
                Image(systemName: proposito.simboloTracking)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                Text(proposito.etiqueta).font(.pildora).lineLimit(1).minimumScaleFactor(ancha ? 0.7 : 1)
            }
            .foregroundStyle(seleccionado ? Color.white : Paleta.tinta)
            .padding(.horizontal, ancha ? 8 : 16)
            .frame(maxWidth: ancha ? .infinity : nil, minHeight: Medidas.tactil)
            .background(seleccionado ? Paleta.primario : Paleta.azulNeutro, in: Capsule())
            .overlay { Capsule().strokeBorder(seleccionado ? Color.clear : Paleta.linea, lineWidth: 1) }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.2), value: seleccionado)
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(proposito.etiqueta)
        .accessibilityHint(proposito.indicacion)
        .accessibilityAddTraits(seleccionado ? .isSelected : [])
    }
}

// MARK: - Recorrido en curso: franja superior, velocímetro y barra inferior

/// Franja azul de la parte superior durante el recorrido (donde una app de mapas pone la indicación de giro).
struct FranjaRecorridoTracking: View {
    let estado: EstadoTracking
    let subtitulo: String
    /// Importe estimado en vivo o el motivo por el que aún no lo hay.
    let deduccion: String
    let hayTarifa: Bool

    private var proposito: PropositoViaje { estado.purpose ?? .personal }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: estado.isPaused ? "pause.fill" : proposito.simboloTracking)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(estado.isPaused ? "Recorrido en pausa" : "Recorrido en curso")
                    .font(.inter(18, .seminegrita, relativa: .headline))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitulo)
                    .font(.inter(13, .medio, relativa: .footnote))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(deduccion)
                    .font(.inter(hayTarifa ? 18 : 13, .negrita, relativa: .headline))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                if hayTarifa {
                    Text("estimado")
                        .font(.inter(11, .medio, relativa: .caption2))
                        .foregroundStyle(Color.white.opacity(0.82))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hayTarifa ? "Deducción estimada" : "Deducción")
            .accessibilityValue(deduccion)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(estado.isPaused ? Paleta.tinta : Paleta.primario, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: (estado.isPaused ? Paleta.tinta : Paleta.primario).opacity(0.30), radius: 14, x: 0, y: 8)
        .animation(.easeInOut(duration: 0.25), value: estado.isPaused)
    }
}

/// Velocímetro redondo que flota sobre el mapa.
struct VelocimetroTracking: View {
    let mph: Double

    var body: some View {
        VStack(spacing: -2) {
            Text(String(format: "%.0f", mph))
                .font(.inter(22, .negrita, relativa: .title3))
                .monospacedDigit()
                .foregroundStyle(Paleta.tinta)
            Text("mph")
                .font(.inter(11, .medio, relativa: .caption2))
                .foregroundStyle(Paleta.apagado)
        }
        .frame(width: 62, height: 62)
        .background(Paleta.tarjeta, in: Circle())
        .overlay { Circle().strokeBorder(Paleta.linea, lineWidth: 1) }
        .shadow(color: Paleta.tinta.opacity(0.16), radius: 10, x: 0, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Velocidad")
        .accessibilityValue(String(format: "%.0f millas por hora", mph))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Barra inferior del recorrido: pausa a la izquierda, distancia y tiempo al centro, finalizar a la derecha.
struct BarraRecorridoTracking: View {
    let estado: EstadoTracking
    let finalizando: Bool
    let ocupado: Bool
    let pausar: () -> Void
    let reanudar: () -> Void
    let finalizar: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Capsule().fill(Paleta.agarre).frame(width: 40, height: 4)
            HStack(spacing: 12) {
                Button(action: estado.isPaused ? reanudar : pausar) {
                    Image(systemName: estado.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Paleta.tinta)
                        .frame(width: Medidas.altoBoton, height: Medidas.altoBoton)
                        .background(Paleta.azulNeutro, in: Circle())
                        .overlay { Circle().strokeBorder(Paleta.linea, lineWidth: 1) }
                        .contentShape(Circle())
                }
                .buttonStyle(EstiloPresionable())
                .disabled(ocupado)
                .accessibilityLabel(estado.isPaused ? "Reanudar recorrido" : "Pausar recorrido")

                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(FormatoTracking.millas(estado.currentDistance))
                            .font(.inter(32, .seminegrita, relativa: .title))
                            .tracking(-1)
                            .monospacedDigit()
                            .foregroundStyle(estado.isPaused ? Paleta.apagado : Paleta.primario)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text("mi")
                            .font(.inter(15, .medio, relativa: .body))
                            .foregroundStyle(Paleta.apagado)
                    }
                    Text(FormatoTracking.tiempo(estado.elapsedTime) + (estado.isPaused ? " · en pausa" : " · en ruta"))
                        .font(.inter(13, .medio, relativa: .footnote))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.apagado)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(estado.isPaused ? "Distancia, recorrido pausado" : "Distancia")
                .accessibilityValue("\(FormatoTracking.millas(estado.currentDistance)) millas, \(FormatoTracking.tiempoHablado(estado.elapsedTime))")
                .accessibilityAddTraits(.updatesFrequently)

                Button(action: finalizar) {
                    HStack(spacing: 7) {
                        if finalizando {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "stop.fill").font(.system(size: 14, weight: .semibold))
                        }
                        Text("Finalizar").font(.inter(16, .seminegrita, relativa: .body))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: Medidas.altoBoton)
                    .background(Paleta.rojo, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(EstiloPresionable())
                .disabled(ocupado)
                .accessibilityLabel("Finalizar recorrido")
            }
            .padding(.horizontal, Medidas.margen)
        }
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Paleta.tarjeta)
                .shadow(color: Paleta.tinta.opacity(0.12), radius: 16, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}


