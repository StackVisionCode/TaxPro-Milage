import Foundation

/// Datos de ejemplo para las vistas previas y las pruebas de interfaz (`-uiPreviewData`).
enum DatosMuestra {
    static let oficina = OficinaPerfil(id: "ofi-rivera", name: "Rivera Tax & Accounting", subDomain: "rivera", defaultTimeZoneId: "America/New_York")

    static let cliente = PerfilCliente(
        customerId: "cli-0001", userId: "usr-0001", firstName: "María", lastName: "Fernández",
        email: "maria.fernandez@correo.com", phoneNumber: "+1 (305) 555-0142", companyId: oficina.id,
        actorType: "CustomerPortal", tenant: oficina, roles: ["Customer"], permissions: [], timeZoneId: "America/New_York")

    static let oficinas = [
        OficinaCliente(tenantId: "ofi-rivera", name: "Rivera Tax & Accounting", subdomain: "rivera", mfaRequired: false),
        OficinaCliente(tenantId: "ofi-solano", name: "Solano Contadores", subdomain: "solano", mfaRequired: true),
        OficinaCliente(tenantId: "ofi-lago", name: "Lago Taxes", subdomain: "lago", availability: "ApplicationNotIncluded",
                       alternativeApplication: "client_portal"),
    ]

    static let contacto = ContactoCliente(primaryPhone: cliente.phoneNumber, primaryEmail: cliente.email)

    static let vehiculos = [
        Vehiculo(id: "veh-1", plate: "KLM4821", make: "Toyota", model: "Camry", year: 2022, color: "Gris",
                 currentMileage: 28_450, updatedAt: hace(dias: 2), isDefault: true),
        Vehiculo(id: "veh-2", plate: "RTX9034", make: "Honda", model: "CR-V", year: 2019, color: "Azul",
                 currentMileage: 61_230, updatedAt: hace(dias: 40), isDefault: false),
    ]

    static let tarifa = ConfiguracionMillaje(date: nil, purpose: .negocios, distanceUnit: "miles", rateId: "tarifa-2026",
                                             mileageRate: 0.70, currency: "USD", isConfigured: true)

    /// Lugares de Miami entre los que se mueven los recorridos de ejemplo.
    private static let lugares: [(nombre: String, lat: Double, lon: Double)] = [
        ("1450 Brickell Ave, Miami", 25.7602, -80.1918),
        ("Miami International Airport", 25.7959, -80.2870),
        ("2100 Coral Way, Miami", 25.7505, -80.2283),
        ("Baptist Hospital, Kendall", 25.6851, -80.3386),
        ("8800 NW 36th St, Doral", 25.8087, -80.3384),
        ("Lincoln Rd, Miami Beach", 25.7907, -80.1392),
        ("Goodwill, 2121 NW 21st St", 25.7961, -80.2302),
    ]

    private static func hace(dias: Int, horas: Double = 0) -> Date {
        let base = Calendar.current.date(byAdding: .day, value: -dias, to: .now) ?? .now
        return Calendar.current.date(bySettingHour: 9, minute: 15, second: 0, of: base)?.addingTimeInterval(horas * 3600) ?? base
    }

    /// Ruta suave entre dos lugares, con una curva leve para que el mapa no dibuje una recta.
    static func ruta(desde a: (lat: Double, lon: Double), hasta b: (lat: Double, lon: Double), inicio: Date, segundos: Double, puntos: Int = 24) -> [PuntoGPS] {
        (0...puntos).map { i in
            let t = Double(i) / Double(puntos)
            let curva = sin(t * .pi) * 0.008
            return PuntoGPS(latitude: a.lat + (b.lat - a.lat) * t + curva, longitude: a.lon + (b.lon - a.lon) * t - curva * 0.6,
                            altitude: 3, accuracy: 6, speed: 11 + sin(t * .pi) * 7, heading: 90,
                            timestamp: FechasAPI.ms(inicio.addingTimeInterval(segundos * t)))
        }
    }

    static let viajes: [Viaje] = {
        let plan: [(dias: Int, horas: Double, de: Int, a: Int, proposito: PropositoViaje, notas: String?)] = [
            (0, 0, 0, 4, .negocios, "Reunión con cliente en Doral"),
            (1, 0, 0, 1, .negocios, "Recoger documentos en el aeropuerto"),
            (1, 6, 1, 0, .negocios, nil),
            (2, 1, 2, 3, .medico, "Consulta de control"),
            (4, 0, 0, 5, .negocios, "Visita a la oficina de Miami Beach"),
            (5, 3, 2, 6, .beneficencia, "Entrega de donaciones"),
            (7, 0, 0, 4, .negocios, nil),
            (9, 2, 5, 2, .personal, nil),
            (12, 0, 0, 1, .negocios, "Entrega de declaración firmada"),
            (15, 4, 2, 3, .medico, nil),
            (19, 0, 4, 0, .negocios, "Notaría"),
            (24, 1, 0, 2, .mudanza, "Traslado de archivo"),
            (33, 0, 0, 5, .negocios, nil),
            (41, 2, 1, 4, .negocios, "Cliente nuevo"),
        ]
        return plan.enumerated().map { indice, p in
            let inicio = hace(dias: p.dias, horas: p.horas)
            let a = lugares[p.de], b = lugares[p.a]
            let recta = Distancias.millas(PuntoGPS(latitude: a.lat, longitude: a.lon, timestamp: 0), PuntoGPS(latitude: b.lat, longitude: b.lon, timestamp: 0))
            let duracion = (recta * 1.35 / 26 * 3600).rounded()
            let puntos = ruta(desde: (a.lat, a.lon), hasta: (b.lat, b.lon), inicio: inicio, segundos: duracion)
            let millas = (Distancias.millas(puntos) * 100).rounded() / 100
            let deducible = p.proposito != .personal
            return Viaje(
                id: "viaje-\(indice + 1)", clientTripId: "local-\(indice + 1)", revision: 3, lastAcceptedPointSequence: puntos.count - 1,
                estimatedAmount: deducible ? (millas * 0.70 * 100).rounded() / 100 : 0, currency: "USD", ratePerMile: deducible ? 0.70 : 0,
                syncState: .sincronizado, vehicleId: "veh-1", vehiclePlate: "KLM4821", startTime: inicio,
                endTime: inicio.addingTimeInterval(duracion), status: .completado, purpose: p.proposito, notes: p.notas,
                startLocation: puntos[0], endLocation: puntos.last, route: puntos, distanceMiles: millas,
                distanceKm: (millas * Distancias.kmPorMilla * 100).rounded() / 100, durationSeconds: duracion,
                averageSpeedMph: Distancias.velocidadMedia(millas: millas, segundos: duracion), maxSpeedMph: Distancias.velocidadMaxima(puntos),
                startAddress: a.nombre, endAddress: b.nombre, createdAt: inicio, updatedAt: inicio.addingTimeInterval(duracion))
        }
    }()

    static func estadisticas(_ viajes: [Viaje] = DatosMuestra.viajes) -> EstadisticasUsuario {
        let calendario = Calendar.current
        let ahora = Date.now
        func desde(_ componente: Calendar.Component) -> [Viaje] {
            let inicio = calendario.dateInterval(of: componente, for: ahora)?.start ?? ahora
            return viajes.filter { $0.startTime >= inicio }
        }
        func millas(_ lista: [Viaje]) -> Double { lista.reduce(0) { $0 + $1.distanceMiles } }
        let semana = desde(.weekOfYear), mes = desde(.month), anio = desde(.year)
        let total = millas(viajes)
        let importe = viajes.reduce(0) { $0 + ($1.estimatedAmount ?? 0) }
        var porProposito: [PropositoViaje: Double] = [:]
        for p in PropositoViaje.allCases { porProposito[p] = millas(viajes.filter { $0.purpose == p }) }
        let duracion = viajes.reduce(0) { $0 + $1.durationSeconds }
        return EstadisticasUsuario(
            totalTrips: viajes.count, totalMiles: total, totalKilometers: total * Distancias.kmPorMilla, totalDurationSeconds: duracion,
            totalDeductionAmount: importe, deductionThisMonth: Deducciones.total(mes).importe,
            deductionThisYear: Deducciones.total(anio).importe, estimatedAmounts: [ImporteEstimado(currency: "USD", amount: importe)], tripsWithoutRate: 0,
            tripsThisWeek: semana.count, milesThisWeek: millas(semana), tripsThisMonth: mes.count, milesThisMonth: millas(mes),
            tripsThisYear: anio.count, milesThisYear: millas(anio),
            averageTripMiles: viajes.isEmpty ? 0 : total / Double(viajes.count),
            averageTripDuration: viajes.isEmpty ? 0 : duracion / Double(viajes.count),
            averageTripsPerWeek: 0, milesByPurpose: porProposito, timeZone: "America/New_York")
    }

    static func millajeDiario(_ viajes: [Viaje] = DatosMuestra.viajes) -> [MillajeDiario] {
        let calendario = Calendar.current
        let formato = DateFormatter()
        formato.calendar = Calendar(identifier: .gregorian)
        formato.locale = Locale(identifier: "en_US_POSIX")
        formato.dateFormat = "yyyy-MM-dd"
        return (0..<7).reversed().compactMap { atras in
            guard let dia = calendario.date(byAdding: .day, value: -atras, to: calendario.startOfDay(for: .now)) else { return nil }
            let delDia = viajes.filter { calendario.isDate($0.startTime, inSameDayAs: dia) }
            return MillajeDiario(day: formato.string(from: dia), miles: delDia.reduce(0) { $0 + $1.distanceMiles }, tripsCount: delDia.count)
        }
    }

    /// Recorrido en curso de ejemplo (para vistas previas de la pantalla de tracking).
    static var trackingEnCurso: EstadoTracking {
        let inicio = Date.now.addingTimeInterval(-754)
        let puntos = ruta(desde: (lugares[0].lat, lugares[0].lon), hasta: (lugares[2].lat, lugares[2].lon), inicio: inicio, segundos: 754, puntos: 18)
        var estado = EstadoTracking()
        estado.vehicleId = "veh-1"
        estado.tripId = "local-en-curso"
        estado.purpose = .negocios
        estado.isTracking = true
        estado.routePoints = puntos
        estado.currentPosition = puntos.last
        estado.startTime = FechasAPI.ms(inicio)
        estado.elapsedTime = 754
        estado.currentDistance = Distancias.millas(puntos)
        estado.currentSpeed = 31
        estado.lastUpdate = FechasAPI.ms()
        return estado
    }
}
