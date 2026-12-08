import SwiftUI

/// Lo que el cascarón de la app (barra de pestañas y menú "Más") lee de los servicios del portal:
/// contadores, el valor al final de cada fila y si una sección está disponible para la cuenta.
/// Es el único sitio que conoce los nombres del estado de cada servicio. Si un dato no existe, no se inventa:
/// la fila queda sin valor y la insignia en cero.
@MainActor
struct ResumenPortal {
    private let dependencias: Dependencias

    init(_ dependencias: Dependencias) {
        self.dependencias = dependencias
    }

    // MARK: Contadores

    /// Mensajes de chat sin leer (insignia de la pestaña Chat).
    var mensajesSinLeer: Int { dependencias.mensajes.totalSinLeer }
    /// Notificaciones sin leer.
    var notificacionesNuevas: Int { dependencias.notificaciones.sinLeer }
    /// Solicitudes que la persona todavía tiene que atender.
    var solicitudesPorHacer: Int { dependencias.solicitudes.porHacer }
    /// Documentos cargados ("48", o "100+" si el servidor tiene más); nil mientras no se hayan cargado.
    var documentos: String? {
        let servicio = dependencias.documentos
        guard servicio.estadoArchivos == .listo else { return nil }
        return "\(servicio.archivos.count)\(servicio.hayMasEnServidor ? "+" : "")"
    }
    /// Próximo evento del calendario ("Hoy, 10:00 a. m."); nil si no hay nada en 30 días o no se ha cargado.
    var proximoEvento: String? { dependencias.calendario.proximo?.cuando }
    /// Reuniones en curso.
    var reunionesEnVivo: Int { dependencias.reuniones.enVivo.count }
    /// Llamadas perdidas desde la última vez que se abrió la pantalla de llamadas.
    var llamadasPerdidas: Int { dependencias.llamadas.perdidasSinVer }
    /// Respuestas de soporte sin leer.
    var respuestasSoporte: Int { dependencias.soporte.respuestasSinLeer }

    /// Insignia de la pestaña "Más": notificaciones nuevas + solicitudes por hacer.
    var pendientesEnMas: Int { notificacionesNuevas + solicitudesPorHacer }

    // MARK: Filas del menú

    /// Valor al final de la fila de una sección; nil = la fila no muestra nada.
    func valor(de destino: DestinoMas) -> ValorFilaMas? {
        switch destino {
        case .solicitudes:
            return solicitudesPorHacer > 0 ? ValorFilaMas(texto: "\(solicitudesPorHacer) por hacer", tono: .primario) : nil
        case .documentos:
            return documentos.map { ValorFilaMas(texto: $0) }
        case .finanzas:
            return ValorFilaMas(texto: "Estados de cuenta")
        case .calendario:
            return proximoEvento.map { ValorFilaMas(texto: $0) }
        case .reuniones:
            return reunionesEnVivo > 0 ? ValorFilaMas(texto: "\(reunionesEnVivo) en vivo", tono: .verde) : nil
        case .llamadas:
            guard llamadasPerdidas > 0 else { return nil }
            return ValorFilaMas(texto: "\(llamadasPerdidas) \(llamadasPerdidas == 1 ? "perdida" : "perdidas")", tono: .rojo)
        case .soporte:
            guard respuestasSoporte > 0 else { return nil }
            return ValorFilaMas(texto: "\(respuestasSoporte) \(respuestasSoporte == 1 ? "respuesta" : "respuestas")")
        case .notificaciones:
            guard notificacionesNuevas > 0 else { return nil }
            return ValorFilaMas(texto: "\(notificacionesNuevas) \(notificacionesNuevas == 1 ? "nueva" : "nuevas")", tono: .primario)
        case .perfil, .ajustes:
            return nil
        }
    }

    /// Por qué una sección no está disponible para esta cuenta (plan de la oficina o permiso); nil = disponible.
    /// Mientras un servicio no haya consultado su acceso, la sección cuenta como disponible.
    func motivoNoDisponible(_ destino: DestinoMas) -> String? {
        switch destino {
        case .solicitudes:
            guard case .noDisponible(let motivo) = dependencias.solicitudes.disponibilidad else { return nil }
            return Self.texto("las solicitudes", sinPlan: motivo == .plan)
        case .documentos:
            guard case .noDisponible(let motivo) = dependencias.documentos.disponibilidad else { return nil }
            return Self.texto("los documentos", sinPlan: motivo == .plan)
        case .finanzas:
            guard case .noDisponible(let motivo) = dependencias.finanzas.disponibilidad else { return nil }
            return Self.texto("el envío de estados de cuenta", sinPlan: motivo == .plan)
        case .calendario:
            return dependencias.calendario.disponibilidad.mensaje
        case .reuniones:
            return dependencias.reuniones.acceso.mensaje(modulo: "Reuniones")
        case .llamadas:
            return dependencias.llamadas.acceso.mensaje(modulo: "Llamadas")
        case .soporte:
            return dependencias.soporte.acceso.mensaje(modulo: "Soporte")
        case .notificaciones, .perfil, .ajustes:
            return nil
        }
    }

    /// Nunca nombra planes ni precios.
    private static func texto(_ modulo: String, sinPlan: Bool) -> String {
        sinPlan
            ? "Tu oficina no tiene activado \(modulo). Habla con tu oficina si lo necesitas."
            : "Tu oficina no te ha dado acceso a \(modulo). Escríbele para pedirlo."
    }

    // MARK: Carga

    /// Al entrar a la app con sesión: conecta el tiempo real y trae los contadores de las insignias.
    func iniciar() async {
        async let mensajes: Void = dependencias.mensajes.iniciar()
        async let notificaciones: Void = dependencias.notificaciones.iniciar()
        async let solicitudes: Void = dependencias.solicitudes.cargar(silencioso: true)
        _ = await (mensajes, notificaciones, solicitudes)
    }

    /// Pide a los servicios lo necesario para los valores del menú "Más" y las insignias. Nada de esto lanza:
    /// cada sección enseña su propio error al abrirla.
    func refrescar() async {
        let d = dependencias
        async let mensajes: Void = d.mensajes.refrescarSinLeer()
        async let notificaciones: Void = d.notificaciones.refrescarSinLeer()
        async let solicitudes: Void = d.solicitudes.cargar(silencioso: true)
        async let documentos: Void = Self.cargarDocumentos(d.documentos)
        async let finanzas: Void = d.finanzas.cargar(silencioso: true)
        async let calendario: Void = Self.cargarCalendario(d.calendario)
        async let reuniones: Void = Self.cargarReuniones(d.reuniones)
        async let llamadas: Void = Self.cargarLlamadas(d.llamadas)
        async let soporte: Void = Self.cargarSoporte(d.soporte)
        _ = await (mensajes, notificaciones, solicitudes, documentos, finanzas, calendario, reuniones, llamadas, soporte)
    }

    /// La lista de documentos solo se pide si aún no está cargada (la pantalla de Documentos la mantiene al día).
    private static func cargarDocumentos(_ servicio: any ServicioDocumentos) async {
        if servicio.estadoArchivos != .listo || servicio.archivos.isEmpty { await servicio.cargar() }
    }

    private static func cargarCalendario(_ servicio: any ServicioCalendario) async {
        await servicio.preparar()
        if servicio.disponibilidad.estaDisponible { await servicio.refrescarResumen() }
    }

    private static func cargarReuniones(_ servicio: any ServicioReuniones) async {
        await servicio.refrescarAcceso()
        if servicio.acceso.estaDisponible { await servicio.cargar(.proximas, silencioso: true) }
    }

    private static func cargarLlamadas(_ servicio: any ServicioLlamadas) async {
        await servicio.refrescarAcceso()
        if servicio.acceso.estaDisponible { await servicio.refrescarPerdidas() }
    }

    private static func cargarSoporte(_ servicio: any ServicioSoporte) async {
        await servicio.refrescarAcceso()
        if servicio.acceso.estaDisponible { await servicio.refrescarContador() }
    }
}
