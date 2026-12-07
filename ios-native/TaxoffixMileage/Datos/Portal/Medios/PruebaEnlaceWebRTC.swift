#if DEBUG
import Foundation
import WebRTC

/// Autoprueba del enlace WebRTC SIN servidor: dos `EnlacePar` dentro del mismo proceso, conectados entre sí
/// por una "señalización" en memoria que respeta el orden, como el socket. Comprueba lo que no se puede
/// probar sin una llamada real: el orden de las cuatro líneas de medios, el ajuste de Opus, la negociación
/// (también con colisión de ofertas, como en una reunión en malla), que la conexión llega a establecerse y
/// que la cámara y la pantalla del par se distinguen.
///
/// Solo en Debug. Se lanza con el argumento `-uiPruebaWebRTC YES`; el resultado sale por consola y queda en
/// `tmp/prueba-webrtc.txt` del contenedor de la app.
@MainActor
enum PruebaEnlaceWebRTC {
    static func correr() async {
        var lineas: [String] = []
        // La prueba es de la negociación, no del sonido: con `-uiPruebaWebRTCConAudio YES` además arranca la
        // unidad de audio (micrófono y altavoz). Sin eso el audio queda en manual y apagado, porque en un
        // simulador sin audio en el Mac anfitrión `AudioUnitInitialize` aborta el proceso.
        let conAudio = UserDefaults.standard.bool(forKey: "uiPruebaWebRTCConAudio")
        let audio = RTCAudioSession.sharedInstance()
        if !conAudio {
            audio.useManualAudio = true
            audio.isAudioEnabled = false
        }
        defer {
            audio.useManualAudio = false
            audio.isAudioEnabled = true
        }
        lineas.append(conAudio ? "(con la unidad de audio)" : "(sin arrancar la unidad de audio)")
        AudioDeSesion.preparar(conVideo: false)
        lineas += await escenario("Llamada (oferta solo quien llama)", ofertanLosDos: false)
        lineas += await escenario("Malla (ofertan los dos a la vez: colisión)", ofertanLosDos: true)
        let fallos = lineas.filter { $0.hasPrefix("FALLO") }.count
        lineas.append(fallos == 0 ? "TODO BIEN" : "\(fallos) FALLOS")
        let texto = lineas.joined(separator: "\n")
        print("[PruebaEnlaceWebRTC]\n\(texto)")
        try? texto.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("prueba-webrtc.txt"), atomically: true, encoding: .utf8)
    }

    /// Canal en memoria hacia un enlace: entrega las señales de una en una y en orden.
    private final class Canal {
        let entrada: AsyncStream<(ClaseSenal, ValorJSON)>.Continuation
        private let flujo: AsyncStream<(ClaseSenal, ValorJSON)>
        private var tarea: Task<Void, Never>?

        init() {
            var continuacion: AsyncStream<(ClaseSenal, ValorJSON)>.Continuation!
            flujo = AsyncStream { continuacion = $0 }
            entrada = continuacion
        }

        @MainActor func entregar(a destino: @escaping @MainActor () -> EnlacePar?) {
            let flujo = self.flujo
            tarea = Task { @MainActor in
                for await (clase, datos) in flujo {
                    // Latencia de red: sin ella las dos ofertas no llegarían a cruzarse
                    try? await Task.sleep(for: .milliseconds(40))
                    await destino()?.recibir(clase, datos)
                }
            }
        }

        func cerrar() {
            entrada.finish()
            tarea?.cancel()
        }
    }

    private final class Marcas {
        var conectadoA = false
        var conectadoB = false
        var ofertasDeA: [String] = []
        var ofertasDeB: [String] = []
        var respuestas = 0
        var candidatos = 0
    }

    private static func escenario(_ nombre: String, ofertanLosDos: Bool) async -> [String] {
        var lineas = ["— \(nombre)"]
        func anotar(_ bien: Bool, _ texto: String) { lineas.append("\(bien ? "ok   " : "FALLO") \(texto)") }

        let localesA = MediosLocales(perfil: nil)
        let localesB = MediosLocales(perfil: nil)
        let haciaA = Canal()
        let haciaB = Canal()
        let marcas = Marcas()
        var a: EnlacePar?
        var b: EnlacePar?
        let opus = OpcionesOpus(fec: true, dtx: true, maxKbpsPromedio: 32)

        func anotarSenal(_ clase: ClaseSenal, _ datos: ValorJSON, deA: Bool) {
            switch clase {
            case .offer:
                let sdp = DescripcionSenal(datos)?.sdp ?? ""
                if deA { marcas.ofertasDeA.append(sdp) } else { marcas.ofertasDeB.append(sdp) }
            case .answer: marcas.respuestas += 1
            case .ice: marcas.candidatos += 1
            }
        }

        // A: quien llama (no cede). B: quien recibe (cede); en malla también oferta.
        a = EnlacePar(opciones: .init(servidores: [], cedo: { false }, puedeOfertar: { true }, opus: opus,
                                      senal: { clase, datos in
                                          anotarSenal(clase, datos, deA: true)
                                          haciaB.entrada.yield((clase, datos))
                                      },
                                      alConectar: { marcas.conectadoA = true }), locales: localesA)
        b = EnlacePar(opciones: .init(servidores: [], cedo: { true }, puedeOfertar: { ofertanLosDos }, opus: opus,
                                      senal: { clase, datos in
                                          anotarSenal(clase, datos, deA: false)
                                          haciaA.entrada.yield((clase, datos))
                                      },
                                      alConectar: { marcas.conectadoB = true }), locales: localesB)
        anotar(a != nil && b != nil, "se crean las dos conexiones")
        haciaA.entregar { a }
        haciaB.entregar { b }

        // Hasta 20 s para conectar
        for _ in 0..<200 where !(marcas.conectadoA && marcas.conectadoB) { try? await Task.sleep(for: .milliseconds(100)) }
        anotar(marcas.conectadoA && marcas.conectadoB, "los dos lados conectan (A: \(marcas.conectadoA), B: \(marcas.conectadoB))")
        // Margen para que termine cualquier renegociación en curso
        try? await Task.sleep(for: .seconds(1))

        let primera = marcas.ofertasDeA.first ?? ""
        let medios = primera.components(separatedBy: "\r\n").filter { $0.hasPrefix("m=") }.map { String($0.dropFirst(2).prefix(5)) }
        anotar(medios == ["audio", "video", "video", "audio"], "la oferta lleva micrófono, cámara, pantalla y audio de pantalla en ese orden (\(medios))")
        anotar(primera.contains("usedtx=1") && primera.contains("useinbandfec=1") && primera.contains("maxaveragebitrate=32000"),
               "la oferta que se manda lleva el ajuste de Opus")
        anotar(marcas.respuestas >= 1 && marcas.candidatos >= 2, "hubo respuesta y candidatos ICE (respuestas: \(marcas.respuestas), candidatos: \(marcas.candidatos))")
        if ofertanLosDos {
            anotar(!marcas.ofertasDeB.isEmpty, "los dos lados ofertaron (A: \(marcas.ofertasDeA.count), B: \(marcas.ofertasDeB.count)): hubo colisión y se resolvió")
        } else {
            anotar(marcas.ofertasDeB.isEmpty, "quien recibe la llamada no oferta")
        }
        for (letra, enlace) in [("A", a), ("B", b)] {
            let camara = enlace?.videoCamara?.trackId
            let pantalla = enlace?.videoPantalla?.trackId
            anotar(camara != nil && pantalla != nil && camara != pantalla, "\(letra) distingue la cámara y la pantalla del par")
            anotar(enlace?.estado == .bien && enlace?.conectado == true && enlace?.muerto == false, "\(letra) queda con el enlace en buen estado")
        }
        // B debe recibir la cámara de A por la línea donde A manda su cámara (msid "medios") y la pantalla por la
        // de su pantalla (msid "pantalla"). Los ids de pista no sirven para comprobarlo: el receptor los genera.
        var midPorFlujo: [String: String] = [:]
        for seccion in primera.components(separatedBy: "\r\nm=").dropFirst() where seccion.hasPrefix("video") {
            let renglones = seccion.components(separatedBy: "\r\n")
            guard let mid = renglones.first(where: { $0.hasPrefix("a=mid:") })?.dropFirst(6),
                  let msid = renglones.first(where: { $0.hasPrefix("a=msid:") })?.dropFirst(7) else { continue }
            midPorFlujo[String(msid.prefix { $0 != " " })] = String(mid)
        }
        anotar(midPorFlujo["medios"] != nil && b?.midCamara == midPorFlujo["medios"],
               "la cámara que ve B llega por la línea de la cámara de A (mid \(b?.midCamara ?? "nil"), esperado \(midPorFlujo["medios"] ?? "nil"))")
        anotar(midPorFlujo["pantalla"] != nil && b?.midPantalla == midPorFlujo["pantalla"],
               "la pantalla que ve B llega por la línea de la pantalla de A (mid \(b?.midPantalla ?? "nil"), esperado \(midPorFlujo["pantalla"] ?? "nil"))")

        // Reinicio ICE pedido por A: debe renegociar sin perder la conexión
        let ofertasAntes = marcas.ofertasDeA.count
        a?.reiniciarICE()
        try? await Task.sleep(for: .seconds(3))
        anotar(marcas.ofertasDeA.count > ofertasAntes, "el reinicio ICE manda una oferta nueva")
        anotar(a?.conectado == true && b?.conectado == true, "tras el reinicio ICE los dos siguen conectados")

        a?.cerrar()
        b?.cerrar()
        haciaA.cerrar()
        haciaB.cerrar()
        localesA.soltar()
        localesB.soltar()
        anotar(a?.muerto == true && b?.muerto == true, "al cerrar, los enlaces quedan cerrados")
        return lineas
    }
}
#endif
