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
                             fareDOP: r.fareDOP, partialFare: r.partialFare, minutes: r.totalMinutes, lineIds: r.linesUsed,
                             lineColorHexes: r.linesUsed.map { red.line($0)?.colorHex ?? "#64748B" },
                             integrated: r.requires90MinTimer, isSaved: saved != nil)
        }
        let station = widgetStation.map { st in
            let schedule = service.line(st.lineId)?.hours.map {
                WidgetSnapshot.DaySchedule(days: $0.days.map(\.rawValue), open: $0.open, close: $0.close)
            }
            return WidgetSnapshot.Station(id: st.id, name: st.officialName, lineId: st.lineId,
                                          lineColorHex: red.line(st.lineId)?.colorHex ?? "#64748B",
                                          mode: st.isBus ? .bus : (st.isTeleferico ? .teleferico : .metro),
                                          schedule: schedule, holidays: service.holidays)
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

    /// Al abrir la app o volver a ella: incorpora cambios hechos desde widgets/Siri/Control Center
    func refreshWidgetsAndLiveActivity() {
        if let rec = SITWindowStore.load() {
            let localUpdated = LocalStore.load(Date.self, "timerUpdatedAt") ?? .distantPast
            if rec.updatedAt > localUpdated {
                if let w = rec.window, w.isActive(at: .now) {
                    timerStartedAt = w.startedAt
                    let existing = Self.transfersUsed(in: activity, startedAt: w.startedAt, windowMinutes: windowMinutes)
                    if w.transfersUsed > existing {
                        let stamped = min(w.endsAt, max(w.startedAt, rec.updatedAt))
                        for _ in 0..<(w.transfersUsed - existing) {
                            activity.insert(
                                WalletActivity(
                                    id: "act_\(UUID().uuidString)",
                                    cardId: selectedCard?.id ?? "sit_widget",
                                    cardTitle: selectedCard?.title ?? t("Ventana SIT", "SIT window"),
                                    title: t("Transbordo gratuito · Widget", "Free transfer · Widget"),
                                    subtitle: t("Registrado desde widget o pantalla bloqueada",
                                                "Recorded from widget or Lock Screen"),
                                    amountDOP: 0,
                                    date: stamped,
                                    kind: .transferFree
                                ),
                                at: 0
                            )
                        }
                        activity = Array(activity.prefix(30))
                    }
                    Task { await WindowAlerts.schedule(start: w.startedAt, windowMinutes: windowMinutes, lang: lang, requestPermission: false) }
                } else if rec.window == nil {
                    timerStartedAt = nil
                    WindowAlerts.cancel()
                }
                LocalStore.save(rec.updatedAt, "timerUpdatedAt")
            }
        }
        publishWidgets()
        LiveWindow.reconcile(sitWindow, lang: lang)
    }
}
