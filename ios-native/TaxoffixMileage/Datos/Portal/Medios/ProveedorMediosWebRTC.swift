import AVFoundation
import Observation
import SwiftUI
import UIKit
import WebRTC

// ─────────────────────────────────────────────────────────────────────────────────────────────
// AUDIO Y VIDEO EN VIVO CON WEBRTC
//
// Porta al iPhone los dos orquestadores del portal web:
//   · `active-call.service.ts`    → llamadas 1:1 (un solo enlace; oferta solo quien llama)
//   · `active-meeting.service.ts` → reuniones en MALLA (un enlace por participante; ofertan los dos y
//                                   cede el de `userId` menor)
// Las reuniones con estrategia SFU (mediasoup) no se portan: `unirseAReunion` devuelve `.noCompatible`.
//
// LO QUE MANDA (cliente → servidor)
//   HTTP    GET /communication/media-policy · GET /communication/webrtc/ice?ttl=300
//   socket  call.signal · call.media_status · call.upgrade_to_video · call.consent.respond · call.rejoin
//           meeting.signal · meeting.media_status · meeting.chat.send · meeting.consent.respond · meeting.rejoin
//   (por los servicios: call.initiate / accept / cancel / end · meeting.join / leave)
// LO QUE ESCUCHA (servidor → cliente)
//   call.state_changed · call.peer_joined · call.signal_from · call.media_status_changed ·
//   call.upgraded_to_video · call.duration.warning · call.recording.consent_requested ·
//   call.recording.state_changed · call.recording.capture_requested
//   meeting.signal.from · meeting.snapshot · meeting.participant.changed · meeting.participant.denied ·
//   meeting.state.changed · meeting.ended · meeting.you.removed · meeting.you.muted · meeting.cancelled ·
//   meeting.rescheduled · meeting.host.changed · meeting.duration.warning · meeting.chat.message.new ·
//   meeting.recording.consent_requested · meeting.recording.state_changed · settings.changed
//
// LO QUE NO SE PORTA de la web: monitor de calidad y modo solo audio automático (`*.connection_quality`),
// detector de eco, compartir la pantalla propia, levantar la mano, reacciones, `meeting.speaking` y la
// publicación al SFU para la grabación en servidor de una llamada (`call.sfu.*`, necesita mediasoup).
// ─────────────────────────────────────────────────────────────────────────────────────────────

@MainActor @Observable
final class ProveedorMediosWebRTC: ProveedorMedios {
    // MARK: Estado observable

    private(set) var sesion: SesionMedios?
    private(set) var microfonoActivo = true
    private(set) var camaraActiva = false
    private(set) var altavozActivo = false
    let camaraDisponible = MediosLocales.hayCamara
    /// Cambia cuando llega, cambia o se va un video: quien pinta `videoLocal()` / `videoRemoto(de:)` se entera.
    private var versionVideo = 0

    // MARK: Interior

    private struct Llamada {
        enum Fase { case saliente, conectando, activa }
        /// nil mientras el servidor no confirma `call.initiate`.
        var id: String?
        var tipo: TipoLlamada
        var par: String
        var nombre: String
        /// Cedo en una colisión de ofertas (quien recibe la llamada; el servidor lo confirma en `call.peer_joined`).
        var cedo: Bool
        /// Solo quien llama crea ofertas.
        var soyQuienLlama: Bool
        var fase: Fase
        var conectoUnaVez = false
    }

    private struct EnlaceDeSala {
        var enlace: EnlacePar
        /// `joinOrder` con el que se armó: si llega uno mayor, el participante volvió a entrar.
        var orden: Int?
    }

    private struct Sala {
        /// Id real de la reunión (el de la instantánea).
        var id: String
        /// Lo que se mandó en `meeting.join` (el id o el código corto).
        var idDeUnion: String
        var conversacion: String?
        var anfitrion: String?
        var servidores: [ServidorICE]
        /// Ya admitido (false = en la sala de espera).
        var dentro = false
        var entre: Date?
        /// Quienes están dentro, sin contar a la persona del iPhone.
        var participantes: [String: ParticipanteSala] = [:]
        var enlaces: [String: EnlaceDeSala] = [:]
        var reintentos: [String: Int] = [:]
    }

    @ObservationIgnored private let api: ClienteAPI
    @ObservationIgnored private let cuenta: SesionCliente
    @ObservationIgnored private let tiempoReal: TiempoReal
    @ObservationIgnored private let llamadas: any ServicioLlamadas
    @ObservationIgnored private let reuniones: any ServicioReuniones

    @ObservationIgnored private var llamada: Llamada?
    @ObservationIgnored private var enlaceLlamada: EnlacePar?
    /// Armado del enlace de la llamada: se dispara desde varios eventos casi a la vez y debe ocurrir UNA vez.
    @ObservationIgnored private var armado: Task<Void, Never>?
    @ObservationIgnored private var sala: Sala?
    @ObservationIgnored private var locales: MediosLocales?
    @ObservationIgnored private var politica: PoliticaMedios?
    @ObservationIgnored private var politicaGuardada: (cuenta: String?, politica: PoliticaMedios)?
    /// Cambia cada vez que empieza o termina una sesión: lo que quedó en vuelo de la anterior se descarta.
    @ObservationIgnored private var generacion = 0
    @ObservationIgnored private var cierrePendiente: Task<Void, Never>?
    @ObservationIgnored private var avisoPendiente: Task<Void, Never>?
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []
    /// La app no está a la vista: la sesión sigue solo con audio (iOS corta la cámara).
    @ObservationIgnored private var enSegundoPlano = false
    @ObservationIgnored private let tiempoExtra = TiempoExtra()

    private var yo: String? { cuenta.idUsuario }

    init(api: ClienteAPI, sesion: SesionCliente, llamadas: any ServicioLlamadas, reuniones: any ServicioReuniones) {
        self.api = api
        cuenta = sesion
        tiempoReal = TiempoReal.compartido(api: api, sesion: sesion)
        self.llamadas = llamadas
        self.reuniones = reuniones
        escuchar()
        escucharSistema()
    }

    // MARK: - Sistema (CallKit y segundo plano)

    private func escucharSistema() {
        LlamadaDelSistema.compartida.alColgar = { [weak self] in
            guard let self, self.llamada != nil else { return }
            Task { await self.colgarLlamada() }
        }
        LlamadaDelSistema.compartida.alSilenciar = { [weak self] silencio in
            guard let self, self.llamada != nil, self.microfonoActivo == silencio else { return }
            self.alternarMicrofono()
        }
        for (aviso, fuera) in [(UIApplication.didEnterBackgroundNotification, true), (UIApplication.willEnterForegroundNotification, false)] {
            escuchas.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: aviso).map({ _ in () }) {
                    guard let self else { return }
                    self.enSegundoPlano = fuera
                    // El otro lado ve "cámara apagada" en vez de una imagen congelada; al volver, la cámara sigue sola
                    if self.camaraActiva { self.publicarEstadoMedios() }
                }
            })
        }
    }

    // MARK: - Llamadas 1:1

    func iniciarLlamada(a contacto: ContactoOficina, tipo: TipoLlamada, idConversacion: String?) async throws {
        try exigirLibre()
        guard await PermisosMedios.pedir(.audio) else { throw ErrorMedios.microfonoDenegado }
        // La cámara se pide antes de que suene el teléfono de la oficina, no a mitad de la conexión
        if tipo == .video, camaraDisponible { _ = await PermisosMedios.pedir(.video) }
        try exigirLibre()

        generacion += 1
        let mia = generacion
        let nombre = Self.nombreVisible(contacto.displayName)
        llamada = Llamada(id: nil, tipo: tipo, par: contacto.userId, nombre: nombre, cedo: false, soyQuienLlama: true, fase: .saliente)
        microfonoActivo = true
        camaraActiva = false
        altavozActivo = tipo == .video
        sesion = SesionMedios(id: "llamada-\(mia)", clase: .llamada(tipo), fase: .llamando, titulo: nombre,
                              subtitulo: contacto.esPreparadorPrincipal ? "Tu preparador" : nil, inicio: nil, grabando: false,
                              participantes: [Self.par(contacto.userId, nombre)])
        actualizarDispositivo()
        tiempoExtra.pedir()
        await LlamadaDelSistema.compartida.empezar(nombre: nombre, conVideo: tipo == .video)
        // Colgó antes de que saliera la llamada
        guard mia == generacion else { return }
        do {
            let iniciada = try await llamadas.iniciar(a: contacto.userId, tipo: tipo, idConversacion: idConversacion)
            guard mia == generacion, llamada != nil else {
                // Colgó antes de que el servidor contestara: se cancela la llamada recién creada
                try? await llamadas.cancelar(idLlamada: iniciada.callId)
                return
            }
            llamada?.id = iniciada.callId
            sesion?.id = iniciada.callId
            SonidosLlamada.compartidos.sonarSaliente()
        } catch {
            if mia == generacion { limpiar() }
            throw error
        }
    }

    func aceptarLlamada(_ entrante: LlamadaEntrante) async throws {
        if sala != nil { throw ErrorApp.mensaje("Estás en una reunión. Sal de ella para contestar.") }
        try exigirLibre()
        guard await PermisosMedios.pedir(.audio) else { throw ErrorMedios.microfonoDenegado }
        // Contestada desde la pantalla de bloqueo: iOS no puede preguntar por la cámara y se entra solo con audio
        let aLaVista = UIApplication.shared.applicationState == .active
        enSegundoPlano = UIApplication.shared.applicationState == .background
        if entrante.tipo == .video, camaraDisponible, aLaVista { _ = await PermisosMedios.pedir(.video) }
        try exigirLibre()
        // Pudo dejar de sonar mientras se pedía el permiso
        guard llamadas.entrante?.callId == entrante.callId else { throw ErrorApp.mensaje("La llamada ya no está disponible.") }

        generacion += 1
        let mia = generacion
        SonidosLlamada.compartidos.detener()
        llamada = Llamada(id: entrante.callId, tipo: entrante.tipo, par: entrante.callerUserId, nombre: entrante.nombre,
                          cedo: true, soyQuienLlama: false, fase: .conectando)
        microfonoActivo = true
        camaraActiva = false
        altavozActivo = entrante.tipo == .video
        let esPreparador = llamadas.preparador?.userId == entrante.callerUserId
        sesion = SesionMedios(id: entrante.callId, clase: .llamada(entrante.tipo), fase: .conectando, titulo: entrante.nombre,
                              subtitulo: esPreparador ? "Tu preparador" : nil, inicio: nil, grabando: false,
                              participantes: [Self.par(entrante.callerUserId, entrante.nombre)])
        actualizarDispositivo()
        tiempoExtra.pedir()
        await LlamadaDelSistema.compartida.empezar(idLlamada: entrante.callId, nombre: LlamadaDelSistema.nombreSinPersona,
                                                   conVideo: entrante.tipo == .video)
        guard mia == generacion else { return }
        do {
            try await llamadas.aceptar(idLlamada: entrante.callId)
        } catch {
            if mia == generacion { limpiar() }
            throw error
        }
        guard mia == generacion else { return }
        Task { await self.asegurarEnlace() }
    }

    private func colgarLlamada() async {
        guard let actual = llamada else {
            limpiar()
            return
        }
        // Colgar una llamada SALIENTE que aún suena es cancelar, no terminar: el servidor rechaza `call.end`
        // fuera de Accepted/Active y el teléfono de la oficina se quedaría sonando.
        let cancelando = actual.fase == .saliente
        // Al colgar desde la pantalla de bloqueo iOS suspende la app enseguida: hay que alcanzar a avisar al servidor
        let aviso = TiempoExtra()
        aviso.pedir()
        defer { aviso.soltar() }
        limpiar()
        // Colgó mientras conectaba: la pantalla de entrante no debe volver
        if !actual.soyQuienLlama, let id = actual.id, llamadas.entrante?.callId == id { llamadas.silenciarEntrante() }
        guard let id = actual.id else { return }   // sin id aún: `iniciarLlamada` la cancela al llegar el ack
        if cancelando {
            try? await llamadas.cancelar(idLlamada: id)
            return
        }
        do {
            try await llamadas.terminar(idLlamada: id)
        } catch {
            // Colgó antes de que el servidor supiera que contestaba: para la oficina todavía suena
            if !actual.soyQuienLlama, actual.fase == .conectando { try? await llamadas.rechazar(idLlamada: id) }
        }
    }

    /// `call.state_changed` de la llamada en curso.
    private func recibir(_ estado: EstadoLlamadaSenal) {
        guard let actual = llamada, actual.id == estado.callId else { return }
        switch estado.status {
        case "Accepted":
            // Se calla el tono y aún no hay audio de la llamada: sin esto iOS puede suspender la app en ese hueco
            tiempoExtra.pedir()
            SonidosLlamada.compartidos.detener()
            llamada?.fase = .conectando
            if sesion?.fase == .llamando { sesion?.fase = .conectando }
            Task { await self.asegurarEnlace() }
        case "Active":
            llamada?.fase = .activa
            if sesion?.fase == .llamando || sesion?.fase == .conectando { sesion?.fase = .enCurso }
        case "Ended", "Rejected", "Cancelled", "MissedCall", "Failed":
            terminar(TextosMedios.finDeLlamada(status: estado.status, endReason: estado.endReason,
                                               soyQuienLlamo: actual.soyQuienLlama, nombre: actual.nombre))
        default:
            break
        }
    }

    /// Arma el enlace UNA sola vez por llamada; los disparos simultáneos esperan el mismo armado.
    private func asegurarEnlace() async {
        if let armado {
            await armado.value
            return
        }
        guard llamada != nil, enlaceLlamada == nil else { return }
        let tarea = Task { await self.armarEnlace() }
        armado = tarea
        await tarea.value
    }

    private func armarEnlace() async {
        let mia = generacion
        guard let idLlamada = llamada?.id else { return }
        let politica: PoliticaMedios
        do {
            politica = try await cargarPolitica()
        } catch {
            guard mia == generacion else { return }
            await terminarLlamadaPorFallo("No se pudo cargar la configuración de la llamada. Inténtalo de nuevo.", id: idLlamada)
            return
        }
        let servidores = await cargarServidoresICE()
        // La llamada pudo terminar mientras se esperaba
        guard mia == generacion, let actual = llamada else { return }
        guard !PermisosMedios.microfonoDenegado else {
            await terminarLlamadaPorFallo(ErrorMedios.microfonoDenegado.errorDescription, id: idLlamada)
            return
        }

        self.politica = politica
        // Contestada bloqueado y sin permiso de cámara aún: no se espera la pregunta, se entra con audio
        let puedePreguntar = AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined
            || UIApplication.shared.applicationState == .active
        let quiereVideo = actual.tipo == .video && !politica.prefiereSoloAudio && puedePreguntar
        AudioDeSesion.preparar(conVideo: actual.tipo == .video)
        let locales = MediosLocales(perfil: politica.video?.camera)
        locales.microfonoActivo = microfonoActivo
        self.locales = locales
        var conCamara = false
        if quiereVideo { conCamara = await encender(camaraDe: locales) }
        guard mia == generacion else {
            locales.soltar()
            return
        }
        camaraActiva = conCamara
        versionVideo += 1

        let opciones = EnlacePar.Opciones(
            servidores: servidores,
            cedo: { [weak self] in self?.llamada?.cedo ?? false },
            puedeOfertar: { [weak self] in self?.llamada?.soyQuienLlama ?? false },
            opus: politica.opus,
            senal: { [weak self] clase, datos in
                guard let self, mia == self.generacion, let actual = self.llamada, let id = actual.id else { return }
                self.tiempoReal.emitir("call.signal", ComandoSenalLlamada(callId: id, targetPeerUserId: actual.par, kind: clase, data: datos))
            },
            alConectar: { [weak self] in self?.enlaceDeLlamadaConectado(mia) },
            alCambiarEstado: { [weak self] estado in self?.enlaceDeLlamadaCambio(estado, mia) },
            alCerrar: { [weak self] in
                guard let self, mia == self.generacion else { return }
                self.terminar("Llamada terminada")
            },
            alCambiarVideo: { [weak self] in self?.versionVideo += 1 })
        guard let enlace = EnlacePar(opciones: opciones, locales: locales) else {
            await terminarLlamadaPorFallo("No se pudo preparar la llamada en este iPhone.", id: idLlamada)
            return
        }
        enlaceLlamada = enlace
        actualizarDispositivo()
    }

    private func enlaceDeLlamadaConectado(_ mia: Int) {
        guard mia == generacion, llamada != nil else { return }
        llamada?.fase = .activa
        sesion?.fase = .enCurso
        if llamada?.conectoUnaVez == false {
            llamada?.conectoUnaVez = true
            // El reloj arranca al conectar
            sesion?.inicio = .now
            LlamadaDelSistema.compartida.conectada()
            tiempoExtra.soltar()
            AudioDeSesion.usarAltavoz(altavozActivo)
        }
        // El par no recibe mi estado hasta que cambio algo: se anuncia al conectar
        publicarEstadoMedios()
    }

    private func enlaceDeLlamadaCambio(_ estado: EstadoEnlaceMedios, _ mia: Int) {
        guard mia == generacion, let actual = llamada else { return }
        switch estado {
        case .reconectando:
            // Caída pasajera de ICE: puede recuperarse, no se corta
            sesion?.fase = .reconectando
        case .bien:
            if sesion?.fase == .reconectando { sesion?.fase = .enCurso }
        case .caido:
            // Reintentos agotados. La web solo limpia en local (el servidor se entera por sus reportes de
            // calidad, que aquí no se mandan): se cuelga también en el servidor para no dejar la llamada viva.
            let id = actual.id
            terminar("La llamada terminó: se perdió la conexión")
            if let id { Task { try? await self.llamadas.terminar(idLlamada: id) } }
        }
    }

    /// Fallo al armar la llamada: se avisa, se cuelga en el servidor y se enseña el motivo.
    private func terminarLlamadaPorFallo(_ motivo: String?, id: String) async {
        terminar(motivo)
        try? await llamadas.terminar(idLlamada: id)
    }

    /// `call.signal_from`: espera el armado COMPLETO (las pistas propias deben estar en el enlace antes de
    /// construir la respuesta, o el audio quedaría en un solo sentido).
    private func recibir(_ senal: SenalDeLlamada) async {
        guard senal.callId == llamada?.id, let clase = ClaseSenal(rawValue: senal.kind) else { return }
        await asegurarEnlace()
        guard senal.callId == llamada?.id else { return }
        await enlaceLlamada?.recibir(clase, senal.data)
    }

    private func trasReconectarLlamada() async {
        // Quien recibe la llamada no está en su sala hasta aceptar: aquí solo hay llamada si ya se llamó o aceptó
        guard let id = llamada?.id else { return }
        struct Respuesta: Decodable { var state: EstadoLlamadaSenal }
        guard let respuesta: Respuesta = try? await tiempoReal.comando("call.rejoin", ComandoSoloLlamada(callId: id)),
              respuesta.state.callId == llamada?.id else { return }
        // Abierta: nada que hacer. Terminó mientras no había socket: se cierra.
        if !["Ringing", "Accepted", "Active"].contains(respuesta.state.status) { recibir(respuesta.state) }
    }

    // MARK: - Reuniones (malla)

    func unirseAReunion(_ destino: DestinoReunion, titulo: String, microfono: Bool, camara: Bool,
                        codigoAcceso: String?) async throws -> ResultadoUnionReunion {
        if llamada != nil { throw ErrorApp.mensaje("Ya estás en una llamada. Cuelga para entrar a la reunión.") }
        // Otra reunión viva (o una sesión que solo enseña su final): se deja antes de entrar a esta
        if sala != nil { await salirDeReunion() } else if sesion != nil { limpiar() }
        generacion += 1
        let mia = generacion

        let politica: PoliticaMedios
        do {
            politica = try await cargarPolitica()
        } catch {
            throw ErrorApp.mensaje("No se pudo cargar la configuración de la reunión. Inténtalo de nuevo.")
        }
        // Sin micrófono se entra igual, como oyente (la web también deja entrar)
        let conMicrofono = await PermisosMedios.pedir(.audio)
        var conCamara = camara && camaraDisponible && !politica.prefiereSoloAudio
        if conCamara { conCamara = await PermisosMedios.pedir(.video) }
        guard mia == generacion else { throw CancellationError() }

        self.politica = politica
        AudioDeSesion.preparar(conVideo: true)
        // En malla cada participante recibe una copia del video: se usa el perfil reducido de la política
        let locales = MediosLocales(perfil: politica.video?.meshCamera ?? politica.video?.camera)
        locales.microfonoActivo = microfono && conMicrofono
        if conCamara { conCamara = await locales.encenderCamara() }
        guard mia == generacion else {
            locales.soltar()
            throw CancellationError()
        }
        self.locales = locales
        microfonoActivo = microfono && conMicrofono
        camaraActiva = conCamara
        altavozActivo = true

        do {
            let (resultado, respuesta) = try await reuniones.unirsePorSenalizacion(destino, codigoAcceso: codigoAcceso,
                                                                                  microfono: microfonoActivo, camara: camaraActiva)
            guard mia == generacion else {
                if let id = respuesta?.snapshot?.meetingId { try? await reuniones.salirPorSenalizacion(idReunion: id) }
                throw CancellationError()
            }
            guard resultado == .dentro || resultado == .esperandoAnfitrion else {
                // Código de acceso, no encontrada o terminada: lo resuelve la antesala
                limpiar()
                return resultado
            }
            guard let instantanea = respuesta?.snapshot else {
                limpiar()
                throw ErrorApp.mensaje("La respuesta del servidor no se pudo leer.")
            }
            if instantanea.esSFU {
                // Reunión grande (mediasoup): este iPhone no puede con ese transporte. Se sale sin molestar a nadie.
                limpiar()
                try? await reuniones.salirPorSenalizacion(idReunion: instantanea.meetingId)
                return .noCompatible
            }
            var servidores = respuesta?.iceServers?.iceServers.filter { !$0.urls.isEmpty } ?? []
            if servidores.isEmpty { servidores = await cargarServidoresICE() }
            guard mia == generacion else {
                try? await reuniones.salirPorSenalizacion(idReunion: instantanea.meetingId)
                throw CancellationError()
            }
            sala = Sala(id: instantanea.meetingId, idDeUnion: destino.idParaUnirse, servidores: servidores)
            sesion = SesionMedios(id: instantanea.meetingId, clase: .reunion,
                                  fase: resultado == .dentro ? .conectando : .esperandoAnfitrion,
                                  titulo: titulo, subtitulo: nil, inicio: nil, grabando: false, participantes: [])
            if !conMicrofono {
                avisar("Activa el micrófono en Ajustes para que te escuchen. Mientras tanto entras como oyente.", ajustes: true)
            } else if camara, camaraDisponible, !conCamara, PermisosMedios.camaraDenegada {
                avisar("Activa la cámara en Ajustes para que te vean.", ajustes: true)
            }
            // Admitido directo: la instantánea viene en el ack. Desde la sala de espera llega por `meeting.snapshot`.
            if resultado == .dentro { aplicar(instantanea) }
            actualizarDispositivo()
            return resultado
        } catch {
            if mia == generacion { limpiar() }
            throw error
        }
    }

    private func salirDeReunion() async {
        guard let actual = sala else {
            limpiar()
            return
        }
        // Salida local inmediata; el aviso al servidor va detrás
        limpiar()
        try? await reuniones.salirPorSenalizacion(idReunion: actual.id)
    }

    private func esDeMiSala(_ idReunion: String) -> Bool {
        guard let sala else { return false }
        return sala.id == idReunion || sala.idDeUnion == idReunion
    }

    /// Aplica una instantánea (ack del join, `meeting.snapshot` al ser admitido, o `meeting.rejoin`). Idempotente.
    private func aplicar(_ instantanea: InstantaneaSala) {
        guard sala != nil else { return }
        if instantanea.esSFU {
            let id = instantanea.meetingId
            terminar("Esta reunión no es compatible con este iPhone. Únete desde el portal web.")
            Task { try? await self.reuniones.salirPorSenalizacion(idReunion: id) }
            return
        }
        sala?.conversacion = instantanea.conversationId ?? sala?.conversacion
        sala?.anfitrion = instantanea.hostUserId ?? sala?.anfitrion
        let recienDentro = sala?.dentro == false
        if recienDentro {
            sala?.dentro = true
            sala?.entre = .now
        }
        // Reloj: desde el inicio real (corte − tope) o, sin tope, desde que entré
        if let corte = instantanea.endsAtUtc, let tope = instantanea.maxDurationMinutes, tope > 0 {
            let inicioServidor = corte.addingTimeInterval(-tope * 60)
            sesion?.inicio = min(inicioServidor.addingTimeInterval(-tiempoReal.desfaseServidorMs / 1000), .now)
        } else if sesion?.inicio == nil {
            sesion?.inicio = sala?.entre
        }
        if let grabacion = instantanea.recording { sesion?.grabando = grabacion.grabando }
        if sesion?.fase == .conectando || sesion?.fase == .esperandoAnfitrion { sesion?.fase = .enCurso }
        aplicarParticipantes(instantanea.participants ?? [])
        if recienDentro {
            // Avisar mi estado inicial a los que ya están
            publicarEstadoMedios()
            AudioDeSesion.usarAltavoz(altavozActivo)
        }
    }

    /// Puebla y depura los participantes y sus enlaces a partir de una instantánea.
    private func aplicarParticipantes(_ lista: [ParticipanteSala]) {
        guard sala != nil else { return }
        // La instantánea también lista a quienes ya salieron
        let dentro = lista.filter { $0.dentro && $0.userId != yo }
        let ids = Set(dentro.map(\.userId))
        for participante in dentro {
            let fusionado = Self.fusionar(sala?.participantes[participante.userId], participante)
            sala?.participantes[participante.userId] = fusionado
            conectar(con: participante.userId, orden: participante.joinOrder)
        }
        for id in sala?.participantes.keys.map({ $0 }) ?? [] where !ids.contains(id) { sala?.participantes[id] = nil }
        for id in sala?.enlaces.keys.map({ $0 }) ?? [] where !ids.contains(id) { cerrarEnlace(con: id) }
        publicarParticipantes()
    }

    /// `meeting.participant.changed`: altas, bajas y cambios de micrófono/cámara de cada quien.
    private func recibir(_ cambio: CambioParticipanteSala) async {
        guard esDeMiSala(cambio.meetingId), let participante = cambio.participant else { return }
        if participante.userId == yo {
            // La admisión llega por `meeting.snapshot`; aquí solo la expulsión
            if participante.status == "Removed" {
                await salirConMotivo("El anfitrión te sacó de la reunión")
            }
            return
        }
        if participante.salio {
            cerrarEnlace(con: participante.userId)
            sala?.participantes[participante.userId] = nil
            sala?.reintentos[participante.userId] = nil
        } else if participante.dentro {
            let fusionado = Self.fusionar(sala?.participantes[participante.userId], participante)
            sala?.participantes[participante.userId] = fusionado
            if sala?.dentro == true { conectar(con: participante.userId, orden: participante.joinOrder) }
        }
        publicarParticipantes()
    }

    /// Idempotente y auto-sanador: con un enlace vivo y vigente no hace nada; si murió o el `joinOrder` es
    /// MAYOR (el participante volvió a entrar) descarta el viejo y arma otro.
    private func conectar(con par: String, orden: Int?) {
        guard let yo, par != yo, let locales, let actual = sala else { return }
        if let existente = actual.enlaces[par] {
            let reingreso = orden.flatMap { nuevo in existente.orden.map { nuevo > $0 } } ?? false
            if !existente.enlace.muerto, !reingreso {
                if existente.orden == nil, orden != nil { sala?.enlaces[par]?.orden = orden }
                return
            }
            cerrarEnlace(con: par)
        }
        let mia = generacion
        let idSala = actual.id
        let opciones = EnlacePar.Opciones(
            servidores: actual.servidores,
            // Determinista por userId: los dos lados calculan la misma relación
            cedo: { CortesiaMalla.cedo(yo: yo, par: par) },
            puedeOfertar: { true },
            opus: politica?.opus,
            senal: { [weak self] clase, datos in
                guard let self, mia == self.generacion else { return }
                self.tiempoReal.emitir("meeting.signal", ComandoSenalSala(meetingId: idSala, targetPeerUserId: par, kind: clase, data: datos))
            },
            alCambiarEstado: { [weak self] estado in self?.enlaceDeSalaCambio(par, estado, mia) },
            alCerrar: { [weak self] in
                guard let self, mia == self.generacion else { return }
                self.cerrarEnlace(con: par)
            },
            alCambiarVideo: { [weak self] in self?.versionVideo += 1 })
        guard let enlace = EnlacePar(opciones: opciones, locales: locales) else { return }
        sala?.enlaces[par] = EnlaceDeSala(enlace: enlace, orden: orden)
    }

    private func cerrarEnlace(con par: String) {
        guard let enlace = sala?.enlaces.removeValue(forKey: par) else { return }
        enlace.enlace.cerrar()
        versionVideo += 1
        actualizarFaseDeSala()
    }

    private func enlaceDeSalaCambio(_ par: String, _ estado: EstadoEnlaceMedios, _ mia: Int) {
        guard mia == generacion, sala != nil else { return }
        switch estado {
        case .bien:
            sala?.reintentos[par] = nil
        case .reconectando:
            break
        case .caido:
            // Como el "Retry" de la sala web, pero solo: se rearma el enlace caído un par de veces
            let hechos = sala?.reintentos[par] ?? 0
            let orden = sala?.enlaces[par]?.orden
            cerrarEnlace(con: par)
            if hechos < 2 {
                sala?.reintentos[par] = hechos + 1
                conectar(con: par, orden: orden)
            }
        }
        actualizarFaseDeSala()
    }

    /// El peor enlace manda: con alguno reconectando la sala lo dice.
    private func actualizarFaseDeSala() {
        guard let actual = sala, actual.dentro, let fase = sesion?.fase, fase == .enCurso || fase == .reconectando else { return }
        let estado = EstadoEnlaceMedios.agregado(actual.enlaces.values.map { $0.enlace.estado })
        sesion?.fase = estado == .bien ? .enCurso : .reconectando
    }

    /// `meeting.signal.from`.
    private func recibir(_ senal: SenalDeSala) async {
        guard esDeMiSala(senal.meetingId), sala?.dentro == true, let clase = ClaseSenal(rawValue: senal.kind) else { return }
        if sala?.enlaces[senal.fromPeerUserId] == nil { conectar(con: senal.fromPeerUserId, orden: nil) }
        await sala?.enlaces[senal.fromPeerUserId]?.enlace.recibir(clase, senal.data)
    }

    /// Lleva los participantes de la sala a la sesión que leen las vistas.
    private func publicarParticipantes() {
        guard let actual = sala, sesion != nil else { return }
        let ordenados = actual.participantes.values.sorted { ($0.joinOrder ?? .max, $0.userId) < ($1.joinOrder ?? .max, $1.userId) }
        sesion?.participantes = ordenados.map { p in
            ParticipanteMedios(id: p.userId, nombre: Self.nombreVisible(p.displayName, porDefecto: "Participante"),
                               microfonoActivo: p.audioEnabled ?? true, camaraActiva: p.videoEnabled ?? true,
                               compartePantalla: p.screenSharing ?? false,
                               esAnfitrion: p.userId == actual.anfitrion || p.role == "Host")
        }
        // A pantalla completa: quien comparte pantalla; si no, quien ya estaba; si no, el primero
        let lista = sesion?.participantes ?? []
        if let comparte = lista.first(where: \.compartePantalla) {
            sesion?.idDestacado = comparte.id
        } else if !lista.contains(where: { $0.id == sesion?.idDestacado }) {
            sesion?.idDestacado = lista.first(where: \.camaraActiva)?.id ?? lista.first?.id
        }
        versionVideo += 1
    }

    /// Fin decidido por el servidor (anfitrión, tope de tiempo, todos salieron): ya no hay sala que abandonar.
    private func terminarReunionPorServidor(_ motivo: String?) {
        guard sala != nil else { return }
        terminar(TextosMedios.finDeReunion(motivo))
    }

    /// Sale de la reunión avisando al servidor y enseña por qué.
    private func salirConMotivo(_ motivo: String) async {
        guard let id = sala?.id else { return }
        terminar(motivo)
        try? await reuniones.salirPorSenalizacion(idReunion: id)
    }

    private func trasReconectarReunion() async {
        // Solo si se estaba DENTRO: se vuelve a la sala sin pasar otra vez por la sala de espera
        guard let actual = sala, actual.dentro else { return }
        guard let respuesta: RespuestaReingresoSala = try? await tiempoReal.comando("meeting.rejoin", SoloReunion(meetingId: actual.id)),
              esDeMiSala(respuesta.snapshot.meetingId) else { return }
        aplicar(respuesta.snapshot)
    }

    func enviarMensajeSala(_ texto: String) async throws {
        guard let actual = sala, actual.dentro else { throw ErrorApp.mensaje("Aún no estás dentro de la reunión.") }
        try await tiempoReal.comando("meeting.chat.send", ComandoChatSala(clientKey: tiempoReal.nuevaClave(), meetingId: actual.id, body: texto))
    }

    private func recibir(_ mensaje: MensajeChatSala) {
        guard let actual = sala, actual.dentro, let conversacion = actual.conversacion, mensaje.conversationId == conversacion,
              sesion?.mensajes.contains(where: { $0.id == mensaje.id }) == false else { return }
        let cuerpo = mensaje.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let texto = cuerpo.isEmpty ? (mensaje.attachmentFileId != nil ? "Archivo adjunto" : "") : cuerpo
        guard !texto.isEmpty else { return }
        let mio = mensaje.senderId == yo
        let autor = mensaje.kind == "System" ? "Aviso" : (mio ? "Tú" : Self.nombreVisible(mensaje.senderDisplayName, porDefecto: "Participante"))
        sesion?.mensajes.append(MensajeSalaMedios(id: mensaje.id, autor: autor, texto: texto, mio: mio))
        if let total = sesion?.mensajes.count, total > 200 { sesion?.mensajes.removeFirst(total - 200) }
        sesion?.ultimoMensaje = "\(autor): \(texto)"
    }

    // MARK: - Controles

    func colgar() async {
        if llamada != nil {
            await colgarLlamada()
        } else if sala != nil {
            await salirDeReunion()
        } else {
            limpiar()   // sesión ya terminada: se cierra sin esperar
        }
    }

    func alternarMicrofono() {
        guard sesion != nil else { return }
        let nuevo = !microfonoActivo
        if nuevo, PermisosMedios.microfonoDenegado {
            avisar(ErrorMedios.microfonoDenegado.errorDescription ?? "", ajustes: true)
            return
        }
        microfonoActivo = nuevo
        locales?.microfonoActivo = nuevo
        if llamada != nil { LlamadaDelSistema.compartida.silenciar(!nuevo) }
        publicarEstadoMedios()
    }

    func alternarCamara() {
        guard sesion != nil else { return }
        guard camaraDisponible else {
            avisar("Este dispositivo no tiene cámara: la sesión es solo de audio.")
            return
        }
        // Sin captura armada (la llamada aún suena) no hay nada que encender
        guard let locales else { return }
        if camaraActiva {
            locales.apagarCamara()
            camaraActiva = false
            versionVideo += 1
            publicarEstadoMedios()
            actualizarDispositivo()
            return
        }
        let mia = generacion
        Task {
            guard await self.encender(camaraDe: locales), mia == self.generacion else { return }
            self.camaraActiva = true
            self.versionVideo += 1
            // Subir a video una llamada de audio ya conectada: la imagen ya viaja por su emisor, sin renegociar
            if let actual = self.llamada, actual.tipo == .audio, actual.fase == .activa, let id = actual.id {
                self.llamada?.tipo = .video
                self.sesion?.clase = .llamada(.video)
                if !self.altavozActivo {
                    self.altavozActivo = true
                    AudioDeSesion.usarAltavoz(true)
                }
                // La imagen ya fluye y la pantalla ya cambió; el aviso al par es de mejor esfuerzo
                try? await self.tiempoReal.comando("call.upgrade_to_video", ComandoLlamadaConClave(clientKey: self.tiempoReal.nuevaClave(), callId: id))
            }
            guard mia == self.generacion else { return }
            self.publicarEstadoMedios()
            self.actualizarDispositivo()
        }
    }

    func alternarAltavoz() {
        guard sesion != nil else { return }
        altavozActivo.toggle()
        AudioDeSesion.usarAltavoz(altavozActivo)
        actualizarDispositivo()
    }

    func voltearCamara() {
        guard let locales, camaraActiva else { return }
        Task {
            await locales.voltearCamara()
            self.versionVideo += 1
        }
    }

    func responderConsentimientoGrabacion(_ acepta: Bool) {
        guard sesion?.consentimientoGrabacion != nil else { return }
        let respuesta = acepta ? "Accepted" : "Rejected"
        if let id = llamada?.id {
            tiempoReal.emitir("call.consent.respond", RespuestaConsentimientoLlamada(callId: id, response: respuesta))
        } else if let actual = sala {
            tiempoReal.emitir("meeting.consent.respond", RespuestaConsentimientoSala(meetingId: actual.id, response: respuesta))
        }
        sesion?.consentimientoGrabacion = nil
    }

    func descartarAviso() {
        avisoPendiente?.cancel()
        sesion?.aviso = nil
        sesion?.avisoOfreceAjustes = false
    }

    func videoLocal() -> AnyView {
        _ = versionVideo
        return AnyView(VistaVideoWebRTC(pista: locales?.pistaCamara, espejo: locales?.camaraFrontal ?? true))
    }

    func videoRemoto(de idParticipante: String?) -> AnyView {
        _ = versionVideo
        let id = idParticipante ?? sesion?.idDestacado ?? sesion?.participantes.first?.id
        let participante = sesion?.participantes.first { $0.id == id }
        let enlace = llamada != nil ? enlaceLlamada : id.flatMap { sala?.enlaces[$0]?.enlace }
        // Si comparte pantalla se ve su pantalla, entera; si no, su cámara
        let pantalla = participante?.compartePantalla == true ? enlace?.videoPantalla : nil
        return AnyView(VistaVideoWebRTC(pista: pantalla ?? enlace?.videoCamara, rellena: pantalla == nil))
    }

    // MARK: - Estado propio y avisos

    /// Avisa a los demás mi micrófono y mi cámara (al entrar, al conectar y en cada cambio).
    private func publicarEstadoMedios() {
        if let id = llamada?.id {
            tiempoReal.emitir("call.media_status", EstadoMediosLlamada(callId: id, audioEnabled: microfonoActivo,
                                                                       videoEnabled: camaraActiva && !enSegundoPlano, screenSharing: false))
        } else if let actual = sala, actual.dentro {
            tiempoReal.emitir("meeting.media_status", EstadoMediosSala(meetingId: actual.id, audioEnabled: microfonoActivo,
                                                                       videoEnabled: camaraActiva && !enSegundoPlano, screenSharing: false))
        }
    }

    /// Enciende la cámara pidiendo el permiso si hace falta; si no se puede, lo explica.
    private func encender(camaraDe locales: MediosLocales) async -> Bool {
        guard camaraDisponible else { return false }
        guard await PermisosMedios.pedir(.video) else {
            avisar(ErrorMedios.camaraDenegada.errorDescription ?? "", ajustes: true)
            return false
        }
        guard await locales.encenderCamara() else {
            if locales === self.locales { avisar("No se pudo encender la cámara.") }
            return false
        }
        return true
    }

    private func avisar(_ texto: String, ajustes: Bool = false) {
        guard sesion != nil, !texto.isEmpty else { return }
        avisoPendiente?.cancel()
        sesion?.aviso = texto
        sesion?.avisoOfreceAjustes = ajustes
        // Los que se arreglan en Ajustes se quedan hasta que la persona los cierra
        guard !ajustes else { return }
        avisoPendiente = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, self.sesion?.aviso == texto else { return }
            self.sesion?.aviso = nil
        }
    }

    /// Pantalla siempre encendida con video; con una llamada de audio por el auricular, el sensor de
    /// proximidad apaga la pantalla al acercar el iPhone a la cara.
    private func actualizarDispositivo() {
        var viva = false
        if let fase = sesion?.fase {
            if case .terminada = fase { viva = false } else { viva = true }
        }
        let conVideo = sala != nil || llamada?.tipo == .video || camaraActiva
        UIApplication.shared.isIdleTimerDisabled = viva && conVideo
        UIDevice.current.isProximityMonitoringEnabled = viva && !conVideo && !altavozActivo
    }

    // MARK: - Fin y limpieza

    /// Sin sesión viva. Una sesión que ya terminó (y solo enseña su motivo) se retira.
    private func exigirLibre() throws {
        guard let sesion else { return }
        if case .terminada = sesion.fase {
            limpiar()
            return
        }
        throw ErrorApp.mensaje(sesion.clase == .reunion ? "Estás en una reunión. Sal de ella primero." : "Ya estás en una llamada.")
    }

    /// Termina la sesión en local y deja unos segundos el motivo a la vista antes de retirarla.
    private func terminar(_ motivo: String?) {
        guard var final = sesion else {
            limpiar()
            return
        }
        if case .terminada = final.fase { return }
        soltarMedios()
        final.fase = .terminada(motivo)
        final.grabando = false
        final.consentimientoGrabacion = nil
        final.aviso = nil
        final.avisoOfreceAjustes = false
        sesion = final
        actualizarDispositivo()
        cierrePendiente = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self.limpiar()
        }
    }

    /// Cierra enlaces y suelta micrófono, cámara y audio. No toca `sesion`.
    private func soltarMedios() {
        generacion += 1
        cierrePendiente?.cancel()
        cierrePendiente = nil
        avisoPendiente?.cancel()
        avisoPendiente = nil
        SonidosLlamada.compartidos.detener()
        enlaceLlamada?.cerrar()
        enlaceLlamada = nil
        armado = nil
        sala?.enlaces.values.forEach { $0.enlace.cerrar() }
        sala = nil
        llamada = nil
        locales?.soltar()
        locales = nil
        LlamadaDelSistema.compartida.terminar()
        tiempoExtra.soltar()
        AudioDeSesion.soltar()
        versionVideo += 1
    }

    private func limpiar() {
        soltarMedios()
        sesion = nil
        microfonoActivo = true
        camaraActiva = false
        altavozActivo = false
        actualizarDispositivo()
    }

    // MARK: - Configuración del servidor

    private func cargarPolitica() async throws -> PoliticaMedios {
        if let guardada = politicaGuardada, guardada.cuenta == cuenta.identidad { return guardada.politica }
        let identidad = cuenta.identidad
        let nueva: PoliticaMedios = try await api.pedir(.get, "/communication/media-policy")
        politicaGuardada = (identidad, nueva)
        return nueva
    }

    /// Si `/webrtc/ice` falla se sigue con un STUN público: mejor que no conectar.
    private func cargarServidoresICE() async -> [ServidorICE] {
        let respuesta: RespuestaICE? = try? await api.pedir(.get, "/communication/webrtc/ice", consulta: ["ttl": "300"])
        let servidores = respuesta?.iceServers.filter { !$0.urls.isEmpty } ?? []
        return servidores.isEmpty ? ServidorICE.respaldo : servidores
    }

    // MARK: - Tiempo real

    private func oir<T: Decodable & Sendable>(_ evento: String, _ tipo: T.Type, _ accion: @escaping @MainActor (ProveedorMediosWebRTC, T) async -> Void) {
        let flujo = tiempoReal.suscribir(evento, como: tipo)
        escuchas.append(Task { [weak self] in
            for await valor in flujo {
                guard let self else { return }
                await accion(self, valor)
            }
        })
    }

    private func escuchar() {
        // ----- Llamadas -----
        oir("call.state_changed", EstadoLlamadaSenal.self) { este, estado in este.recibir(estado) }
        oir("call.peer_joined", ParDeLlamadaUnido.self) { este, par in
            guard par.callId == este.llamada?.id else { return }
            if let cede = par.isPolite { este.llamada?.cedo = cede }
            Task { await este.asegurarEnlace() }
        }
        oir("call.signal_from", SenalDeLlamada.self) { este, senal in await este.recibir(senal) }
        // El otro subió la llamada a video: su imagen ya llega por el emisor que estaba preparado
        oir("call.upgraded_to_video", LlamadaSubidaAVideo.self) { este, dato in
            guard dato.callId == este.llamada?.id else { return }
            este.llamada?.tipo = .video
            este.sesion?.clase = .llamada(.video)
            if este.sesion?.participantes.isEmpty == false { este.sesion?.participantes[0].camaraActiva = true }
            este.actualizarDispositivo()
        }
        oir("call.media_status_changed", EstadoMediosLlamada.self) { este, estado in
            guard estado.callId == este.llamada?.id, este.sesion?.participantes.isEmpty == false else { return }
            este.sesion?.participantes[0].microfonoActivo = estado.audioEnabled
            este.sesion?.participantes[0].camaraActiva = estado.videoEnabled
            este.sesion?.participantes[0].compartePantalla = estado.screenSharing
            este.versionVideo += 1
        }
        oir("call.duration.warning", AvisoDeDuracion.self) { este, aviso in
            guard aviso.callId == este.llamada?.id, let segundos = aviso.remainingSeconds else { return }
            este.avisar(TextosMedios.tiempoRestante(segundos, de: "la llamada"))
        }
        // La oficina pide grabar: se pregunta (solo si lo pidió el otro lado de ESTA llamada)
        oir("call.recording.consent_requested", ConsentimientoGrabacionPedido.self) { este, pedido in
            guard let actual = este.llamada, actual.id != nil, pedido.callId == nil || pedido.callId == actual.id,
                  pedido.requestedByUserId == actual.par else { return }
            este.sesion?.consentimientoGrabacion = actual.nombre
        }
        oir("call.recording.state_changed", EstadoGrabacionSenal.self) { este, estado in
            guard let actual = este.llamada, actual.id != nil, estado.callId == nil || estado.callId == actual.id else { return }
            este.sesion?.grabando = estado.grabando
            if !estado.pidiendo { este.sesion?.consentimientoGrabacion = nil }
        }
        // La grabación en servidor pide publicar a un SFU (mediasoup), que este iPhone no puede: se dice
        oir("call.recording.capture_requested", CapturaGrabacionLlamada.self) { este, captura in
            guard let actual = este.llamada, actual.id != nil, captura.callId == nil || captura.callId == actual.id else { return }
            este.avisar("Tu oficina está grabando. Desde el iPhone tu voz y tu imagen pueden no quedar en la grabación.")
        }

        // ----- Reuniones -----
        oir("meeting.signal.from", SenalDeSala.self) { este, senal in await este.recibir(senal) }
        // Solo llega al ser ADMITIDO desde la sala de espera (en la entrada directa viene en el ack)
        oir("meeting.snapshot", InstantaneaSala.self) { este, instantanea in
            guard este.esDeMiSala(instantanea.meetingId) else { return }
            este.aplicar(instantanea)
        }
        oir("meeting.participant.changed", CambioParticipanteSala.self) { este, cambio in await este.recibir(cambio) }
        oir("meeting.participant.denied", SoloReunion.self) { este, dato in
            guard este.esDeMiSala(dato.meetingId) else { return }
            await este.salirConMotivo("El anfitrión no aceptó tu solicitud para entrar")
        }
        oir("meeting.state.changed", EstadoSala.self) { este, estado in
            guard este.esDeMiSala(estado.meetingId) else { return }
            if let anfitrion = estado.hostUserId {
                este.sala?.anfitrion = anfitrion
                este.publicarParticipantes()
            }
            if estado.status == "Ended" || estado.status == "Expired" { este.terminarReunionPorServidor(estado.endReason) }
        }
        // Si el `state.changed` de la sala no llegó (socket caído), esto cierra igual
        oir("meeting.ended", FinDeSala.self) { este, fin in
            guard este.esDeMiSala(fin.meetingId) else { return }
            este.terminarReunionPorServidor(fin.reason)
        }
        // El servidor me sacó: salida LOCAL, sin `meeting.leave` (ya no estoy en la sala)
        oir("meeting.you.removed", FinDeSala.self) { este, fin in
            guard este.esDeMiSala(fin.meetingId) else { return }
            este.terminar(TextosMedios.expulsion(fin.reason))
        }
        oir("meeting.you.muted", SoloReunion.self) { este, dato in
            guard este.esDeMiSala(dato.meetingId), este.microfonoActivo else { return }
            este.microfonoActivo = false
            este.locales?.microfonoActivo = false
            este.publicarEstadoMedios()
            este.avisar("El anfitrión te silenció.")
        }
        oir("meeting.cancelled", SoloReunion.self) { este, dato in
            guard este.esDeMiSala(dato.meetingId) else { return }
            await este.salirConMotivo("Tu oficina canceló la reunión")
        }
        oir("meeting.rescheduled", SoloReunion.self) { este, dato in
            guard este.esDeMiSala(dato.meetingId) else { return }
            await este.salirConMotivo("Tu oficina cambió la fecha de la reunión")
        }
        oir("meeting.host.changed", CambioDeAnfitrion.self) { este, cambio in
            guard este.esDeMiSala(cambio.meetingId), let nuevo = cambio.newHostUserId else { return }
            este.sala?.anfitrion = nuevo
            este.publicarParticipantes()
        }
        oir("meeting.duration.warning", AvisoDeDuracion.self) { este, aviso in
            guard let id = aviso.meetingId, este.esDeMiSala(id), este.sala?.dentro == true, let segundos = aviso.remainingSeconds else { return }
            este.avisar(TextosMedios.tiempoRestante(segundos, de: "la reunión"))
        }
        oir("meeting.chat.message.new", MensajeChatSala.self) { este, mensaje in este.recibir(mensaje) }
        oir("meeting.recording.consent_requested", ConsentimientoGrabacionPedido.self) { este, pedido in
            guard let id = pedido.meetingId, este.esDeMiSala(id), let quien = pedido.requestedByUserId, quien != este.yo else { return }
            let nombre = este.sala?.participantes[quien]?.displayName
            este.sesion?.consentimientoGrabacion = Self.nombreVisible(nombre, porDefecto: "El anfitrión")
        }
        oir("meeting.recording.state_changed", EstadoGrabacionSenal.self) { este, estado in
            guard let id = estado.meetingId, este.esDeMiSala(id) else { return }
            este.sesion?.grabando = estado.grabando
            if !estado.pidiendo { este.sesion?.consentimientoGrabacion = nil }
        }

        // ----- Socket y cuenta -----
        // Cambió la configuración de la oficina o de la plataforma: la política se vuelve a pedir la próxima vez
        let ajustes = tiempoReal.suscribir("settings.changed")
        escuchas.append(Task { [weak self] in
            for await _ in ajustes { self?.politicaGuardada = nil }
        })
        // El socket volvió: el audio y el video entre pares siguen, pero el canal nuevo no está en la sala de la
        // llamada ni de la reunión; sin volver a entrar no llegan señales ni el final.
        let conexiones = tiempoReal.conexiones()
        escuchas.append(Task { [weak self] in
            for await esReconexion in conexiones where esReconexion {
                await self?.trasReconectarLlamada()
                await self?.trasReconectarReunion()
            }
        })
        // Cierre de sesión o cambio de cuenta: se cuelga y se suelta todo
        let cuentas = tiempoReal.cambiosDeCuenta()
        escuchas.append(Task { [weak self] in
            for await _ in cuentas {
                self?.politicaGuardada = nil
                if self?.sesion != nil { self?.limpiar() }
            }
        })
    }

    // MARK: - Apoyo

    private static func nombreVisible(_ nombre: String?, porDefecto: String = "Tu oficina") -> String {
        let limpio = nombre?.trimmingCharacters(in: .whitespaces) ?? ""
        return limpio.isEmpty ? porDefecto : limpio
    }

    private static func par(_ id: String, _ nombre: String) -> ParticipanteMedios {
        ParticipanteMedios(id: id, nombre: nombre, microfonoActivo: true, camaraActiva: false, compartePantalla: false, esAnfitrion: false)
    }

    /// Un `participant.changed` no siempre repite todo (nombre, orden): se conserva lo ya conocido.
    private static func fusionar(_ anterior: ParticipanteSala?, _ nuevo: ParticipanteSala) -> ParticipanteSala {
        guard let anterior else { return nuevo }
        var fusionado = nuevo
        if (fusionado.displayName ?? "").isEmpty { fusionado.displayName = anterior.displayName }
        fusionado.role = nuevo.role ?? anterior.role
        fusionado.joinOrder = nuevo.joinOrder ?? anterior.joinOrder
        fusionado.audioEnabled = nuevo.audioEnabled ?? anterior.audioEnabled
        fusionado.videoEnabled = nuevo.videoEnabled ?? anterior.videoEnabled
        fusionado.screenSharing = nuevo.screenSharing ?? anterior.screenSharing
        return fusionado
    }
}
