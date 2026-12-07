import Foundation

/// POST firmado al almacenamiento (paso 2 de la cadena de subida): `multipart/form-data` con los campos
/// que devolvió `POST /storage/files/uploads` y el archivo al final. No lleva el token de la API.
/// A diferencia de `ClienteAPI.subirExterno`, informa el avance real de los bytes enviados.
enum SubidaFirmadaSolicitudes {
    private final class Delegado: NSObject, URLSessionTaskDelegate {
        let alAvanzar: @Sendable (Int) -> Void
        init(alAvanzar: @escaping @Sendable (Int) -> Void) { self.alAvanzar = alAvanzar }

        func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                        totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
            guard totalBytesExpectedToSend > 0 else { return }
            // Como en la web: 99 como máximo hasta que el servidor responde
            alAvanzar(min(99, Int((Double(totalBytesSent) / Double(totalBytesExpectedToSend) * 100).rounded())))
        }
    }

    /// `progreso` recibe 0–99 en el hilo principal.
    @MainActor
    static func enviar(a direccion: String, campos: [String: String], archivo: ArchivoSolicitud,
                       progreso: @escaping @MainActor (Int) -> Void) async throws {
        guard let url = URL(string: direccion) else { throw ErrorApp.mensaje("La dirección de subida no es válida.") }
        let limite = "Limite-\(UUID().uuidString)"
        var cuerpo = Data()
        func agregar(_ texto: String) { cuerpo.append(Data(texto.utf8)) }
        for (nombre, valor) in campos.sorted(by: { $0.key < $1.key }) {
            agregar("--\(limite)\r\nContent-Disposition: form-data; name=\"\(nombre)\"\r\n\r\n\(valor)\r\n")
        }
        let nombreSeguro = archivo.nombre.replacingOccurrences(of: "\"", with: "'")
        agregar("--\(limite)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(nombreSeguro)\"\r\n")
        agregar("Content-Type: \(archivo.tipo)\r\n\r\n")
        cuerpo.append(archivo.datos)
        agregar("\r\n--\(limite)--\r\n")

        var solicitud = URLRequest(url: url)
        solicitud.httpMethod = "POST"
        solicitud.timeoutInterval = 300
        solicitud.setValue("multipart/form-data; boundary=\(limite)", forHTTPHeaderField: "Content-Type")

        let delegado = Delegado { porcentaje in Task { @MainActor in progreso(porcentaje) } }
        let respuesta: URLResponse
        do {
            (_, respuesta) = try await URLSession.shared.upload(for: solicitud, from: cuerpo, delegate: delegado)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ErrorAPI.sinRespuesta
        }
        guard let http = respuesta as? HTTPURLResponse else { throw ErrorAPI.sinRespuesta }
        guard (200..<300).contains(http.statusCode) else { throw ErrorAPI(estado: http.statusCode) }
    }
}
