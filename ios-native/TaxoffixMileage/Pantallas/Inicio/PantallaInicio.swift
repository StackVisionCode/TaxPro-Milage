import SwiftUI

/// Destinos que el inicio empuja en su pila.
enum DestinoInicio: Hashable {
    case viaje(String)
    case formulario(String)
}

/// Inicio del portal (nodo `Vc5Up` "P · 01 Inicio (portal + millas)" de milage.pen).
///
/// Sobre el cielo: oficina, campana y avatar; fecha y saludo; carrusel de tarjetas de vidrio (solicitudes y millas)
/// y la fila de acciones. En la hoja blanca: "Siguiente paso", las tarjetas de millas y de la próxima cita, y "Tu oficina".
///
/// Los módulos del portal dependen de la cuenta: sin Solicitudes, la primera tarjeta es la de millas y
/// "Siguiente paso" se sustituye por los recorridos recientes; sin Calendario, la segunda tarjeta pastel
/// muestra los recorridos del mes; sin preparador asignado, "Tu oficina" no aparece.
struct PantallaInicio: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(ControlBarraPestanas.self) private var controlBarra: ControlBarraPestanas?
    @Environment(\.dynamicTypeSize) private var tamanoLetra

    @State private var ruta: [DestinoInicio] = []
    /// A quién llamar desde "Tu oficina" (lo atiende `presentaLlamada(a:)`).
    @State private var contactoALlamar: ContactoOficina?
    /// Solo la primera carga muestra esqueletos; al refrescar se conservan los datos en pantalla.
    @State private var cargando = true
    @State private var deduccionDelMes: Double?
    @State private var errorCarga: String?
    @State private var reintentando = false
    @State private var accionesAbiertas = false
    @State private var abriendoChat = false
    // Subida del "Siguiente paso" (el mismo flujo que `PantallaSolicitudes`)
    @State private var solicitudParaSubir: SolicitudDocumento?
    @State private var errorDeSubida: String?
    @State private var aviso: AvisoFlotanteSolicitudes?

    init() {}

    // MARK: Datos

    private var estadisticas: EstadisticasUsuario? { dependencias.viajes.estadisticas }
    private var recientes: [Viaje] { dependencias.viajes.viajesRecientes }
    private var tracking: EstadoTracking { dependencias.tracking.estado }
    private var cliente: PerfilCliente? { dependencias.autenticacion.cliente }
    private var cargandoMillas: Bool { cargando && estadisticas == nil }

    /// Solicitudes está disponible para esta cuenta (plan de la oficina y permiso).
    private var conSolicitudes: Bool {
        let servicio = dependencias.solicitudes
        return servicio.disponibilidad.estaDisponible && servicio.estado != .sinAcceso
    }

    private var conMensajes: Bool { dependencias.mensajes.disponible }
    private var conCalendario: Bool { dependencias.calendario.disponibilidad.estaDisponible }

    private var nombreOficina: String? {
        let nombre = cliente?.tenant.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nombre.isEmpty ? nil : nombre
    }

    /// Como la plantilla: inicial del nombre + inicial del apellido (o "U").
    private var iniciales: String {
        let letras = cliente?.iniciales ?? ""
        return letras.isEmpty ? "U" : letras
    }

    private var saludo: String {
        let nombre = cliente?.firstName.trimmingCharacters(in: .whitespaces) ?? ""
        return nombre.isEmpty ? FormatoInicio.saludo() : "\(FormatoInicio.saludo()), \(nombre)"
    }

    /// Primer paso pendiente que no se acaba de enviar desde este iPhone.
    private var siguientePaso: PasoSiguienteSolicitudes? {
        let servicio = dependencias.solicitudes
        return servicio.pasosSiguientes.first { paso in
            if case .subir(let solicitud, _) = paso { return !servicio.enviadasRecientes.contains(solicitud.id) }
            return true
        }
    }

    /// El preparador asignado: de "Mi oficina" del chat o, si no, el destinatario de "Llamar a mi oficina".
    private var preparador: (id: String, nombre: String, principal: Bool)? {
        let personas = dependencias.mensajes.oficina
        if let persona = personas.first(where: \.isPrimaryPreparer) ?? personas.first {
            return (persona.userId, persona.displayName, persona.isPrimaryPreparer)
        }
        if let contacto = dependencias.llamadas.preparador {
            return (contacto.userId, contacto.displayName, true)
        }
        return nil
    }

    // MARK: Vista

    var body: some View {
        NavigationStack(path: $ruta) {
            GeometryReader { geometria in
                ScrollView {
                    VStack(spacing: 0) {
                        heroe(ancho: geometria.size.width, margenSuperior: geometria.safeAreaInsets.top)
                        hoja
                    }
                }
                .refreshable { await Task { await cargar(completo: true) }.value }
            }
            // Lo que asoma al rebotar: cielo arriba, blanco de la hoja abajo
            .background {
                VStack(spacing: 0) {
                    Paleta.cieloArriba.frame(height: 300)
                    Paleta.tarjeta
                }
                .ignoresSafeArea()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DestinoInicio.self) { destino in
                switch destino {
                case .viaje(let id): PantallaDetalleViaje(idViaje: id).cubreBarraPestanas()
                case .formulario(let id): PantallaFormulario(idSolicitud: id).cubreBarraPestanas()
                }
            }
        }
        .presentaLlamada(a: $contactoALlamar)
        // Fuera del contenedor principal (vistas previas) nadie más arranca los servicios del portal
        .task { await cargar(completo: controlBarra == nil) }
        .onChange(of: estadoApp.pestana) { _, nueva in
            // Como `ionViewWillEnter`: al volver al inicio se refrescan las cifras
            if nueva == .inicio, !cargando { estadoApp.trasElCambio(a: .inicio) { await refrescarCifras() } }
        }
        .onChange(of: dependencias.tracking.ultimoViajeGuardado?.id) { _, nuevo in
            if nuevo != nil { Task { await cargarMillas() } }
        }
        .onChange(of: controlBarra?.repeticiones(de: .inicio)) { _, _ in ruta = [] }
        .confirmationDialog("Acciones rápidas", isPresented: $accionesAbiertas, titleVisibility: .visible) {
            Button("Iniciar recorrido") { ir(.tracking) }
            if dependencias.documentos.disponibilidad.estaDisponible {
                Button("Enviar documentos") { estadoApp.abrirEnMas(.documentos) }
            }
            if conCalendario {
                Button("Reservar una cita") { estadoApp.abrirEnMas(.calendario) }
            }
            if conMensajes {
                Button("Escribir a mi oficina") { escribirAMiOficina() }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .sheet(item: $solicitudParaSubir, onDismiss: { errorDeSubida = nil }) { solicitud in
            HojaElegirArchivoSolicitud(
                titulo: "Subir \(solicitud.title)",
                pista: TextosSubidaSolicitudes.pista(dependencias.solicitudes.politicaSubida),
                subida: dependencias.solicitudes.subidas[solicitud.id],
                error: errorDeSubida,
                nota: "Tu oficina recibe un aviso cuando termina la subida."
            ) { archivos in
                subir(archivos, a: solicitud)
            }
        }
        .avisoFlotanteSolicitudes($aviso)
    }

    // MARK: - Héroe sobre el cielo

    private func heroe(ancho: CGFloat, margenSuperior: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BarraSuperiorInicio(
                nombreOficina: nombreOficina,
                iniciales: iniciales,
                avisosSinLeer: dependencias.notificaciones.sinLeer,
                alAbrirAvisos: { estadoApp.abrirEnMas(.notificaciones) },
                alAbrirPerfil: { estadoApp.abrirEnMas(.perfil) })
                .padding(.horizontal, Medidas.margen)
            titular
                .padding(.horizontal, Medidas.margen)
                .padding(.top, 18)
            carrusel(ancho: ancho)
                .padding(.top, 24)
            acciones
                .padding(.horizontal, Medidas.margen)
                .padding(.top, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background {
            // El cielo sube por detrás de la barra de estado
            FondoHeroeInicio().padding(.top, -margenSuperior)
        }
    }

    private var titular: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(FormatoInicio.fechaLarga())
                .font(.detalleFuerte)
                .foregroundStyle(Paleta.sub)
            Text(saludo)
                .estiloTituloPagina()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func carrusel(ancho: CGFloat) -> some View {
        let anchoTarjeta = CarruselInicio<EmptyView>.anchoTarjeta(pagina: ancho, varias: conSolicitudes)
        return CarruselInicio {
            if conSolicitudes {
                tarjetaSolicitudes(ancho: anchoTarjeta)
                tarjetaMillas(ancho: anchoTarjeta, infinito: false)
            } else {
                tarjetaMillas(ancho: anchoTarjeta, infinito: true)
            }
        }
    }

    private func tarjetaSolicitudes(ancho: CGFloat) -> some View {
        let servicio = dependencias.solicitudes
        let progreso = servicio.progreso
        return TarjetaCarruselInicio(ancho: ancho, infinito: true, etiqueta: "Tus solicitudes", pista: "Abre tus solicitudes",
                                     accion: { estadoApp.abrirEnMas(.solicitudes) }) {
            ContenidoTarjetaSolicitudes(
                progreso: progreso,
                cargando: servicio.estado == .cargando,
                conError: servicio.estado == .error && progreso.total == 0,
                pieIzquierdo: pieDePendientes(servicio),
                pieDerecho: pieDeMensajes(progreso))
        }
    }

    private func tarjetaMillas(ancho: CGFloat, infinito: Bool) -> some View {
        TarjetaCarruselInicio(ancho: ancho, infinito: infinito, etiqueta: "Millas", pista: "Abre el historial de recorridos",
                              accion: { ir(.historial) }) {
            ContenidoTarjetaMillas(estadisticas: estadisticas, deduccionDelMes: deduccionDelMes, cargando: cargandoMillas)
        }
    }

    /// "Por enviar · 2 documentos"; si solo quedan formularios, "Por completar · 1 formulario".
    private func pieDePendientes(_ servicio: any ServicioSolicitudes) -> (etiqueta: String, valor: String) {
        let documentos = servicio.solicitudes
            .filter { LogicaSolicitudes.estadoEfectivo($0, enviadas: servicio.enviadasRecientes) == .pending }.count
        let formularios = servicio.formularios.filter { $0.status == .pending || $0.status == .returned }.count
        if documentos == 0, formularios > 0 {
            return ("Por completar", "\(formularios) \(formularios == 1 ? "formulario" : "formularios")")
        }
        return ("Por enviar", "\(documentos) \(documentos == 1 ? "documento" : "documentos")")
    }

    /// "Mensajes · 3 nuevos"; sin chat en la cuenta, lo que la oficina está revisando.
    private func pieDeMensajes(_ progreso: ProgresoSolicitudes) -> (etiqueta: String, valor: String) {
        guard conMensajes else { return ("En revisión", String(progreso.enRevision)) }
        let nuevos = dependencias.mensajes.totalSinLeer
        return ("Mensajes", nuevos == 0 ? "Sin nuevos" : "\(nuevos) \(nuevos == 1 ? "nuevo" : "nuevos")")
    }

    private var acciones: some View {
        HStack(spacing: Medidas.separacionCorta) {
            // Las píldoras se desplazan si no caben (pantallas estrechas o letra grande); el "+" queda fijo
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Medidas.separacionCorta) {
                    if conSolicitudes {
                        PildoraInicio(titulo: "Solicitudes") { estadoApp.abrirEnMas(.solicitudes) }
                    } else {
                        PildoraInicio(titulo: "Recorrido") { ir(.tracking) }
                    }
                    if conMensajes {
                        PildoraInicio(titulo: "Mensajes") { ir(.chat) }
                    } else {
                        PildoraInicio(titulo: "Historial") { ir(.historial) }
                    }
                    PildoraMasInicio { ir(.mas) }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            BotonRedondo(simbolo: "plus", etiqueta: "Acciones rápidas") { accionesAbiertas = true }
        }
    }

    // MARK: - Hoja blanca

    private var hoja: some View {
        HojaBlanca(separacion: 18) {
            AvisoAccesoApp()
            if let errorCarga {
                VStack(alignment: .leading, spacing: Medidas.separacionCorta) {
                    Aviso(errorCarga)
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno,
                                  cargando: reintentando) { reintentar() }
                }
            }
            if tracking.isTracking {
                TarjetaTrackingActivo(estado: tracking) { ir(.tracking) }
            }
            if conSolicitudes {
                seccionSiguientePaso
            } else {
                seccionRecientes
            }
            bento
            if let preparador {
                seccionOficina(preparador)
            }
        }
        // Detrás de las esquinas redondeadas sigue el gris en el que termina el cielo
        .background(alignment: .top) { Paleta.fondo.frame(height: Medidas.radioHoja + 8) }
    }

    private var seccionSiguientePaso: some View {
        let servicio = dependencias.solicitudes
        let paso = siguientePaso
        var subida: SubidaSolicitud?
        if case .subir(let solicitud, _)? = paso { subida = servicio.subidas[solicitud.id] }
        return SeccionSiguientePaso(
            estado: servicio.estado,
            paso: paso,
            vencimiento: paso.flatMap { LogicaSolicitudes.vencimiento($0.vence, zona: servicio.zonaHoraria) },
            puedeSubir: servicio.subidaDisponible.estaDisponible,
            subida: subida,
            alActuar: { actuar($0) },
            alVerSolicitudes: { estadoApp.abrirEnMas(.solicitudes) },
            alReintentar: { Task { await dependencias.solicitudes.cargar(silencioso: false) } })
    }

    private var seccionRecientes: some View {
        VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Recorridos recientes", tituloAccion: "Ver todos") { ir(.historial) }
            if cargando && recientes.isEmpty {
                VStack(spacing: Medidas.separacionCorta) {
                    ForEach(0..<3, id: \.self) { _ in Esqueleto() }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cargando recorridos")
            } else if recientes.isEmpty {
                EstadoVacio(simbolo: "car", titulo: "No hay recorridos aún", mensaje: "Inicia tu primer recorrido ahora")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                ListaTarjeta(enTarjeta: false) {
                    ForEach(recientes.prefix(5)) { viaje in
                        FilaViajeInicio(viaje: viaje) { ruta.append(.viaje(viaje.id)) }
                    }
                }
            }
        }
    }

    // MARK: Tarjetas pastel

    @ViewBuilder
    private var bento: some View {
        if tamanoLetra.isAccessibilitySize {
            VStack(spacing: Medidas.separacionCorta) {
                tarjetaMillasDelMes
                tarjetaCita
            }
        } else {
            HStack(spacing: Medidas.separacionCorta) {
                tarjetaMillasDelMes
                tarjetaCita
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Menta: "277.9 mi" + "Millas en nov · $186.20" y el botón que lleva a iniciar un recorrido.
    private var tarjetaMillasDelMes: some View {
        let mes = FormatoInicio.mesCorto()
        return TarjetaBentoInicio(
            tono: .menta,
            simbolo: "point.topleft.down.curvedto.point.bottomright.up",
            valor: estadisticas.map { FormatoInicio.millas($0.milesThisMonth, decimales: 1) } ?? "—",
            rotulo: "Millas en \(mes) · \(deduccionDelMes.map(FormatoInicio.moneda) ?? "Sin estimación")",
            cargando: cargandoMillas,
            esquina: .init(simbolo: tracking.isTracking ? "location.north.fill" : "play.fill",
                           etiqueta: tracking.isTracking ? "Ver el recorrido en curso" : "Iniciar recorrido",
                           accion: { ir(.tracking) }))
    }

    /// Lila: lo próximo del calendario. Sin módulo de calendario, los recorridos del mes.
    @ViewBuilder
    private var tarjetaCita: some View {
        let calendario = dependencias.calendario
        if !conCalendario {
            TarjetaBentoInicio(
                tono: .lila, simbolo: "car",
                valor: estadisticas.map { String($0.tripsThisMonth) } ?? "—",
                rotulo: "Recorridos en \(FormatoInicio.mesCorto())",
                cargando: cargandoMillas,
                pista: "Abre el historial", accion: { ir(.historial) })
        } else if let proximo = calendario.proximo {
            TarjetaBentoInicio(
                tono: .lila, simbolo: simbolo(de: proximo),
                valor: proximo.cuando, rotulo: proximo.titulo,
                pista: "Abre el calendario", accion: { estadoApp.abrirEnMas(.calendario) })
        } else {
            TarjetaBentoInicio(
                tono: .lila, simbolo: "calendar",
                valor: "Sin citas próximas",
                rotulo: calendario.puedeReservar ? "Reservar una cita" : "Ver calendario",
                cargando: !calendario.accesoListo,
                pista: "Abre el calendario", accion: { estadoApp.abrirEnMas(.calendario) })
        }
    }

    private func simbolo(de proximo: ProximoEvento) -> String {
        switch proximo.entrada.clase {
        case .reunion: return "video"
        case .vencimiento: return "clock"
        case .cita: return proximo.entrada.cita?.isVirtual == true ? "video" : "calendar"
        }
    }

    // MARK: Tu oficina

    private func seccionOficina(_ preparador: (id: String, nombre: String, principal: Bool)) -> some View {
        let nombre = preparador.nombre.trimmingCharacters(in: .whitespaces)
        let presencia = dependencias.mensajes.presencia[preparador.id]?.texto
        let rol = preparador.principal ? "Tu preparador" : "Oficina"
        let llamadas = dependencias.llamadas
        return SeccionOficinaInicio(
            nombre: nombre.isEmpty ? (nombreOficina ?? "Tu oficina") : nombre,
            detalle: [rol, presencia].compactMap { $0 }.joined(separator: " · "),
            puedeEscribir: conMensajes,
            puedeLlamar: llamadas.acceso.estaDisponible && llamadas.puedeLlamar,
            abriendoChat: abriendoChat,
            alEscribir: { escribirAMiOficina() },
            // Misma entrada que "Llamar a mi oficina" de Llamadas: elige audio o video y abre la antesala
            alLlamar: {
                contactoALlamar = ContactoOficina(userId: preparador.id, displayName: nombre.isEmpty ? "Tu oficina" : nombre,
                                                  isPrimaryPreparer: preparador.principal)
            })
    }

    // MARK: - Acciones

    private func ir(_ pestana: Pestana) { estadoApp.pestana = pestana }

    private func actuar(_ paso: PasoSiguienteSolicitudes) {
        switch paso {
        case .subir(let solicitud, _):
            if dependencias.solicitudes.subidaDisponible.estaDisponible {
                errorDeSubida = nil
                solicitudParaSubir = solicitud
            } else {
                estadoApp.abrirEnMas(.solicitudes)
            }
        case .formulario(let formulario, _):
            ruta.append(.formulario(formulario.id))
        case .rechazada:
            estadoApp.abrirEnMas(.solicitudes)
        }
    }

    /// Igual que `PantallaSolicitudes.subir`: al terminar cierra la hoja y avisa; si falla, el error queda en la hoja.
    private func subir(_ archivos: [ArchivoSolicitud], a solicitud: SolicitudDocumento) {
        guard let archivo = archivos.first else { return }
        errorDeSubida = nil
        Task {
            let resultado = await dependencias.solicitudes.subir(archivo, aSolicitud: solicitud.id)
            let hojaAbierta = solicitudParaSubir?.id == solicitud.id
            if resultado.vinculado {
                if hojaAbierta { solicitudParaSubir = nil }
                aviso = AvisoFlotanteSolicitudes(texto: resultado.mensaje, esError: resultado.esError)
            } else if hojaAbierta {
                errorDeSubida = resultado.mensaje
            } else {
                aviso = AvisoFlotanteSolicitudes(texto: resultado.mensaje, esError: true)
            }
        }
    }

    /// Abre el chat con el preparador (la pestaña Chat abre la conversación pedida); si no se puede, deja la lista.
    private func escribirAMiOficina() {
        let mensajes = dependencias.mensajes
        guard let preparador, !abriendoChat else {
            ir(.chat)
            return
        }
        if let existente = mensajes.conversaciones.first(where: { conversacion in
            conversacion.esDirecta && conversacion.participants.contains { $0.userId == preparador.id }
        }) {
            mensajes.conversacionPorAbrir = existente.id
            ir(.chat)
            return
        }
        guard mensajes.puedeIniciarConversacion else {
            ir(.chat)
            return
        }
        abriendoChat = true
        Task {
            if let id = try? await mensajes.iniciarConversacion(con: preparador.id) {
                mensajes.conversacionPorAbrir = id
            }
            abriendoChat = false
            ir(.chat)
        }
    }

    private func reintentar() {
        guard !reintentando else { return }
        reintentando = true
        Task {
            await cargar(completo: true)
            reintentando = false
        }
    }

    // MARK: - Carga

    /// Millas + portal. `completo`: también lo que el contenedor principal ya arrancó al entrar
    /// (`ResumenPortal.iniciar()` y el presentador de llamadas), para "deslizar para refrescar" y las vistas previas.
    private func cargar(completo: Bool) async {
        async let portal: Void = cargarPortal(completo: completo)
        await cargarMillas()
        await portal
    }

    /// `loadData`: perfil (si falta), recorridos, estadísticas y estimado del mes.
    private func cargarMillas() async {
        let viajes = dependencias.viajes
        if dependencias.autenticacion.cliente == nil {
            _ = try? await dependencias.autenticacion.cargarPerfil()
        }
        var fallo = false
        // Listado completo (no solo la primera página): `viajes` es el mismo listado que lee el historial
        do { try await viajes.cargarViajes() } catch { fallo = true }
        do { try await viajes.cargarEstadisticas() } catch { fallo = true }
        deduccionDelMes = try? await viajes.estimadoDelMes()
        if !Task.isCancelled {
            errorCarga = fallo ? "No se pudieron actualizar tus datos. Desliza hacia abajo o toca Reintentar." : nil
        }
        cargando = false
    }

    private func cargarPortal(completo: Bool) async {
        let d = dependencias
        async let calendario: Void = Self.cargarCalendario(d.calendario)
        if completo {
            let primeraVez = controlBarra == nil
            async let solicitudes: Void = d.solicitudes.cargar(silencioso: d.solicitudes.estado == .lista)
            async let mensajes: Void = Self.cargarMensajes(d.mensajes, iniciar: primeraVez)
            async let notificaciones: Void = Self.cargarNotificaciones(d.notificaciones, iniciar: primeraVez)
            async let llamadas: Void = Self.cargarLlamadas(d.llamadas)
            _ = await (solicitudes, mensajes, notificaciones, llamadas)
        }
        await calendario
    }

    private static func cargarCalendario(_ servicio: any ServicioCalendario) async {
        await servicio.preparar()
        if servicio.disponibilidad.estaDisponible { await servicio.refrescarResumen() }
    }

    private static func cargarMensajes(_ servicio: any ServicioMensajes, iniciar: Bool) async {
        if iniciar { await servicio.iniciar() } else { await servicio.refrescarSinLeer() }
    }

    private static func cargarNotificaciones(_ servicio: any ServicioNotificaciones, iniciar: Bool) async {
        if iniciar { await servicio.iniciar() } else { await servicio.refrescarSinLeer() }
    }

    private static func cargarLlamadas(_ servicio: any ServicioLlamadas) async {
        await servicio.refrescarAcceso()
        if servicio.preparador == nil { await servicio.cargarPreparador() }
    }

    /// Refresco ligero al volver a la pestaña: cifras de millas y lo próximo del calendario, sin recargar el listado.
    private func refrescarCifras() async {
        let viajes = dependencias.viajes
        async let calendario: Void = Self.cargarCalendario(dependencias.calendario)
        _ = try? await viajes.cargarEstadisticas()
        deduccionDelMes = try? await viajes.estimadoDelMes()
        await calendario
    }
}

#Preview("Inicio") {
    PantallaInicio().conDatosDeMuestra()
}

#Preview("Inicio con tracking activo") {
    PantallaInicio().conDatosDeMuestra(tracking: DatosMuestra.trackingEnCurso)
}

#Preview("Inicio, letra grande") {
    PantallaInicio().conDatosDeMuestra()
        .environment(\.dynamicTypeSize, .accessibility2)
}
