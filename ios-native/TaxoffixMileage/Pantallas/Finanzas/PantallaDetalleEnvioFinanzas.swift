import SwiftUI

/// Detalle de un envío de estados de cuenta: el estado de cada uno y, si falló, el motivo.
/// Se actualiza sola cada 10 s mientras haya alguno en curso.
struct PantallaDetalleEnvioFinanzas: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    private let idEnvio: String
    private let recienEnviado: Bool

    @State private var envio: EnvioFinanzas?
    @State private var cargando = true
    @State private var refrescando = false
    @State private var error: String?

    /// - Parameter recienEnviado: muestra el aviso "Tus estados de cuenta se enviaron".
    init(idEnvio: String, recienEnviado: Bool = false) {
        self.idEnvio = idEnvio
        self.recienEnviado = recienEnviado
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack {
                    BotonVidrio(simbolo: "arrow.left", etiqueta: "Todos los envíos") { cerrar() }
                    Spacer()
                    BotonVidrio(simbolo: "arrow.clockwise", etiqueta: "Actualizar") {
                        Task { await cargar(silencioso: true) }
                    }
                    .disabled(cargando || refrescando)
                }
                .padding(.top, 8)

                EncabezadoPagina("Envío", subtitulo: envio.map { "Enviado el \(FormatoFinanzas.completa($0.createdAtUtc))" }
                                 ?? "Estados de cuenta enviados a tu oficina")

                if recienEnviado {
                    Aviso(MensajesFinanzas.enviado, tipo: .info, simbolo: "checkmark.circle")
                }

                if let envio {
                    if let error { Aviso(error) }
                    VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
                        EncabezadoSeccion("Estados de cuenta · \(envio.documents.count)")
                            .padding(.horizontal, Medidas.sangriaTitulo)
                        ListaTarjeta {
                            ForEach(Array(envio.documents.enumerated()), id: \.element.id) { indice, documento in
                                fila(documento, numero: indice + 1)
                            }
                        }
                    }
                    Aviso(envio.hayPendientes ? MensajesFinanzas.procesando : MensajesFinanzas.revision, tipo: .info, simbolo: "info.circle")
                } else if cargando {
                    VStack(spacing: Medidas.separacionSeccion) { ForEach(0..<3, id: \.self) { _ in Esqueleto() } }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Cargando envío")
                } else {
                    Tarjeta {
                        EstadoVacio(simbolo: "exclamationmark.circle", titulo: MensajesFinanzas.cargaDetalle, mensaje: error,
                                    tituloAccion: "Reintentar") {
                            Task { await cargar(silencioso: false) }
                        }
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.bottom, 24)
        }
        .fondoCielo()
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await cargar(silencioso: true) }
        .task {
            await cargar(silencioso: envio != nil)
            while !Task.isCancelled, envio?.hayPendientes == true {
                try? await Task.sleep(for: ReglasFinanzas.sondeoDetalle)
                if Task.isCancelled { return }
                await cargar(silencioso: true)
            }
        }
    }

    private func fila(_ documento: DocumentoImportacionFinanzas, numero: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Mosaico(simbolo: "doc.text", tono: documento.status.tono.pastel)
                Text("Estado de cuenta \(numero)")
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Insignia(documento.status.etiqueta, tono: documento.status.tono.pastel)
            }
            if let motivo = documento.motivo {
                Label(motivo, systemImage: "exclamationmark.circle")
                    .font(.detalle)
                    .foregroundStyle(Paleta.rojo)
                    .padding(.leading, Medidas.ladoMosaico + 12)
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: Medidas.tactil)
        .separadorDeFila()
        .accessibilityElement(children: .combine)
    }

    private func cargar(silencioso: Bool) async {
        if silencioso { refrescando = true } else { cargando = true }
        defer {
            cargando = false
            refrescando = false
        }
        do {
            envio = try await dependencias.finanzas.envio(id: idEnvio)
            error = nil
        } catch let fallo {
            if Task.isCancelled || fallo is CancellationError { return }
            error = MensajesFinanzas.deError(fallo)
        }
    }
}

#Preview("Detalle de envío") {
    NavigationStack {
        PantallaDetalleEnvioFinanzas(idEnvio: "env-2", recienEnviado: true)
    }
    .conDatosDeMuestra()
}
