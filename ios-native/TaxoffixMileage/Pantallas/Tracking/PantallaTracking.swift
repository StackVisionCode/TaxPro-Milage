import MapKit
import SwiftUI
import UIKit

/// Pestaña de tracking: mapa a pantalla completa para elegir el propósito, iniciar el recorrido y
/// seguirlo en vivo (distancia, tiempo, velocidad), con pausa, reanudación y cierre.
/// Equivale a `tracking.page.ts`. Toda la lógica del recorrido vive en `ServicioTracking`.
struct PantallaTracking: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.scenePhase) private var fase
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var abrirURL
    @Environment(\.accessibilityReduceMotion) private var reducirMovimiento
    @Environment(ControlBarraPestanas.self) private var barraPestanas: ControlBarraPestanas?
    /// true mientras esta pantalla tiene oculta la barra de pestañas (recorrido en curso).
    @State private var barraOculta = false

    // Mapa
    @State private var camara: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: Entorno.Mapa.latitud, longitude: Entorno.Mapa.longitud),
        span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 40)))
    @State private var cargandoMapa = true
    @State private var cargaEnCurso = false
    @State private var errorMapa: String?
    /// Última posición obtenida sin recorrido activo.
    @State private var posicionInicial: PuntoGPS?
    /// Ruta del recorrido recién guardado: se queda unos segundos en el mapa con su marcador de fin.
    @State private var rutaFinal: [PuntoGPS] = []

    // Recorrido
    @State private var propositoElegido: PropositoViaje?
    @State private var iniciando = false
    @State private var finalizando = false
    @State private var cambiandoPausa = false
    /// Tarifa de la oficina para el recorrido en curso; nil mientras no se conoce.
    @State private var tarifa: ConfiguracionMillaje?
    @State private var idViajeAtendido: String?

    // Avisos y diálogos
    @State private var aviso: AvisoFlotanteTracking?
    @State private var confirmandoFin = false
    @State private var proponiendoInicio = false
    @State private var eligiendoPropositoAuto = false

    /// Altura de la cámara sobre la posición, en metros (equivale al zoom 16 de la app híbrida).
    private let alturaCamara: CLLocationDistance = 1600

    init() {}

    private var tracking: any ServicioTracking { dependencias.tracking }

    var body: some View {
        let estado = tracking.estado
        mapa(estado)
            .overlay { capaDelMapa }
            .confirmationDialog(TextosTracking.tituloProposito, isPresented: $eligiendoPropositoAuto, titleVisibility: .visible) {
                ForEach(PropositoViaje.deTracking) { opcion in
                    Button(opcion.etiqueta) {
                        propositoElegido = opcion
                        Task { await iniciar() }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(TextosTracking.mensajeProposito)
            }
            // El panel mide lo que pide su contenido: sin esto las tarjetas de propósito se estiran a toda la pantalla
            .safeAreaInset(edge: .bottom, spacing: 0) {
                panelInferior(estado).fixedSize(horizontal: false, vertical: true)
            }
            .overlay(alignment: .top) { cabecera(estado) }
            .overlay(alignment: .top) { capaAviso }
            .background { Paleta.cieloMedio.ignoresSafeArea() }
            .animation(reducirMovimiento ? nil : .spring(duration: 0.4), value: estado.isTracking)
            .animation(.easeOut(duration: 0.25), value: aviso)
            .alert(TextosTracking.tituloFinalizar, isPresented: $confirmandoFin) {
                Button("Cancelar", role: .cancel) {}
                Button("Finalizar") { Task { await finalizar() } }
            } message: {
                Text(TextosTracking.mensajeFinalizar)
            }
            .alert(TextosTracking.tituloConduccion, isPresented: $proponiendoInicio) {
                Button("No, gracias", role: .cancel) {}
                Button("Sí, iniciar") { eligiendoPropositoAuto = true }
            } message: {
                Text(TextosTracking.mensajeConduccion)
            }
            .task { await alAparecer() }
            .task(id: estado.tripId) { await cargarTarifaSiFalta() }
            .task(id: aviso?.id) { await ocultarAvisoLuego() }
            .task(id: idViajeAtendido) { await limpiarRutaFinalLuego() }
            .onChange(of: estado.currentPosition) { _, posicion in seguir(posicion) }
            .onChange(of: estado.isTracking, initial: true) { _, activo in ajustarBarra(activo) }
            .onChange(of: estado.isTracking) { _, activo in
                guard activo else { return }
                errorMapa = nil
                rutaFinal = []
                if let posicion = tracking.estado.currentPosition { centrar(en: posicion) }
            }
            .onChange(of: tracking.conduccionDetectada) { _, detectada in
                if detectada, !tracking.estado.isTracking, !iniciando { proponiendoInicio = true }
            }
            .onChange(of: tracking.ultimoViajeGuardado?.id) { _, _ in
                // También llega aquí el cierre por auto-stop
                if let viaje = tracking.ultimoViajeGuardado, !tracking.estado.isTracking { alGuardar(viaje, rutaPrevia: []) }
            }
            .onChange(of: tracking.permiso) { _, permiso in
                if permiso.concedido, errorMapa != nil { Task { await cargarMapa() } }
            }
            .onChange(of: fase) { _, nueva in
                // Al volver de Ajustes con el permiso ya dado
                if nueva == .active, errorMapa != nil { Task { await cargarMapa() } }
            }
    }

    // MARK: Mapa

    private func mapa(_ estado: EstadoTracking) -> some View {
        let puntos = estado.isTracking ? estado.routePoints : rutaFinal
        return MapaTracking(
            camara: $camara,
            ruta: puntos.map(\.coordenada),
            inicio: puntos.first?.coordenada,
            fin: estado.isTracking ? nil : rutaFinal.last?.coordenada,
            posicion: (estado.currentPosition ?? rutaFinal.last ?? posicionInicial)?.coordenada,
            // Con un recorrido registrándose manda la posición del servicio; si no, la del sistema
            puntoDelSistema: !dependencias.esMuestra && tracking.permiso.concedido && !estado.registrando)
            // El margen que el contenedor reserva para las listas subiría el logo de Mapas
            .contentMargins(.bottom, 0, for: .scrollContent)
            // En recorrido el logo de Mapas queda entre el velocímetro y el botón de centrar, sin que lo tapen
            .safeAreaPadding(.horizontal, estado.isTracking ? 82 : 0)
    }

    @ViewBuilder
    private var capaDelMapa: some View {
        if let errorMapa {
            CapaErrorMapaTracking(
                mensaje: errorMapa,
                ofrecerAjustes: tracking.permiso == .denegado,
                reintentar: { Task { await cargarMapa() } },
                abrirAjustes: {
                    if let url = URL(string: UIApplication.openSettingsURLString) { abrirURL(url) }
                })
            .transition(.opacity)
        } else if cargandoMapa {
            CapaCargaMapaTracking().transition(.opacity)
        }
    }

    // MARK: Cabecera

    private func cabecera(_ estado: EstadoTracking) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if estado.isTracking {
                FranjaRecorridoTracking(estado: estado, subtitulo: subtitulo(estado),
                                        deduccion: textoDeduccion(millas: estado.currentDistance),
                                        hayTarifa: tarifa?.mileageRate != nil)
            }
            // Con el error del mapa a la vista lo taparía; Inicio muestra los mismos avisos
            if errorMapa == nil || estado.isTracking { AvisoAccesoApp(conExportar: !estado.isTracking, breve: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// "Negocios · jue, 19 nov"
    private func subtitulo(_ estado: EstadoTracking) -> String {
        let proposito = (estado.purpose ?? .personal).etiqueta
        guard let inicio = estado.fechaInicio else { return proposito }
        let fecha = inicio.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
        return "\(proposito) · \(fecha)"
    }

    private var botonCentrar: some View {
        BotonFlotanteMapa(simbolo: "location.fill", etiqueta: "Centrar el mapa en mi ubicación") { recentrar() }
    }

    // MARK: Panel inferior

    @ViewBuilder
    private func panelInferior(_ estado: EstadoTracking) -> some View {
        if estado.isTracking {
                BarraRecorridoTracking(
                    estado: estado,
                    finalizando: finalizando,
                    ocupado: finalizando || cambiandoPausa,
                    pausar: { Task { await pausar() } },
                    reanudar: { Task { await reanudar() } },
                    finalizar: { confirmandoFin = true })
                // Sobre el mapa, como en una app de mapas: velocímetro a la izquierda y centrar a la derecha
                .overlay(alignment: .top) {
                    HStack(alignment: .bottom) {
                        VelocimetroTracking(mph: estado.isPaused ? 0 : estado.currentSpeed)
                        Spacer(minLength: 0)
                        botonCentrar
                    }
                    .padding(.horizontal, 16)
                    .alignmentGuide(.top) { $0[.bottom] + 12 }
                }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            // Fuera del alto del panel: así el logo de Mapas baja hasta su borde
            HojaInicioTracking(proposito: $propositoElegido, iniciando: iniciando) { Task { await iniciar() } }
                .overlay(alignment: .topTrailing) {
                    botonCentrar.padding(.trailing, 16).alignmentGuide(.top) { $0[.bottom] + 12 }
                }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Durante el recorrido la barra de pestañas se quita y el mapa ocupa toda la pantalla.
    private func ajustarBarra(_ enRecorrido: Bool) {
        guard enRecorrido != barraOculta else { return }
        barraOculta = enRecorrido
        if enRecorrido { barraPestanas?.cubrir(.tracking) } else { barraPestanas?.descubrir(.tracking) }
    }

    /// Deducción en vivo: "+$8.36", "Sin tarifa configurada" si la oficina no tiene tarifa, nil si aún no se sabe.
    private func textoDeduccion(millas: Double) -> String? {
        guard let tarifa else { return nil }
        guard let importe = Deducciones.enCurso(millas: millas, tarifa: tarifa.mileageRate) else { return Deducciones.sinTarifa }
        guard let moneda = tarifa.currency, !moneda.isEmpty else {
            return Deducciones.textoEnCurso(millas: millas, tarifa: tarifa.mileageRate, moneda: nil)
        }
        return "+" + importe.formatted(.currency(code: moneda).locale(locale))
    }

    // MARK: Aviso flotante

    @ViewBuilder
    private var capaAviso: some View {
        if let aviso {
            VistaAvisoFlotanteTracking(aviso: aviso) { self.aviso = nil }
                .padding(.horizontal, Medidas.margen)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(aviso.id)
        }
    }

    private func mostrar(_ mensaje: String, _ tono: AvisoFlotanteTracking.Tono) {
        aviso = AvisoFlotanteTracking(mensaje: mensaje, tono: tono)
        AccessibilityNotification.Announcement(mensaje).post()
    }

    private func ocultarAvisoLuego() async {
        guard aviso != nil else { return }
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { aviso = nil }
    }

    // MARK: Carga del mapa y cámara

    private func alAparecer() async {
        await cargarMapa()
        if tracking.conduccionDetectada, !tracking.estado.isTracking { proponiendoInicio = true }
    }

    /// Pide el permiso si hace falta y centra el mapa en la posición actual (`loadMapbox` + `initializeMap`).
    private func cargarMapa() async {
        guard !cargaEnCurso else { return }
        cargaEnCurso = true
        cargandoMapa = true
        errorMapa = nil
        defer {
            cargaEnCurso = false
            cargandoMapa = false
        }
        // Con un recorrido en curso ya hay posición: no se espera al GPS
        if let actual = tracking.estado.currentPosition {
            centrar(en: actual, animado: false)
            return
        }
        do {
            try await tracking.solicitarPermisos()
        } catch {
            errorMapa = TextosTracking.errorUbicacion
            return
        }
        guard let posicion = await tracking.posicionActual() else {
            // Si mientras tanto empezó un recorrido, el mapa ya tiene dónde centrarse
            if tracking.estado.currentPosition == nil { errorMapa = TextosTracking.errorUbicacion }
            return
        }
        posicionInicial = posicion
        if !tracking.estado.isTracking { centrar(en: posicion, animado: false) }
    }

    private func centrar(en punto: PuntoGPS, animado: Bool = true) {
        let destino = MapCameraPosition.camera(MapCamera(centerCoordinate: punto.coordenada, distance: alturaCamara))
        if animado, !reducirMovimiento {
            withAnimation(.easeInOut(duration: 0.4)) { camara = destino }
        } else {
            camara = destino
        }
    }

    /// La cámara sigue al recorrido hasta que la persona mueve el mapa; el botón de centrar la reengancha.
    private func seguir(_ posicion: PuntoGPS?) {
        guard let posicion, tracking.estado.isTracking, !camara.positionedByUser else { return }
        centrar(en: posicion)
    }

    private func recentrar() {
        guard tracking.permiso.concedido || tracking.estado.currentPosition != nil else {
            Task { await cargarMapa() }
            return
        }
        if let conocida = tracking.estado.currentPosition ?? posicionInicial { centrar(en: conocida) }
        // Sin recorrido registrándose la posición conocida puede ser vieja: se pide una nueva
        guard !tracking.estado.registrando else { return }
        Task {
            guard let posicion = await tracking.posicionActual() else {
                if posicionInicial == nil, tracking.estado.currentPosition == nil { errorMapa = TextosTracking.errorUbicacion }
                return
            }
            if !tracking.estado.isTracking { posicionInicial = posicion }
            if !tracking.estado.registrando { centrar(en: posicion) }
        }
    }

    // MARK: Controles del recorrido

    private func iniciar() async {
        guard let proposito = propositoElegido else {
            mostrar(TextosTracking.sinProposito, .advertencia)
            return
        }
        guard !iniciando, !tracking.estado.isTracking else { return }
        // En gracia o sin acceso no se inician viajes nuevos; lo ya grabado sigue sincronizando
        if let bloqueo = dependencias.autenticacion.acceso?.bloqueoDeViajes {
            mostrar(bloqueo, .advertencia)
            return
        }
        iniciando = true
        defer { iniciando = false }
        do {
            // Igual que la app híbrida: primero la tarifa de la oficina para ese propósito
            tarifa = try await dependencias.viajes.configuracionMillaje(proposito: proposito)
            try await tracking.iniciar(proposito: proposito)
            rutaFinal = []
            mostrar(TextosTracking.iniciado, .exito)
        } catch {
            mostrar(RechazoAcceso(error)?.mensaje ?? MensajesError.general(error, porDefecto: TextosTracking.errorIniciar), .error)
        }
    }

    private func pausar() async {
        guard !cambiandoPausa else { return }
        cambiandoPausa = true
        defer { cambiandoPausa = false }
        do {
            try await tracking.pausar()
            mostrar(TextosTracking.pausado, .advertencia)
        } catch {
            mostrar(TextosTracking.errorPausar, .error)
        }
    }

    private func reanudar() async {
        guard !cambiandoPausa else { return }
        cambiandoPausa = true
        defer { cambiandoPausa = false }
        do {
            try await tracking.reanudar()
            mostrar(TextosTracking.reanudado, .exito)
        } catch {
            mostrar(TextosTracking.errorReanudar, .error)
        }
    }

    private func finalizar() async {
        guard !finalizando else { return }
        finalizando = true
        defer { finalizando = false }
        let rutaPrevia = tracking.estado.routePoints
        do {
            if let viaje = try await tracking.detener() { alGuardar(viaje, rutaPrevia: rutaPrevia) }
        } catch {
            mostrar(MensajesError.general(error, porDefecto: TextosTracking.errorFinalizar), .error)
        }
    }

    /// Después de guardar (a mano o por auto-stop): aviso, ruta con marcador de fin unos segundos y vuelta al inicio.
    private func alGuardar(_ viaje: Viaje, rutaPrevia: [PuntoGPS]) {
        guard viaje.id != idViajeAtendido else { return }
        idViajeAtendido = viaje.id
        rutaFinal = viaje.route.isEmpty ? rutaPrevia : viaje.route
        if let ultimo = rutaFinal.last { posicionInicial = ultimo }
        propositoElegido = nil
        tarifa = nil
        mostrar(viaje.pendiente ? TextosTracking.guardadoPendiente : TextosTracking.guardadoSincronizado, .exito)
    }

    private func limpiarRutaFinalLuego() async {
        guard idViajeAtendido != nil, !rutaFinal.isEmpty else { return }
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { rutaFinal = [] }
    }

    /// Un recorrido restaurado (app reabierta) no trae la tarifa: se consulta sin bloquear la pantalla.
    private func cargarTarifaSiFalta() async {
        let estado = tracking.estado
        guard estado.isTracking, tarifa == nil, !iniciando, let proposito = estado.purpose else { return }
        let id = estado.tripId
        guard let configuracion = try? await dependencias.viajes.configuracionMillaje(proposito: proposito) else { return }
        if tracking.estado.tripId == id, tracking.estado.isTracking, tarifa == nil { tarifa = configuracion }
    }
}

#Preview("Inicio") {
    PantallaTracking().conDatosDeMuestra()
}

#Preview("Recorrido en curso") {
    PantallaTracking().conDatosDeMuestra(tracking: DatosMuestra.trackingEnCurso)
}

#Preview("Recorrido en pausa") {
    var estado = DatosMuestra.trackingEnCurso
    estado.isPaused = true
    estado.currentSpeed = 0
    return PantallaTracking().conDatosDeMuestra(tracking: estado)
}
