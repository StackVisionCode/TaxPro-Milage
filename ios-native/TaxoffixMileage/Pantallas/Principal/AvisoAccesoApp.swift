import SwiftUI

/// Avisos de acceso (`app-access-banner`): gracia de la oficina, viajes sin sincronizar con "Exportar viajes",
/// error de sincronización y fin de la sesión de 90 días. No ocupa espacio si no hay nada que decir.
struct AvisoAccesoApp: View {
    /// Con un recorrido en curso solo informa: el botón estorbaría sobre el mapa.
    var conExportar = true
    /// Sobre el mapa: solo el motivo principal y lo pendiente, para no taparlo. Inicio muestra todo.
    var breve = false

    @Environment(Dependencias.self) private var dependencias

    var body: some View {
        let auth = dependencias.autenticacion, viajes = dependencias.viajes
        let pendientes = viajes.viajesSinSincronizar > 0 ? TextosAccesoApp.pendientes(viajes.viajesSinSincronizar) : nil
        let mensajes = (breve
            ? [viajes.errorSincronizacion ?? auth.acceso?.avisoGracia, pendientes]
            : [auth.acceso?.avisoGracia, viajes.errorSincronizacion, TextosAccesoApp.venceSesion(auth.sesionVence), pendientes])
            .compactMap { $0 }
        if !mensajes.isEmpty {
            VStack(alignment: .leading, spacing: Medidas.separacionCorta) {
                Aviso(mensajes.joined(separator: "\n"), tipo: .info)
                    .accessibilityIdentifier("acceso.aviso")
                if conExportar, viajes.viajesSinSincronizar > 0 {
                    BotonExportarViajes(variante: .fantasma)
                }
            }
        }
    }
}

/// "Exportar viajes": CSV de lo que sigue en el iPhone, por la hoja de compartir.
struct BotonExportarViajes: View {
    /// Cuenta de una sesión ya cerrada; nil = la activa.
    var ambito: String? = nil
    var variante: VarianteBoton = .suave

    private struct Archivo: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @Environment(Dependencias.self) private var dependencias
    @State private var archivo: Archivo?
    @State private var mensaje: String?

    var body: some View {
        BotonPrimario(TextosAccesoApp.exportar, simbolo: "square.and.arrow.up", variante: variante, tamano: .pequeno) {
            do {
                if let url = try dependencias.viajes.exportarPendientes(ambito: ambito) {
                    archivo = Archivo(url: url)
                } else {
                    mensaje = TextosAccesoApp.nadaQueExportar
                }
            } catch {
                mensaje = TextosAccesoApp.errorExportar
            }
        }
        .accessibilityIdentifier("acceso.exportar")
        .sheet(item: $archivo) { HojaCompartirArchivoPortal(url: $0.url) }
        .alert(mensaje ?? "", isPresented: Binding(get: { mensaje != nil }, set: { if !$0 { mensaje = nil } })) {
            Button("Entendido", role: .cancel) {}
        }
    }
}
