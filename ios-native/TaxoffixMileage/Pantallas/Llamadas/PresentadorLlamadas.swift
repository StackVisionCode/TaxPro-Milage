import SwiftUI
import UIKit

/// Presenta la llamada entrante y la llamada en curso por encima de CUALQUIER pantalla (también de una hoja
/// o de otra pantalla completa que esté abierta). La raíz de la app lo engancha una vez:
///
/// ```swift
/// ContenedorPrincipal().presentaLlamadasEntrantes()
/// ```
///
/// - "Rechazar" manda `call.reject`; "Aceptar" contesta con el `ProveedorMedios` (pide el micrófono si hace falta).
/// - Una llamada saliente (desde Llamadas, el chat o Inicio) se ve aquí en cuanto empieza a sonar.
/// - Si la oficina cuelga o la llamada deja de sonar, la pantalla se retira sola (`call.state_changed`).
/// - Con la app cerrada o el iPhone bloqueado suena la pantalla de llamadas de iOS (`TimbreLlamadas`).
///
/// Va en una ventana propia y no en un `fullScreenCover`: SwiftUI no presenta una pantalla completa mientras
/// haya otra presentación abierta, y una llamada no puede esperar a que la persona cierre una hoja.
private struct PresentadorLlamadas: ViewModifier {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.proveedorMedios) private var proveedor
    @State private var ventana = VentanaLlamadas()

    private var visible: Bool { dependencias.llamadas.entrante != nil || proveedor?.enLlamada == true }

    func body(content: Content) -> some View {
        let servicio = dependencias.llamadas
        content
            .onChange(of: visible, initial: true) { _, mostrar in
                if mostrar {
                    ventana.mostrar(
                        CapaLlamadas()
                            .environment(dependencias)
                            .environment(\.proveedorMedios, proveedor)
                            .environment(\.locale, Locale(identifier: "es_US")))
                } else {
                    ventana.ocultar()
                }
            }
            // Cierre de sesión: la raíz desmonta el contenedor y con él la ventana
            .onDisappear { ventana.ocultar() }
            .task {
                await servicio.refrescarAcceso()
                await servicio.cargarPreparador()
                await servicio.refrescarPerdidas()
            }
    }
}

/// Ventana que flota sobre la de la app mientras hay una llamada sonando o en curso.
@MainActor
private final class VentanaLlamadas {
    private var ventana: UIWindow?

    func mostrar(_ contenido: some View) {
        guard ventana == nil else { return }
        let escenas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let escena = escenas.first(where: { $0.activationState == .foregroundActive }) ?? escenas.first else { return }
        // El teclado de la pantalla de abajo taparía los botones de la llamada
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let controlador = UIHostingController(rootView: AnyView(contenido))
        controlador.view.backgroundColor = .clear
        controlador.view.accessibilityViewIsModal = true
        let nueva = UIWindow(windowScene: escena)
        nueva.windowLevel = .normal + 1
        nueva.backgroundColor = .clear
        nueva.rootViewController = controlador
        nueva.alpha = 0
        nueva.isHidden = false
        ventana = nueva
        UIView.animate(withDuration: 0.25) { nueva.alpha = 1 }
        UIAccessibility.post(notification: .screenChanged, argument: controlador.view)
    }

    func ocultar() {
        guard let saliente = ventana else { return }
        ventana = nil
        UIView.animate(withDuration: 0.2, animations: { saliente.alpha = 0 }, completion: { _ in
            saliente.isHidden = true
            saliente.rootViewController = nil
        })
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

/// Contenido de la ventana: la llamada en curso o, si aún no se contestó, la llamada entrante.
private struct CapaLlamadas: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.proveedorMedios) private var proveedor

    @State private var rechazando = false
    @State private var aceptando = false
    @State private var error: String?
    @State private var errorOfreceAjustes = false
    @State private var explicando = false

    private var cliente: PerfilCliente? { dependencias.autenticacion.cliente }
    /// Suena el timbre: hay una llamada entrante sin contestar.
    private var sonando: Bool { dependencias.llamadas.entrante != nil && proveedor?.enLlamada != true && !suenaEniOS }
    /// Ya suena el timbre de iOS: el de la app no se encima.
    private var suenaEniOS: Bool { dependencias.timbre?.idSonando != nil || dependencias.timbre?.contestando == true }

    var body: some View {
        let servicio = dependencias.llamadas
        Group {
            if let proveedor, proveedor.enLlamada {
                VistaLlamadaEnCurso(proveedor: proveedor)
            } else if let llamada = servicio.entrante {
                VistaLlamadaEntrante(llamada: llamada, lineaRol: lineaRol(llamada), rechazando: rechazando, aceptando: aceptando,
                                     error: error, errorOfreceAjustes: errorOfreceAjustes,
                                     alRechazar: { rechazar(llamada) }, alAceptar: { aceptar(llamada) })
                    .overlay(alignment: .topLeading) {
                        // Solo si algo falló: una salida que no deja a la persona atrapada
                        if error != nil {
                            BotonVidrio("Cerrar", simbolo: "xmark", simboloAlFinal: false, sobreAzul: true) { servicio.silenciarEntrante() }
                                .padding(.horizontal, Medidas.margen)
                                .padding(.top, 8)
                        }
                    }
            } else {
                Paleta.llamadaOscuro.ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: sonando, initial: true) { _, suena in
            if suena {
                // Con una reunión en curso el audio es de la reunión: solo vibra
                SonidosLlamada.compartidos.sonarEntrante(soloVibrar: proveedor?.sesion != nil)
            } else {
                SonidosLlamada.compartidos.detener(.entrante)
            }
        }
        .onChange(of: servicio.entrante?.callId) { _, _ in
            error = nil
            errorOfreceAjustes = false
        }
        .onDisappear { SonidosLlamada.compartidos.detener(.entrante) }
        .sheet(isPresented: $explicando) {
            HojaMediosProximamente(
                titulo: "Contesta desde el portal web",
                mensaje: "Las llamadas no están disponibles con los datos de muestra. Con una cuenta real se contestan aquí mismo.",
                enlace: EnlacesPortalWeb.llamadas(cliente: cliente),
                tituloExtra: servicio.entrante == nil ? nil : "Rechazar llamada",
                accionExtra: { if let llamada = servicio.entrante { rechazar(llamada) } })
                .preferredColorScheme(.light)
        }
    }

    private func lineaRol(_ llamada: LlamadaEntrante) -> String? {
        let esPreparador = dependencias.llamadas.preparador?.userId == llamada.callerUserId
        let partes = [esPreparador ? "Tu preparador" : nil, cliente?.tenant.name].compactMap { $0 }.filter { !$0.isEmpty }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    private func rechazar(_ llamada: LlamadaEntrante) {
        guard !rechazando else { return }
        rechazando = true
        error = nil
        errorOfreceAjustes = false
        Task {
            do { try await dependencias.llamadas.rechazar(idLlamada: llamada.callId) }
            catch { self.error = TextosLlamadas.errorAlRechazar(error) }
            rechazando = false
        }
    }

    private func aceptar(_ llamada: LlamadaEntrante) {
        guard let proveedor else {
            explicando = true
            return
        }
        guard !aceptando else { return }
        aceptando = true
        error = nil
        errorOfreceAjustes = false
        Task {
            do {
                try await proveedor.aceptarLlamada(llamada)
            } catch let fallo as ErrorMedios {
                self.error = fallo.errorDescription
                errorOfreceAjustes = true
            } catch {
                self.error = MensajesError.general(error, porDefecto: "No se pudo contestar la llamada.")
            }
            aceptando = false
        }
    }
}

extension View {
    /// Engancha en la raíz la pantalla de llamada entrante y la de llamada en curso.
    /// También carga el acceso, el preparador asignado y las llamadas perdidas para la raíz.
    func presentaLlamadasEntrantes() -> some View { modifier(PresentadorLlamadas()) }
}

// MARK: - Llamar a alguien de la oficina

private struct DestinoLlamada: Identifiable {
    var contacto: ContactoOficina
    var tipo: TipoLlamada
    var id: String { "\(contacto.userId)-\(tipo.rawValue)" }
}

/// Entrada común a "llamar a alguien de mi oficina": pregunta audio o video (según lo que la oficina
/// permite a este cliente) y abre la antesala de la llamada.
private struct LlamadorDeOficina: ViewModifier {
    @Environment(Dependencias.self) private var dependencias
    @Binding var contacto: ContactoOficina?

    @State private var eligiendoTipo: ContactoOficina?
    @State private var destino: DestinoLlamada?

    func body(content: Content) -> some View {
        content
            .onChange(of: contacto) { _, pedido in
                guard let pedido else { return }
                contacto = nil
                let servicio = dependencias.llamadas
                switch (servicio.puedeLlamarAudio, servicio.puedeLlamarVideo) {
                case (true, true): eligiendoTipo = pedido
                case (true, false): destino = DestinoLlamada(contacto: pedido, tipo: .audio)
                case (false, true): destino = DestinoLlamada(contacto: pedido, tipo: .video)
                case (false, false): break
                }
            }
            .confirmationDialog("Llamar a \(eligiendoTipo?.displayName ?? "mi oficina")", isPresented: Binding(
                get: { eligiendoTipo != nil }, set: { if !$0 { eligiendoTipo = nil } }), titleVisibility: .visible) {
                if let elegido = eligiendoTipo {
                    Button("Llamada de audio") { destino = DestinoLlamada(contacto: elegido, tipo: .audio) }
                    Button("Videollamada") { destino = DestinoLlamada(contacto: elegido, tipo: .video) }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .fullScreenCover(item: $destino) { PantallaAntesLlamada(contacto: $0.contacto, tipo: $0.tipo) }
    }
}

extension View {
    /// Punto de entrada a una llamada con alguien de la oficina para cualquier pantalla (Llamadas, Inicio…):
    ///
    /// ```swift
    /// @State private var contactoALlamar: ContactoOficina?
    /// …
    /// Button("Llamar a mi oficina") { contactoALlamar = dependencias.llamadas.preparador }
    /// …
    /// .presentaLlamada(a: $contactoALlamar)
    /// ```
    /// Al poner un contacto pregunta audio o video si el cliente puede las dos, abre la antesala y deja el
    /// enlace otra vez en nil. Quien lo usa comprueba antes `ServicioLlamadas.puedeLlamar`.
    func presentaLlamada(a contacto: Binding<ContactoOficina?>) -> some View {
        modifier(LlamadorDeOficina(contacto: contacto))
    }
}

#Preview("Llamada entrante sobre la app") {
    Text("Contenido de la app")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fondoCielo()
        .presentaLlamadasEntrantes()
        .conDatosDeMuestra()
}
