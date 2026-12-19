import Foundation

/// App Group que comparten la app y la extensión de widgets
enum AppGroup {
    static let id = "group.com.joypawbs.metrosd"
    /// Sin el permiso del App Group (IPA instalada sin volver a firmar con él) cae en los ajustes propios
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
}

enum WidgetKind {
    static let favoriteRoute = "MetroSDFavoriteRoute"
    static let sitWindow = "MetroSDSITWindow"
    static let lastTrain = "MetroSDLastTrain"
    static let sitControl = "MetroSDSITWindowControl"
}

/// Estado persistido de la ventana SIT compartido entre app, widgets, Siri y Control Center
struct SITWindowRecord: Codable, Equatable, Sendable {
    var window: SITWindowInfo?
    var updatedAt: Date
}

enum SITWindowStore {
    static let storageKey = "sitWindowState.v1"

    static func load(from defaults: UserDefaults = AppGroup.defaults) -> SITWindowRecord? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(SITWindowRecord.self, from: data)
    }

    static func save(_ window: SITWindowInfo?, at date: Date = .now, to defaults: UserDefaults = AppGroup.defaults) {
        let rec = SITWindowRecord(window: window, updatedAt: date)
        if let data = try? JSONEncoder().encode(rec) { defaults.set(data, forKey: storageKey) }
    }
}

/// Lo que la app deja en el App Group para los widgets. Solo datos ya calculados en la app:
/// la extensión no carga red.json ni el motor de rutas.
struct WidgetSnapshot: Codable, Hashable, Sendable {
    struct FavoriteRoute: Codable, Hashable, Sendable {
        var label: String
        var originName: String
        var destinationName: String
        var fareDOP: Int
        var partialFare: Bool? = nil
        var minutes: Int
        var lineIds: [String]
        var lineColorHexes: [String]
        /// Tarifa integrada SIT (la que abre la ventana de 90 minutos)
        var integrated: Bool
        /// false: no hay rutas guardadas y se muestra la del planificador
        var isSaved: Bool
    }

    struct DaySchedule: Codable, Hashable, Sendable {
        var days: [String]
        var open: String
        var close: String
    }

    struct Station: Codable, Hashable, Sendable {
        var id: String
        var name: String
        var lineId: String
        var lineColorHex: String
        var mode: ServiceMode
        var schedule: [DaySchedule]? = nil
        var holidays: [String]? = nil
    }

    /// "es" o "en"
    var lang: String
    var favorite: FavoriteRoute?
    var window: SITWindowInfo?
    var station: Station?
}

extension WidgetSnapshot {
    static let storageKey = "widgetSnapshot.v1"

    static func load(from defaults: UserDefaults = AppGroup.defaults) -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to defaults: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    /// Vista previa de la galería de widgets (datos de ejemplo de la red, nada personal)
    static func preview(now: Date = .now) -> WidgetSnapshot {
        WidgetSnapshot(
            lang: "es",
            favorite: FavoriteRoute(label: "Universidad", originName: "Los Alcarrizos (T2)", destinationName: "Amín Abel Hasbún",
                                    fareDOP: 35, minutes: 41, lineIds: ["T2", "L2", "L1"],
                                    lineColorHexes: ["#7C3AED", "#16A34A", "#0055A5"], integrated: true, isSaved: true),
            window: SITWindowInfo(startedAt: now.addingTimeInterval(-25 * 60), windowMinutes: 90, transfersUsed: 1),
            station: Station(id: "L1_JUAN_PABLO_DUARTE", name: "Juan Pablo Duarte", lineId: "L1",
                             lineColorHex: "#0055A5", mode: .metro))
    }
}

/// Fechas de las entradas de cada widget: solo cuando cambia lo que se ve. Los relojes van con
/// Text(timerInterval:) y Text(_, style: .relative), que el sistema actualiza solo.
enum WidgetTimeline {
    static func dates(kind: String, snapshot: WidgetSnapshot?, now: Date) -> [Date] {
        var extra: [Date] = []
        switch kind {
        case WidgetKind.sitWindow:
            extra = snapshot?.window?.stageChanges(after: now) ?? []
        case WidgetKind.lastTrain:
            if let station = snapshot?.station {
                let lt = BuiltInHours.lastTrain(for: station, at: now)
                extra = [lt.lastDeparture, lt.opensAt].compactMap { $0 }.filter { $0 > now }
            }
        default:
            break
        }
        return [now] + extra.sorted()
    }

    /// Cuándo pedir otra línea de tiempo (la app además recarga los widgets al cambiar sus datos)
    static func refresh(kind: String, dates: [Date], now: Date) -> Date {
        let last = dates.last ?? now
        return max(last.addingTimeInterval(60), now.addingTimeInterval(kind == WidgetKind.lastTrain ? 3600 : 6 * 3600))
    }
}
