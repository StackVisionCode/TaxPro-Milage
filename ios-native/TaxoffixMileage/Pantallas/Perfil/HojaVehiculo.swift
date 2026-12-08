import SwiftUI

/// Formulario para agregar o editar un vehículo. Mismos campos y validación que los diálogos
/// `addVehicle` / `editVehicle` de la app híbrida: solo la matrícula es obligatoria.
struct HojaVehiculo: View {
    @Environment(Dependencias.self) private var dependencias
    @Environment(\.dismiss) private var cerrar

    private let vehiculo: Vehiculo?
    private let alGuardar: (String) -> Void

    @State private var placa: String
    @State private var marca: String
    @State private var modelo: String
    @State private var anio: String
    @State private var millaje: String
    @State private var error: String?
    @State private var guardando = false
    @FocusState private var foco: Campo?

    private enum Campo: Hashable { case placa, marca, modelo, anio, millaje }

    /// - Parameters:
    ///   - vehiculo: el que se edita; nil para agregar uno nuevo.
    ///   - alGuardar: se llama con el mensaje de éxito después de guardar (la hoja se cierra sola).
    init(vehiculo: Vehiculo? = nil, alGuardar: @escaping (String) -> Void = { _ in }) {
        self.vehiculo = vehiculo
        self.alGuardar = alGuardar
        _placa = State(initialValue: vehiculo?.plate ?? "")
        _marca = State(initialValue: vehiculo?.make ?? "")
        _modelo = State(initialValue: vehiculo?.model ?? "")
        _anio = State(initialValue: vehiculo?.year.map { String($0) } ?? "")
        _millaje = State(initialValue: vehiculo.map { String(Int($0.currentMileage.rounded())) } ?? "")
    }

    private var esNuevo: Bool { vehiculo == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Medidas.separacion) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(esNuevo ? "Agregar vehículo" : "Editar vehículo")
                        .estiloTituloSeccion()
                        .accessibilityAddTraits(.isHeader)
                    Text("Todos los campos son opcionales excepto la matrícula")
                        .estiloDetalle()
                }
                .padding(.horizontal, Medidas.sangriaTitulo)

                VStack(alignment: .leading, spacing: 14) {
                    campo("Matrícula/Placa *", .placa) {
                        CampoTexto("Matrícula/Placa", texto: $placa, simbolo: "number")
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .focused($foco, equals: .placa)
                            .onSubmit { foco = .marca }
                            .accessibilityIdentifier("vehiculo.placa")
                    }
                    campo("Marca", .marca) {
                        CampoTexto("Marca (ej: Toyota)", texto: $marca, simbolo: "car")
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .focused($foco, equals: .marca)
                            .onSubmit { foco = .modelo }
                    }
                    campo("Modelo", .modelo) {
                        CampoTexto("Modelo (ej: Camry)", texto: $modelo, simbolo: "car.side")
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .focused($foco, equals: .modelo)
                            .onSubmit { foco = .anio }
                    }
                    campo("Año", .anio) {
                        CampoTexto("Año (ej: 2020)", texto: $anio, simbolo: "calendar")
                            .keyboardType(.numberPad)
                            .focused($foco, equals: .anio)
                    }
                    campo("Millaje actual", .millaje) {
                        CampoTexto("Millaje actual", texto: $millaje, simbolo: "speedometer")
                            .keyboardType(.numberPad)
                            .focused($foco, equals: .millaje)
                    }
                }

                if let error { Aviso(error) }

                HStack(spacing: Medidas.separacionCorta) {
                    BotonPrimario("Cancelar", variante: .fantasma, tamano: .pequeno) { cerrar() }
                        .disabled(guardando)
                    BotonPrimario(esNuevo ? "Agregar" : "Guardar", tamano: .pequeno, cargando: guardando) { guardar() }
                        .accessibilityIdentifier("vehiculo.guardar")
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .fondoLienzo()
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Listo") { foco = nil }
            }
        }
        .onChange(of: anio) { _, nuevo in
            let limpio = String(nuevo.filter(\.isNumber).prefix(4))
            if limpio != nuevo { anio = limpio }
        }
        .onChange(of: millaje) { _, nuevo in
            let limpio = String(nuevo.filter(\.isNumber).prefix(7))
            if limpio != nuevo { millaje = limpio }
        }
        .onChange(of: placa) { _, _ in if error != nil { error = nil } }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(guardando)
    }

    private func campo<Contenido: View>(_ etiqueta: String, _ cual: Campo, @ViewBuilder contenido: () -> Contenido) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(etiqueta)
                .font(.etiqueta)
                .foregroundStyle(Paleta.sub)
                .padding(.horizontal, Medidas.sangriaTitulo)
                .accessibilityHidden(true)
            contenido()
        }
    }

    private func guardar() {
        let placaLimpia = placa.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !placaLimpia.isEmpty else {
            error = "La matrícula es requerida"
            foco = .placa
            AccessibilityNotification.Announcement("La matrícula es requerida").post()
            return
        }
        func limpio(_ texto: String) -> String? {
            let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        let anioElegido = Int(anio)
        let millas = Double(Int(millaje) ?? 0)
        let perfil = dependencias.perfil
        error = nil
        guardando = true
        foco = nil
        Task {
            defer { guardando = false }
            do {
                if let vehiculo, let id = vehiculo.id {
                    var datos = vehiculo.datos
                    datos.plate = placaLimpia
                    datos.make = limpio(marca)
                    datos.model = limpio(modelo)
                    datos.year = anioElegido
                    datos.currentMileage = millas
                    try await perfil.actualizarVehiculo(id: id, datos)
                    _ = try? await perfil.cargarVehiculos()
                    alGuardar("Vehículo actualizado")
                } else {
                    let datos = perfil.datosVehiculoNuevo(placa: placaLimpia, marca: marca, modelo: modelo,
                                                          anio: anioElegido, millaje: millas)
                    try await perfil.crearVehiculo(datos)
                    _ = try? await perfil.cargarVehiculos()
                    alGuardar("Vehículo agregado correctamente")
                }
                cerrar()
            } catch {
                self.error = MensajesError.general(
                    error, porDefecto: esNuevo ? "No se pudo agregar el vehículo" : "No se pudo actualizar el vehículo")
            }
        }
    }
}

#Preview("Agregar vehículo") {
    Color.clear.sheet(isPresented: .constant(true)) { HojaVehiculo() }.conDatosDeMuestra()
}

#Preview("Editar vehículo") {
    Color.clear.sheet(isPresented: .constant(true)) { HojaVehiculo(vehiculo: DatosMuestra.vehiculos[0]) }.conDatosDeMuestra()
}
