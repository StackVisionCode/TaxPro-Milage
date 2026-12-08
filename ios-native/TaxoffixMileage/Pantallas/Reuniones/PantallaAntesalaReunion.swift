import SwiftUI

/// Antesala de una reunión (diseño "Reunión — Sala de espera"): pantalla oscura con la cámara propia en un
/// recuadro redondeado ("Tú · nombre"), "¿Listo para unirte?", la línea de la reunión, los interruptores
/// redondos y la píldora "Unirse ahora".
///
/// Antes de enseñar el botón comprueba la reunión sin unirse (existe, ya terminó, pide código de acceso…) y
/// mira su transporte ANTES de pedir cámara o micrófono:
/// - Reunión en malla (`strategy == "Mesh"`): "Unirse ahora" entra de verdad con el `ProveedorMedios` y la
///   antesala da paso a la sala (`VistaSalaReunion`), con sala de espera y código de acceso si la reunión los pide.
/// - Reunión grande (`strategy == "Sfu"`, mediasoup): no hay cliente nativo, así que "Unirse ahora" abre la
///   sala web dentro de la app (`SalaReunionWeb`, la misma sala de la app de Android). Si el transporte solo
///   se conoce al entrar (por código o por invitación), el proveedor sale enseguida y se abre esa misma sala.
/// - Sin proveedor (datos de muestra) se explica que ahí no hay reuniones en vivo.
///
/// Otros módulos la abren con `.presentaAntesalaReunion($destino)`.
struct PantallaAntesalaReunion: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.proveedorMedios) private var proveedor
    @Environment(\.dismiss) private var cerrar

    let destino: DestinoReunion

    @State private var camara = ModeloCamaraLocal()
    @State private var comprobacion: ComprobacionReunion?
    @State private var microfono = true
    /// Sonido por el altavoz (true) o por el auricular al entrar.
    @State private var altavoz = true
    @State private var explicando = false
    @State private var uniendose = false
    @State private var error: String?
    /// Resultado del último intento de unión (solo con proveedor).
    @State private var resultado: ResultadoUnionReunion?
    @State private var pidiendoCodigo = false
    @State private var codigoAcceso = ""
    /// La reunión usa el transporte SFU (lo dijo la lista o el intento de unión): va por la sala web.
    @State private var noCompatible = false
    /// Sala web abierta (reuniones SFU).
    @State private var salaWeb: EntradaReunionWeb?

    private var cliente: PerfilCliente? { dependencias.autenticacion.cliente }

    var body: some View {
        Group {
            if let proveedor, proveedor.sesion?.clase == .reunion {
                VistaSalaReunion(proveedor: proveedor)
            } else {
                antesala
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $explicando) {
            HojaMediosProximamente(titulo: "Reuniones en iPhone",
                                   mensaje: mensajeExplicacion,
                                   enlace: EnlacesPortalWeb.reunion(destino, cliente: cliente),
                                   tituloEnlace: "Unirme desde el portal web")
                .preferredColorScheme(.light)
        }
        .fullScreenCover(item: $salaWeb) { entrada in
            SalaReunionWeb(entrada: entrada) { fallo in
                salaWeb = nil
                if let fallo {
                    // No pudo entrar: se queda en la antesala con el motivo
                    error = fallo
                    codigoAcceso = ""
                    Task { await camara.encender() }
                } else {
                    cerrar()
                }
            }
        }
        .alert("Código de acceso", isPresented: $pidiendoCodigo) {
            SecureField("Código de acceso", text: $codigoAcceso)
            Button("Unirse") { unirse() }
            Button("Cancelar", role: .cancel) { codigoAcceso = "" }
        } message: {
            Text(resultado == .requiereCodigoAcceso(incorrecto: true) ? "El código es incorrecto. Inténtalo de nuevo."
                : "Esta reunión pide un código de acceso. Te lo dio tu oficina con la invitación.")
        }
        .task {
            let resultado = await dependencias.reuniones.comprobar(destino)
            comprobacion = resultado
            if resultado.reunion?.strategy == "Sfu" { noCompatible = true }
            if resultado.sePuedeEntrar { await camara.encender() }
        }
        .onDisappear { camara.apagar() }
        .onChange(of: proveedor?.sesion?.clase == .reunion) { estaba, sigue in
            // Salió de la sala (o la reunión terminó): se cierra la antesala
            if estaba, !sigue { cerrar() }
        }
    }

    private var mensajeExplicacion: String {
        var texto = proveedor == nil
            ? "Las reuniones en vivo no están disponibles con los datos de muestra. Con una cuenta real se entra desde aquí."
            : "Esta reunión es para un grupo grande y todavía no se puede abrir desde el iPhone. Únete desde el portal web."
        if comprobacion?.requiereCodigoAcceso == true { texto += " Ten a mano el código de acceso que te dio tu oficina." }
        return texto
    }

    // MARK: - Antesala

    private var antesala: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                BotonVidrio(simbolo: "xmark", etiqueta: "Cerrar", sobreAzul: true) { cerrar() }
                Spacer()
            }
            RecuadroCamaraPropia(camara: camara, nombre: cliente?.nombreCompleto ?? "Tú")
                .padding(.top, 16)
            if let proveedor, !proveedor.camaraDisponible, !noCompatible {
                Label("Este dispositivo no tiene cámara: entrarás solo con audio.", systemImage: "video.slash")
                    .font(.detalle)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 10)
            }
            pie
        }
        .padding(.horizontal, Medidas.margen)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paleta.llamadaOscuro.ignoresSafeArea())
    }

    @ViewBuilder private var pie: some View {
        if let comprobacion {
            let bloqueo = comprobacion.mensajeBloqueo ?? mensajeResultado
            VStack(alignment: .leading, spacing: 6) {
                Text(bloqueo != nil ? "No se puede entrar"
                    : resultado == .esperandoAnfitrion ? "Esperando al anfitrión…" : "¿Listo para unirte?")
                    .font(.inter(24, .seminegrita, relativa: .title))
                    .tracking(-0.5)
                    .foregroundStyle(.white)
                Text(bloqueo ?? linea(comprobacion))
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 20)
            if let error { Aviso(error).padding(.top, 14) }
            HStack(spacing: 12) {
                if bloqueo == nil {
                    interruptor(activo: microfono, simbolo: microfono ? "mic.fill" : "mic.slash.fill",
                                etiqueta: microfono ? "Entrar con el micrófono apagado" : "Entrar con el micrófono encendido") {
                        microfono.toggle()
                    }
                    interruptor(activo: altavoz, simbolo: altavoz ? "speaker.wave.2.fill" : "speaker.slash.fill",
                                etiqueta: altavoz ? "Entrar con el sonido por el auricular" : "Entrar con el sonido por el altavoz") {
                        altavoz.toggle()
                    }
                    interruptor(activo: camara.estado == .activa, simbolo: camara.estado == .activa ? "video.fill" : "video.slash.fill",
                                etiqueta: camara.estado == .activa ? "Apagar la cámara" : "Encender la cámara") {
                        Task { await camara.alternar() }
                    }
                    BotonPrimario("Unirse ahora", cargando: uniendose) { unirse() }
                        .disabled(resultado == .esperandoAnfitrion)
                } else {
                    BotonPrimario("Volver", variante: .sobreAzul) { cerrar() }
                }
            }
            .padding(.top, 20)
        } else {
            HStack(spacing: 12) {
                CargadorInfinito(tamano: 32, claro: true, etiqueta: "Comprobando la reunión")
                Text("Comprobando la reunión…")
                    .font(.cuerpo)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, minHeight: Medidas.altoBoton, alignment: .leading)
            .padding(.top, 20)
        }
    }

    /// "Revisión rápida de tu W-2 · 2 participantes dentro".
    private func linea(_ c: ComprobacionReunion) -> String {
        var partes = [c.titulo]
        switch c.estado {
        case .enVivo:
            if let n = c.participantes, n > 0 { partes.append(n == 1 ? "1 participante dentro" : "\(n) participantes dentro") }
            else { partes.append("En vivo ahora") }
        case .esperandoInicio:
            partes.append(c.fecha.map { "Empieza \(FormatoComunicaciones.diaYHora($0))" } ?? "Aún no ha empezado")
        default:
            if let anfitrion = c.anfitrion, !anfitrion.isEmpty { partes.append("Con \(anfitrion)") }
        }
        if c.requiereCodigoAcceso { partes.append("Pide código de acceso") }
        return partes.joined(separator: " · ")
    }

    /// Mensaje cuando el intento de unión (con proveedor) no puede seguir.
    private var mensajeResultado: String? {
        switch resultado {
        case .noEncontrada: return TextosReuniones.noEncontrada
        case .terminada: return "Esta reunión ya terminó."
        default: return nil
        }
    }

    private func interruptor(activo: Bool, simbolo: String, etiqueta: String, accion: @escaping () -> Void) -> some View {
        BotonRedondo(simbolo: simbolo, etiqueta: etiqueta, lado: 56, fondo: activo ? .white.opacity(0.16) : .white,
                     color: activo ? .white : Paleta.llamadaOscuro, accion: accion)
    }

    // MARK: - Unirse

    private func unirse() {
        guard let proveedor else {
            explicando = true
            return
        }
        guard let comprobacion, !uniendose else { return }
        if noCompatible {
            abrirSalaWeb(comprobacion)
            return
        }
        uniendose = true
        error = nil
        let camaraEncendida = camara.estado == .activa
        let codigo = codigoAcceso.isEmpty ? nil : codigoAcceso
        Task {
            defer { uniendose = false }
            do {
                // El proveedor toma la cámara: se suelta la vista previa
                camara.apagar()
                let r = try await proveedor.unirseAReunion(destino, titulo: comprobacion.titulo, microfono: microfono,
                                                           camara: camaraEncendida, codigoAcceso: codigo)
                resultado = r
                // La sala entra con el altavoz; si se eligió el auricular, se cambia al entrar
                if r == .dentro || r == .esperandoAnfitrion, !altavoz, proveedor.altavozActivo { proveedor.alternarAltavoz() }
                if case .requiereCodigoAcceso = r {
                    codigoAcceso = ""
                    pidiendoCodigo = true
                }
                if r == .noCompatible {
                    // Lo supo al entrar (por código o invitación): ya salió; sigue por la sala web
                    noCompatible = true
                    abrirSalaWeb(comprobacion, camaraEncendida: camaraEncendida)
                    return
                }
                if r != .dentro, r != .esperandoAnfitrion, camaraEncendida { await camara.encender() }
            } catch {
                self.error = MensajesError.general(error, porDefecto: "No se pudo entrar a la reunión.")
                if camaraEncendida { await camara.encender() }
            }
        }
    }
}

extension PantallaAntesalaReunion {
    /// Reunión SFU: entra por la sala web con lo elegido en la antesala. Si la reunión pide código de
    /// acceso y aún no se escribió, primero se pide.
    fileprivate func abrirSalaWeb(_ comprobacion: ComprobacionReunion, camaraEncendida: Bool? = nil) {
        if comprobacion.requiereCodigoAcceso, codigoAcceso.isEmpty {
            pidiendoCodigo = true
            return
        }
        let conCamara = camaraEncendida ?? (camara.estado == .activa)
        error = nil
        // La sala web toma la cámara: se suelta la vista previa
        camara.apagar()
        salaWeb = EntradaReunionWeb(destino: destino, codigoAcceso: codigoAcceso.isEmpty ? nil : codigoAcceso,
                                    microfono: microfono, camara: conCamara)
    }
}

extension View {
    /// Punto de entrada a una reunión para cualquier módulo (Reuniones, Calendario, Notificaciones):
    /// al poner un destino se abre la antesala a pantalla completa.
    ///
    /// ```swift
    /// @State private var destinoReunion: DestinoReunion?
    /// …
    /// destinoReunion = .id(idDeLaReunion)                    // o .codigo("ABC123XYZ")
    /// destinoReunion = try .deInvitacion(idReunion: id, token: token)   // enlace de invitación
    /// …
    /// .presentaAntesalaReunion($destinoReunion)
    /// ```
    func presentaAntesalaReunion(_ destino: Binding<DestinoReunion?>) -> some View {
        fullScreenCover(item: destino) { PantallaAntesalaReunion(destino: $0) }
    }
}

#Preview("Antesala") {
    PantallaAntesalaReunion(destino: .id("m-vivo")).conDatosDeMuestra()
}

#Preview("Antesala: reunión terminada") {
    PantallaAntesalaReunion(destino: .id("m-p1")).conDatosDeMuestra()
}
