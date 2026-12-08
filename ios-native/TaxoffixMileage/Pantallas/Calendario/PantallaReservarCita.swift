import SwiftUI

/// Reserva desde el portal (`/client/calendar/book`): tipo → preparador (se omite si hay uno) → día y hora →
/// confirmar. Con aprobación de la oficina la reserva es una solicitud ("Solicitud enviada · Pendiente de
/// confirmar"); sin ella queda reservada al momento. Se empuja sobre un `NavigationStack` ajeno.
struct PantallaReservarCita: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var volver

    private enum Paso: Int, Hashable {
        case tipo, preparador, hora, confirmar, listo

        var titulo: String {
            switch self {
            case .tipo: return "¿Qué necesitas?"
            case .preparador: return "¿Con quién quieres reunirte?"
            case .hora: return "Elige día y hora"
            case .confirmar: return "Confirma tu cita"
            case .listo: return ""
            }
        }
    }

    private enum Estado: Equatable {
        case cargando, lista, error, noDisponible
    }

    /// A quién se eligió: una persona o "Cualquiera disponible" (el servidor asigna a quien esté libre).
    private enum Eleccion: Equatable {
        case cualquiera
        case persona(PreparadorReservable)
    }

    @State private var estado = Estado.cargando
    @State private var opciones: OpcionesReserva?
    @State private var paso = Paso.tipo
    @State private var tipo: TipoReservable?
    @State private var eleccion: Eleccion?
    @State private var hueco: HuecoReserva?
    @State private var recarga = 0
    @State private var enviando = false
    @State private var error: String?
    /// Aviso del paso 3 (por ejemplo, la hora se acaba de ocupar).
    @State private var avisoDeHora: String?
    @State private var reservada: CitaPortal?
    /// Nace al entrar al paso de confirmar y se reutiliza en los reintentos.
    @State private var claveIdempotencia: String?

    private let alVerEnCalendario: ((CitaPortal) -> Void)?

    /// - Parameter alVerEnCalendario: "Ver en calendario" del final. Sin él, el botón solo vuelve atrás.
    init(alVerEnCalendario: ((CitaPortal) -> Void)? = nil) {
        self.alVerEnCalendario = alVerEnCalendario
    }

    private var calendario: any ServicioCalendario { dependencias.calendario }
    private var formato: FormatoCalendario { calendario.formato }
    private var pideAprobacion: Bool { opciones?.pideAprobacion == true }
    private var unSoloPreparador: Bool { opciones?.preparers.count == 1 }
    /// Pasos visibles: sin el del preparador cuando solo hay uno.
    private var pasos: [Paso] { unSoloPreparador ? [.tipo, .hora, .confirmar] : [.tipo, .preparador, .hora, .confirmar] }
    private var indice: Int { pasos.firstIndex(of: paso) ?? 0 }
    private var idPreparador: String? {
        if case .persona(let p) = eleccion { return p.userId }
        return nil
    }
    private var nombrePreparador: String {
        switch eleccion {
        case .persona(let p): return p.displayName
        case .cualquiera: return "cualquier preparador disponible"
        case nil: return ""
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                barraSuperior

                switch estado {
                case .cargando:
                    EncabezadoPagina("Reservar una cita", subtitulo: "Elige lo que necesitas y una hora que te venga bien")
                    VStack(spacing: 10) { ForEach(0..<3, id: \.self) { _ in Esqueleto(alto: 76) } }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Cargando opciones de reserva")
                case .error:
                    EncabezadoPagina("Reservar una cita")
                    Aviso("No pudimos cargar las opciones de reserva.")
                    BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                        Task { await cargarOpciones() }
                    }
                case .noDisponible:
                    noDisponible
                case .lista:
                    if paso == .listo, let reservada {
                        confirmacion(reservada)
                    } else {
                        EncabezadoPagina(paso == .confirmar && pideAprobacion ? "Revisa tu solicitud" : paso.titulo,
                                         subtitulo: "Reservar una cita · paso \(indice + 1) de \(pasos.count)")
                        switch paso {
                        case .tipo: pasoTipo
                        case .preparador: pasoPreparador
                        case .hora: pasoHora
                        case .confirmar: pasoConfirmar
                        case .listo: EmptyView()
                        }
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { pie }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .task { if estado != .lista { await cargarOpciones() } }
    }

    // MARK: - Barra superior e indicador de pasos

    private var barraSuperior: some View {
        let enAsistente = estado == .lista && paso != .listo
        return HStack(spacing: 14) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: enAsistente && indice > 0 ? "Paso anterior" : "Volver") { atras() }
                .disabled(enviando)
                .accessibilityIdentifier("reserva.volver")
            if enAsistente {
                HStack(spacing: 6) {
                    ForEach(Array(pasos.enumerated()), id: \.offset) { posicion, _ in
                        Capsule()
                            .fill(posicion < indice ? Paleta.primario : posicion == indice ? Paleta.primario.opacity(0.45) : Color.white.opacity(0.7))
                            .frame(height: 5)
                            .frame(maxWidth: 36)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
                Text("\(indice + 1) de \(pasos.count)")
                    .font(.detalleFuerte)
                    .foregroundStyle(Paleta.sub)
                    .monospacedDigit()
                    .accessibilityLabel("Paso \(indice + 1) de \(pasos.count)")
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - No disponible

    private var noDisponible: some View {
        let sinPreparador = opciones?.faltaPreparador == true
        let mensaje: String
        if !calendario.puedeReservar {
            mensaje = "Tu oficina no te ha dado acceso para reservar citas en línea. Escríbele para agendar una hora."
        } else if sinPreparador {
            mensaje = "Tu oficina todavía no abrió horarios para reservar en línea. Envíale un mensaje para agendar una hora."
        } else {
            mensaje = "Tu oficina no toma citas en línea por ahora. Contáctala para agendar una hora."
        }
        return VStack(spacing: 16) {
            EstadoVacio(simbolo: "calendar.badge.exclamationmark", titulo: "La reserva no está disponible", mensaje: mensaje)
            if sinPreparador || !calendario.puedeReservar {
                BotonPrimario("Escribe a tu oficina", simbolo: "bubble.left") { estadoApp.pestana = .chat }
                    .accessibilityIdentifier("reserva.escribirOficina")
            }
            BotonPrimario("Volver al calendario", variante: .suave) { volver() }
        }
        .accessibilityIdentifier("reserva.noDisponible")
    }

    // MARK: - Paso 1: tipo

    private var pasoTipo: some View {
        VStack(spacing: 10) {
            ForEach(opciones?.types ?? []) { opcion in
                let color = Color(hexCalendario: opcion.colorHex) ?? Paleta.primario
                Button {
                    elegir(tipo: opcion)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: opcion.isVirtual ? "video" : "building.2")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(color)
                            .frame(width: Medidas.ladoMosaico, height: Medidas.ladoMosaico)
                            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: Medidas.radioMosaico, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(opcion.name)
                                .font(.cuerpoFuerte)
                                .foregroundStyle(Paleta.tinta)
                                .multilineTextAlignment(.leading)
                            Text("\(FormatoCalendario.duracion(opcion.durationMinutes)) · \(TextosCalendario.modalidad(virtual: opcion.isVirtual))")
                                .font(.detalle)
                                .foregroundStyle(Paleta.apagado)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        FlechaFila()
                    }
                    .padding(Medidas.rellenoTarjeta)
                    .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
                    .overlay {
                        if tipo?.id == opcion.id {
                            RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous)
                                .strokeBorder(Paleta.primario, lineWidth: 1.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityAddTraits(tipo?.id == opcion.id ? .isSelected : [])
                .accessibilityIdentifier("reserva.tipo.\(opcion.id)")
            }
        }
    }

    // MARK: - Paso 2: preparador

    private var pasoPreparador: some View {
        VStack(alignment: .leading, spacing: 10) {
            if opciones?.preparadoresDeLaOficina == true {
                Aviso("Todavía no tienes un preparador asignado, así que te reunirás con alguien de tu oficina.", tipo: .info)
            }
            if pideAprobacion {
                filaPreparador(titulo: "Cualquiera disponible", detalle: "Verás más horarios. Tu oficina asigna a quien esté libre.",
                               mosaico: Mosaico(simbolo: "person.2", tono: .cielo, forma: .circular), recomendado: true,
                               elegido: eleccion == .cualquiera) { elegir(.cualquiera) }
                    .accessibilityIdentifier("reserva.preparador.cualquiera")
            }
            ForEach(opciones?.preparers ?? []) { persona in
                filaPreparador(titulo: persona.displayName, detalle: nil,
                               mosaico: Mosaico(iniciales: Mosaico.iniciales(de: persona.displayName), tono: .lila, forma: .circular),
                               recomendado: false, elegido: eleccion == .persona(persona)) { elegir(.persona(persona)) }
                    .accessibilityIdentifier("reserva.preparador.\(persona.userId)")
            }
        }
    }

    private func filaPreparador(titulo: String, detalle: String?, mosaico: Mosaico, recomendado: Bool, elegido: Bool,
                                accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                mosaico
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(titulo)
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.tinta)
                            .multilineTextAlignment(.leading)
                        if recomendado { Insignia("Recomendado", tono: .cielo, simbolo: "sparkles") }
                    }
                    if let detalle {
                        Text(detalle)
                            .font(.detalle)
                            .foregroundStyle(Paleta.apagado)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FlechaFila()
            }
            .padding(Medidas.rellenoTarjeta)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .overlay {
                if elegido {
                    RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous)
                        .strokeBorder(Paleta.primario, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }

    // MARK: - Paso 3: día y hora

    @ViewBuilder
    private var pasoHora: some View {
        if let tipo {
            resumenDelTipo(tipo)
            if let avisoDeHora { Aviso(avisoDeHora) }
            SelectorHorarios(tipo: tipo.id, preparador: idPreparador, recarga: recarga, seleccionado: $hueco)
        }
    }

    /// Tarjeta "Planificación fiscal · 30 min / Videollamada · con Marta Peña".
    private func resumenDelTipo(_ tipo: TipoReservable) -> some View {
        Tarjeta {
            HStack(spacing: 12) {
                Mosaico(simbolo: tipo.isVirtual ? "video" : "building.2", tono: .lila)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(tipo.name) · \(FormatoCalendario.duracion(tipo.durationMinutes))")
                        .font(.cuerpoFuerte)
                        .foregroundStyle(Paleta.tinta)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(TextosCalendario.modalidad(virtual: tipo.isVirtual)) · con \(nombrePreparador)")
                        .font(.detalle)
                        .foregroundStyle(Paleta.apagado)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Paso 4: confirmar

    @ViewBuilder
    private var pasoConfirmar: some View {
        if pideAprobacion {
            Aviso("Tu oficina confirmará esta hora. Te avisaremos por correo.", tipo: .info, simbolo: "hourglass")
        }
        if let tipo, let hueco {
            Tarjeta {
                VStack(alignment: .leading, spacing: 16) {
                    FilaDatoCita(simbolo: "tag", etiqueta: "Qué") {
                        Text(tipo.name).font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                        Text("\(FormatoCalendario.duracion(tipo.durationMinutes)) · \(TextosCalendario.modalidad(virtual: tipo.isVirtual))")
                            .font(.etiqueta).foregroundStyle(Paleta.apagado)
                    }
                    FilaDatoCita(simbolo: "calendar", etiqueta: "Cuándo") {
                        Text(formato.cuando(inicio: hueco.inicio, fin: hueco.fin))
                            .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(formato.leyendaZona).font(.etiqueta).foregroundStyle(Paleta.apagado)
                    }
                    FilaDatoCita(simbolo: eleccion == .cualquiera ? "person.2" : "person", etiqueta: "Con") {
                        Text(eleccion == .cualquiera ? "Cualquier preparador disponible" : nombrePreparador)
                            .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                    }
                }
            }
        }
        if let nota = notaDeCambios {
            Label(nota, systemImage: "info.circle")
                .font(.detalle)
                .foregroundStyle(Paleta.sub)
                .padding(.horizontal, Medidas.sangriaTitulo)
        }
        if let error { Aviso(error) }
    }

    /// Hasta cuándo se puede cambiar en línea (`cutoffLabel`).
    private var notaDeCambios: String? {
        if pideAprobacion { return "Puedes retirar tu solicitud en cualquier momento antes de que tu oficina la confirme." }
        let minutos = opciones?.customerChangeCutoffMinutes ?? 0
        guard minutos > 0 else { return nil }
        let cantidad: String
        if minutos % 60 == 0 {
            let horas = minutos / 60
            cantidad = "\(horas) \(horas == 1 ? "hora" : "horas")"
        } else {
            cantidad = "\(minutos) minutos"
        }
        return "Puedes reprogramar o cancelar en línea hasta \(cantidad) antes de la cita."
    }

    // MARK: - Final

    @ViewBuilder
    private func confirmacion(_ cita: CitaPortal) -> some View {
        let solicitud = cita.pendiente
        VStack(spacing: 12) {
            Image(systemName: solicitud ? "hourglass" : "checkmark.circle.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(solicitud ? Paleta.mantequillaTinta : Paleta.verde)
                .frame(width: 72, height: 72)
                .background(solicitud ? Paleta.mantequilla : Paleta.menta, in: Circle())
                .accessibilityHidden(true)
            Text(solicitud ? "Solicitud enviada" : "¡Tu cita está reservada!")
                .estiloTituloPagina()
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if solicitud {
                Insignia("Pendiente de confirmar", tono: .mantequilla, simbolo: "circle.dashed")
                    .accessibilityIdentifier("reserva.pendiente")
            }
            Text(solicitud
                ? "Estamos apartando esta hora para ti. Tu oficina la confirmará y te avisaremos por correo."
                : "Enviamos los detalles a tu oficina. También la verás en tu calendario.")
                .font(.cuerpo)
                .foregroundStyle(Paleta.sub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .accessibilityIdentifier("reserva.listo")

        Tarjeta {
            VStack(alignment: .leading, spacing: 16) {
                FilaDatoCita(simbolo: "tag", etiqueta: "Qué") {
                    Text(cita.typeName?.isEmpty == false ? cita.typeName! : cita.title)
                        .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                }
                FilaDatoCita(simbolo: "person", etiqueta: "Con") {
                    Text(cita.preparerDisplayName.isEmpty ? "Tu oficina" : cita.preparerDisplayName)
                        .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                }
                FilaDatoCita(simbolo: "calendar", etiqueta: "Cuándo") {
                    Text(formato.cuando(inicio: cita.inicio, fin: cita.fin))
                        .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(formato.leyendaZona).font(.etiqueta).foregroundStyle(Paleta.apagado)
                }
                FilaDatoCita(simbolo: cita.isVirtual ? "video" : "mappin.and.ellipse", etiqueta: "Dónde") {
                    Text(lugar(cita))
                        .font(.detalleFuerte).foregroundStyle(Paleta.tinta)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func lugar(_ cita: CitaPortal) -> String {
        if cita.isVirtual {
            return cita.pendiente ? "Videollamada: el enlace llega cuando tu oficina confirme"
                                  : "Videollamada: entra desde tu calendario"
        }
        return cita.location?.isEmpty == false ? cita.location! : "Tu oficina confirmará el lugar"
    }

    // MARK: - Pie

    @ViewBuilder
    private var pie: some View {
        if estado == .lista {
            VStack(spacing: Medidas.separacionCorta) {
                switch paso {
                case .hora:
                    BotonPrimario(hueco.map { "Continuar · \(formato.diaYHora($0.inicio))" } ?? "Continuar") { aConfirmar() }
                        .disabled(hueco == nil)
                        .accessibilityIdentifier("reserva.continuar")
                case .confirmar:
                    BotonPrimario(error != nil ? "Reintentar" : pideAprobacion ? "Enviar solicitud" : "Reservar cita",
                                  simbolo: pideAprobacion ? "paperplane" : "checkmark", cargando: enviando) {
                        Task { await reservar() }
                    }
                    .accessibilityIdentifier("reserva.confirmar")
                    BotonPrimario("Cambiar hora", variante: .suave, tamano: .pequeno) { atras() }
                        .disabled(enviando)
                case .listo:
                    if let reservada {
                        BotonPrimario("Ver en calendario", simbolo: "calendar") {
                            if let alVerEnCalendario { alVerEnCalendario(reservada) } else { volver() }
                        }
                        .accessibilityIdentifier("reserva.verEnCalendario")
                        BotonPrimario("Reservar otra", variante: .suave, tamano: .pequeno) { reiniciar() }
                            .accessibilityIdentifier("reserva.otra")
                    }
                case .tipo, .preparador:
                    EmptyView()
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background {
                if paso == .hora || paso == .confirmar || paso == .listo {
                    LinearGradient(colors: [Paleta.fondo.opacity(0), Paleta.fondo], startPoint: .top,
                                   endPoint: UnitPoint(x: 0.5, y: 0.3))
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }

    // MARK: - Acciones

    private func cargarOpciones() async {
        estado = .cargando
        await calendario.preparar()
        guard calendario.disponibilidad.estaDisponible, calendario.puedeReservar else {
            estado = .noDisponible
            return
        }
        do {
            let nuevas = try await calendario.cargarOpcionesReserva()
            guard !Task.isCancelled else { return }
            opciones = nuevas
            estado = nuevas.sePuedeReservar ? .lista : .noDisponible
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            estado = .error
        }
    }

    private func ir(a nuevo: Paso) {
        if nuevo != .hora { avisoDeHora = nil }
        withAnimation(.easeOut(duration: 0.2)) { paso = nuevo }
    }

    private func elegir(tipo nuevo: TipoReservable) {
        tipo = nuevo
        hueco = nil
        if let unico = opciones?.preparers.first, unSoloPreparador {
            eleccion = .persona(unico)
            ir(a: .hora)
        } else {
            ir(a: .preparador)
        }
    }

    private func elegir(_ nueva: Eleccion) {
        eleccion = nueva
        hueco = nil
        ir(a: .hora)
    }

    /// Paso 4: aquí nace la clave; volver atrás y elegir otra hora genera una nueva.
    private func aConfirmar() {
        guard hueco != nil else { return }
        claveIdempotencia = ClaveIdempotencia.nueva()
        error = nil
        ir(a: .confirmar)
    }

    private func atras() {
        guard estado == .lista, paso != .listo, indice > 0 else {
            volver()
            return
        }
        ir(a: pasos[indice - 1])
    }

    private func reservar() async {
        guard !enviando, let tipo, eleccion != nil, let hueco else { return }
        let clave = claveIdempotencia ?? ClaveIdempotencia.nueva()
        claveIdempotencia = clave
        enviando = true
        error = nil
        defer { enviando = false }
        do {
            let cita = try await calendario.reservar(tipo: tipo.id, preparador: idPreparador, inicioUtc: hueco.startUtc,
                                                     claveIdempotencia: clave)
            reservada = cita
            ir(a: .listo)
        } catch is CancellationError {
        } catch {
            if ErroresCalendario.codigo(error) == ErroresCalendario.horaOcupada {
                // Otra persona tomó la hora: se vuelve al paso 3 con los huecos al día.
                self.hueco = nil
                claveIdempotencia = nil
                ir(a: .hora)
                avisoDeHora = "Esa hora se acaba de ocupar. Elige otra."
                recarga += 1
                return
            }
            self.error = ErroresCalendario.mensaje(error, porDefecto: pideAprobacion
                ? "No pudimos enviar tu solicitud. Inténtalo de nuevo."
                : "No pudimos reservar la cita. Inténtalo de nuevo.")
        }
    }

    private func reiniciar() {
        reservada = nil
        tipo = nil
        eleccion = nil
        hueco = nil
        claveIdempotencia = nil
        error = nil
        ir(a: .tipo)
    }
}

#Preview("Reservar cita") {
    NavigationStack { PantallaReservarCita() }
        .conDatosDeMuestra()
}
