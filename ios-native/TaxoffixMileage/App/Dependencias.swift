import Observation
import SwiftUI

/// Contenedor de dependencias: los servicios de la capa de datos, cada uno detrás de su protocolo.
/// En una vista: `@Environment(Dependencias.self) private var dependencias` y luego
/// `dependencias.viajes.viajes`, `try await dependencias.tracking.iniciar(proposito: .negocios)`, etc.
@MainActor @Observable
final class Dependencias {
    // Millas
    let autenticacion: any ServicioAutenticacion
    let viajes: any ServicioViajes
    let perfil: any ServicioPerfil
    let tracking: any ServicioTracking
    /// Subida, revisión y caché de las fotos de los vehículos.
    let fotosVehiculo: FotosVehiculo

    // Portal del cliente. Cada servicio vigila `SesionCliente.identidad` y suelta sus datos al cerrar sesión
    // o cambiar de cuenta: no hace falta reiniciarlos desde aquí.
    let solicitudes: any ServicioSolicitudes
    let documentos: any ServicioDocumentos
    let finanzas: any ServicioFinanzas
    let calendario: any ServicioCalendario
    let mensajes: any ServicioMensajes
    let notificaciones: any ServicioNotificaciones
    let llamadas: any ServicioLlamadas
    let reuniones: any ServicioReuniones
    let soporte: any ServicioSoporte

    /// Audio y video en vivo de llamadas y reuniones (WebRTC). nil con los servicios en memoria: sin servidor
    /// no hay con quién conectar y las pantallas lo explican en vez de fingir una llamada.
    let medios: (any ProveedorMedios)?

    /// Hace sonar el iPhone con la app cerrada (push VoIP + CallKit). nil con los servicios en memoria.
    let timbre: TimbreLlamadas?

    /// Notificaciones locales del iPhone (mensajes, llamadas, avisos del portal y recorrido), insignia del icono
    /// y toques sobre un aviso. Lo arranca `TaxoffixMileageApp`.
    let avisos: AvisosLocales

    /// true con los servicios en memoria (`-uiPreviewData` y vistas previas).
    let esMuestra: Bool

    /// Sesión del cliente para la sala de reunión web (`SalaReunionWeb`). nil con los datos de muestra.
    let sesionWeb: SesionParaWeb?

    /// Los nueve servicios del portal, para pasarlos juntos al `init`.
    struct Portal {
        let solicitudes: any ServicioSolicitudes
        let documentos: any ServicioDocumentos
        let finanzas: any ServicioFinanzas
        let calendario: any ServicioCalendario
        let mensajes: any ServicioMensajes
        let notificaciones: any ServicioNotificaciones
        let llamadas: any ServicioLlamadas
        let reuniones: any ServicioReuniones
        let soporte: any ServicioSoporte

        /// Servicios reales contra el API del portal.
        @MainActor
        static func real(api: ClienteAPI, sesion: SesionCliente) -> Portal {
            Portal(
                solicitudes: ServicioSolicitudesAPI(api: api, sesion: sesion),
                documentos: ServicioDocumentosAPI(api: api, sesion: sesion),
                finanzas: ServicioFinanzasAPI(api: api, sesion: sesion),
                calendario: ServicioCalendarioAPI(api: api, sesion: sesion),
                mensajes: ServicioMensajesAPI(api: api, sesion: sesion),
                notificaciones: ServicioNotificacionesAPI(api: api, sesion: sesion),
                llamadas: ServicioLlamadasAPI(api: api, sesion: sesion),
                reuniones: ServicioReunionesAPI(api: api, sesion: sesion),
                soporte: ServicioSoporteAPI(api: api, sesion: sesion))
        }

        /// Servicios en memoria con datos de ejemplo.
        @MainActor
        static func muestra() -> Portal {
            Portal(
                solicitudes: ServicioSolicitudesMuestra(),
                documentos: ServicioDocumentosMuestra(),
                finanzas: ServicioFinanzasMuestra(),
                calendario: ServicioCalendarioMuestra(),
                mensajes: ServicioMensajesMuestra(),
                notificaciones: ServicioNotificacionesMuestra(),
                llamadas: ServicioLlamadasMuestra(),
                reuniones: ServicioReunionesMuestra(),
                soporte: ServicioSoporteMuestra())
        }
    }

    init(autenticacion: any ServicioAutenticacion, viajes: any ServicioViajes, perfil: any ServicioPerfil,
         tracking: any ServicioTracking, portal: Portal, medios: (any ProveedorMedios)? = nil, timbre: TimbreLlamadas? = nil,
         tiempoReal: TiempoReal? = nil, esMuestra: Bool, sesionWeb: SesionParaWeb? = nil,
         identidad: @escaping () -> String?) {
        self.sesionWeb = sesionWeb
        self.autenticacion = autenticacion
        self.viajes = viajes
        self.perfil = perfil
        self.fotosVehiculo = FotosVehiculo(perfil: perfil, identidad: identidad)
        self.tracking = tracking
        self.solicitudes = portal.solicitudes
        self.documentos = portal.documentos
        self.finanzas = portal.finanzas
        self.calendario = portal.calendario
        self.mensajes = portal.mensajes
        self.notificaciones = portal.notificaciones
        self.llamadas = portal.llamadas
        self.reuniones = portal.reuniones
        self.soporte = portal.soporte
        self.medios = medios
        self.timbre = timbre
        self.esMuestra = esMuestra
        self.avisos = AvisosLocales(autenticacion: autenticacion, mensajes: portal.mensajes, notificaciones: portal.notificaciones,
                                    llamadas: portal.llamadas, tracking: tracking, preferencias: perfil.preferencias,
                                    tiempoReal: tiempoReal, timbre: timbre, esMuestra: esMuestra, identidad: identidad)
    }

    /// Servicios reales: API de TaxOffix, llavero, CoreLocation y la cola durable de recorridos.
    static func reales() -> Dependencias {
        let secretos = Llavero()
        let almacen = AlmacenPreferencias()
        let sesion = SesionCliente(secretos: secretos)
        let api = ClienteAPI(sesion: sesion)
        let preferencias = Preferencias(almacen: almacen)
        let cola = ColaViajes(api: api, sesion: sesion, almacen: almacen)
        let viajes = ServicioViajesAPI(api: api, sesion: sesion, cola: cola, almacen: almacen)
        let perfil = ServicioPerfilAPI(api: api, sesion: sesion, preferencias: preferencias)
        let tracking = ServicioTrackingGPS(sesion: sesion, cola: cola, viajes: viajes, perfil: perfil,
                                           almacen: almacen, preferencias: preferencias)
        let autenticacion = ServicioAutenticacionAPI(api: api, sesion: sesion, secretos: secretos, almacen: almacen,
                                                     preferencias: preferencias, viajes: viajes, tracking: tracking)
        let portal = Portal.real(api: api, sesion: sesion)
        let medios = ProveedorMediosWebRTC(api: api, sesion: sesion, llamadas: portal.llamadas, reuniones: portal.reuniones)
        return Dependencias(autenticacion: autenticacion, viajes: viajes, perfil: perfil, tracking: tracking,
                            portal: portal, medios: medios,
                            timbre: TimbreLlamadas(api: api, sesion: sesion, llamadas: portal.llamadas, medios: medios),
                            tiempoReal: TiempoReal.compartido(api: api, sesion: sesion),
                            esMuestra: false,
                            sesionWeb: SesionParaWeb(token: { sesion.tokenAcceso },
                                                     renovar: { try? await api.renovarAcceso() },
                                                     alCambiar: { sesion.alCambiar($0) }),
                            identidad: { sesion.identidad })
    }

    /// Servicios en memoria con datos de ejemplo. `tracking`: estado inicial del recorrido (por ejemplo
    /// `DatosMuestra.trackingEnCurso` para la vista previa de un recorrido activo).
    static func muestra(conSesion: Bool = true, tracking estadoTracking: EstadoTracking = EstadoTracking()) -> Dependencias {
        let preferencias = Preferencias(almacen: AlmacenEnMemoria())
        let viajes = ServicioViajesMuestra()
        let autenticacion = ServicioAutenticacionMuestra(conSesion: conSesion)
        return Dependencias(
            autenticacion: autenticacion,
            viajes: viajes,
            perfil: ServicioPerfilMuestra(preferencias: preferencias),
            tracking: ServicioTrackingMuestra(estado: estadoTracking, viajes: viajes, preferencias: preferencias),
            portal: .muestra(),
            esMuestra: true,
            // Cuenta fija de ejemplo: los avisos de prueba quedan a su nombre
            identidad: { autenticacion.estado == .conSesion ? "muestra:cli-0001:usr-0001" : nil })
    }

    /// Lo que usa la app al arrancar: muestras con `-uiPreviewData`, servicios reales en otro caso.
    static func segunArranque() -> Dependencias {
        guard Entorno.usaDatosDeMuestra else { return reales() }
        // `-uiRecorrido`: arranca con un recorrido de muestra en curso (para revisar esa pantalla)
        let enRecorrido = ProcessInfo.processInfo.arguments.contains("-uiRecorrido")
        return muestra(conSesion: !Entorno.arrancaSinSesion, tracking: enRecorrido ? DatosMuestra.trackingEnCurso : EstadoTracking())
    }
}

extension View {
    /// Para `#Preview`: inyecta servicios de muestra y el estado de la app.
    /// `#Preview { MiPantalla().conDatosDeMuestra() }`
    @MainActor
    func conDatosDeMuestra(conSesion: Bool = true, tracking: EstadoTracking = EstadoTracking()) -> some View {
        let dependencias = Dependencias.muestra(conSesion: conSesion, tracking: tracking)
        return self
            .environment(dependencias)
            .environment(EstadoApp(dependencias: dependencias))
            .environment(\.proveedorMedios, dependencias.medios)
            .environment(\.locale, Locale(identifier: "es_US"))
    }
}
