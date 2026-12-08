import SwiftUI

// Piezas de la zona de cielo del inicio (nodo `Vc5Up` de milage.pen): fondo, barra superior,
// carrusel de tarjetas de vidrio y fila de acciones.

// MARK: - Fondo del héroe

/// Cielo del inicio: degradado #B9D6EE → #DDEAF4 (60 %) → #F4F5F7 con la foto de nubes al 35 %
/// y un fundido final al gris del lienzo. Ocupa todo el alto del héroe.
struct FondoHeroeInicio: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: Paleta.cieloArriba, location: 0),
                    .init(color: Paleta.cieloMedio, location: 0.6),
                    .init(color: Paleta.fondo, location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
            Color.clear
                .overlay(alignment: .top) {
                    Image("sky")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .opacity(0.35)
            // En el diseño el fundido empieza a 280 de 486 pt
            LinearGradient(
                stops: [
                    .init(color: Paleta.fondo.opacity(0), location: 280.0 / 486.0),
                    .init(color: Paleta.fondo, location: 1),
                ],
                startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Barra superior

/// Oficina a la izquierda (mosaico con su inicial + nombre) y, a la derecha, la campana de vidrio y el avatar.
/// Sin nombre de oficina se muestra el logo de Taxoffix: no se inventa un nombre.
struct BarraSuperiorInicio: View {
    let nombreOficina: String?
    let iniciales: String
    let avisosSinLeer: Int
    let alAbrirAvisos: () -> Void
    let alAbrirPerfil: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            marca
            Spacer(minLength: 0)
            HStack(spacing: Medidas.separacionCorta) {
                campana
                avatar
            }
        }
    }

    @ViewBuilder
    private var marca: some View {
        if let nombreOficina, let inicial = nombreOficina.first {
            HStack(spacing: 10) {
                Text(String(inicial).uppercased())
                    .font(.custom("Inter-Bold", fixedSize: 16))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Paleta.primario, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(nombreOficina)
                    .font(.cuerpoFuerte)
                    .foregroundStyle(Paleta.tinta)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Oficina: \(nombreOficina)")
        } else {
            Image("taxoffix-logo")
                .resizable()
                .scaledToFit()
                .frame(height: 22)
                .accessibilityLabel("Taxoffix")
        }
    }

    private var campana: some View {
        Button(action: alAbrirAvisos) {
            Image(systemName: "bell")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Paleta.tinta)
                .frame(width: Medidas.tactil, height: Medidas.tactil)
                .vidrio(Circle(), relleno: 0.75, filo: 0.9)
                .overlay(alignment: .topTrailing) {
                    if avisosSinLeer > 0 {
                        Circle()
                            .fill(Paleta.rojo)
                            .frame(width: 10, height: 10)
                            .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                            .offset(x: -9, y: 9)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel("Notificaciones")
        .accessibilityValue(avisosSinLeer > 0 ? "\(avisosSinLeer) sin leer" : "")
    }

    private var avatar: some View {
        Button(action: alAbrirPerfil) {
            Text(iniciales)
                .font(.custom("Inter-Bold", fixedSize: 14))
                .foregroundStyle(TonoPastel.cielo.tintaMosaico)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: Medidas.tactil, height: Medidas.tactil)
                .background(Paleta.cielo, in: Circle())
                // Aro blanco de 2 pt por fuera del círculo
                .overlay { Circle().stroke(.white, lineWidth: 2).padding(-1) }
                .contentShape(Circle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel("Mi perfil")
    }
}

// MARK: - Carrusel

/// Carrusel paginado de tarjetas de vidrio: la primera a 20 pt del borde y la siguiente asomando por la derecha
/// (algo más pequeña y tenue, como `glass-card-next`). Con una sola tarjeta, ocupa todo el ancho.
struct CarruselInicio<Tarjetas: View>: View {
    /// Ancho de la tarjeta para un ancho de página: 300 en 390 pt cuando hay dos.
    static func anchoTarjeta(pagina: CGFloat, varias: Bool) -> CGFloat {
        max(240, pagina - Medidas.margen * 2 - (varias ? 50 : 0))
    }

    private let tarjetas: Tarjetas

    init(@ViewBuilder tarjetas: () -> Tarjetas) {
        self.tarjetas = tarjetas()
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                tarjetas
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Medidas.margen, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }
}

/// Superficie de la tarjeta del carrusel: 212 pt de alto mínimo, radio 28, blanco al 45 %, filo al 70 %,
/// desenfoque y sombra; con `infinito`, el infinito de marca (48×24, discreto) en la esquina superior derecha.
/// Toda la tarjeta es un botón. Crece con Dynamic Type.
struct TarjetaCarruselInicio<Contenido: View>: View {
    private let ancho: CGFloat
    private let infinito: Bool
    private let etiqueta: String
    private let pista: String
    private let accion: () -> Void
    private let contenido: Contenido

    init(ancho: CGFloat, infinito: Bool, etiqueta: String, pista: String, accion: @escaping () -> Void,
         @ViewBuilder contenido: () -> Contenido) {
        self.ancho = ancho
        self.infinito = infinito
        self.etiqueta = etiqueta
        self.pista = pista
        self.accion = accion
        self.contenido = contenido()
    }

    private var forma: RoundedRectangle {
        RoundedRectangle(cornerRadius: Medidas.radioVidrio, style: .continuous)
    }

    var body: some View {
        Button(action: accion) {
            contenido
                .frame(maxWidth: .infinity, minHeight: 172, maxHeight: .infinity, alignment: .topLeading)
                .padding(Medidas.rellenoVidrio)
                .background(alignment: .topTrailing) {
                    if infinito {
                        // En el diseño: 48×24 en la esquina superior derecha, a la altura de la etiqueta
                        InfinitoDecorativo()
                            .padding(.trailing, Medidas.rellenoVidrio)
                            .padding(.top, Medidas.rellenoVidrio + 6)
                    }
                }
                .clipShape(forma)
                .vidrio(forma, relleno: 0.72, filo: 0.9, sombra: true)
                .contentShape(forma)
        }
        .buttonStyle(EstiloPresionable())
        .frame(width: ancho)
        .scrollTransition(.interactive, axis: .horizontal) { vista, fase in
            let lejos = min(1, abs(fase.value))
            return vista
                .scaleEffect(1 - 0.132 * lejos, anchor: fase.value > 0 ? .leading : .trailing)
                .opacity(1 - 0.2 * lejos)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(etiqueta)
        .accessibilityHint(pista)
    }
}

/// Encabezado de una tarjeta: círculo primario de 32 pt con símbolo blanco + título 14 semibold.
struct EncabezadoTarjetaInicio: View {
    let simbolo: String
    let titulo: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: simbolo)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Paleta.primario, in: Circle())
                .accessibilityHidden(true)
            Text(titulo)
                .font(.pildora)
                .foregroundStyle(Paleta.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Pareja del pie de una tarjeta: etiqueta 11 medium + valor 15 semibold.
struct ParTarjetaInicio: View {
    private let etiqueta: String
    private let valor: String?
    private let cargando: Bool
    private let alFinal: Bool

    init(_ etiqueta: String, valor: String?, cargando: Bool = false, alFinal: Bool = false) {
        self.etiqueta = etiqueta
        self.valor = valor
        self.cargando = cargando
        self.alFinal = alFinal
    }

    var body: some View {
        VStack(alignment: alFinal ? .trailing : .leading, spacing: 2) {
            Text(etiqueta)
                .font(.inter(11, .medio, relativa: .caption2))
                .foregroundStyle(Paleta.sub)
            if cargando {
                Esqueleto(alto: 18, ancho: 64, radio: 6)
            } else {
                Text(valor ?? "—")
                    .font(.inter(15, .seminegrita, relativa: .subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Paleta.tinta)
            }
        }
        .multilineTextAlignment(alFinal ? .trailing : .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Tarjeta "Tus solicitudes"

/// Tarjeta 1 del diseño: "Completas · 3 de 5 · 60 %", barra de avance y el pie con lo pendiente y los mensajes.
struct ContenidoTarjetaSolicitudes: View {
    let progreso: ProgresoSolicitudes
    let cargando: Bool
    /// La bandeja no se pudo cargar y no hay nada que mostrar.
    let conError: Bool
    let pieIzquierdo: (etiqueta: String, valor: String)
    let pieDerecho: (etiqueta: String, valor: String)

    private var porcentaje: Int { Int((progreso.fraccion * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EncabezadoTarjetaInicio(simbolo: "list.clipboard", titulo: "Tus solicitudes")
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Completas")
                    .font(.inter(13, .medio, relativa: .footnote))
                    .foregroundStyle(Paleta.sub)
                if cargando {
                    Esqueleto(alto: 32, ancho: 120, radio: 8)
                } else if conError {
                    Text("Sin datos")
                        .font(.inter(24, .medio, relativa: .title))
                        .tracking(-0.5)
                        .foregroundStyle(Paleta.sub)
                } else if progreso.total == 0 {
                    Text("Sin solicitudes")
                        .font(.inter(24, .medio, relativa: .title))
                        .tracking(-0.5)
                        .foregroundStyle(Paleta.tinta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(progreso.completas) de \(progreso.total)")
                            .estiloCifraGrande()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("\(porcentaje)%")
                            .font(.inter(15, .seminegrita, relativa: .subheadline))
                            .monospacedDigit()
                            .foregroundStyle(Paleta.sub)
                    }
                }
                BarraProgresoInicio(fraccion: cargando || conError ? 0 : progreso.fraccion)
            }
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 12) {
                ParTarjetaInicio(pieIzquierdo.etiqueta, valor: pieIzquierdo.valor, cargando: cargando)
                Spacer(minLength: 0)
                ParTarjetaInicio(pieDerecho.etiqueta, valor: pieDerecho.valor, cargando: cargando, alFinal: true)
            }
        }
    }
}

/// Barra de 6 pt: pista blanca al 60 % y relleno primario, radio 3.
private struct BarraProgresoInicio: View {
    let fraccion: Double

    var body: some View {
        GeometryReader { geometria in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.6))
                Capsule()
                    .fill(Paleta.primario)
                    .frame(width: geometria.size.width * min(1, max(0, fraccion)))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Tarjeta "Millas"

/// Tarjeta de millas del mes con la misma anatomía: rótulo 13 semibold, valor 26 medium y el pie con
/// los recorridos del mes y la deducción del año.
struct ContenidoTarjetaMillas: View {
    let estadisticas: EstadisticasUsuario?
    let deduccionDelMes: Double?
    let cargando: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EncabezadoTarjetaInicio(simbolo: "gauge.with.dots.needle.67percent", titulo: "Millas")
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Millas en \(FormatoInicio.mesCorto())")
                    .font(.inter(13, .seminegrita, relativa: .footnote))
                    .foregroundStyle(Paleta.sub)
                if cargando {
                    Esqueleto(alto: 30, ancho: 130, radio: 8)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(estadisticas.map { FormatoInicio.millas($0.milesThisMonth, decimales: 1) } ?? "—")
                            .font(.inter(26, .medio, relativa: .title))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(Paleta.tinta)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(deduccionDelMes.map(FormatoInicio.moneda) ?? "Sin estimación")
                            .font(.inter(15, .seminegrita, relativa: .subheadline))
                            .monospacedDigit()
                            .foregroundStyle(Paleta.sub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 12) {
                ParTarjetaInicio("Recorridos del mes", valor: estadisticas.map { String($0.tripsThisMonth) }, cargando: cargando)
                Spacer(minLength: 0)
                ParTarjetaInicio("Deducción del año",
                                 valor: estadisticas == nil ? nil : (estadisticas?.totalDeductionAmount.map(FormatoInicio.moneda) ?? "Sin estimación"),
                                 cargando: cargando, alFinal: true)
            }
        }
    }
}

// MARK: - Fila de acciones

/// Píldora blanca al 70 % de 40 pt con filo blanco: "Solicitudes ↗".
struct PildoraInicio: View {
    let titulo: String
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                Text(titulo)
                    .font(.pildora)
                    .lineLimit(1)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Paleta.tinta)
            .padding(.horizontal, 14)
            .frame(minHeight: Medidas.altoChip)
            .background(Color.white.opacity(0.7), in: Capsule())
            .overlay { Capsule().strokeBorder(.white, lineWidth: 1) }
            .frame(minHeight: Medidas.tactil)
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
    }
}

/// Píldora redonda de 40 pt con los tres puntos verticales (objetivo táctil de 44 pt).
struct PildoraMasInicio: View {
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .rotationEffect(.degrees(90))
                .foregroundStyle(Paleta.tinta)
                .frame(width: Medidas.altoChip, height: Medidas.altoChip)
                .background(Color.white.opacity(0.7), in: Circle())
                .overlay { Circle().strokeBorder(.white, lineWidth: 1) }
                .frame(width: Medidas.tactil, height: Medidas.tactil)
                .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .accessibilityLabel("Más secciones")
    }
}
