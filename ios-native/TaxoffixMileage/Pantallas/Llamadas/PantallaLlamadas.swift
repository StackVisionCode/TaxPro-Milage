import SwiftUI

/// Llamadas con la oficina y sus grabaciones (`customer-calls.component.ts`): historial agrupado por día con
/// búsqueda por nombre, filtro "Con grabación", paginación, reproductor de grabaciones y "Llamar a mi oficina".
/// Va empujada en un `NavigationStack` ajeno; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaLlamadas: View {
    @Environment(Dependencias.self) private var dependencias

    private enum Filtro: Hashable, CaseIterable {
        case todas, grabadas
        var titulo: String { self == .todas ? "Todas" : "Con grabación" }
    }

    private struct ClaveCarga: Equatable {
        var filtro: Filtro
        var busqueda: String
        var intento: Int
    }

    /// Llamada cuya grabación se abre al entrar (enlace del aviso "Grabación lista", `?callId=` en la web).
    private let idLlamadaEnlazada: String?

    @State private var filtro = Filtro.todas
    @State private var busqueda = ""
    @State private var intento = 0
    @State private var cargaHecha = false
    @State private var grabacion: RutaGrabacion?
    /// A quién llamar (lo atiende `presentaLlamada(a:)`: audio o video y la antesala).
    @State private var contactoALlamar: ContactoOficina?
    @State private var aviso: String?
    @State private var enlaceResuelto = false

    init(idLlamada: String? = nil) { idLlamadaEnlazada = idLlamada }

    var body: some View {
        let servicio = dependencias.llamadas
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                BarraSuperiorComunicacion()
                EncabezadoPagina("Llamadas", subtitulo: "Tus llamadas con tu oficina y sus grabaciones")
                if servicio.acceso.estaDisponible {
                    CampoBusqueda("Buscar por nombre", texto: $busqueda)
                    FilaDeChips(Filtro.allCases, seleccion: $filtro) { $0.titulo }
                        .padding(.horizontal, -Medidas.margen)
                    if let aviso { Aviso(aviso, tipo: .info) }
                    if !servicio.puedeLlamar {
                        Aviso("Tu oficina desactivó las llamadas nuevas para tu cuenta. Puedes ver tu historial.", tipo: .info)
                    }
                    lista(servicio)
                } else {
                    ModuloComunicacionNoDisponible(modulo: "Llamadas", acceso: servicio.acceso, simbolo: "phone")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await servicio.cargar(soloGrabadas: filtro == .grabadas, busqueda: busqueda) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if servicio.acceso.estaDisponible, servicio.puedeLlamar {
                BotonPrimario("Llamar a mi oficina", simbolo: "phone") { llamarAMiOficina() }
                    .padding(.horizontal, Medidas.margen)
                    .padding(.top, 18)
                    .padding(.bottom, 10)
                    // Velo para que la lista no se lea por debajo del botón
                    .background(
                        LinearGradient(colors: [Paleta.fondo.opacity(0), Paleta.fondo, Paleta.fondo],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    )
            }
        }
        .fondoCielo()
        .pantallaEmpujadaComunicacion()
        .navigationDestination(item: $grabacion) { PantallaGrabacion($0).cubreBarraPestanas() }
        .presentaLlamada(a: $contactoALlamar)
        .task {
            await servicio.refrescarAcceso()
            await servicio.cargarPreparador()
        }
        .task(id: ClaveCarga(filtro: filtro, busqueda: busqueda.trimmingCharacters(in: .whitespacesAndNewlines), intento: intento)) {
            // Espera a que deje de escribir para no pedir una página por tecla
            if cargaHecha, busqueda.trimmingCharacters(in: .whitespacesAndNewlines) != servicio.busqueda {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }
            await servicio.cargar(soloGrabadas: filtro == .grabadas, busqueda: busqueda)
            guard !Task.isCancelled else { return }
            cargaHecha = true
            servicio.marcarPerdidasVistas()
            await abrirEnlazada()
        }
    }

    // MARK: - Lista

    @ViewBuilder private func lista(_ servicio: any ServicioLlamadas) -> some View {
        if !cargaHecha || (servicio.cargando && servicio.llamadas.isEmpty) {
            VStack(spacing: Medidas.separacionSeccion) {
                Esqueleto(alto: 20, ancho: 80, radio: 8).frame(maxWidth: .infinity, alignment: .leading)
                Esqueleto(alto: 136)
                Esqueleto(alto: 136)
            }
        } else if let error = servicio.errorCarga {
            Aviso(error)
            BotonPrimario("Reintentar", variante: .suave, tamano: .pequeno) { intento += 1 }
        } else if servicio.llamadas.isEmpty {
            Tarjeta { EstadoVacio(simbolo: "phone", titulo: tituloVacio(servicio), mensaje: mensajeVacio(servicio)) }
        } else {
            ForEach(servicio.grupos) { grupo in
                VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                    EncabezadoSeccion(FormatoComunicaciones.tituloDia(grupo.dia))
                    ListaTarjeta {
                        ForEach(grupo.llamadas) { llamada in
                            FilaLlamada(llamada: llamada, puedeLlamar: puedeLlamar(a: llamada, servicio)) { tocar(llamada, servicio) }
                        }
                    }
                }
            }
            if servicio.hayMas {
                BotonPrimario("Cargar más", variante: .suave, tamano: .pequeno, cargando: servicio.cargandoMas) {
                    Task { await servicio.cargarMas() }
                }
            }
        }
    }

    private func tituloVacio(_ servicio: any ServicioLlamadas) -> String {
        if !servicio.busqueda.isEmpty { return "Sin llamadas con «\(servicio.busqueda)»" }
        return servicio.soloGrabadas ? "Aún no hay llamadas grabadas" : "Aún no hay llamadas"
    }

    private func mensajeVacio(_ servicio: any ServicioLlamadas) -> String {
        servicio.busqueda.isEmpty ? "Tus llamadas con tu oficina aparecerán aquí." : "Prueba con otro nombre o borra la búsqueda."
    }

    // MARK: - Acciones

    private func puedeLlamar(a llamada: LlamadaHistorial, _ servicio: any ServicioLlamadas) -> Bool {
        guard llamada.vistaGrabacion == .ninguna, llamada.counterpart?.userId?.isEmpty == false else { return false }
        return servicio.puedeLlamar
    }

    private func tocar(_ llamada: LlamadaHistorial, _ servicio: any ServicioLlamadas) {
        switch llamada.vistaGrabacion {
        case .ver:
            grabacion = RutaGrabacion(origen: .llamada(llamada.id), titulo: llamada.tituloGrabacion)
        case .ninguna:
            guard puedeLlamar(a: llamada, servicio), let id = llamada.counterpart?.userId else { return }
            // Devolver la llamada a la misma persona
            pedirTipo(ContactoOficina(userId: id, displayName: llamada.nombre,
                                      isPrimaryPreparer: id == servicio.preparador?.userId), servicio)
        case .procesando:
            aviso = "Esta grabación todavía se está procesando. Estará lista en unos minutos."
        case .conservada:
            aviso = TextosGrabacion.noCompartida
        }
    }

    private func llamarAMiOficina() {
        let servicio = dependencias.llamadas
        guard let preparador = servicio.preparador else {
            aviso = "Tu oficina aún no te ha asignado un preparador a quien llamar."
            Task {
                await servicio.cargarPreparador()
                if servicio.preparador != nil { aviso = nil }
            }
            return
        }
        pedirTipo(preparador, servicio)
    }

    private func pedirTipo(_ contacto: ContactoOficina, _ servicio: any ServicioLlamadas) {
        aviso = nil
        guard servicio.puedeLlamar else { return }
        contactoALlamar = contacto
    }

    /// Enlace de un aviso: abre la grabación si se puede ver; si no, explica por qué (`openById`).
    private func abrirEnlazada() async {
        guard let id = idLlamadaEnlazada, !enlaceResuelto else { return }
        enlaceResuelto = true
        let servicio = dependencias.llamadas
        var llamada = servicio.llamadas.first { $0.id == id }
        if llamada == nil { llamada = try? await servicio.llamada(id: id) }
        guard let llamada else {
            aviso = "Esta llamada ya no está disponible."
            return
        }
        switch llamada.vistaGrabacion {
        case .ver: grabacion = RutaGrabacion(origen: .llamada(llamada.id), titulo: llamada.tituloGrabacion)
        case .procesando: aviso = "Esta grabación todavía se está procesando. Estará lista en unos minutos."
        default: aviso = TextosGrabacion.noCompartida
        }
    }
}

/// Fila del historial: mosaico por tipo, nombre (rojo si fue perdida), detalle, hora y la nota de la derecha.
private struct FilaLlamada: View {
    let llamada: LlamadaHistorial
    let puedeLlamar: Bool
    let accion: () -> Void

    private var mosaico: Mosaico {
        if llamada.perdida { return Mosaico(simbolo: "phone.down", tono: .rosa) }
        if llamada.esVideo { return Mosaico(simbolo: "video", tono: .lila) }
        return llamada.entrante ? Mosaico(simbolo: "phone.arrow.down.left", tono: .cielo)
            : Mosaico(simbolo: "phone.arrow.up.right", tono: .menta)
    }

    private var nota: (texto: String, color: Color)? {
        switch llamada.vistaGrabacion {
        case .ver: return ("Ver", Paleta.primario)
        case .procesando: return ("Procesando…", Paleta.apagado)
        case .conservada: return ("Grabada", Paleta.verde)
        case .ninguna: return puedeLlamar ? ("Llamar", Paleta.primario) : nil
        }
    }

    private var descripcionAccion: String {
        switch llamada.vistaGrabacion {
        case .ver: return "Ver la grabación"
        case .procesando: return "La grabación se está procesando"
        case .conservada: return "Grabada; tu oficina conserva la grabación"
        case .ninguna: return puedeLlamar ? "Llamar" : ""
        }
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                mosaico
                VStack(alignment: .leading, spacing: 2) {
                    Text(llamada.nombre)
                        .font(.cuerpoFuerte)
                        .foregroundStyle(llamada.perdida ? Paleta.rojo : Paleta.tinta)
                    Text(llamada.detalle)
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(FormatoComunicaciones.hora(llamada.ringingAtUtc))
                        .font(.inter(12, .medio, relativa: .caption))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.apagado)
                    if let nota {
                        Text(nota.texto)
                            .font(.inter(13, .seminegrita, relativa: .footnote))
                            .foregroundStyle(nota.color)
                    }
                }
                .layoutPriority(1)
            }
            .padding(.vertical, 12)
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(llamada.vistaGrabacion == .ninguna && !puedeLlamar)
        .separadorDeFila()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(llamada.nombre). \(llamada.detalle). \(FormatoComunicaciones.hora(llamada.ringingAtUtc))")
        .accessibilityHint(descripcionAccion)
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Llamadas") {
    NavigationStack { PantallaLlamadas() }.conDatosDeMuestra()
}
