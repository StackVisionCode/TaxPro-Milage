import Foundation

/// Campo `vehiclePhoto` del vehículo (`VehiclePhotoState`).
struct EstadoFotoVehiculo: Codable, Equatable, Hashable {
    static let ninguna = "none", procesando = "processing", enRevision = "in_review", lista = "ready", fallida = "failed"

    /// Foto que se puede mostrar ahora, aunque la última subida siga en revisión o haya fallado.
    var fileId: String? = nil
    /// Estado de la última subida.
    var status: String = EstadoFotoVehiculo.ninguna
    /// Solo viene con `failed`.
    var failureCode: String? = nil
    var updatedAt: Date? = nil
}

/// Respuesta 202 de POST /mobile/vehicles/{id}/photo.
struct RespuestaSubidaFotoVehiculo: Codable, Equatable {
    var fileId: String
    var status: String
}

/// GET /mobile/vehicles/{id}/photo: enlace temporal, no se guarda.
struct EnlaceFotoVehiculo: Codable, Equatable {
    var fileId: String
    var url: String
}

/// Vehículo (`Vehicle`). `photo` es la foto heredada (una URL o `storage:<fileId>`): solo se lee.
struct Vehiculo: Codable, Equatable, Hashable, Identifiable {
    var id: String?
    var plate: String
    var photo: String? = nil
    var make: String? = nil
    var model: String? = nil
    var year: Int? = nil
    var color: String? = nil
    var currentMileage: Double = 0
    var updatedAt: Date? = nil
    var isDefault: Bool = false
    /// nil si nunca tuvo foto con el sistema actual.
    var vehiclePhoto: EstadoFotoVehiculo? = nil

    /// Identifica la foto que hay que mostrar: la vigente o, si nunca tuvo una, la heredada.
    var claveFoto: String? {
        if let vehiclePhoto { return vehiclePhoto.fileId }
        return photo?.isEmpty == false ? photo : nil
    }
    /// "Toyota Camry 2021"
    var descripcion: String {
        [make, model, year.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }
    var datos: DatosVehiculo {
        DatosVehiculo(plate: plate, make: make, model: model, year: year, color: color,
                      currentMileage: currentMileage, isDefault: isDefault)
    }
}

extension Vehiculo {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        plate = try c.decodeIfPresent(String.self, forKey: .plate) ?? ""
        photo = try c.decodeIfPresent(String.self, forKey: .photo)
        make = try c.decodeIfPresent(String.self, forKey: .make)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        currentMileage = try c.decodeIfPresent(Double.self, forKey: .currentMileage) ?? 0
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        vehiclePhoto = try c.decodeIfPresent(EstadoFotoVehiculo.self, forKey: .vehiclePhoto)
    }
}

/// Lo que se envía al crear o editar un vehículo (`VehicleInput`). El dueño sale del JWT.
struct DatosVehiculo: Codable, Equatable {
    var plate: String
    var make: String? = nil
    var model: String? = nil
    var year: Int? = nil
    var color: String? = nil
    var currentMileage: Double = 0
    var isDefault: Bool = false
}
