import SwiftUI

/// Selector de día y hora (`slot-picker.component.ts`): ventana de 7 días con anterior/siguiente, tira de días
/// con "N horarios" y las horas del día elegido agrupadas en Mañana / Tarde / Noche. Lo usan el asistente de
/// reserva y "Reprogramar" del detalle de la cita.
struct SelectorHorarios: View {
    @Environment(Dependencias.self) private var dependencias

    let tipo: String
    /// nil = "Cualquiera disponible" (solo con aprobación de la oficina).
    let preparador: String?
    /// Al mover una cita, su propio hueco no cuenta como ocupado.
    var citaAMover: String? = nil
    /// Cambiarlo recarga los huecos (por ejemplo, cuando la hora elegida se acaba de ocupar).
    var recarga: Int = 0
    @Binding var seleccionado: HuecoReserva?

    private enum Fase: Equatable {
        case cargando, lista, error(String)
    }

    private struct ClaveCarga: Hashable {
        var tipo: String
        var preparador: String?
        var citaAMover: String?
        var recarga: Int
        var inicio: String
        var intento: Int
    }

    @State private var inicioVentana = ""
    @State private var huecos: [HuecoReserva] = []
    @State private var fase: Fase = .cargando
    @State private var diaElegido: String?
    @State private var intento = 0

    private var calendario: any ServicioCalendario { dependencias.calendario }
    private var formato: FormatoCalendario { calendario.formato }
    private var hoy: String { formato.hoy() }
    private var inicio: String { inicioVentana.isEmpty ? hoy : inicioVentana }

    private var dias: [DiaConHuecos] {
        LogicaCalendario.huecosPorDia(huecos, dias: FechasCalendario.dias(desde: inicio, cuantos: LimitesCalendario.diasDeHuecos),
                                      zona: formato.zona)
    }

    /// El día elegido o, si no hay, el primero con huecos.
    private func diaActivo(_ dias: [DiaConHuecos]) -> DiaConHuecos? {
        dias.first { $0.clave == diaElegido && !$0.huecos.isEmpty } ?? dias.first { !$0.huecos.isEmpty }
    }

    var body: some View {
        let dias = self.dias
        let activo = diaActivo(dias)

        VStack(alignment: .leading, spacing: 16) {
            barraDeVentana

            switch fase {
            case .cargando:
                esqueleto
            case .error(let mensaje):
                VStack(alignment: .leading, spacing: 12) {
                    Aviso("No pudimos cargar los horarios disponibles. \(mensaje)")
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) { intento += 1 }
                }
            case .lista:
                if let activo {
                    tiraDeDias(dias, activo: activo.clave)
                    ForEach(LogicaCalendario.franjas(activo.huecos, zona: formato.zona)) { franja in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(franja.titulo)
                                .estiloTituloSeccion()
                                .padding(.horizontal, Medidas.sangriaTitulo)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(franja.huecos) { hueco in pildora(hueco) }
                            }
                        }
                    }
                } else {
                    EstadoVacio(simbolo: "calendar", titulo: "No hay horarios en este rango",
                                mensaje: "Prueba la semana siguiente o contacta a tu oficina si necesitas una hora concreta.",
                                tituloAccion: "Semana siguiente") { mover(1) }
                }
            }

            Label(formato.leyendaZona, systemImage: "globe")
                .font(.etiqueta)
                .foregroundStyle(Paleta.apagado)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityIdentifier("horarios.zona")
        }
        .task(id: ClaveCarga(tipo: tipo, preparador: preparador, citaAMover: citaAMover, recarga: recarga,
                             inicio: inicio, intento: intento)) {
            await cargar()
        }
    }

    // MARK: Piezas

    private var barraDeVentana: some View {
        let ultimo = FechasCalendario.sumar(inicio, dias: LimitesCalendario.diasDeHuecos - 1)
        return HStack(spacing: 8) {
            BotonVidrio(simbolo: "chevron.left", etiqueta: "Semana anterior") { mover(-1) }
                .disabled(inicio <= hoy || fase == .cargando)
                .opacity(inicio <= hoy ? 0.4 : 1)
            Text("\(FormatoCalendario.diaYMes(inicio)) – \(FormatoCalendario.diaYMes(ultimo))")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .frame(maxWidth: .infinity)
            BotonVidrio(simbolo: "chevron.right", etiqueta: "Semana siguiente") { mover(1) }
                .disabled(fase == .cargando)
        }
    }

    private func tiraDeDias(_ dias: [DiaConHuecos], activo: String) -> some View {
        ScrollViewReader { lector in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dias) { dia in
                        let elegido = dia.clave == activo
                        let cuantos = dia.huecos.count
                        Button {
                            diaElegido = dia.clave
                        } label: {
                            VStack(spacing: 4) {
                                Text(FormatoCalendario.diaSemanaCorto(dia.clave))
                                    .font(.etiqueta)
                                    .foregroundStyle(elegido ? Color.white.opacity(0.85) : Paleta.apagado)
                                Text(FormatoCalendario.numeroDia(dia.clave))
                                    .font(.cifra)
                                    .monospacedDigit()
                                    .foregroundStyle(elegido ? Color.white : Paleta.tinta)
                                Text(cuantos == 0 ? "—" : "\(cuantos) \(cuantos == 1 ? "horario" : "horarios")")
                                    .font(.inter(10, .medio, relativa: .caption2))
                                    .foregroundStyle(elegido ? Color.white.opacity(0.85) : Paleta.apagado)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 10)
                            .frame(minWidth: 68)
                            .background(elegido ? Paleta.primario : Paleta.tarjeta,
                                        in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
                            .opacity(cuantos == 0 ? 0.5 : 1)
                        }
                        .buttonStyle(EstiloPresionable())
                        .disabled(cuantos == 0)
                        .id(dia.clave)
                        .accessibilityLabel(cuantos == 0
                            ? "\(FormatoCalendario.diaCompleto(dia.clave)), sin horarios"
                            : "\(FormatoCalendario.diaCompleto(dia.clave)), \(cuantos) \(cuantos == 1 ? "horario disponible" : "horarios disponibles")")
                        .accessibilityAddTraits(elegido ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Medidas.margen)
            }
            .padding(.horizontal, -Medidas.margen)
            .onAppear { lector.scrollTo(activo, anchor: .center) }
            .onChange(of: activo) { _, nuevo in withAnimation { lector.scrollTo(nuevo, anchor: .center) } }
        }
    }

    private func pildora(_ hueco: HuecoReserva) -> some View {
        let elegido = seleccionado?.startUtc == hueco.startUtc
        return Button {
            seleccionado = hueco
        } label: {
            Text(formato.horaCorta(hueco.inicio))
                .font(.pildora)
                .monospacedDigit()
                .foregroundStyle(elegido ? Color.white : Paleta.tinta)
                .frame(maxWidth: .infinity, minHeight: Medidas.tactil)
                .background(elegido ? Paleta.primario : Paleta.tarjeta, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel("\(formato.diaLargo(hueco.inicio)) a las \(formato.hora(hueco.inicio))")
        .accessibilityAddTraits(elegido ? .isSelected : [])
        .accessibilityIdentifier("horarios.hueco")
    }

    private var esqueleto: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { _ in Esqueleto(alto: 82, radio: Medidas.radioAviso) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in Esqueleto(alto: Medidas.tactil, radio: Medidas.tactil / 2) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cargando horarios disponibles")
    }

    // MARK: Acciones

    private func mover(_ direccion: Int) {
        let siguiente = FechasCalendario.sumar(inicio, dias: LimitesCalendario.diasDeHuecos * direccion)
        inicioVentana = siguiente < hoy ? hoy : siguiente
        diaElegido = nil
    }

    private func cargar() async {
        await calendario.preparar()
        if inicioVentana.isEmpty {
            // La primera ventana empieza hoy, ya con la zona de la oficina conocida.
            inicioVentana = hoy
        }
        fase = .cargando
        do {
            let nuevos = try await calendario.huecos(tipo: tipo, preparador: preparador, desde: inicio, citaAMover: citaAMover)
            guard !Task.isCancelled else { return }
            huecos = nuevos
            fase = .lista
            // Un hueco elegido que ya no está deja de estar elegido.
            if let elegido = seleccionado, !nuevos.contains(where: { $0.startUtc == elegido.startUtc }) { seleccionado = nil }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            fase = .error(ErroresCalendario.mensaje(error, porDefecto: ""))
        }
    }
}

#Preview {
    ScrollView {
        SelectorHorarios(tipo: "tipo-planificacion", preparador: nil, seleccionado: .constant(nil))
            .padding(Medidas.margen)
    }
    .fondoCielo()
    .conDatosDeMuestra()
}
