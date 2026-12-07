import Observation
import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────────────────────
// PROVEEDOR DE MEDIOS — el contrato del audio/video en vivo que usan las pantallas.
//
// El portal web y la app híbrida llevan el audio y el video por WebRTC (malla entre pares para las
// llamadas 1:1 y las reuniones pequeñas; SFU mediasoup para las reuniones grandes).
//
// La implementación real es `ProveedorMediosWebRTC` (`Datos/Portal/Medios/`), sobre el
// `WebRTC.xcframework` de Google (único paquete de terceros, ver `project.yml`). `Dependencias.medios`
// la crea con los servicios reales y la raíz la inyecta con `.environment(\.proveedorMedios, …)`.
// Con `-uiPreviewData` y en las vistas previas es nil: ahí las pantallas explican que la función no
// está disponible en vez de fingir una conexión.
//
// QUÉ CUBRE Y QUÉ NO
//   · Llamadas 1:1 (audio y video): completas (`active-call.service.ts`).
//   · Reuniones en malla (`strategy == "Mesh"`): completas salvo levantar la mano, reacciones y
//     compartir la pantalla del iPhone (la pantalla que comparte otro sí se ve).
//   · Reuniones con `strategy == "Sfu"` (mediasoup): NO. No hay cliente mediasoup oficial para Swift y
//     negociar `meeting.sfu.*` a mano no se puede verificar sin servidor: `unirseAReunion` devuelve
//     `.noCompatible` y la antesala ofrece el portal web.
//   · Llamada entrante con la app cerrada o en segundo plano: NO (hace falta PushKit + CallKit + push
//     VoIP del servidor). Con la app abierta suena por el socket.
//
// La señalización que NO es de medios sigue en los servicios:
//   · `ServicioLlamadas.iniciar / aceptar / rechazar / cancelar / terminar`  (call.initiate, call.accept…)
//   · `ServicioLlamadas.entrante`                                            (call.incoming)
//   · `ServicioReuniones.unirsePorSenalizacion / salirPorSenalizacion`       (meeting.join, meeting.leave)
// ─────────────────────────────────────────────────────────────────────────────────────────────

/// En qué va la sesión de medios.
enum FaseSesionMedios: Equatable {
    /// Llamada saliente sonando.
    case llamando
    /// Negociando la conexión.
    case conectando
    /// Reunión: esperando a que el anfitrión admita.
    case esperandoAnfitrion
    /// Con audio/video en vivo.
    case enCurso
    case reconectando
    /// Terminó; el texto es el motivo para la persona.
    case terminada(String?)
}

/// Qué sesión es.
enum ClaseSesionMedios: Equatable {
    case llamada(TipoLlamada)
    case reunion
}

/// Un participante con medios (el par de una llamada o alguien de la sala).
struct ParticipanteMedios: Identifiable, Equatable {
    var id: String
    var nombre: String
    var microfonoActivo: Bool
    var camaraActiva: Bool
    var compartePantalla: Bool
    var esAnfitrion: Bool
}

/// Estado de la sesión en vivo. Todo sale del proveedor: las vistas no inventan nada.
struct SesionMedios: Equatable {
    var id: String
    var clase: ClaseSesionMedios
    var fase: FaseSesionMedios
    /// Nombre del par (llamada) o título de la reunión.
    var titulo: String
    /// Línea bajo el nombre ("Preparadora · Peña Tax Services").
    var subtitulo: String?
    /// Cuándo empezó a correr el reloj (según el servidor). nil = todavía no hay reloj que mostrar.
    var inicio: Date?
    var grabando: Bool
    /// Los demás (sin contar a la persona del iPhone).
    var participantes: [ParticipanteMedios]
    /// Quién se ve a pantalla completa en la sala.
    var idDestacado: String?
    /// Último mensaje del chat de la sala ("Marta: ¿Ves la línea 12?").
    var ultimoMensaje: String?
    /// Mensajes del chat de la sala recibidos desde que se entró (el más nuevo al final).
    var mensajes: [MensajeSalaMedios] = []
    /// Quién pide permiso para grabar ("Marta Peña"); nil = nadie lo está pidiendo.
    var consentimientoGrabacion: String?
    /// Aviso pasajero para la persona ("El anfitrión te silenció"); nil = ninguno.
    var aviso: String?
    /// Si el aviso se arregla en Ajustes (permiso de micrófono o de cámara negado).
    var avisoOfreceAjustes = false
}

/// Un mensaje del chat de la sala.
struct MensajeSalaMedios: Identifiable, Equatable {
    var id: String
    var autor: String
    var texto: String
    var mio: Bool
}

/// Resultado de intentar entrar a una reunión por señalización (`meeting.join`).
enum ResultadoUnionReunion: Equatable {
    case dentro
    /// La sala tiene sala de espera: el anfitrión debe admitir.
    case esperandoAnfitrion
    /// La reunión pide código de acceso (o el que se dio es incorrecto).
    case requiereCodigoAcceso(incorrecto: Bool)
    case noEncontrada
    /// El dispositivo no puede con el transporte de esta reunión.
    case noCompatible
    case terminada
}

/// Contrato del transporte de audio/video. La implementación real es `ProveedorMediosWebRTC`.
@MainActor
protocol ProveedorMedios: AnyObject, Observable {
    /// La sesión en vivo; nil = no hay ninguna.
    var sesion: SesionMedios? { get }
    var microfonoActivo: Bool { get }
    var camaraActiva: Bool { get }
    var altavozActivo: Bool { get }
    /// false si el dispositivo no tiene cámara (simulador): la sesión es solo de audio.
    var camaraDisponible: Bool { get }

    /// Llama a un contacto de la oficina (usa `ServicioLlamadas.iniciar`). Vuelve cuando el teléfono de la
    /// oficina ya suena. Lanza `ErrorMedios.microfonoDenegado` si no hay permiso de micrófono.
    func iniciarLlamada(a contacto: ContactoOficina, tipo: TipoLlamada, idConversacion: String?) async throws
    /// Contesta la llamada entrante (usa `ServicioLlamadas.aceptar`). Lanza `ErrorMedios.microfonoDenegado`
    /// si no hay permiso de micrófono.
    func aceptarLlamada(_ entrante: LlamadaEntrante) async throws
    /// Entra a una reunión (usa `ServicioReuniones.unirsePorSenalizacion`).
    func unirseAReunion(_ destino: DestinoReunion, titulo: String, microfono: Bool, camara: Bool,
                        codigoAcceso: String?) async throws -> ResultadoUnionReunion
    /// Cuelga o sale de la reunión y suelta micrófono y cámara.
    func colgar() async

    func alternarMicrofono()
    func alternarCamara()
    func alternarAltavoz()
    func voltearCamara()
    /// Manda un mensaje al chat de la sala (`meeting.chat.send`).
    func enviarMensajeSala(_ texto: String) async throws
    /// Responde a quien pidió grabar (`call.consent.respond` / `meeting.consent.respond`).
    func responderConsentimientoGrabacion(_ acepta: Bool)
    /// Quita el aviso pasajero de la sesión.
    func descartarAviso()

    /// Video propio (vista previa de la cámara que se está enviando).
    func videoLocal() -> AnyView
    /// Video remoto de un participante; nil = el que esté destacado.
    func videoRemoto(de idParticipante: String?) -> AnyView
}

extension ProveedorMedios {
    var camaraDisponible: Bool { true }
    func responderConsentimientoGrabacion(_ acepta: Bool) {}
    func descartarAviso() {}

    /// Llama sin enlazar la llamada a una conversación del chat.
    func iniciarLlamada(a contacto: ContactoOficina, tipo: TipoLlamada) async throws {
        try await iniciarLlamada(a: contacto, tipo: tipo, idConversacion: nil)
    }

    /// Hay una llamada (no una reunión) en curso o sonando.
    var enLlamada: Bool {
        if case .llamada = sesion?.clase { return true }
        return false
    }
}

private struct ClaveProveedorMedios: EnvironmentKey {
    static let defaultValue: (any ProveedorMedios)? = nil
}

extension EnvironmentValues {
    /// El transporte de audio/video. nil con los datos de muestra: las pantallas lo explican en vez de fingir.
    var proveedorMedios: (any ProveedorMedios)? {
        get { self[ClaveProveedorMedios.self] }
        set { self[ClaveProveedorMedios.self] = newValue }
    }
}
