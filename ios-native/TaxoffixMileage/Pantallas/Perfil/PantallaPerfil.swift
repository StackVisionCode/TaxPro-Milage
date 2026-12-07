import PhotosUI
import SwiftUI

/// Perfil (`profile.page.ts`): cuenta, foto, vehículos, preferencias de tracking, biometría y cierre de sesión.
struct PantallaPerfil: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(EstadoApp.self) private var estadoApp
    @Environment(\.dismiss) private var volver
    @Environment(\.pestanaAnfitriona) private var pestanaAnfitriona

    // Navegación y avisos
    @State private var mostrarAjustes = false
    @State private var aviso: AvisoFlotantePerfil?
    @State private var mensajeCarga: String?

    // Vehículos
    @State private var cargandoVehiculos = true
    @State private var errorVehiculos: String?
    @State private var formulario: FormularioVehiculo?
    @State private var porEliminar: Vehiculo?
    @State private var confirmarEliminar = false
    @State private var vehiculoEnCurso: String?

    // Fotos
    @State private var destinoFoto = DestinoFoto.perfil
    @State private var dialogoFoto = false
    @State private var mostrarCamara = false
    @State private var mostrarGaleria = false
    @State private var confirmarQuitarFoto = false
    @State private var elementoGaleria: PhotosPickerItem?
    /// Cambia para volver a pedir la foto de perfil aunque la URL sea la misma.
    @State private var versionFoto = 0

    // Ajustes e información
    @State private var biometria: TipoBiometria?
    @State private var biometriaPendiente: Bool?
    @State private var tarifa = EstadoTarifa.cargando
    @State private var confirmarCierre = false
    @State private var cerrando = false

    init() {}

    private enum DestinoFoto: Equatable {
        case perfil
        case vehiculo(Vehiculo)
    }

    private enum FormularioVehiculo: Identifiable {
        case nuevo
        case editar(Vehiculo)
        var id: String {
            switch self {
            case .nuevo: return "nuevo"
            case .editar(let vehiculo): return vehiculo.id ?? vehiculo.plate
            }
        }
        var vehiculo: Vehiculo? {
            if case .editar(let vehiculo) = self { return vehiculo }
            return nil
        }
    }

    private enum EstadoTarifa: Equatable {
        case cargando, sinTarifa
        case valor(String)
        var texto: String {
            switch self {
            case .cargando: return "Cargando…"
            case .sinTarifa: return "Sin tarifa configurada"
            case .valor(let texto): return texto
            }
        }
    }

    private var perfil: any ServicioPerfil { dependencias.perfil }
    private var fotos: FotosVehiculo { dependencias.fotosVehiculo }
    private var autenticacion: any ServicioAutenticacion { dependencias.autenticacion }
    private var preferencias: Preferencias { dependencias.perfil.preferencias }

    // MARK: Vista

    var body: some View {
        // Se empuja sobre la pila de "Más": no crea su propio `NavigationStack`.
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                HStack {
                    BotonVidrio(simbolo: "arrow.left", etiqueta: "Volver") { volver() }
                        .accessibilityIdentifier("perfil.volver")
                    Spacer(minLength: 0)
                    BotonVidrio(simbolo: "gearshape", etiqueta: "Ajustes y soporte") { abrirAjustes() }
                        .accessibilityIdentifier("perfil.ajustes")
                }
                EncabezadoPagina("Mi perfil", subtitulo: "Tu cuenta, vehículos y tracking")
                tarjetaUsuario
                seccionVehiculos
                seccionTracking
                ListaTarjeta {
                    FilaAjuste("Tarifa IRS", simbolo: "speedometer", valor: tarifa.texto)
                    FilaAjuste("Versión", simbolo: "info.circle", valor: InfoAppPerfil.version)
                }
                BotonPrimario("Cerrar sesión", simbolo: "rectangle.portrait.and.arrow.right",
                              variante: .peligro, cargando: cerrando) { confirmarCierre = true }
                    .accessibilityIdentifier("perfil.cerrarSesion")
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .refreshable { await recargar() }
        .fondoCielo()
        .avisoFlotantePerfil($aviso)
        .toolbar(.hidden, for: .navigationBar)
        // Fuera de la pestaña "Más" (vistas previas, otra pila) Ajustes se empuja desde aquí
        .navigationDestination(isPresented: $mostrarAjustes) { PantallaAjustes().cubreBarraPestanas() }
        .cargaBloqueantePerfil(mensajeCarga)
        .task { await cargarInicial() }
        .task(id: perfil.vehiculos.map(\.claveFoto)) { await fotos.cargar(perfil.vehiculos) }
        // Origen de la foto (perfil o vehículo)
        .confirmationDialog(destinoFoto == .perfil ? "Cambiar foto de perfil" : "Foto del vehículo",
                            isPresented: $dialogoFoto, titleVisibility: .visible) {
            Button("Tomar foto") { abrirCamara() }
            Button("Elegir de galería") { mostrarGaleria = true }
            if case .vehiculo(let vehiculo) = destinoFoto, vehiculo.vehiclePhoto?.fileId != nil {
                Button("Quitar foto", role: .destructive) { confirmarQuitarFoto = true }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("¿Quitar la foto de este vehículo?", isPresented: $confirmarQuitarFoto) {
            Button("Cancelar", role: .cancel) {}
            Button("Quitar", role: .destructive) { quitarFoto() }
        } message: {
            Text("El vehículo y sus viajes no cambian.")
        }
        .fullScreenCover(isPresented: $mostrarCamara) {
            CamaraPerfil { imagen in
                mostrarCamara = false
                if let imagen { subir(FotosPerfil.jpeg(de: imagen, ladoMaximo: ladoMaximoFoto)) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $mostrarGaleria, selection: $elementoGaleria, matching: .images)
        .onChange(of: elementoGaleria) { _, elemento in
            guard let elemento else { return }
            elementoGaleria = nil
            Task {
                let datos = try? await elemento.loadTransferable(type: Data.self)
                subir(datos.flatMap { FotosPerfil.jpeg(de: $0, ladoMaximo: ladoMaximoFoto) })
            }
        }
        // Vehículos
        .sheet(item: $formulario) { formulario in
            HojaVehiculo(vehiculo: formulario.vehiculo) { mensaje in aviso = AvisoFlotantePerfil(mensaje) }
        }
        .alert("Eliminar vehículo", isPresented: $confirmarEliminar, presenting: porEliminar) { vehiculo in
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar", role: .destructive) { eliminar(vehiculo) }
        } message: { vehiculo in
            Text("¿Estás seguro de eliminar el vehículo \(vehiculo.plate)?")
        }
        // Cierre de sesión
        .alert("Cerrar sesión", isPresented: $confirmarCierre) {
            Button("Cancelar", role: .cancel) {}
            Button("Cerrar sesión", role: .destructive) { cerrarSesion() }
        } message: {
            Text("¿Estás seguro de que deseas cerrar sesión?")
        }
    }

    // MARK: Usuario

    private var tarjetaUsuario: some View {
        let cliente = autenticacion.cliente
        return Tarjeta {
            HStack(spacing: 14) {
                Button {
                    destinoFoto = .perfil
                    dialogoFoto = true
                } label: {
                    avatar(iniciales: cliente?.iniciales ?? "")
                }
                .buttonStyle(EstiloPresionable())
                .accessibilityLabel("Cambiar foto de perfil")
                .accessibilityIdentifier("perfil.foto")

                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre(cliente))
                        .font(.inter(18, .seminegrita, relativa: .headline))
                        .foregroundStyle(Paleta.tinta)
                    if let correo = cliente?.email, !correo.isEmpty {
                        Text(correo)
                            .font(.inter(14, .regular, relativa: .subheadline))
                            .foregroundStyle(Paleta.apagado)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func nombre(_ cliente: PerfilCliente?) -> String {
        let nombre = cliente?.nombreCompleto ?? ""
        return nombre.isEmpty ? "Tu cuenta" : nombre
    }

    private func avatar(iniciales: String) -> some View {
        let forma = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ZStack {
            Paleta.cielo
            if iniciales.isEmpty {
                Image(systemName: "person.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Paleta.cieloTinta)
            } else {
                Text(iniciales)
                    .font(.custom("Inter-SemiBold", fixedSize: 22))
                    .foregroundStyle(Paleta.cieloTinta)
            }
            if let url = perfil.urlFotoPerfil {
                AsyncImage(url: url) { fase in
                    if let imagen = fase.image {
                        imagen.resizable().scaledToFill()
                    }
                }
                .id("\(url.absoluteString)#\(versionFoto)")
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(forma)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "camera")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Paleta.primario, in: Circle())
                .overlay(Circle().strokeBorder(Paleta.tarjeta, lineWidth: 2))
                .offset(x: 4, y: 4)
        }
        .contentShape(Rectangle())
    }

    // MARK: Vehículos

    private var seccionVehiculos: some View {
        let vehiculos = perfil.vehiculos
        return VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Vehículos", tituloAccion: "Agregar", simboloAccion: "plus") { formulario = .nuevo }

            if !vehiculos.isEmpty {
                ForEach(vehiculos) { vehiculo in
                    TarjetaVehiculoPerfil(
                        vehiculo: vehiculo,
                        foto: fotos.imagen(vehiculo),
                        previa: fotos.previa(vehiculo),
                        fase: fotos.fase(vehiculo),
                        puedeCambiarFoto: fotos.puedeCambiar,
                        ocupado: vehiculoEnCurso != nil,
                        alCambiarFoto: {
                            destinoFoto = .vehiculo(vehiculo)
                            dialogoFoto = true
                        },
                        alReintentarFoto: { avisarFoto { await fotos.reintentar(vehiculo) } },
                        alUsar: { usar(vehiculo) },
                        alEditar: { formulario = .editar(vehiculo) },
                        alEliminar: {
                            porEliminar = vehiculo
                            confirmarEliminar = true
                        })
                }
            } else if cargandoVehiculos {
                Esqueleto(alto: 80)
                    .accessibilityLabel("Cargando vehículos")
            } else if let errorVehiculos {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 12) {
                        Aviso(errorVehiculos)
                        BotonPrimario("Reintentar", simbolo: "arrow.clockwise", variante: .suave, tamano: .pequeno) {
                            Task { await cargarVehiculos() }
                        }
                    }
                }
            } else {
                Tarjeta {
                    VStack(spacing: 4) {
                        EstadoVacio(simbolo: "car", titulo: "No hay vehículos registrados",
                                    mensaje: "Agregar un vehículo es opcional")
                        BotonPrimario("Agregar vehículo (opcional)", simbolo: "plus", variante: .suave, tamano: .pequeno) {
                            formulario = .nuevo
                        }
                        .accessibilityIdentifier("perfil.agregarVehiculo")
                    }
                }
            }
        }
    }

    // MARK: Tracking

    /// Las opciones de auto-stop de la app híbrida, en el mismo orden (0 = solo manual).
    private static let minutosAutoStop = [1, 2, 5, 10, 15, 30, 60, 120, 240, 0]
    /// La app híbrida no ofrece "Beneficencia" como propósito por defecto.
    private static let propositos: [PropositoViaje] = [.negocios, .medico, .mudanza, .personal]

    private static func autoStopLargo(_ minutos: Int) -> String {
        switch minutos {
        case 0: return "Desactivado (manual)"
        case 1: return "1 minuto"
        case 60: return "1 hora"
        case let m where m > 60 && m % 60 == 0: return "\(m / 60) horas"
        default: return "\(minutos) minutos"
        }
    }

    private static func autoStopCorto(_ minutos: Int) -> String {
        if minutos == 0 { return "Manual" }
        if minutos >= 60, minutos % 60 == 0 { return "\(minutos / 60) h" }
        return "\(minutos) min"
    }

    private var seccionTracking: some View {
        let autoStop = Binding<Int>(
            get: { preferencias.minutosAutoStop },
            set: { guardarAutoStop($0) })
        let deteccion = Binding<Bool>(
            get: { preferencias.deteccionConduccion },
            set: { guardarDeteccion($0) })
        let proposito = Binding<PropositoViaje>(
            get: { preferencias.propositoPorDefecto },
            set: { preferencias.propositoPorDefecto = $0 })
        let actualAutoStop = preferencias.minutosAutoStop
        let actualProposito = preferencias.propositoPorDefecto
        // Un valor guardado que no esté en la lista se sigue mostrando
        let opcionesAutoStop = Self.minutosAutoStop.contains(actualAutoStop)
            ? Self.minutosAutoStop : [actualAutoStop] + Self.minutosAutoStop
        let opcionesProposito = Self.propositos.contains(actualProposito)
            ? Self.propositos : Self.propositos + [actualProposito]

        return VStack(alignment: .leading, spacing: Medidas.separacionSeccion) {
            EncabezadoSeccion("Tracking")
            ListaTarjeta {
                FilaAjuste("Auto-stop", descripcion: "Finalizar viaje después de estar detenido", simbolo: "clock") {
                    MenuValorPerfil("Tiempo de auto-stop", seleccion: autoStop, opciones: opcionesAutoStop,
                                    corto: Self.autoStopCorto, largo: Self.autoStopLargo)
                        .accessibilityIdentifier("perfil.autoStop")
                }
                FilaAjuste("Detectar conducción", descripcion: "Preguntar si iniciar tracking al detectar movimiento",
                           simbolo: "car", activo: deteccion)
                FilaAjuste("Propósito por defecto", descripcion: "Para nuevos viajes", simbolo: "briefcase") {
                    MenuValorPerfil("Propósito por defecto", seleccion: proposito, opciones: opcionesProposito,
                                    corto: { $0.etiqueta }, largo: { $0.etiqueta })
                        .accessibilityIdentifier("perfil.proposito")
                }
                if let biometria {
                    let activa = Binding<Bool>(
                        get: { biometriaPendiente ?? autenticacion.loginBiometricoActivo },
                        set: { cambiarBiometria($0, tipo: biometria) })
                    FilaAjuste("Login con \(biometria.nombre)", descripcion: "Iniciar sesión rápido con \(biometria.nombre)",
                               simbolo: biometria.simbolo, activo: activa)
                        .disabled(biometriaPendiente != nil)
                }
            }
        }
    }

    // MARK: Carga

    private func cargarInicial() async {
        biometria = autenticacion.biometriaDisponible()
        if autenticacion.cliente == nil { _ = try? await autenticacion.cargarPerfil() }
        await recargar()
    }

    /// Lo que la app híbrida refresca cada vez que se entra al perfil, más la tarifa.
    private func recargar() async {
        await perfil.refrescarFotoPerfil()
        await cargarVehiculos()
        await cargarTarifa()
    }

    private func cargarVehiculos() async {
        cargandoVehiculos = true
        defer { cargandoVehiculos = false }
        do {
            try await perfil.cargarVehiculos()
            errorVehiculos = nil
        } catch is CancellationError {
        } catch {
            let mensaje = MensajesError.general(error, porDefecto: "Error al cargar los vehículos")
            errorVehiculos = mensaje
            if !perfil.vehiculos.isEmpty { aviso = AvisoFlotantePerfil(mensaje, tono: .peligro) }
        }
    }

    private func cargarTarifa() async {
        guard let configuracion = try? await dependencias.viajes.configuracionIRS(),
              let valor = configuracion.mileageRate else {
            if tarifa == .cargando || !Task.isCancelled { tarifa = .sinTarifa }
            return
        }
        let moneda = configuracion.currency ?? Entorno.App.moneda
        let importe = valor.formatted(.currency(code: moneda).precision(.fractionLength(2...3)).locale(Locale(identifier: "es_US")))
        tarifa = .valor("\(importe)/milla")
    }

    // MARK: Fotos

    /// La de vehículo va a 1600 px, como en la app híbrida; el servidor la deja en 1280.
    private var ladoMaximoFoto: CGFloat { destinoFoto == .perfil ? 1280 : 1600 }

    private func abrirCamara() {
        Task {
            switch await FotosPerfil.prepararCamara() {
            case .lista: mostrarCamara = true
            case .sinCamara:
                aviso = AvisoFlotantePerfil("La cámara no está disponible en este dispositivo", tono: .advertencia)
            case .sinPermiso:
                aviso = AvisoFlotantePerfil("Permite el acceso a la cámara en los Ajustes de iOS para tomar la foto", tono: .advertencia)
            }
        }
    }

    private func subir(_ jpeg: Data?) {
        guard let jpeg else {
            aviso = AvisoFlotantePerfil("No se pudo leer la foto seleccionada", tono: .peligro)
            return
        }
        switch destinoFoto {
        case .perfil: subirFotoPerfil(jpeg)
        case .vehiculo(let vehiculo): avisarFoto { await fotos.cambiar(vehiculo, jpeg: jpeg) }
        }
    }

    private func subirFotoPerfil(_ jpeg: Data) {
        guard mensajeCarga == nil else { return }
        mensajeCarga = "Subiendo y verificando la foto..."
        Task {
            defer { mensajeCarga = nil }
            do {
                let resultado = try await perfil.subirFotoPerfil(jpeg)
                switch resultado {
                case .aprobada:
                    versionFoto += 1
                    aviso = AvisoFlotantePerfil(resultado.mensaje)
                case .pendiente: aviso = AvisoFlotantePerfil(resultado.mensaje, tono: .neutro)
                case .rechazada: aviso = AvisoFlotantePerfil(resultado.mensaje, tono: .advertencia)
                }
            } catch {
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "No se pudo subir la foto de perfil"), tono: .peligro)
            }
        }
    }

    /// El avance se ve en la tarjeta del vehículo; aquí solo se avisa del resultado.
    private func avisarFoto(_ accion: @escaping () async -> FotosVehiculo.Desenlace) {
        Task {
            switch await accion() {
            case .actualizada: aviso = AvisoFlotantePerfil("Foto del vehículo actualizada.")
            case .fallo(let mensaje): aviso = AvisoFlotantePerfil(mensaje, tono: .peligro)
            case .enProceso: break
            }
        }
    }

    private func quitarFoto() {
        guard case .vehiculo(let vehiculo) = destinoFoto else { return }
        Task {
            do {
                try await fotos.quitar(vehiculo)
                aviso = AvisoFlotantePerfil("Foto del vehículo eliminada.")
            } catch {
                let sinConexion = (error as? ErrorAPI)?.sinConexion == true
                aviso = AvisoFlotantePerfil(sinConexion ? ErrorAPI.mensajeSinConexion : "No se pudo quitar la foto. Inténtalo de nuevo.",
                                            tono: .peligro)
            }
        }
    }

    // MARK: Acciones de vehículos

    private func usar(_ vehiculo: Vehiculo) {
        guard vehiculoEnCurso == nil else { return }
        vehiculoEnCurso = vehiculo.id ?? vehiculo.plate
        Task {
            defer { vehiculoEnCurso = nil }
            do {
                try await perfil.marcarPredeterminado(vehiculo)
                aviso = AvisoFlotantePerfil("Vehículo actualizado")
            } catch {
                _ = try? await perfil.cargarVehiculos()
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "No se pudo actualizar el vehículo"), tono: .peligro)
            }
        }
    }

    private func eliminar(_ vehiculo: Vehiculo) {
        guard let id = vehiculo.id, vehiculoEnCurso == nil else { return }
        vehiculoEnCurso = id
        Task {
            defer { vehiculoEnCurso = nil }
            do {
                try await perfil.eliminarVehiculo(id: id)
                _ = try? await perfil.cargarVehiculos()
                aviso = AvisoFlotantePerfil("Vehículo eliminado")
            } catch {
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "No se pudo eliminar el vehículo"), tono: .peligro)
            }
        }
    }

    // MARK: Preferencias

    private func guardarAutoStop(_ minutos: Int) {
        guard minutos != preferencias.minutosAutoStop else { return }
        preferencias.minutosAutoStop = minutos
        dependencias.tracking.fijarMinutosAutoStop(minutos)
        aviso = AvisoFlotantePerfil(minutos == 0 ? "Auto-stop desactivado (solo manual)" : "Auto-stop: \(Self.autoStopLargo(minutos))")
    }

    private func guardarDeteccion(_ activa: Bool) {
        guard activa != preferencias.deteccionConduccion else { return }
        preferencias.deteccionConduccion = activa
        if activa {
            Task { await dependencias.tracking.iniciarDeteccionConduccion() }
            aviso = AvisoFlotantePerfil("Detección de conducción activada")
        } else {
            dependencias.tracking.detenerDeteccionConduccion()
            aviso = AvisoFlotantePerfil("Detección de conducción desactivada")
        }
    }

    /// Activar pide Face ID / Touch ID (lo hace el servicio) y guarda las credenciales; desactivar no pide nada.
    private func cambiarBiometria(_ activar: Bool, tipo: TipoBiometria) {
        guard biometriaPendiente == nil, activar != autenticacion.loginBiometricoActivo else { return }
        biometriaPendiente = activar
        Task {
            defer { biometriaPendiente = nil }
            do {
                try await autenticacion.activarLoginBiometrico(activar)
                aviso = AvisoFlotantePerfil("Login con \(tipo.nombre) \(activar ? "activado" : "desactivado")")
            } catch is CancellationError {
                // Canceló la verificación: el interruptor vuelve a su estado sin avisar de error
            } catch {
                aviso = AvisoFlotantePerfil(activar ? TextosAcceso.biometriaFallida : "Error al desactivar login biométrico",
                                            tono: .peligro)
            }
        }
    }

    // MARK: Sesión

    /// Dentro de "Más" Ajustes se apila en la pila de la pestaña (así su fila "Cuenta" puede volver aquí).
    private func abrirAjustes() {
        if pestanaAnfitriona == .mas {
            estadoApp.abrirEnMas(.ajustes)
        } else {
            mostrarAjustes = true
        }
    }

    private func cerrarSesion() {
        guard !cerrando else { return }
        cerrando = true
        Task {
            defer { cerrando = false }
            do {
                try await autenticacion.cerrarSesion()   // la raíz de la app pasa sola al login
            } catch {
                aviso = AvisoFlotantePerfil(MensajesError.general(error, porDefecto: "Error cerrando sesión"), tono: .peligro)
            }
        }
    }
}

// MARK: - Tarjeta de vehículo

/// Tarjeta de un vehículo: menta la del vehículo activo, blanca las demás.
private struct TarjetaVehiculoPerfil: View {
    let vehiculo: Vehiculo
    let foto: UIImage?
    let previa: UIImage?
    let fase: FaseFotoVehiculo?
    let puedeCambiarFoto: Bool
    let ocupado: Bool
    let alCambiarFoto: () -> Void
    let alReintentarFoto: () -> Void
    let alUsar: () -> Void
    let alEditar: () -> Void
    let alEliminar: () -> Void

    @Environment(\.dynamicTypeSize) private var tamanoTexto

    private var activo: Bool { vehiculo.isDefault }
    private var tinta: Color { activo ? Paleta.mentaTinta : Paleta.tinta }
    private var placa: String { vehiculo.plate.isEmpty ? "Sin matrícula" : vehiculo.plate }

    /// "Toyota Camry (2022) · 28,450 millas"
    private var detalle: String {
        var texto = [vehiculo.make, vehiculo.model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        if let anio = vehiculo.year { texto += (texto.isEmpty ? "" : " ") + "(\(String(anio)))" }
        let millas = vehiculo.currentMileage.formatted(
            .number.precision(.fractionLength(0)).locale(Locale(identifier: "en_US"))) + " millas"
        return texto.isEmpty ? millas : "\(texto) · \(millas)"
    }

    var body: some View {
        Group {
            if tamanoTexto.isAccessibilitySize {
                // Con letra muy grande las acciones bajan a su propia fila
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) { botonFoto; datos }
                    HStack(spacing: 0) { Spacer(minLength: 0); acciones }
                }
            } else {
                HStack(spacing: 12) { botonFoto; datos; acciones }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(activo ? Paleta.menta : Paleta.tarjeta,
                    in: RoundedRectangle(cornerRadius: Medidas.radioTarjeta, style: .continuous))
    }

    private var botonFoto: some View {
        Button(action: alCambiarFoto) {
            ZStack {
                activo ? Paleta.tarjeta : Paleta.fondo
                Image(systemName: "car")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(tinta)
                if let imagen = foto ?? previa {
                    (activo ? Paleta.tarjeta : Paleta.fondo)
                    Image(uiImage: imagen).resizable().scaledToFill()
                        .frame(width: 52, height: 52)
                        .opacity(foto == nil ? 0.5 : 1)
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottomTrailing) { insignia.offset(x: 4, y: 4) }
            .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(!puedeCambiarFoto || fase == .subiendo)
        .accessibilityLabel(foto == nil ? "Agregar una foto al vehículo \(placa)" : "Cambiar la foto del vehículo \(placa)")
        .accessibilityIdentifier("vehiculo.foto.\(vehiculo.plate)")
    }

    /// Esquina de la foto: cámara, en curso, en revisión o fallo.
    @ViewBuilder private var insignia: some View {
        switch fase {
        case .subiendo, .verificando:
            CargadorInfinito(tamano: 14, claro: true, etiqueta: fase?.texto ?? "")
                .frame(width: 22, height: 22)
                .background(Paleta.tinta, in: Circle())
                .overlay(Circle().strokeBorder(Paleta.tarjeta, lineWidth: 2))
        case .enRevision: insignia("clock", Paleta.tinta)
        case .fallo: insignia("exclamationmark", Paleta.rojo)
        case nil: if puedeCambiarFoto { insignia("camera", Paleta.primario) }
        }
    }

    private func insignia(_ simbolo: String, _ color: Color) -> some View {
        Image(systemName: simbolo)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(Paleta.tarjeta, lineWidth: 2))
    }

    private var fallo: Bool {
        if case .fallo = fase { return true }
        return false
    }

    private var datos: some View {
        VStack(alignment: .leading, spacing: 2) {
            descripcion
            if let fase {
                Text(fase.texto)
                    .font(.detalle)
                    .foregroundStyle(fallo ? Paleta.rojo : tinta)
                    .fixedSize(horizontal: false, vertical: true)
                if case .fallo(_, reintentable: true) = fase {
                    Button(action: alReintentarFoto) {
                        Text("Reintentar")
                            .font(.pildora)
                            .foregroundStyle(Paleta.primario)
                            .frame(minHeight: Medidas.tactil)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(EstiloPresionable())
                    .accessibilityLabel("Reintentar la foto del vehículo \(placa)")
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var descripcion: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(placa)
                .font(.inter(18, .seminegrita, relativa: .headline))
                .foregroundStyle(tinta)
            Text(detalle)
                .font(.detalle)
                .foregroundStyle(activo ? Paleta.mentaTinta.opacity(0.8) : Paleta.apagado)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(placa), \(detalle)\(activo ? ", vehículo activo" : "")")
    }

    private var acciones: some View {
        HStack(spacing: 0) {
            if activo {
                Text("Activo")
                    .font(.inter(11, .negrita, relativa: .caption2))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Paleta.mentaTinta, in: RoundedRectangle(cornerRadius: Medidas.radioInsignia, style: .continuous))
                    .padding(.trailing, 4)
                    .accessibilityHidden(true)
            } else {
                Button(action: alUsar) {
                    Text("Usar")
                        .font(.pildora)
                        .foregroundStyle(Paleta.primario)
                        .padding(.horizontal, 8)
                        .frame(minWidth: Medidas.tactil, minHeight: Medidas.tactil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(EstiloPresionable())
                .disabled(ocupado)
                .accessibilityLabel("Usar \(placa) como vehículo activo")
            }
            botonIcono("square.and.pencil", etiqueta: "Editar vehículo \(placa)", color: activo ? Paleta.mentaTinta : Paleta.apagado,
                       accion: alEditar)
            botonIcono("trash", etiqueta: "Eliminar vehículo \(placa)", color: Paleta.rojo, accion: alEliminar)
                .padding(.leading, -6)
        }
        .fixedSize()
    }

    private func botonIcono(_ simbolo: String, etiqueta: String, color: Color, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(color)
                .frame(width: Medidas.tactil, height: Medidas.tactil)
                .contentShape(Rectangle())
        }
        .buttonStyle(EstiloPresionable())
        .disabled(ocupado)
        .accessibilityLabel(etiqueta)
    }
}

#Preview("Perfil") {
    NavigationStack { PantallaPerfil() }.conDatosDeMuestra()
}

#Preview("Perfil con letra grande") {
    NavigationStack { PantallaPerfil() }.conDatosDeMuestra().environment(\.dynamicTypeSize, .accessibility2)
}
