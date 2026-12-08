import SwiftUI

/// "Enviar documentos" (`send-documents-dialog.component.ts`) en tres pasos:
/// 1) agregar archivos (cámara, fotos o Archivos), 2) para qué son (una solicitud abierta u "Otra cosa":
/// Documentos › año actual), 3) envío en secuencia con progreso real por archivo.
/// Sin solicitudes abiertas se salta el paso 2.
struct HojaEnviarDocumentos: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    private enum Fase: Equatable {
        case enCola, subiendo, escaneando, enviado, bloqueado, revision, fallido, rechazado

        var terminada: Bool { [.enviado, .bloqueado, .revision, .fallido, .rechazado].contains(self) }
    }

    private struct Elemento: Identifiable, Equatable {
        var archivo: ArchivoLocalPortal
        var fase = Fase.enCola
        var porcentaje = 0
        var error: String?
        /// Bloqueado por la política de contenido (no por el antivirus).
        var porPolitica = false
        var id: UUID { archivo.id }
    }

    private let preseleccion: String?

    @State private var paso = 1
    @State private var cola: [Elemento] = []
    @State private var rechazados: [String] = []
    @State private var destino = DestinoEnvioDocumentos.general
    @State private var enviando = false
    @State private var politica: PoliticaSubidaDocumentos?
    @State private var preseleccionAplicada = false

    /// - Parameter solicitud: id de la solicitud preseleccionada (desde "Para: …" o desde Solicitudes).
    init(solicitud: String? = nil) {
        preseleccion = solicitud
    }

    private var servicio: any ServicioDocumentos { dependencias.documentos }
    private var abiertas: [SolicitudVinculadaDocumentos] { servicio.solicitudesAbiertas }
    private var puedeVincular: Bool { !abiertas.isEmpty }
    private var anio: Int { Calendar.current.component(.year, from: .now) }
    private var todoTerminado: Bool { !cola.isEmpty && cola.allSatisfy(\.fase.terminada) }

    private var solicitudDestino: SolicitudVinculadaDocumentos? {
        guard case .solicitud(let id) = destino else { return nil }
        return abiertas.first { $0.id == id } ?? servicio.solicitudes.first { $0.id == id }
    }

    private var titulo: String {
        switch paso {
        case 1: return "Enviar documentos"
        case 2: return "¿Para qué son?"
        default: return "Enviando a \(servicio.nombreOficina)"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            encabezado
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch paso {
                    case 1: pasoArchivos
                    case 2: pasoDestino
                    default: pasoEnvio
                    }
                }
                .padding(Medidas.margen)
            }
            pie
        }
        .background(Paleta.tarjeta)
        .presentationDragIndicator(.visible)
        // Mientras se envía la hoja no se cierra: así los resultados (bloqueado, reintentar) no se pierden de vista.
        .interactiveDismissDisabled(enviando)
        .task {
            politica = await servicio.politicaSubida()
            if !preseleccionAplicada {
                preseleccionAplicada = true
                if let preseleccion, abiertas.contains(where: { $0.id == preseleccion }) { destino = .solicitud(id: preseleccion) }
            }
        }
    }

    // MARK: - Encabezado con pasos

    private var encabezado: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(titulo)
                    .estiloTituloHoja()
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { cerrar() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Paleta.tinta)
                        .frame(width: Medidas.tactil, height: Medidas.tactil)
                }
                .accessibilityLabel("Cerrar")
                .disabled(enviando)
            }
            HStack(spacing: 14) {
                marcaDePaso(1, "Agregar archivos")
                if puedeVincular { marcaDePaso(2, "Elegir destino") }
                marcaDePaso(3, "Enviado")
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Paleta.linea).frame(height: 1) }
    }

    private func marcaDePaso(_ numero: Int, _ nombre: String) -> some View {
        let hecho = paso > numero, actual = paso == numero
        return HStack(spacing: 6) {
            ZStack {
                Circle().fill(hecho ? Paleta.menta : actual ? Paleta.primario : Paleta.azulNeutro)
                if hecho {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Paleta.mentaTinta)
                } else {
                    Text("\(numero == 3 && !puedeVincular ? 2 : numero)")
                        .font(.inter(11, .seminegrita, relativa: .caption2))
                        .foregroundStyle(actual ? Color.white : Paleta.apagado)
                }
            }
            .frame(width: 20, height: 20)
            Text(nombre)
                .font(.etiqueta)
                .foregroundStyle(actual ? Paleta.tinta : Paleta.apagado)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Paso \(nombre)")
        .accessibilityValue(hecho ? "Completado" : actual ? "Actual" : "Pendiente")
    }

    // MARK: - 1 · Agregar archivos

    @ViewBuilder
    private var pasoArchivos: some View {
        MenuElegirArchivosPortal(alElegir: agregar) {
            VStack(spacing: 8) {
                Mosaico(simbolo: "arrow.up", tono: .cielo)
                Text("Tomar una foto o elegir archivos")
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                Text(politica?.pista ?? "PDF, imágenes, archivos de Office, CSV, ZIP")
                    .font(.detalle)
                    .foregroundStyle(Paleta.sub)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 16)
            .background(Paleta.cielo.opacity(0.5), in: RoundedRectangle(cornerRadius: Medidas.radioCampo, style: .continuous))
        }

        if !rechazados.isEmpty {
            Aviso(rechazados.joined(separator: "\n"))
        }

        if !cola.isEmpty {
            ListaTarjeta(enTarjeta: false) {
                ForEach(cola) { elemento in
                    HStack(spacing: 12) {
                        Mosaico(simbolo: LogicaDocumentos.categoria(elemento.archivo.nombre).simbolo, tono: .neutro, forma: .circular)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(elemento.archivo.nombre).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta).lineLimit(2)
                            Text(LogicaDocumentos.formatoBytes(elemento.archivo.tamano)).font(.detalle).foregroundStyle(Paleta.apagado)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button { cola.removeAll { $0.id == elemento.id } } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Paleta.apagado)
                                .frame(width: Medidas.tactil, height: Medidas.tactil)
                        }
                        .accessibilityLabel("Quitar \(elemento.archivo.nombre)")
                    }
                    .padding(.vertical, 8)
                    .separadorDeFila()
                }
            }
        }
    }

    private func agregar(_ archivos: [ArchivoLocalPortal]) {
        var motivos: [String] = []
        var aceptados: [Elemento] = []
        for archivo in archivos {
            // Sin política solo se mira que no esté vacío: el servidor valida el resto.
            if archivo.tamano == 0 {
                motivos.append(MensajesDocumentos.archivoVacio(archivo.nombre))
            } else if let motivo = politica?.rechazo(de: archivo) {
                motivos.append(motivo)
            } else {
                aceptados.append(Elemento(archivo: archivo))
            }
        }
        rechazados = motivos
        cola += aceptados
    }

    // MARK: - 2 · ¿Para qué son?

    @ViewBuilder
    private var pasoDestino: some View {
        Text("Vincúlalos a una solicitud para que tu oficina sepa qué son.")
            .font(.detalleFuerte)
            .foregroundStyle(Paleta.sub)

        VStack(spacing: Medidas.separacionCorta) {
            ForEach(abiertas) { solicitud in
                opcion(.solicitud(id: solicitud.id), titulo: solicitud.title, detalle: detalle(solicitud),
                       color: solicitud.status == "Submitted" ? Paleta.primario : Paleta.mantequillaTinta)
            }
            opcion(.general, titulo: "Otra cosa", detalle: "Se guarda en Documentos › \(anio)", color: Paleta.apagado)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("¿Para qué son?")

        Text("Las solicitudes aceptadas, no aceptadas o canceladas están cerradas y no pueden recibir archivos.")
            .font(.detalle)
            .foregroundStyle(Paleta.apagado)
    }

    private func detalle(_ solicitud: SolicitudVinculadaDocumentos) -> String {
        let estado = solicitud.status == "Submitted" ? "En revisión · puedes agregar otro archivo" : "Esperando tu archivo"
        // La fecha civil (`dueOn`) gana al instante, como en el portal.
        guard let vence = solicitud.dueOn.flatMap(FechasAPI.fecha) ?? solicitud.dueAtUtc else { return estado }
        return "\(estado) · vence \(FormatoDocumentos.corta(vence))"
    }

    private func opcion(_ valor: DestinoEnvioDocumentos, titulo: String, detalle: String, color: Color) -> some View {
        let elegida = destino == valor
        return Button { destino = valor } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: elegida ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(elegida ? Paleta.primario : Paleta.flecha)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta)
                    Text(detalle).font(.detalle).foregroundStyle(color)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(minHeight: Medidas.tactil)
            .background(elegida ? Paleta.primarioSuave : Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Medidas.radioAviso, style: .continuous)
                    .strokeBorder(elegida ? Paleta.primario : Paleta.linea, lineWidth: 1)
            }
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }

    // MARK: - 3 · Envío

    @ViewBuilder
    private var pasoEnvio: some View {
        ListaTarjeta(enTarjeta: false) {
            ForEach(cola) { elemento in
                HStack(alignment: .top, spacing: 12) {
                    Mosaico(simbolo: LogicaDocumentos.categoria(elemento.archivo.nombre).simbolo, tono: .neutro, forma: .circular)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(elemento.archivo.nombre).font(.cuerpoFuerte).foregroundStyle(Paleta.tinta).lineLimit(2)
                        ProgressView(value: [.fallido, .rechazado].contains(elemento.fase) ? 1 : Double(elemento.porcentaje) / 100)
                            .tint(color(elemento.fase, barra: true))
                            .accessibilityHidden(true)
                        Text(texto(elemento))
                            .font(.detalle)
                            .foregroundStyle(color(elemento.fase, barra: false))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    final(elemento)
                }
                .padding(.vertical, 10)
                .separadorDeFila()
                .accessibilityElement(children: .combine)
            }
        }

        if todoTerminado, cola.contains(where: { $0.fase == .enviado || $0.fase == .revision }) {
            Aviso(solicitudDestino != nil ? "Tu oficina recibirá un aviso." : "Tus archivos están guardados en Documentos.",
                  tipo: .info, simbolo: "checkmark.circle")
        }
    }

    @ViewBuilder
    private func final(_ elemento: Elemento) -> some View {
        switch elemento.fase {
        case .enviado: Image(systemName: "checkmark.circle.fill").foregroundStyle(Paleta.verde).accessibilityHidden(true)
        case .bloqueado, .rechazado: Image(systemName: "xmark.circle.fill").foregroundStyle(Paleta.rojo).accessibilityHidden(true)
        case .revision: Image(systemName: "hourglass").foregroundStyle(Paleta.mantequillaTinta).accessibilityHidden(true)
        case .escaneando, .subiendo: ProgressView().controlSize(.small)
        case .fallido:
            Button("Reintentar") { Task { await reintentar(elemento.id) } }
                .font(.pildora)
                .foregroundStyle(Paleta.primario)
                .frame(minHeight: Medidas.tactil)
                .disabled(enviando)
        case .enCola: EmptyView()
        }
    }

    private func color(_ fase: Fase, barra: Bool) -> Color {
        switch fase {
        case .enviado: return barra ? Paleta.verdeVivo : Paleta.verde
        case .bloqueado, .fallido, .rechazado: return Paleta.rojo
        case .revision: return barra ? Paleta.primario : Paleta.mantequillaTinta
        case .escaneando, .subiendo: return Paleta.primario
        case .enCola: return barra ? Paleta.primario : Paleta.apagado
        }
    }

    private func texto(_ elemento: Elemento) -> String {
        switch elemento.fase {
        case .enCola: return "En espera…"
        case .subiendo: return "Subiendo \(elemento.porcentaje) %"
        case .escaneando: return "Buscando virus…"
        case .enviado:
            return solicitudDestino.map { "Enviado · agregado a \($0.title)" } ?? "Enviado · guardado en Documentos › \(anio)"
        case .bloqueado:
            return elemento.porPolitica ? "Bloqueado: este archivo va contra nuestra política de contenido" : "Bloqueado por el análisis de seguridad"
        case .revision: return "En revisión · estará disponible cuando se apruebe"
        case .fallido, .rechazado: return elemento.error ?? "No pudimos enviar este archivo."
        }
    }

    // MARK: - Pie

    private var pie: some View {
        HStack(spacing: Medidas.separacionCorta) {
            switch paso {
            case 1:
                BotonPrimario(puedeVincular ? "Continuar" : "Enviar \(FormatoDocumentos.archivos(cola.count))") {
                    if puedeVincular { paso = 2 } else { Task { await enviar() } }
                }
                .disabled(cola.isEmpty)
            case 2:
                BotonPrimario("Atrás", variante: .suave) { paso = 1 }
                BotonPrimario("Enviar \(FormatoDocumentos.archivos(cola.count))") { Task { await enviar() } }
            default:
                BotonPrimario(todoTerminado ? "Listo" : "Enviando…", cargando: enviando) { cerrar() }
                    .disabled(enviando)
            }
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Paleta.linea).frame(height: 1) }
    }

    // MARK: - Envío en secuencia

    private func enviar() async {
        guard !enviando, !cola.isEmpty else { return }
        paso = 3
        enviando = true
        for elemento in cola where elemento.fase == .enCola || elemento.fase == .fallido {
            await enviarUno(elemento.id)
        }
        enviando = false
    }

    private func reintentar(_ id: UUID) async {
        guard !enviando else { return }
        enviando = true
        await enviarUno(id)
        enviando = false
    }

    private func actualizar(_ id: UUID, _ cambio: (inout Elemento) -> Void) {
        guard let indice = cola.firstIndex(where: { $0.id == id }) else { return }
        cambio(&cola[indice])
    }

    private func enviarUno(_ id: UUID) async {
        guard let elemento = cola.first(where: { $0.id == id }) else { return }
        actualizar(id) { $0.fase = .subiendo; $0.porcentaje = 0; $0.error = nil }
        do {
            let resultado = try await servicio.enviar(elemento.archivo, destino: destino) { avance in
                actualizar(id) {
                    $0.porcentaje = avance.porcentaje
                    switch avance.fase {
                    case .subiendo: $0.fase = .subiendo
                    case .escaneando: $0.fase = .escaneando
                    case .enviado, .bloqueado, .fallido: break   // el resultado final lo decide el estado del archivo
                    }
                }
            }
            actualizar(id) {
                $0.porcentaje = 100
                if resultado.status == "PendingReview" {
                    $0.fase = .revision
                } else {
                    $0.fase = resultado.estaBloqueado ? .bloqueado : .enviado
                    $0.porPolitica = resultado.status == "BlockedByPolicy"
                }
            }
        } catch {
            if let rechazo = MensajesDocumentos.rechazoDefinitivo(error, nombre: elemento.archivo.nombre) {
                actualizar(id) { $0.fase = .rechazado; $0.error = rechazo }
            } else {
                actualizar(id) { $0.fase = .fallido; $0.error = MensajesDocumentos.limiteO(error, porDefecto: MensajesDocumentos.envioFallido) }
            }
        }
    }
}

#Preview("Enviar documentos") {
    Color.clear
        .sheet(isPresented: .constant(true)) { HojaEnviarDocumentos() }
        .conDatosDeMuestra()
}
