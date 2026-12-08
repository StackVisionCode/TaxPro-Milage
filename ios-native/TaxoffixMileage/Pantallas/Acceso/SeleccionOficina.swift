import SwiftUI

/// Segundo paso del acceso: la persona es cliente de varias oficinas (o la suya exige código) y elige con cuál entrar.
/// Va dentro de `LienzoAcceso`.
struct SeleccionOficina: View {
    let oficinas: [OficinaCliente]
    let error: String?
    /// Abre el portal web cuando la oficina tocada lo ofrece; nil si no.
    let alAbrirPortal: (() -> Void)?
    /// `tenantId` de la oficina con la que se está entrando.
    let oficinaEnCurso: String?
    let ocupado: Bool
    let alVolver: () -> Void
    let alElegir: (OficinaCliente) -> Void

    var body: some View {
        HStack(spacing: 14) {
            BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver al inicio de sesión", sobreAzul: true, accion: alVolver)
                .disabled(ocupado)
            LogoAcceso()
        }

        TitularAcceso(titulo: "Selecciona tu oficina",
                      subtitulo: "Elige la oficina con la que deseas iniciar sesión")

        if let error {
            Aviso(error)
                .accessibilityIdentifier("login.error")
            if let alAbrirPortal { BotonPortalAcceso(accion: alAbrirPortal) }
        }

        VStack(spacing: 10) {
            ForEach(oficinas) { oficina in
                FilaOficina(oficina: oficina, cargando: oficinaEnCurso == oficina.tenantId) { alElegir(oficina) }
                    .disabled(ocupado)
            }
        }

        TextoVersion()
    }
}

/// Oficina en una fila blanca: iniciales, nombre, subdominio, nota de MFA y flecha (o el cargador mientras entra).
private struct FilaOficina: View {
    let oficina: OficinaCliente
    let cargando: Bool
    let accion: () -> Void

    @Environment(\.isEnabled) private var habilitada

    private var iniciales: String {
        let letras = Mosaico.iniciales(de: oficina.name)
        return letras.isEmpty ? "?" : letras
    }

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Mosaico(iniciales: iniciales)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(oficina.name)
                        .font(.cuerpoFuerte)
                        .foregroundStyle(Paleta.tinta)
                    if !oficina.subdomain.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 12, weight: .medium))
                                .accessibilityHidden(true)
                            Text(oficina.subdomain)
                                .font(.detalle)
                        }
                        .foregroundStyle(Paleta.apagado)
                    }
                    if oficina.mfaRequired, oficina.seleccionable {
                        Text("Requiere código de autenticación")
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.primario)
                    }
                    if let estado = oficina.estadoVisible {
                        Text(estado)
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.apagado)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if cargando {
                    CargadorInfinito(tamano: 32)
                        .accessibilityHidden(true)
                } else {
                    FlechaFila()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 76)
            .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .shadow(color: Paleta.sombra, radius: 12, x: 0, y: 10)
            // La que está entrando sigue llena; las demás se atenúan
            .opacity(cargando || (habilitada && oficina.seleccionable) ? 1 : 0.7)
        }
        .buttonStyle(EstiloFilaOficina())
        .accessibilityValue(cargando ? "Cargando" : "")
        .accessibilityHint(oficina.seleccionable ? "Inicia sesión con esta oficina" : "Explica por qué no está disponible")
    }
}

/// Se encoge un poco al presionar, sin atenuarse al deshabilitar (la fila decide su opacidad).
private struct EstiloFilaOficina: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
