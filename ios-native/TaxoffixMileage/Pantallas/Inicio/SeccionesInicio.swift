import SwiftUI

// Piezas de la hoja blanca del inicio: "Siguiente paso", las dos tarjetas pastel, "Tu oficina",
// el aviso de tracking activo y la fila de recorrido reciente.

// MARK: - Siguiente paso

/// Bloque "Siguiente paso": título con la insignia de vencimiento, la fila del paso y el botón de la acción.
/// Sin paso pendiente muestra "Estás al día" en lugar de desaparecer.
struct SeccionSiguientePaso: View {
    let estado: EstadoCargaSolicitudes
    let paso: PasoSiguienteSolicitudes?
    let vencimiento: VencimientoSolicitud?
    /// La cuenta puede subir archivos (`subidaDisponible`).
    let puedeSubir: Bool
    /// Subida en curso hacia la solicitud del paso.
    let subida: SubidaSolicitud?
    let alActuar: (PasoSiguienteSolicitudes) -> Void
    let alVerSolicitudes: () -> Void
    let alReintentar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text("Siguiente paso")
                    .estiloTituloHoja()
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                insignia
            }
            if let paso {
                fila(paso)
                boton(paso)
            } else if estado == .cargando {
                Esqueleto(alto: 68, radio: 16)
                Esqueleto(alto: Medidas.altoBotonPequeno, radio: Medidas.altoBotonPequeno / 2)
            } else if estado == .error {
                Aviso("No se pudieron cargar tus solicitudes.")
                BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno, accion: alReintentar)
            } else {
                FilaPasoInicio(simbolo: "checkmark", titulo: "Estás al día",
                               meta: "No tienes solicitudes pendientes de tu oficina")
                BotonPrimario("Ver solicitudes", simbolo: "list.clipboard", variante: .suave, tamano: .pequeno,
                              accion: alVerSolicitudes)
            }
        }
    }

    @ViewBuilder
    private var insignia: some View {
        if let paso {
            if let vencimiento {
                if vencimiento.vencida {
                    Insignia(vencimiento.etiqueta, tono: .rosa)
                } else if vencimiento.dias <= 1 {
                    Insignia(vencimiento.etiqueta, tono: .mantequilla)
                } else {
                    Insignia("Vence \(vencimiento.fecha)", tono: .mantequilla)
                }
            } else if case .rechazada = paso {
                Insignia("No aceptado", tono: .rosa)
            }
        } else if estado == .lista {
            Insignia("Al día", tono: .menta)
        }
    }

    private func vencida(_ motivo: PasoSiguienteSolicitudes.Motivo) -> Bool { motivo == .vencida }

    @ViewBuilder
    private func fila(_ paso: PasoSiguienteSolicitudes) -> some View {
        switch paso {
        case .subir(_, let motivo):
            FilaPasoInicio(simbolo: "arrow.up.doc", titulo: paso.titulo,
                           meta: subida?.etiqueta ?? "Lo pidió tu oficina",
                           accion: puedeSubir ? "Subir" : "Ver",
                           nota: vencida(motivo) ? "Vencida" : "Pendiente")
        case .formulario(let formulario, let motivo):
            FilaPasoInicio(simbolo: "list.bullet.rectangle", titulo: paso.titulo,
                           meta: metaFormulario(formulario),
                           accion: "Abrir",
                           nota: vencida(motivo) ? "Vencido" : (formulario.status == .returned ? "Con cambios" : "Pendiente"))
        case .rechazada:
            FilaPasoInicio(simbolo: "exclamationmark.circle", titulo: paso.titulo,
                           meta: "Tu oficina no lo aceptó", accion: "Ver", nota: "No aceptado")
        }
    }

    private func metaFormulario(_ formulario: ResumenFormulario) -> String {
        if formulario.status == .returned { return "Tu oficina pidió cambios" }
        if formulario.progressPercent > 0 { return "Llevas el \(formulario.progressPercent)% · Lo pidió tu oficina" }
        return "Lo pidió tu oficina"
    }

    @ViewBuilder
    private func boton(_ paso: PasoSiguienteSolicitudes) -> some View {
        switch paso {
        case .subir:
            if puedeSubir {
                BotonPrimario("Tomar foto o elegir archivo", simbolo: "camera", tamano: .pequeno, cargando: subida != nil) {
                    alActuar(paso)
                }
            } else {
                // Sin permiso de subida no se ofrece la cámara: la pantalla de Solicitudes explica por qué
                BotonPrimario("Ver solicitud", simbolo: "list.clipboard", tamano: .pequeno) { alActuar(paso) }
            }
        case .formulario:
            BotonPrimario(paso.tituloAccion, simbolo: "square.and.pencil", tamano: .pequeno) { alActuar(paso) }
        case .rechazada:
            BotonPrimario(paso.tituloAccion, simbolo: "eye", tamano: .pequeno) { alActuar(paso) }
        }
    }
}

/// Fila del paso (como `V2/TripRow` con las sustituciones del diseño): mosaico redondo gris de 44 pt,
/// título 16 medium, detalle 13, y a la derecha la acción en azul con el estado en rojo debajo.
private struct FilaPasoInicio: View {
    let simbolo: String
    let titulo: String
    let meta: String
    var accion: String? = nil
    var nota: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Mosaico(simbolo: simbolo, tono: .neutro, forma: .circular)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.inter(16, .medio, relativa: .body))
                    .foregroundStyle(Paleta.tinta)
                    .fixedSize(horizontal: false, vertical: true)
                Text(meta)
                    .estiloDetalle()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if accion != nil || nota != nil {
                VStack(alignment: .trailing, spacing: 2) {
                    if let accion {
                        Text(accion)
                            .font(.cuerpoFuerte)
                            .foregroundStyle(Paleta.primario)
                    }
                    if let nota {
                        Text(nota)
                            .font(.etiqueta)
                            .foregroundStyle(Paleta.rojo)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tarjetas pastel (bento)

/// Tarjeta pastel de 128 pt de alto mínimo, radio 24 y relleno 16: símbolo arriba a la izquierda, botón redondo
/// opcional arriba a la derecha y, abajo, un valor 22 medium con su rótulo 12 medium al 80 %.
struct TarjetaBentoInicio: View {
    /// Botón redondo de 44 pt en la esquina (el "play" de la tarjeta de millas).
    struct BotonEsquina {
        let simbolo: String
        let etiqueta: String
        let accion: () -> Void
    }

    let tono: TonoPastel
    let simbolo: String
    let valor: String
    let rotulo: String
    var cargando = false
    var esquina: BotonEsquina? = nil
    /// Con acción, toda la tarjeta es un botón (no se combina con `esquina`).
    var pista: String? = nil
    var accion: (() -> Void)? = nil

    private var forma: RoundedRectangle {
        RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous)
    }

    var body: some View {
        if let accion {
            Button(action: accion) { superficie }
                .buttonStyle(EstiloPresionable())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(cargando ? "Cargando" : "\(valor), \(rotulo)")
                .accessibilityHint(pista ?? "")
                .accessibilityAddTraits(.isButton)
        } else {
            superficie
        }
    }

    private var superficie: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: simbolo)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(tono.tintaMosaico)
                    .frame(height: 20)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                if let esquina {
                    Button(action: esquina.accion) {
                        Image(systemName: esquina.simbolo)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: Medidas.tactil, height: Medidas.tactil)
                            .background(tono.tinta, in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(EstiloPresionable())
                    .accessibilityLabel(esquina.etiqueta)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                if cargando {
                    Esqueleto(alto: 24, ancho: 90, radio: 8).opacity(0.6)
                    Esqueleto(alto: 12, ancho: 110, radio: 6).opacity(0.6)
                } else {
                    Text(valor)
                        .font(.inter(22, .medio, relativa: .title2))
                        .tracking(-0.5)
                        .monospacedDigit()
                        .foregroundStyle(tono.tinta)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Text(rotulo)
                        .font(.etiqueta)
                        .foregroundStyle(tono.tintaMosaico.opacity(0.8))
                        .lineLimit(3)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
        .padding(Medidas.rellenoTarjeta)
        .frame(maxWidth: .infinity, minHeight: 128, maxHeight: .infinity, alignment: .topLeading)
        .background(tono.fondo, in: forma)
        .contentShape(forma)
    }
}

// MARK: - Tu oficina

/// Bloque "Tu oficina": avatar de iniciales, nombre y rol · presencia, y los botones redondos de mensaje y llamada.
struct SeccionOficinaInicio: View {
    let nombre: String
    let detalle: String
    let puedeEscribir: Bool
    let puedeLlamar: Bool
    let abriendoChat: Bool
    let alEscribir: () -> Void
    let alLlamar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tu oficina")
                .estiloTituloHoja()
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: 12) {
                Mosaico(iniciales: Mosaico.iniciales(de: nombre), tono: .cielo, forma: .circular)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre)
                        .font(.inter(16, .medio, relativa: .body))
                        .foregroundStyle(Paleta.tinta)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detalle)
                        .estiloDetalle()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if puedeEscribir {
                    boton("message", etiqueta: "Escribir a \(nombre)", fondo: Paleta.azulNeutro, color: Paleta.tinta, accion: alEscribir)
                        .disabled(abriendoChat)
                }
                if puedeLlamar {
                    boton("phone", etiqueta: "Llamar a \(nombre)", fondo: Paleta.primario, color: .white, accion: alLlamar)
                }
            }
            .padding(.vertical, 10)
        }
    }

    private func boton(_ simbolo: String, etiqueta: String, fondo: Color, color: Color, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(color)
                .frame(width: Medidas.tactil, height: Medidas.tactil)
                .background(fondo, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel(etiqueta)
    }
}

// MARK: - Tracking activo

/// Tarjeta gris "Tracking activo" con el tiempo, la velocidad y la distancia del recorrido en curso.
struct TarjetaTrackingActivo: View {
    let estado: EstadoTracking
    let accion: () -> Void

    private var tiempo: String { FormatoInicio.duracion(Double(estado.elapsedTime)) }
    private var velocidad: String { "\(Int(estado.currentSpeed.rounded())) mph" }
    private var distancia: String { FormatoInicio.millas(estado.currentDistance, decimales: 2) }

    var body: some View {
        Button(action: accion) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text("Tracking activo")
                        .font(.inter(17, .seminegrita, relativa: .headline))
                        .tracking(-0.3)
                        .foregroundStyle(Paleta.tinta)
                    Spacer(minLength: 0)
                    if estado.isPaused {
                        Insignia("En pausa", tono: .mantequilla, simbolo: "pause.fill")
                    } else {
                        Insignia("En curso", tono: .menta, simbolo: "circle.fill")
                    }
                }
                HStack(alignment: .top, spacing: Medidas.separacionCorta) {
                    dato("clock", tiempo)
                    dato("speedometer", velocidad)
                    dato("location.north", distancia)
                }
            }
            .padding(Medidas.rellenoTarjeta)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Paleta.azulNeutro, in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tracking activo, \(estado.isPaused ? "en pausa" : "en curso")")
        .accessibilityValue("\(tiempo), \(velocidad), \(distancia)")
        .accessibilityHint("Abre el tracking")
        .accessibilityAddTraits(.isButton)
    }

    private func dato(_ simbolo: String, _ texto: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: simbolo)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Paleta.primario)
            Text(texto)
                .font(.inter(15, .seminegrita, relativa: .subheadline))
                .monospacedDigit()
                .foregroundStyle(Paleta.tinta)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Paleta.tarjeta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Fila de recorrido reciente

/// Fila de un recorrido: mosaico redondo neutro con el símbolo del propósito, fecha · duración,
/// millas a la derecha y debajo la deducción en verde cuando el servidor la calculó.
struct FilaViajeInicio: View {
    let viaje: Viaje
    let accion: () -> Void

    private var nota: String? {
        if viaje.pendiente { return "Pendiente" }
        guard let importe = viaje.estimatedAmount, viaje.currency == nil || viaje.currency == Entorno.App.moneda else { return nil }
        return FormatoInicio.moneda(importe)
    }

    var body: some View {
        FilaLista(
            viaje.purpose.etiqueta,
            subtitulo: "\(FormatoInicio.fecha(viaje.startTime)) · \(FormatoInicio.duracion(viaje.durationSeconds))",
            mosaico: Mosaico(simbolo: viaje.purpose.simbolo, tono: .neutro, forma: .circular),
            valor: FormatoInicio.millas(viaje.distanceMiles, decimales: 2),
            nota: nota,
            tonoNota: viaje.pendiente ? .apagado : .verde,
            accion: accion
        )
        .accessibilityHint("Abre el detalle del recorrido")
    }
}
