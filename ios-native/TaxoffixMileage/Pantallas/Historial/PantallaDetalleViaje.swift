import CoreLocation
import SwiftUI
import UIKit

/// Detalle de un recorrido (`trip-detail.page.ts`): mapa con la ruta, resumen, horas y direcciones,
/// velocidades, edición de propósito y notas, compartir y eliminar.
/// Va empujada en un `NavigationStack`; quien la empuja le pone `.cubreBarraPestanas()`.
struct PantallaDetalleViaje: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    private let idViaje: String

    @State private var viaje: Viaje?
    @State private var cargando = true
    @State private var mensajeError: String?
    @State private var intento = 0
    @State private var direccionInicio: String?
    @State private var direccionFin: String?

    @State private var editando = false
    @State private var guardando = false
    @State private var eliminando = false
    @State private var propositoEditado = PropositoViaje.negocios
    @State private var notasEditadas = ""
    @FocusState private var notasEnfocadas: Bool

    @State private var menuAbierto = false
    @State private var confirmandoEliminar = false
    @State private var compartido: TextoCompartidoViaje?
    @State private var aviso: AvisoFlotanteViaje?

    private static let altoMapa: CGFloat = 380
    /// Cuánto se monta el resumen sobre el borde inferior del mapa.
    private static let solape: CGFloat = 92
    /// Orden del selector de propósito de la app híbrida.
    private static let propositos: [PropositoViaje] = [.negocios, .medico, .mudanza, .personal, .beneficencia]

    init(idViaje: String) {
        self.idViaje = idViaje
    }

    var body: some View {
        ZStack {
            if let viaje, !cargando {
                contenido(viaje)
            } else if cargando {
                estadoCargando
            } else {
                estadoError
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if viaje != nil, !cargando {
                Paleta.fondo.ignoresSafeArea()
            } else {
                FondoCielo()
            }
        }
        .overlay(alignment: .top) { barraSuperior }
        .overlay(alignment: .bottom) { avisoFlotante }
        .overlay { if eliminando { veloEliminando } }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .background { GestoAtrasDetalleViaje() }
        .task(id: intento) { await cargar() }
        .confirmationDialog("Opciones", isPresented: $menuAbierto, titleVisibility: .visible) {
            Button("Editar") { iniciarEdicion() }
            Button("Compartir") { compartir() }
            Button("Eliminar", role: .destructive) { pedirEliminar() }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Eliminar Viaje", isPresented: $confirmandoEliminar) {
            Button("Eliminar", role: .destructive) { Task { await eliminar() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("¿Estás seguro de que deseas eliminar este viaje? Esta acción no se puede deshacer.")
        }
        .hojaCompartirViaje($compartido)
    }

    // MARK: - Barra flotante

    private var barraSuperior: some View {
        HStack(spacing: 12) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { cerrar() }
                .accessibilityIdentifier("detalleViaje.volver")
            Text("Detalle del viaje")
                .font(.inter(20, .medio, relativa: .title3))
                .tracking(-0.4)
                .foregroundStyle(Paleta.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            BotonVidrio(simbolo: "ellipsis", etiqueta: "Opciones del viaje") { menuAbierto = true }
                .disabled(viaje == nil || cargando || eliminando)
                .accessibilityIdentifier("detalleViaje.opciones")
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 8)
    }

    // MARK: - Estados

    private var estadoCargando: some View {
        VStack(spacing: 14) {
            CargadorInfinito(etiqueta: "Cargando viaje")
            Text("Cargando viaje…")
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
                .accessibilityHidden(true)
        }
    }

    private var estadoError: some View {
        EstadoVacio(simbolo: "exclamationmark.circle", titulo: "Error al cargar",
                    mensaje: mensajeError ?? "Error al cargar el viaje", tituloAccion: "Reintentar") {
            intento += 1
        }
        .padding(.horizontal, Medidas.margen)
    }

    // MARK: - Contenido

    private func contenido(_ viaje: Viaje) -> some View {
        ScrollViewReader { lector in
            ScrollView {
                VStack(spacing: 0) {
                    heroe(viaje)
                    cuerpo(viaje)
                        .padding(.top, -Self.solape)
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: editando) { _, activo in
                guard activo else { return }
                withAnimation(.easeOut(duration: 0.3)) { lector.scrollTo(Self.idEdicion, anchor: .bottom) }
            }
            .onChange(of: notasEnfocadas) { _, enfocadas in
                guard enfocadas else { return }
                withAnimation(.easeOut(duration: 0.3)) { lector.scrollTo(Self.idEdicion, anchor: .bottom) }
            }
        }
    }

    private static let idEdicion = "edicion"

    private func heroe(_ viaje: Viaje) -> some View {
        ZStack {
            if viaje.route.isEmpty {
                // Un recorrido sin puntos (la app híbrida deja el mapa cargando para siempre).
                ZStack {
                    Paleta.cieloMedio
                    VStack(spacing: 8) {
                        Image(systemName: "map")
                            .font(.system(size: 34, weight: .regular))
                            .accessibilityHidden(true)
                        Text("Sin ruta registrada").font(.detalleFuerte)
                    }
                    .foregroundStyle(Paleta.sub)
                }
            } else {
                MapaRutaViaje(ruta: viaje.route, margenArriba: 110, margenAbajo: Self.solape + 16)
                    .id(viaje.id)
            }
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: Paleta.cieloArriba, location: 0),
                        .init(color: Paleta.cieloArriba.opacity(0.8), location: 0.35),
                        .init(color: Paleta.cieloArriba.opacity(0), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
                    .frame(height: 170)
                Spacer(minLength: 0)
                LinearGradient(
                    stops: [
                        .init(color: Paleta.fondo.opacity(0), location: 0),
                        .init(color: Paleta.fondo.opacity(0.9), location: 0.6),
                        .init(color: Paleta.fondo, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.solape + 60)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(height: Self.altoMapa)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private func cuerpo(_ viaje: Viaje) -> some View {
        VStack(alignment: .leading, spacing: Medidas.separacion) {
            resumen(viaje)

            HStack(alignment: .top, spacing: Medidas.separacionCorta) {
                cifra("Duración", FormatoHistorial.duracionCorta(viaje.durationSeconds),
                      hablado: FormatoHistorial.duracionHablada(viaje.durationSeconds))
                cifra("Vel. prom.", "\(FormatoHistorial.numero(viaje.averageSpeedMph ?? 0, 1)) mph",
                      etiquetaHablada: "Velocidad promedio",
                      hablado: "\(FormatoHistorial.numero(viaje.averageSpeedMph ?? 0, 1)) millas por hora")
                cifra("Vel. máx.", "\(FormatoHistorial.numero(viaje.maxSpeedMph ?? 0, 1)) mph",
                      etiquetaHablada: "Velocidad máxima",
                      hablado: "\(FormatoHistorial.numero(viaje.maxSpeedMph ?? 0, 1)) millas por hora")
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: Medidas.separacionSeccion) {
                EncabezadoSeccion("Ruta")
                    .padding(.horizontal, Medidas.sangriaTitulo)
                ListaTarjeta {
                    filaRuta(hora: FormatoHistorial.hora(viaje.startTime), etiqueta: "Inicio", color: Paleta.primario,
                             direccion: direccionInicio)
                    filaRuta(hora: FormatoHistorial.hora(viaje.endTime), etiqueta: "Fin", color: Paleta.rojo,
                             direccion: direccionFin)
                }
            }

            ListaTarjeta {
                filaDato("Propósito") {
                    Insignia(viaje.purpose.etiqueta, tono: viaje.purpose.tonoHistorial)
                }
                filaDato("Distancia (km)") {
                    valorDato("\(FormatoHistorial.numero(viaje.distanceMiles * 1.60934)) km")
                }
                filaDato("Puntos GPS") {
                    valorDato("\(viaje.route.count)")
                }
                if viaje.pendiente {
                    filaDato("Sincronización") {
                        Insignia("Pendiente", tono: .mantequilla)
                    }
                }
            }

            if let notas = viaje.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notas.isEmpty, !editando {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notas").font(.etiqueta).foregroundStyle(Paleta.apagado)
                        Text(notas).font(.cuerpo).foregroundStyle(Paleta.tinta)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if editando {
                tarjetaEdicion
                    .id(Self.idEdicion)
            } else {
                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Editar", simbolo: "square.and.pencil", variante: .fantasma) { iniciarEdicion() }
                        .accessibilityIdentifier("detalleViaje.editar")
                    BotonPrimario("Compartir", simbolo: "square.and.arrow.up") { compartir() }
                        .accessibilityIdentifier("detalleViaje.compartir")
                }
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.bottom, 32)
    }

    // MARK: - Resumen

    private func resumen(_ viaje: Viaje) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(FormatoHistorial.fechaLarga(viaje.startTime))
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    distancia(viaje)
                    Spacer(minLength: 8)
                    deduccion(viaje)
                }
                VStack(alignment: .leading, spacing: 8) {
                    distancia(viaje)
                    deduccion(viaje)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Medidas.sangriaTitulo)
    }

    private func distancia(_ viaje: Viaje) -> some View {
        let millas = FormatoHistorial.numero(viaje.distanceMiles)
        return HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(millas)
                .font(.inter(44, .medio, relativa: .largeTitle))
                .tracking(-1.5)
                .monospacedDigit()
                .foregroundStyle(Paleta.tinta)
            Text("millas")
                .font(.inter(18, .medio, relativa: .title3))
                .foregroundStyle(Paleta.sub)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Distancia")
        .accessibilityValue("\(millas) millas")
    }

    private func deduccion(_ viaje: Viaje) -> some View {
        let texto = FormatoHistorial.deduccionDetalle(viaje)
        return Text(texto)
            .font(.pildora)
            .monospacedDigit()
            .foregroundStyle(TonoPastel.menta.tinta)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(TonoPastel.menta.fondo, in: Capsule())
            .fixedSize()
            .accessibilityLabel("Deducción")
            .accessibilityValue(texto)
    }

    /// `TarjetaCifra` blanca estirada al alto de la fila.
    private func cifra(_ etiqueta: String, _ valor: String, etiquetaHablada: String? = nil, hablado: String) -> some View {
        TarjetaCifra(etiqueta, valor: valor)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(etiquetaHablada ?? etiqueta)
            .accessibilityValue(hablado)
    }

    // MARK: - Filas

    private func filaRuta(hora: String, etiqueta: String, color: Color, direccion: String?) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(hora.isEmpty ? "—" : hora)
                    .font(.inter(17, .seminegrita, relativa: .body))
                    .monospacedDigit()
                    .foregroundStyle(Paleta.tinta)
                Text(etiqueta)
                    .font(.etiqueta)
                    .foregroundStyle(color)
            }
            .frame(minWidth: 78, alignment: .leading)
            Rectangle()
                .fill(Paleta.linea)
                .frame(width: 1)
                .padding(.vertical, 2)
            Text(direccion ?? "")
                .font(.inter(14, .medio, relativa: .subheadline))
                .foregroundStyle(Paleta.sub)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
        .separadorDeFila()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etiqueta)
        .accessibilityValue([hora, direccion ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func filaDato<Valor: View>(_ titulo: String, @ViewBuilder valor: () -> Valor) -> some View {
        HStack(spacing: 12) {
            Text(titulo)
                .font(.cuerpo)
                .foregroundStyle(Paleta.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
            valor()
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
        .separadorDeFila()
        .accessibilityElement(children: .combine)
    }

    private func valorDato(_ texto: String) -> some View {
        Text(texto)
            .font(.cuerpoFuerte)
            .monospacedDigit()
            .foregroundStyle(Paleta.tinta)
    }

    // MARK: - Edición

    private var tarjetaEdicion: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 16) {
                Text("Editar viaje")
                    .estiloTituloHoja()
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Propósito")
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityHidden(true)
                    Menu {
                        Picker("Propósito", selection: $propositoEditado) {
                            ForEach(Self.propositos) { proposito in
                                Label(proposito.etiqueta, systemImage: proposito.simbolo).tag(proposito)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: propositoEditado.simbolo)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Paleta.primario)
                            Text(propositoEditado.etiqueta)
                                .font(.inter(16, .medio, relativa: .body))
                                .foregroundStyle(Paleta.tinta)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Paleta.apagado)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: Medidas.altoBotonPequeno)
                        .background(Paleta.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
                    }
                    .disabled(guardando)
                    .accessibilityLabel("Propósito")
                    .accessibilityValue(propositoEditado.etiqueta)
                    .accessibilityIdentifier("detalleViaje.proposito")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Notas")
                        .font(.etiqueta)
                        .foregroundStyle(Paleta.apagado)
                        .accessibilityHidden(true)
                    TextField("", text: $notasEditadas,
                              prompt: Text("Agregar notas sobre este viaje...").foregroundStyle(Paleta.apagado),
                              axis: .vertical)
                        .lineLimit(3...8)
                        .font(.cuerpo)
                        .foregroundStyle(Paleta.tinta)
                        .tint(Paleta.primario)
                        .focused($notasEnfocadas)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(Paleta.fondo, in: RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
                        .disabled(guardando)
                        .accessibilityLabel("Notas")
                        .accessibilityIdentifier("detalleViaje.notas")
                }

                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Cancelar", simbolo: "xmark", variante: .suave, tamano: .pequeno) { cancelarEdicion() }
                        .disabled(guardando)
                    BotonPrimario(guardando ? "Guardando..." : "Guardar", simbolo: "checkmark", tamano: .pequeno,
                                  cargando: guardando) {
                        Task { await guardar() }
                    }
                    .accessibilityIdentifier("detalleViaje.guardar")
                }
            }
        }
    }

    // MARK: - Avisos

    @ViewBuilder private var avisoFlotante: some View {
        if let aviso {
            HStack(spacing: 10) {
                Image(systemName: aviso.esError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityHidden(true)
                Text(aviso.texto)
                    .font(.inter(14, .medio, relativa: .subheadline))
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(aviso.esError ? Paleta.rojo : Paleta.tinta, in: Capsule())
            .shadow(color: Paleta.sombra, radius: 12, x: 0, y: 6)
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .task(id: aviso.id) {
                // Dos segundos, como los toasts de la app híbrida.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { self.aviso = nil }
            }
        }
    }

    private var veloEliminando: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 12) {
                CargadorInfinito(tamano: 56, etiqueta: "Eliminando viaje")
                Text("Eliminando viaje...")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .accessibilityHidden(true)
            }
            .padding(24)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        }
        .transition(.opacity)
    }

    private func avisar(_ texto: String, esError: Bool = false) {
        withAnimation(.easeOut(duration: 0.2)) { aviso = AvisoFlotanteViaje(texto: texto, esError: esError) }
        AccessibilityNotification.Announcement(texto).post()
    }

    // MARK: - Acciones

    private func cargar() async {
        guard !idViaje.isEmpty else {
            mensajeError = "ID de viaje no válido"
            cargando = false
            return
        }
        cargando = true
        mensajeError = nil
        do {
            guard let encontrado = try await dependencias.viajes.viaje(id: idViaje) else {
                viaje = nil
                mensajeError = "Viaje no encontrado"
                cargando = false
                return
            }
            viaje = encontrado
            propositoEditado = encontrado.purpose
            notasEditadas = encontrado.notes ?? ""
            cargando = false
            await resolverDirecciones(encontrado)
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            viaje = nil
            mensajeError = MensajesError.general(error, porDefecto: "Error al cargar el viaje")
            cargando = false
        }
    }

    /// La app híbrida pide las direcciones a Mapbox con el primer y el último punto; aquí, a Apple.
    private func resolverDirecciones(_ viaje: Viaje) async {
        direccionInicio = viaje.startAddress
        direccionFin = viaje.endAddress
        guard !dependencias.esMuestra, let primero = viaje.route.first, let ultimo = viaje.route.last else { return }
        if direccionInicio == nil, let texto = await Self.direccion(de: primero), !Task.isCancelled { direccionInicio = texto }
        if direccionFin == nil, let texto = await Self.direccion(de: ultimo), !Task.isCancelled { direccionFin = texto }
    }

    private static func direccion(de punto: PuntoGPS) async -> String? {
        let lugar = CLLocation(latitude: punto.latitude, longitude: punto.longitude)
        guard let marca = try? await CLGeocoder().reverseGeocodeLocation(lugar, preferredLocale: Locale(identifier: "es_US")).first else {
            return nil
        }
        var partes: [String] = []
        if let nombre = marca.name { partes.append(nombre) }
        if let ciudad = marca.locality, !partes.contains(ciudad) { partes.append(ciudad) }
        if let estado = marca.administrativeArea, !partes.contains(estado) { partes.append(estado) }
        return partes.isEmpty ? nil : partes.joined(separator: ", ")
    }

    private func iniciarEdicion() {
        guard let viaje else { return }
        // Un recorrido pendiente de sincronizar no se puede editar ni eliminar.
        guard !viaje.pendiente else {
            avisar(FormatoHistorial.esperaSincronizacion)
            return
        }
        propositoEditado = viaje.purpose
        notasEditadas = viaje.notes ?? ""
        withAnimation(.easeOut(duration: 0.2)) { editando = true }
    }

    private func cancelarEdicion() {
        notasEnfocadas = false
        withAnimation(.easeOut(duration: 0.2)) { editando = false }
    }

    private func guardar() async {
        guard let actual = viaje, !guardando else { return }
        guard !actual.pendiente else {
            avisar(FormatoHistorial.esperaSincronizacion)
            return
        }
        notasEnfocadas = false
        guardando = true
        defer { guardando = false }
        do {
            var actualizado = try await dependencias.viajes.actualizarViaje(id: actual.id, proposito: propositoEditado, notas: notasEditadas)
            // La respuesta de la edición puede llegar sin la ruta: se conserva la que ya está en pantalla.
            if actualizado.route.isEmpty {
                actualizado.route = actual.route
                actualizado.startLocation = actual.startLocation
                actualizado.endLocation = actual.endLocation
            }
            viaje = actualizado
            withAnimation(.easeOut(duration: 0.2)) { editando = false }
            avisar("Viaje actualizado")
        } catch {
            avisar("Error al guardar cambios", esError: true)
        }
    }

    private func compartir() {
        guard let viaje else { return }
        compartido = TextoCompartidoViaje(viaje)
    }

    private func pedirEliminar() {
        guard let viaje else { return }
        guard !viaje.pendiente else {
            avisar(FormatoHistorial.esperaSincronizacion)
            return
        }
        confirmandoEliminar = true
    }

    private func eliminar() async {
        guard let viaje, !eliminando else { return }
        guard !viaje.pendiente else {
            avisar(FormatoHistorial.esperaSincronizacion)
            return
        }
        withAnimation(.easeOut(duration: 0.2)) { eliminando = true }
        do {
            try await dependencias.viajes.eliminarViaje(id: viaje.id)
            AccessibilityNotification.Announcement("Viaje eliminado").post()
            cerrar()
        } catch {
            withAnimation(.easeOut(duration: 0.2)) { eliminando = false }
            avisar("Error al eliminar el viaje", esError: true)
        }
    }
}

// MARK: - Piezas

/// Mensaje breve al pie (el toast de la app híbrida).
private struct AvisoFlotanteViaje: Equatable {
    let id = UUID()
    let texto: String
    let esError: Bool
}

/// Mantiene el gesto de deslizar desde el borde para volver aunque la barra de navegación esté oculta.
/// Mientras el detalle está en pantalla responde por el gesto y, al salir, devuelve el delegado original.
private struct GestoAtrasDetalleViaje: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controlador { Controlador() }
    func updateUIViewController(_ controlador: Controlador, context: Context) {}

    final class Controlador: UIViewController, UIGestureRecognizerDelegate {
        private weak var gesto: UIGestureRecognizer?
        private weak var delegadoOriginal: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesto = navigationController?.interactivePopGestureRecognizer, gesto.delegate !== self else { return }
            self.gesto = gesto
            delegadoOriginal = gesto.delegate
            gesto.delegate = self
            gesto.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesto, gesto.delegate === self { gesto.delegate = delegadoOriginal }
            gesto = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

#Preview("Detalle del viaje") {
    NavigationStack {
        PantallaDetalleViaje(idViaje: DatosMuestra.viajes[0].id)
    }
    .conDatosDeMuestra()
}

#Preview("Viaje no encontrado") {
    NavigationStack {
        PantallaDetalleViaje(idViaje: "no-existe")
    }
    .conDatosDeMuestra()
}
