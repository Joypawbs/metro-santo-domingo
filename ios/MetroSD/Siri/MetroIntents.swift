import AppIntents
import CoreLocation
import Foundation

// Acciones de Siri y Atajos. Todas responden con los datos guardados en el teléfono
// (ServiceSync si hubo actualización, o los empaquetados): funcionan sin conexión y sin abrir la app.

// MARK: - Estación (o lugar conocido que lleva a una estación)

struct StationEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Estación"
    static var defaultQuery = StationQuery()

    let id: String
    let name: String
    let lineName: String

    init(_ st: Station, in red: TransitNetwork, lang: Lang = SiriAnswers.deviceLang) {
        id = st.id
        name = SiriAnswers.spokenName(st)
        lineName = red.line(st.lineId).map { lang.pick($0.nameEs, $0.nameEn) } ?? st.lineId
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(lineName)")
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [StationEntity.ID]) async throws -> [StationEntity] {
        let red = ServiceSync.initialNetwork()
        return identifiers.compactMap { red.station($0) }.map { StationEntity($0, in: red) }
    }

    /// "la UASD", "Megacentro", "Ágora Mall" o el nombre de la estación
    func entities(matching string: String) async throws -> [StationEntity] {
        let red = ServiceSync.initialNetwork()
        return SiriAnswers.stations(matching: string, in: red).map { StationEntity($0, in: red) }
    }

    func suggestedEntities() async throws -> [StationEntity] {
        let red = ServiceSync.initialNetwork()
        return red.stations.filter { $0.operationalStatus != .planned }.map { StationEntity($0, in: red) }
    }
}

// MARK: - Mi estación

/// Estación de partida cuando no se dice: la elegida, la más cercana (solo si ya hay permiso de
/// ubicación, sin pedirlo desde Siri) o el origen guardado en el planificador.
@MainActor
enum MyStation {
    static func resolve(_ chosen: StationEntity?, in red: TransitNetwork, onlyStepFree: Bool = false) async -> (station: Station, source: SiriAnswers.StartSource)? {
        if let chosen, let st = red.station(chosen.id) { return (st, .chosen) }
        // Más de 5 km de la estación más cercana: la persona no está en la red, mejor el planificador
        if let loc = await locate(),
           let near = TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                                  in: red, onlyStepFree: onlyStepFree),
           near.distanceMeters <= 5_000 {
            return (near.station, .nearby(walkingMinutes: near.walkingMinutes))
        }
        if let id = LocalStore.load(String.self, "originId"), let st = red.station(id) { return (st, .planner) }
        return nil
    }

    private static func locate() async -> CLLocation? {
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: return nil
        }
        if let last = manager.location, last.timestamp.timeIntervalSinceNow > -600 { return last }
        // Siri no espera mucho: sin una ubicación en 4 segundos se usa el planificador
        return await LocationProvider.shared.current(timeoutSeconds: 4)
    }

    static var savedOptions: RouteOptions {
        RouteOptions(requireStepFree: LocalStore.load(Bool.self, "stepFree") ?? false,
                     includeBusCorridor: LocalStore.load(Bool.self, "busCorridor") ?? false)
    }
}

// MARK: - Acciones

struct SITWindowIntent: AppIntent {
    static var title: LocalizedStringResource = "Tiempo de la ventana SIT"
    static var description = IntentDescription("Dice cuánto tiempo te queda de la tarifa integrada del SIT.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let red = ServiceSync.initialNetwork()
        let service = ServiceSync.initialService(for: red)
        let startedAt: Date?
        if let record = SITWindowStore.load() {
            startedAt = record.window?.startedAt
        } else {
            startedAt = LocalStore.load(Date.self, "timerStartedAt")
        }
        let text = SiriAnswers.window(startedAt: startedAt,
                                      windowMinutes: service.fares.integratedWindowMinutes,
                                      lang: SiriAnswers.deviceLang)
        return .result(value: text, dialog: "\(text)")
    }
}

struct RouteToPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Cómo llegar"
    static var description = IntentDescription("Calcula la ruta en Metro y Teleférico con el planificador sin conexión.")
    static var openAppWhenRun = false

    @Parameter(title: "Destino", requestValueDialog: "¿A qué estación o lugar quieres ir?")
    var destination: StationEntity

    @Parameter(title: "Origen", description: "Si lo dejas vacío se usa tu estación más cercana o el origen del planificador.")
    var origin: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Ruta a \(\.$destination) desde \(\.$origin)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let red = ServiceSync.initialNetwork()
        let lang = SiriAnswers.deviceLang
        let options = MyStation.savedOptions
        guard let start = await MyStation.resolve(origin, in: red, onlyStepFree: options.requireStepFree) else {
            throw $origin.needsValueError("¿Desde qué estación sales?")
        }
        let text: String
        if let target = red.station(destination.id),
           let route = TransitEngine.route(from: start.station.id, to: target.id, options: options, in: red) {
            text = SiriAnswers.startIntro(start.station, start.source, lang: lang) + SiriAnswers.route(route, in: red, lang: lang)
        } else if let target = red.station(destination.id) {
            text = SiriAnswers.noRoute(from: start.station, to: target, lang: lang)
        } else {
            throw $destination.needsValueError("¿A qué estación o lugar quieres ir?")
        }
        return .result(value: text, dialog: "\(text)")
    }
}

struct LastTrainIntent: AppIntent {
    static var title: LocalizedStringResource = "Último tren"
    static var description = IntentDescription("Dice hasta qué hora hay servicio desde tu estación (hora de Santo Domingo).")
    static var openAppWhenRun = false

    @Parameter(title: "Estación", description: "Si la dejas vacía se usa tu estación más cercana o el origen del planificador.")
    var station: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Último tren desde \(\.$station)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let red = ServiceSync.initialNetwork()
        let service = ServiceSync.initialService(for: red)
        let lang = SiriAnswers.deviceLang
        guard let start = await MyStation.resolve(station, in: red) else {
            throw $station.needsValueError("¿Desde qué estación?")
        }
        let text = SiriAnswers.lastTrain(from: start.station, in: red, service: service, lang: lang)
        return .result(value: text, dialog: "\(text)")
    }
}

struct TripFareIntent: AppIntent {
    static var title: LocalizedStringResource = "Tarifa del viaje"
    static var description = IntentDescription("Dice cuánto cuesta un viaje según las tarifas oficiales guardadas en el teléfono.")
    static var openAppWhenRun = false

    @Parameter(title: "Destino", requestValueDialog: "¿A qué estación o lugar vas?")
    var destination: StationEntity

    @Parameter(title: "Origen", description: "Si lo dejas vacío se usa tu estación más cercana o el origen del planificador.")
    var origin: StationEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Tarifa a \(\.$destination) desde \(\.$origin)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let red = ServiceSync.initialNetwork()
        let lang = SiriAnswers.deviceLang
        let options = MyStation.savedOptions
        guard let start = await MyStation.resolve(origin, in: red, onlyStepFree: options.requireStepFree) else {
            throw $origin.needsValueError("¿Desde qué estación sales?")
        }
        let text: String
        if let target = red.station(destination.id),
           let route = TransitEngine.route(from: start.station.id, to: target.id, options: options, in: red) {
            text = SiriAnswers.startIntro(start.station, start.source, lang: lang) + SiriAnswers.fare(route, in: red, lang: lang)
        } else if let target = red.station(destination.id) {
            text = SiriAnswers.noRoute(from: start.station, to: target, lang: lang)
        } else {
            throw $destination.needsValueError("¿A qué estación o lugar vas?")
        }
        return .result(value: text, dialog: "\(text)")
    }
}
