import Foundation
import Observation
import UIKit
import UserNotifications

// ─────────────────────────────────────────────────────────────────────────────────────────────
// AVISOS LOCALES — notificaciones del iPhone que la propia app publica (UNUserNotificationCenter)
//
// Equivale a los avisos locales de `mobile-push.service.ts` y a `sendDrivingNotification` de
// `gps-tracking.service.ts`. NO es push remoto: solo avisa mientras el proceso está vivo (app abierta,
// o en segundo plano con un recorrido o una llamada en curso). El push remoto necesita Firebase (README).
//
// Qué avisa y de dónde lo saca (no abre otro socket: usa el `TiempoReal` compartido y el estado de los servicios):
//   · mensaje de chat de otra persona   ← evento `chat.message.new`
//   · notificación del portal           ← evento `notification.received`
//   · llamada entrante                  ← `ServicioLlamadas.entrante`
//   · conducción sin recorrido en curso ← `ServicioTracking.conduccionDetectada` (solo con la app en segundo plano)
//   · vehículo detenido en un recorrido ← `ServicioTracking.vehiculoDetenido`
//   · recorrido cerrado por auto-stop   ← `ServicioTracking.ultimoViajeGuardado` (solo con la app en segundo plano)
//
// Cada aviso guarda la cuenta (`account` = `SesionCliente.identidad`, el `accountKey` de la app híbrida) y la
// sección (`section`): un toque se ignora si la cuenta activa es otra, y al salir se retiran los avisos.
//
//   dependencias.avisos.permiso            // .noDeterminado | .concedido | .denegado (observable)
//   dependencias.avisos.instalar(estadoApp:)   // una vez, al arrancar la app (`TaxoffixMileageApp`)
// ─────────────────────────────────────────────────────────────────────────────────────────────

/// Permiso de notificaciones del sistema.
enum PermisoAvisos: Equatable {
    case noDeterminado, concedido, denegado
}

/// Sección que abre un aviso al tocarlo. El valor es el `section` de la app híbrida (y del push del servidor).
enum SeccionAviso: String {
    case chat = "chat"
    case llamadas = "calls"
    case notificaciones = "notifications"
    case tracking = "tracking"
    case historial = "history"
}

/// Lo que se publica: textos, identificador (un aviso con el mismo id sustituye al anterior) y datos para el toque.
struct ContenidoAviso: Equatable {
    static let idConduccion = "conduccion-detectada"
    static let idParada = "recorrido-detenido"
    static let largoMaximo = 140

    var id: String
    var seccion: SeccionAviso
    var titulo: String
    var subtitulo: String?
    var cuerpo: String
    /// Agrupa los avisos de una misma conversación.
    var hilo: String?
    var datos: [String: String] = [:]

    static func idLlamada(_ idLlamada: String) -> String { "llamada-\(idLlamada)" }

    /// Mensaje de chat de otra persona. `conversacion`: la de la lista cargada, si está.
    static func chat(_ mensaje: Mensaje, conversacion: Conversacion?, yo: String) -> ContenidoAviso {
        var remitente = mensaje.senderDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if remitente.isEmpty, let conversacion, !conversacion.esGrupo {
            remitente = conversacion.participants.first { $0.userId == mensaje.senderId }?.displayName
                ?? conversacion.otroParticipante(yo: yo)?.displayName ?? ""
        }
        let cuerpo: String
        let texto = (mensaje.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if mensaje.esNotaDeVoz {
            cuerpo = "Nota de voz"
        } else if mensaje.esAdjunto {
            cuerpo = "Te enviaron un archivo"
        } else if texto.isEmpty {
            cuerpo = "Tienes un mensaje de tu oficina."
        } else {
            cuerpo = texto.count > largoMaximo ? String(texto.prefix(largoMaximo)).trimmingCharacters(in: .whitespaces) + "…" : texto
        }
        let grupo = conversacion.flatMap { $0.esGrupo ? $0.title : nil }
        return ContenidoAviso(id: "chat-\(mensaje.id)", seccion: .chat, titulo: remitente.isEmpty ? "Nuevo mensaje" : remitente,
                              subtitulo: grupo?.isEmpty == false ? grupo : nil, cuerpo: cuerpo, hilo: "chat-\(mensaje.conversationId)",
                              datos: ["conversationId": mensaje.conversationId])
    }

    /// Notificación del portal: su propio título y cuerpo.
    static func portal(_ notificacion: Notificacion) -> ContenidoAviso {
        let texto = notificacion.texto
        var datos = ["notificationId": notificacion.id]
        // Los mismos nombres que manda el push del servidor
        datos["resourceType"] = notificacion.resourceType
        datos["resourceId"] = notificacion.resourceId
        for clave in ["requestId", "formRequestId"] { datos[clave] = notificacion.resourceContext[clave] }
        return ContenidoAviso(id: "aviso-\(notificacion.id)", seccion: .notificaciones,
                              titulo: texto.titulo.isEmpty ? "Notificación de tu oficina" : texto.titulo, cuerpo: texto.cuerpo,
                              datos: datos)
    }

    static func llamada(_ llamada: LlamadaEntrante) -> ContenidoAviso {
        ContenidoAviso(id: idLlamada(llamada.callId), seccion: .llamadas, titulo: "Llamada entrante",
                       cuerpo: llamada.tipo == .video ? "Videollamada de tu oficina" : "Llamada de tu oficina",
                       datos: ["callId": llamada.callId])
    }

    static let conduccion = ContenidoAviso(id: idConduccion, seccion: .tracking, titulo: "¿Estás conduciendo?",
                                           cuerpo: "Toca para registrar las millas de este viaje.")

    static let parada = ContenidoAviso(id: idParada, seccion: .tracking, titulo: "¿Ya llegaste?",
                                       cuerpo: "Tu recorrido sigue abierto. Si vuelves a arrancar continúa; si no, se cierra solo.")

    /// Recorrido que cerró el auto-stop: "12.4 mi · Negocios".
    static func recorrido(id: String, millas: Double, proposito: PropositoViaje) -> ContenidoAviso {
        ContenidoAviso(id: "recorrido-\(id)", seccion: .historial, titulo: "Recorrido guardado",
                       cuerpo: "\(String(format: "%.1f", millas)) mi · \(proposito.etiqueta)", datos: ["tripId": id])
    }
}

@MainActor @Observable
final class AvisosLocales: NSObject {
    /// Permiso del sistema. Se actualiza al arrancar, al pedirlo y cada vez que la app vuelve a estar activa.
    private(set) var permiso: PermisoAvisos = .noDeterminado

    /// Ajustes de iOS → Notificaciones de la app (para cuando el permiso está denegado).
    static var urlAjustes: URL? { URL(string: UIApplication.openNotificationSettingsURLString) }

    @ObservationIgnored private let autenticacion: any ServicioAutenticacion
    @ObservationIgnored private let mensajes: any ServicioMensajes
    @ObservationIgnored private let notificaciones: any ServicioNotificaciones
    @ObservationIgnored private let llamadas: any ServicioLlamadas
    @ObservationIgnored private let tracking: any ServicioTracking
    @ObservationIgnored private let preferencias: Preferencias
    /// nil con los servicios de muestra (no hay socket).
    @ObservationIgnored private let tiempoReal: TiempoReal?
    /// Si iOS ya enseña la llamada, sobra el aviso local.
    @ObservationIgnored private let timbre: TimbreLlamadas?
    /// Identidad de la cuenta con sesión (`SesionCliente.identidad`); nil sin sesión.
    @ObservationIgnored private let identidad: () -> String?
    @ObservationIgnored private let esMuestra: Bool

    @ObservationIgnored private weak var estadoApp: EstadoApp?
    @ObservationIgnored private var instalado = false
    /// La cuenta con sesión; nil sin sesión o mientras se comprueba la guardada.
    @ObservationIgnored private var cuenta: String?
    @ObservationIgnored private var sesionResuelta = false
    @ObservationIgnored private var contenedorListo = false
    /// Toque sobre un aviso que todavía no se pudo atender (la app arrancó por ese toque).
    @ObservationIgnored private var destinoPendiente: Destino?
    @ObservationIgnored private var escuchas: [Task<Void, Never>] = []
    @ObservationIgnored private var idLlamadaAvisada: String?
    @ObservationIgnored private var conduccionVista = false
    @ObservationIgnored private var paradaVista = false
    @ObservationIgnored private var idViajeVisto: String?
    @ObservationIgnored private var insigniaPuesta: Int?
    @ObservationIgnored private var pruebaLanzada = false

    private struct Destino {
        var cuenta: String?
        var seccion: SeccionAviso
        var idConversacion: String?
        var idNotificacion: String?
        /// Solicitud de documento o formulario del aviso: se abre directo, sin pasar por la bandeja.
        var solicitud: DestinoNotificacion?
    }

    private var centro: UNUserNotificationCenter { .current() }

    init(autenticacion: any ServicioAutenticacion, mensajes: any ServicioMensajes, notificaciones: any ServicioNotificaciones,
         llamadas: any ServicioLlamadas, tracking: any ServicioTracking, preferencias: Preferencias,
         tiempoReal: TiempoReal?, timbre: TimbreLlamadas? = nil, esMuestra: Bool, identidad: @escaping () -> String?) {
        self.autenticacion = autenticacion
        self.mensajes = mensajes
        self.notificaciones = notificaciones
        self.llamadas = llamadas
        self.tracking = tracking
        self.preferencias = preferencias
        self.tiempoReal = tiempoReal
        self.timbre = timbre
        self.esMuestra = esMuestra
        self.identidad = identidad
        super.init()
    }

    // MARK: Arranque

    /// Se llama UNA vez al arrancar la app, antes de que termine el lanzamiento: instala el delegado (para que un
    /// toque que abre la app en frío llegue aquí) y empieza a seguir la sesión y los servicios.
    /// Las vistas previas no lo llaman: ahí el servicio no hace nada.
    func instalar(estadoApp: EstadoApp) {
        guard !instalado else { return }
        instalado = true
        self.estadoApp = estadoApp
        centro.delegate = self
        idViajeVisto = tracking.ultimoViajeGuardado?.id
        // Si la app se cerró durante la espera, el recorrido vuelve en pausa y el aviso ya no dice la verdad
        retirar(ContenidoAviso.idParada)
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refrescarPermiso() }
        }
        Task { await refrescarPermiso() }
        seguirSesion()
        seguirInsignia()
        seguirLlamada()
        seguirTracking()
        escucharTiempoReal()
    }

    /// `ContenedorPrincipal` avisa cuando está en pantalla: solo entonces se atiende el toque pendiente.
    func contenedorVisible(_ visible: Bool) {
        contenedorListo = visible
        if visible { atenderDestinoPendiente() }
    }

    // MARK: Permiso

    func refrescarPermiso() async {
        let nuevo = Self.permiso(await centro.notificationSettings().authorizationStatus)
        guard nuevo != permiso else { return }
        permiso = nuevo
        // La insignia que se intentó poner sin permiso no quedó puesta
        insigniaPuesta = nil
        aplicarInsignia()
    }

    /// Ajustes lo llama al guardar la preferencia: si quedó activada y el sistema aún no preguntó, pregunta.
    func preferenciaCambiada() async {
        if preferencias.notificaciones, cuenta != nil { await pedirPermiso() }
    }

    /// El sistema solo pregunta la primera vez; después esto no muestra nada.
    private func pedirPermiso() async {
        await refrescarPermiso()
        guard permiso == .noDeterminado, preferencias.notificaciones else { return }
        _ = try? await centro.requestAuthorization(options: [.alert, .sound, .badge])
        await refrescarPermiso()
    }

    private static func permiso(_ estado: UNAuthorizationStatus) -> PermisoAvisos {
        switch estado {
        case .notDetermined: return .noDeterminado
        case .denied: return .denegado
        default: return .concedido
        }
    }

    // MARK: Sesión

    private func seguirSesion() {
        let (fase, id) = withObservationTracking { (autenticacion.estado, identidad()) } onChange: { [weak self] in
            Task { @MainActor in self?.seguirSesion() }
        }
        switch fase {
        case .comprobando: return
        case .sinSesion: aplicarCuenta(nil)
        case .conSesion: aplicarCuenta(id)
        }
    }

    private func aplicarCuenta(_ nueva: String?) {
        let primera = !sesionResuelta
        sesionResuelta = true
        guard primera || nueva != cuenta else { return }
        cuenta = nueva
        // Al salir o cambiar de cuenta no queda en el iPhone ningún aviso de otra cuenta
        retirarAvisos(salvoDe: nueva)
        aplicarInsignia()
        guard nueva != nil else {
            destinoPendiente = nil
            idLlamadaAvisada = nil
            return
        }
        // El permiso se pide ya dentro de la app, nunca en el login; con datos de muestra no se pide solo
        if !esMuestra { Task { await pedirPermiso() } }
        atenderDestinoPendiente()
        #if DEBUG
        lanzarAvisoDePrueba()
        #endif
    }

    private func retirarAvisos(salvoDe cuenta: String?) {
        let centro = self.centro
        Task {
            let deOtraCuenta: (UNNotificationRequest) -> Bool = { ($0.content.userInfo["account"] as? String) != cuenta }
            let entregados = await centro.deliveredNotifications().map(\.request).filter(deOtraCuenta).map(\.identifier)
            let pendientes = await centro.pendingNotificationRequests().filter(deOtraCuenta).map(\.identifier)
            centro.removeDeliveredNotifications(withIdentifiers: entregados)
            centro.removePendingNotificationRequests(withIdentifiers: pendientes)
        }
    }

    // MARK: Insignia del icono

    private func seguirInsignia() {
        withObservationTracking {
            _ = (mensajes.totalSinLeer, notificaciones.sinLeer, preferencias.notificaciones)
        } onChange: { [weak self] in
            Task { @MainActor in self?.seguirInsignia() }
        }
        aplicarInsignia()
    }

    /// Mensajes sin leer + notificaciones sin leer; cero sin sesión o con los avisos apagados.
    private func aplicarInsignia() {
        let total = cuenta != nil && preferencias.notificaciones ? max(0, mensajes.totalSinLeer + notificaciones.sinLeer) : 0
        guard total != insigniaPuesta else { return }
        insigniaPuesta = total
        centro.setBadgeCount(total) { _ in }
    }

    // MARK: Llamadas y recorrido (estado observable de los servicios)

    private func seguirLlamada() {
        let (entrante, delSistema) = withObservationTracking { (llamadas.entrante, timbre?.ultimaDelSistema) } onChange: { [weak self] in
            Task { @MainActor in self?.seguirLlamada() }
        }
        if let entrante, entrante.callId.lowercased() != delSistema {
            guard entrante.callId != idLlamadaAvisada else { return }
            idLlamadaAvisada = entrante.callId
            publicar(.llamada(entrante))
        } else if let id = idLlamadaAvisada {
            // Contestada, rechazada o perdida: el aviso de "llamada entrante" ya no dice la verdad
            idLlamadaAvisada = nil
            retirar(ContenidoAviso.idLlamada(id))
        }
    }

    private func seguirTracking() {
        let (conduccion, parada, viaje, automatico) = withObservationTracking {
            (tracking.conduccionDetectada && !tracking.estado.isTracking, tracking.vehiculoDetenido,
             tracking.ultimoViajeGuardado, tracking.ultimoCierreAutomatico)
        } onChange: { [weak self] in
            Task { @MainActor in self?.seguirTracking() }
        }
        if conduccion != conduccionVista {
            conduccionVista = conduccion
            if !conduccion {
                retirar(ContenidoAviso.idConduccion)
            } else if !appActiva {
                // Con la app al frente la pantalla ya propone iniciar el recorrido
                publicar(.conduccion)
            }
        }
        if parada != paradaVista {
            paradaVista = parada
            if parada { publicar(.parada) } else { retirar(ContenidoAviso.idParada) }
        }
        if let viaje, viaje.id != idViajeVisto {
            idViajeVisto = viaje.id
            if automatico, !appActiva {
                publicar(.recorrido(id: viaje.id, millas: viaje.distanceMiles, proposito: viaje.purpose))
            }
        }
    }

    // MARK: Tiempo real (chat y notificaciones del portal)

    private func escucharTiempoReal() {
        guard let tiempoReal else { return }
        let nuevos = tiempoReal.suscribir("chat.message.new")
        let avisos = tiempoReal.suscribir("notification.received")
        escuchas = [
            Task { [weak self] in
                for await evento in nuevos {
                    guard let self else { return }
                    if let mensaje = evento.leer(Mensaje.self) { self.recibir(mensaje) }
                }
            },
            Task { [weak self] in
                for await evento in avisos {
                    guard let self else { return }
                    if let notificacion = evento.leer(Notificacion.self) { self.publicar(.portal(notificacion)) }
                }
            },
        ]
    }

    private func recibir(_ mensaje: Mensaje) {
        // Los míos (también los enviados desde otro equipo), los borrados y las notas del sistema no avisan
        guard mensaje.senderId != mensajes.idUsuario, !mensaje.isDeleted, !mensaje.esSistema else { return }
        let conversacion = mensajes.conversaciones.first { $0.id == mensaje.conversationId }
        guard conversacion?.isMuted != true else { return }
        publicar(.chat(mensaje, conversacion: conversacion, yo: mensajes.idUsuario))
    }

    // MARK: Publicar y retirar

    private var appActiva: Bool { UIApplication.shared.applicationState == .active }

    /// Publica el aviso si hay sesión, la preferencia está activada y el sistema lo permite.
    /// - Parameter espera: segundos hasta que aparece (nil = ya).
    private func publicar(_ aviso: ContenidoAviso, espera: TimeInterval? = nil) {
        guard let cuenta, preferencias.notificaciones else { return }
        let contenido = UNMutableNotificationContent()
        contenido.title = aviso.titulo
        if let subtitulo = aviso.subtitulo { contenido.subtitle = subtitulo }
        contenido.body = aviso.cuerpo
        contenido.sound = .default
        if let hilo = aviso.hilo { contenido.threadIdentifier = hilo }
        var datos = aviso.datos
        datos["account"] = cuenta
        datos["section"] = aviso.seccion.rawValue
        contenido.userInfo = datos
        let disparo = espera.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }
        let peticion = UNNotificationRequest(identifier: aviso.id, content: contenido, trigger: disparo)
        let centro = self.centro
        Task {
            guard Self.permiso(await centro.notificationSettings().authorizationStatus) == .concedido else { return }
            try? await centro.add(peticion)
        }
    }

    private func retirar(_ id: String) {
        centro.removeDeliveredNotifications(withIdentifiers: [id])
        centro.removePendingNotificationRequests(withIdentifiers: [id])
    }

    // MARK: Presentación y toques

    /// Con la app al frente: sin tira para la llamada (ya está su pantalla) ni para la conversación abierta.
    private func presentacion(_ datos: [String: String]) -> UNNotificationPresentationOptions {
        let visible: UNNotificationPresentationOptions = [.banner, .list, .sound]
        if let suya = datos["account"], suya != cuenta { return [] }
        guard appActiva else { return visible }
        switch SeccionAviso(rawValue: datos["section"] ?? "") {
        case .llamadas:
            return []
        case .chat:
            if let id = datos["conversationId"], id == mensajes.idConversacionAbierta { return [] }
            return visible
        default:
            return visible
        }
    }

    private func tocar(_ datos: [String: String]) {
        destinoPendiente = Destino(cuenta: datos["account"],
                                   seccion: SeccionAviso(rawValue: datos["section"] ?? "") ?? .notificaciones,
                                   idConversacion: datos["conversationId"],
                                   idNotificacion: datos["notificationId"],
                                   solicitud: Self.solicitud(datos))
        atenderDestinoPendiente()
    }

    private static func solicitud(_ datos: [String: String]) -> DestinoNotificacion? {
        let aviso = Notificacion(id: "", kind: "", resourceType: datos["resourceType"], resourceId: datos["resourceId"],
                                 resourceContext: datos, title: "", body: "", createdAtUtc: .now)
        switch aviso.destino {
        case .formulario(let id): return .formulario(idSolicitud: id)
        case .solicitud(let id?): return .solicitud(id: id)
        default: return nil
        }
    }

    /// Abre la sección del aviso tocado cuando ya se sabe quién tiene sesión y el contenedor principal está en pantalla.
    private func atenderDestinoPendiente() {
        guard let destino = destinoPendiente, sesionResuelta else { return }
        // Sin sesión, o con la sesión de otra cuenta, el toque no abre nada
        guard let cuenta, destino.cuenta == nil || destino.cuenta == cuenta else {
            destinoPendiente = nil
            return
        }
        guard contenedorListo, let estadoApp else { return }
        destinoPendiente = nil
        if destino.seccion == .notificaciones, let solicitud = destino.solicitud {
            if let id = destino.idNotificacion { Task { try? await notificaciones.marcarLeidas([id]) } }
            estadoApp.abrir(solicitud)
            return
        }
        switch destino.seccion {
        case .chat:
            if let id = destino.idConversacion { mensajes.conversacionPorAbrir = id }
            estadoApp.pestana = .chat
        case .notificaciones: estadoApp.abrirEnMas(.notificaciones)
        case .llamadas: estadoApp.abrirEnMas(.llamadas)
        case .tracking: estadoApp.pestana = .tracking
        case .historial: estadoApp.pestana = .historial
        }
    }

    fileprivate nonisolated static func textos(_ datos: [AnyHashable: Any]) -> [String: String] {
        var textos: [String: String] = [:]
        for (clave, valor) in datos {
            if let clave = clave as? String, let valor = valor as? String { textos[clave] = valor }
        }
        return textos
    }

    // MARK: Aviso de prueba

    #if DEBUG
    /// `-uiAvisoPrueba <chat|aviso|documento|llamada|conduccion|parada|recorrido>`: pide el permiso y publica ese aviso de ejemplo
    /// 5 segundos después (para verlo en el simulador: manda la app a segundo plano antes).
    private func lanzarAvisoDePrueba() {
        guard !pruebaLanzada, let nombre = UserDefaults.standard.string(forKey: "uiAvisoPrueba"),
              let aviso = avisoDePrueba(nombre) else { return }
        pruebaLanzada = true
        Task {
            await pedirPermiso()
            publicar(aviso, espera: 5)
        }
    }

    private func avisoDePrueba(_ nombre: String) -> ContenidoAviso? {
        switch nombre {
        case "chat":
            let conversacion = mensajes.conversaciones.first
            let otro = conversacion?.otroParticipante(yo: mensajes.idUsuario)
            let mensaje = Mensaje(id: "prueba", conversationId: conversacion?.id ?? "prueba", senderId: otro?.userId ?? "oficina",
                                  senderDisplayName: otro?.displayName ?? "",
                                  body: "Hola, ya revisé tus documentos. ¿Tienes un minuto hoy para hablar?", createdAtUtc: .now)
            return .chat(mensaje, conversacion: conversacion, yo: mensajes.idUsuario)
        case "aviso":
            return .portal(notificaciones.notificaciones.first
                ?? Notificacion(id: "prueba", kind: "prueba", title: "Tu oficina te pidió un documento",
                                body: "Sube tu formulario W-2 para continuar con tu declaración.", createdAtUtc: .now))
        case "documento":
            // Con los datos de muestra: una solicitud pendiente de subir
            return .portal(Notificacion(id: "prueba", kind: "prueba", resourceType: "client_request", resourceId: "sol-w2",
                                        title: "Tu oficina te pidió un documento", body: "Toca para subirlo.", createdAtUtc: .now))
        case "llamada":
            return .llamada(LlamadaEntrante(callId: "prueba", kind: "Video", callerUserId: "oficina"))
        case "conduccion":
            return .conduccion
        case "parada":
            return .parada
        case "recorrido":
            return .recorrido(id: "prueba", millas: 12.4, proposito: .negocios)
        default:
            return nil
        }
    }
    #endif
}

// MARK: - Delegado del centro de notificaciones

extension AvisosLocales: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let datos = Self.textos(notification.request.content.userInfo)
        Task { @MainActor in completionHandler(self.presentacion(datos)) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let datos = Self.textos(response.notification.request.content.userInfo)
        let esToque = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        Task { @MainActor in
            if esToque { self.tocar(datos) }
            completionHandler()
        }
    }
}
