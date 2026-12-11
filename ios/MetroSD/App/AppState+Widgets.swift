import Combine
import Foundation
import WidgetKit

/// Datos para los widgets (App Group) y la Live Activity de la ventana SIT
extension AppState {
    /// Transbordos gratuitos registrados dentro de la ventana que empezó en `startedAt`
    nonisolated static func transfersUsed(in activity: [WalletActivity], startedAt: Date, windowMinutes: Int) -> Int {
        let end = startedAt.addingTimeInterval(Double(windowMinutes * 60))
        return activity.filter { $0.kind == .transferFree && $0.date >= startedAt && $0.date <= end }.count
    }

    var sitWindow: SITWindowInfo? {
        guard let start = timerStartedAt else { return nil }
        return SITWindowInfo(startedAt: start, windowMinutes: windowMinutes,
                             transfersUsed: Self.transfersUsed(in: activity, startedAt: start, windowMinutes: windowMinutes))
    }

    /// Estación del widget de último tren: la elegida en Ajustes o, si no, el origen de la ruta favorita
    var widgetStation: Station? {
        if let id = widgetStationId, let st = red.station(id) { return st }
        return red.station(savedRoutes.first?.originId ?? originId)
    }

    func widgetSnapshot() -> WidgetSnapshot {
        var favorite: WidgetSnapshot.FavoriteRoute?
        let saved = savedRoutes.first
        let options = RouteOptions(requireStepFree: saved?.stepFree ?? requireStepFree,
                                   includeBusCorridor: saved?.busCorridor ?? includeBusCorridor)
        if let r = TransitEngine.route(from: saved?.originId ?? originId, to: saved?.destinationId ?? destinationId,
                                       options: options, in: red) {
            favorite = .init(label: saved?.label ?? t("A \(r.destination.officialName)", "To \(r.destination.officialName)"),
                             originName: r.origin.officialName, destinationName: r.destination.officialName,
                             fareDOP: r.fareDOP, minutes: r.totalMinutes, lineIds: r.linesUsed,
                             lineColorHexes: r.linesUsed.map { red.line($0)?.colorHex ?? "#64748B" },
                             integrated: r.requires90MinTimer, isSaved: saved != nil)
        }
        let station = widgetStation.map {
            WidgetSnapshot.Station(id: $0.id, name: $0.officialName, lineId: $0.lineId,
                                   lineColorHex: red.line($0.lineId)?.colorHex ?? "#64748B",
                                   mode: $0.isTeleferico ? .teleferico : .metro)
        }
        return WidgetSnapshot(lang: lang.rawValue, favorite: favorite, window: sitWindow, station: station)
    }

    /// Guarda la foto para los widgets y los recarga solo si cambió
    func publishWidgets() {
        let snapshot = widgetSnapshot()
        guard snapshot != WidgetSnapshot.load() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Cualquier cambio del estado se refleja en los widgets medio segundo después
    func startWidgetSync() -> AnyCancellable {
        objectWillChange
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.publishWidgets() }
    }

    /// Al abrir la app o volver a ella
    func refreshWidgetsAndLiveActivity() {
        publishWidgets()
        LiveWindow.reconcile(sitWindow, lang: lang)
    }
}
