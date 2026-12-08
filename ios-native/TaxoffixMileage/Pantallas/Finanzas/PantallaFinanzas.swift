import SwiftUI
import UniformTypeIdentifiers

/// Finanzas (`customer-financial.component.ts`): elegir estados de cuenta y enviarlos a la oficina, y la lista
/// paginada de envíos con su estado. Va empujada en un `NavigationStack` ajeno.
struct PantallaFinanzas: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    /// Envío abierto en el detalle.
    private struct EnvioAbierto: Hashable {
        var id: String
        var recienEnviado: Bool
    }

    @State private var abierto: EnvioAbierto?
    @State private var cargaInicialHecha = false

    /// Lo que ofrece la app Archivos: los tipos aceptados por el portal.
    private static let tipos: [UTType] = [.pdf, .png, .jpeg, .commaSeparatedText] + [UTType(filenameExtension: "xlsx")].compactMap { $0 }

    init() {}

    private var servicio: any ServicioFinanzas { dependencias.finanzas }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { cerrar() }
                    .padding(.top, 8)
                EncabezadoPagina("Finanzas", subtitulo: "Comparte tus estados de cuenta con tu oficina")

                switch servicio.disponibilidad {
                case .noDisponible(.plan):
                    Tarjeta {
                        EstadoVacio(simbolo: "lock", titulo: "Finanzas no está disponible", mensaje: MensajesFinanzas.sinPlan)
                    }
                case .noDisponible(.permiso):
                    Tarjeta {
                        EstadoVacio(simbolo: "lock", titulo: "Aún no hay nada aquí", mensaje: MensajesFinanzas.bloqueado)
                    }
                case .disponible:
                    if servicio.puedeEnviar {
                        tarjetaDeEnvio
                    }
                    seccionEnvios
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 24)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await servicio.cargar(silencioso: true) }
        .task {
            await servicio.cargar(silencioso: cargaInicialHecha)
            cargaInicialHecha = true
            await sondear()
        }
        .navigationDestination(item: $abierto) { envio in
            PantallaDetalleEnvioFinanzas(idEnvio: envio.id, recienEnviado: envio.recienEnviado)
                .cubreBarraPestanas()
        }
    }

    // MARK: - Nuevo envío

    private var tarjetaDeEnvio: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 14) {
                MenuElegirArchivosPortal(tipos: Self.tipos, desactivado: servicio.enviando, alElegir: { servicio.agregar($0) }) {
                    VStack(spacing: 8) {
                        Image(systemName: "building.columns")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(TonoPastel.cielo.tintaMosaico)
                            .accessibilityHidden(true)
                        Text("Elegir estados de cuenta")
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.cieloTinta)
                        Text(MensajesFinanzas.tipos)
                            .font(.detalle)
                            .foregroundStyle(Paleta.sub)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .padding(.horizontal, 14)
                    .background(Paleta.cielo, in: RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
                    .opacity(servicio.enviando ? 0.6 : 1)
                }

                if let error = servicio.errorEnvio {
                    Aviso(error)
                }

                if !servicio.elegidos.isEmpty {
                    ListaTarjeta(enTarjeta: false) {
                        ForEach(servicio.elegidos) { elegido in
                            filaElegido(elegido)
                        }
                    }
                }

                BotonPrimario(servicio.enviando ? "Enviando…" : "Enviar a mi oficina", cargando: servicio.enviando) {
                    Task { await enviar() }
                }
                .disabled(servicio.elegidos.isEmpty || servicio.enviando)

                Text(MensajesFinanzas.aviso)
                    .font(.detalle)
                    .foregroundStyle(Paleta.apagado)
            }
        }
    }

    private func filaElegido(_ elegido: EstadoDeCuentaElegido) -> some View {
        HStack(spacing: 12) {
            Mosaico(simbolo: LogicaDocumentos.categoria(elegido.archivo.nombre).simbolo,
                    tono: LogicaDocumentos.categoria(elegido.archivo.nombre) == .hojaCalculo ? .menta : .rosa)
            VStack(alignment: .leading, spacing: 2) {
                Text(elegido.archivo.nombre)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .lineLimit(2)
                if elegido.estado == .subiendo {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Paleta.primario)
                        .accessibilityLabel("Subiendo")
                } else {
                    Text(elegido.estado == .listo
                            ? "\(LogicaDocumentos.formatoBytes(elegido.archivo.tamano)) · \(elegido.estado.etiqueta)"
                            : LogicaDocumentos.formatoBytes(elegido.archivo.tamano))
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if elegido.estado == .subido {
                Text("Subido")
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(Paleta.verde)
            }
            if !servicio.enviando {
                Button("Quitar") { servicio.quitar(id: elegido.id) }
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(Paleta.rojo)
                    .frame(minHeight: Medidas.tactil)
                    .accessibilityLabel("Quitar \(elegido.archivo.nombre)")
            }
        }
        .padding(.vertical, 10)
        .separadorDeFila()
    }

    private func enviar() async {
        guard let creado = await servicio.enviar() else { return }
        abierto = EnvioAbierto(id: creado.id, recienEnviado: true)
    }

    // MARK: - Tus envíos

    @ViewBuilder
    private var seccionEnvios: some View {
        let cargando = servicio.envios.isEmpty && (servicio.cargandoLista || !cargaInicialHecha)
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Tus envíos")
                .padding(.horizontal, Medidas.sangriaTitulo)
            if cargando {
                VStack(spacing: Medidas.separacionSeccion) { ForEach(0..<3, id: \.self) { _ in Esqueleto() } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Cargando envíos")
            } else if let error = servicio.errorLista {
                Aviso(error.isEmpty ? MensajesFinanzas.cargaLista : "\(MensajesFinanzas.cargaLista) \(error)")
                BotonPrimario("Reintentar", variante: .fantasma, tamano: .pequeno) { Task { await servicio.cargar() } }
            } else if servicio.envios.isEmpty {
                Tarjeta {
                    EstadoVacio(simbolo: "tray", titulo: "Aún no has enviado estados de cuenta",
                                mensaje: servicio.puedeEnviar ? "Elige tus estados de cuenta arriba para empezar." : MensajesFinanzas.bloqueado)
                }
            } else {
                ListaTarjeta {
                    ForEach(servicio.envios) { envio in
                        filaEnvio(envio)
                    }
                    if servicio.totalPaginas > 1 { paginacion }
                }
            }
        }
    }

    private func filaEnvio(_ envio: ResumenEnvioFinanzas) -> some View {
        let estado = envio.documentCounts.estadoGeneral
        return Button { abierto = EnvioAbierto(id: envio.id, recienEnviado: false) } label: {
            HStack(spacing: 12) {
                Mosaico(simbolo: estado.simbolo, tono: estado.tono.pastel)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enviado el \(FormatoFinanzas.dia(envio.createdAtUtc))")
                        .font(.cuerpoFuerte)
                        .foregroundStyle(Paleta.tinta)
                    Text(FormatoFinanzas.estados(envio.documentCounts.total))
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(estado.etiqueta)
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(estado.tono.color)
                    .multilineTextAlignment(.trailing)
                FlechaFila()
            }
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .separadorDeFila()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre el detalle del envío")
    }

    private var paginacion: some View {
        HStack {
            Button { Task { await servicio.irAPagina(servicio.pagina - 1) } } label: {
                Label("Anterior", systemImage: "chevron.left")
            }
            .disabled(servicio.pagina <= 1)
            Spacer()
            Text("Página \(servicio.pagina) de \(servicio.totalPaginas)")
                .monospacedDigit()
                .foregroundStyle(Paleta.apagado)
            Spacer()
            Button { Task { await servicio.irAPagina(servicio.pagina + 1) } } label: {
                Label("Siguiente", systemImage: "chevron.right").labelStyle(IconoAlFinalFinanzas())
            }
            .disabled(servicio.pagina >= servicio.totalPaginas)
        }
        .font(.detalleFuerte)
        .tint(Paleta.primario)
        .frame(minHeight: Medidas.tactil)
        .padding(.vertical, 4)
        .separadorDeFila()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Páginas de envíos")
    }

    /// Mientras haya estados de cuenta en curso, la lista se refresca sola cada 15 s.
    private func sondear() async {
        while !Task.isCancelled, servicio.hayEnviosEnCurso {
            try? await Task.sleep(for: ReglasFinanzas.sondeoLista)
            if Task.isCancelled { return }
            await servicio.cargar(silencioso: true)
        }
    }
}

private struct IconoAlFinalFinanzas: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

extension TonoFinanzas {
    var color: Color {
        switch self {
        case .neutro: return Paleta.apagado
        case .info: return Paleta.primario
        case .exito: return Paleta.verde
        case .aviso: return Paleta.mantequillaTinta
        case .peligro: return Paleta.rojo
        }
    }
    var pastel: TonoPastel {
        switch self {
        case .neutro: return .neutro
        case .info: return .cielo
        case .exito: return .menta
        case .aviso: return .mantequilla
        case .peligro: return .rosa
        }
    }
    var simbolo: String {
        switch self {
        case .neutro: return "circle.dashed"
        case .info: return "arrow.triangle.2.circlepath"
        case .exito: return "checkmark.circle"
        case .aviso: return "exclamationmark.triangle"
        case .peligro: return "xmark.circle"
        }
    }
}

extension EstadoGeneralEnvioFinanzas {
    var simbolo: String {
        switch self {
        case .procesando: return "arrow.triangle.2.circlepath"
        case .requiereAtencion: return "exclamationmark.triangle"
        case .recibido: return "checkmark.circle"
        }
    }
}

#Preview("Finanzas") {
    NavigationStack {
        PantallaFinanzas()
    }
    .conDatosDeMuestra()
}
