import XCTest
@testable import MetroSD

/// Widgets y Live Activity: etapas de la ventana SIT, último tren, foto del App Group y líneas de tiempo.
/// Hora de Santo Domingo (UTC-4). El 9 de diciembre de 2026 es miércoles.
final class WidgetTests: XCTestCase {
    private func sd(_ s: String) -> Date { ISO8601DateFormatter().date(from: "\(s):00-04:00")! }

    // MARK: Ventana SIT

    func testStageAndRemainingMatchTransitEngine() {
        let start = sd("2026-12-09T08:00")
        let w = SITWindowInfo(startedAt: start, windowMinutes: 90, transfersUsed: 0)
        let urgency: [WindowUrgency: SITStage] = [.normal: .normal, .warning15: .warning15, .critical5: .critical5, .expired: .expired]
        for elapsed in [0, 60, 4499, 4500, 4501, 4799, 4800, 4801, 5099, 5100, 5101, 5399, 5400, 5401, 7200] {
            let now = start.addingTimeInterval(Double(elapsed))
            let engine = TransitEngine.transferWindow(startedAt: start, now: now, windowMinutes: 90)
            XCTAssertEqual(w.stage(at: now), urgency[engine.urgency], "a los \(elapsed) s")
            XCTAssertEqual(w.remainingSeconds(at: now), engine.remainingSeconds, "a los \(elapsed) s")
            XCTAssertEqual(w.isActive(at: now), engine.isActive, "a los \(elapsed) s")
        }
    }

    func testWarningDatesAreFifteenAndFiveMinutesBeforeTheEnd() {
        let start = sd("2026-12-09T08:00")
        let w = SITWindowInfo(startedAt: start, windowMinutes: 90, transfersUsed: 0)
        XCTAssertEqual(w.endsAt, sd("2026-12-09T09:30"))
        XCTAssertEqual(w.warningDate(minutesLeft: 15), sd("2026-12-09T09:15"))
        XCTAssertEqual(w.warningDate(minutesLeft: 5), sd("2026-12-09T09:25"))
        XCTAssertEqual(w.stage(at: w.warningDate(minutesLeft: 15)), .warning15)
        XCTAssertEqual(w.stage(at: w.warningDate(minutesLeft: 5)), .critical5)
        XCTAssertEqual(w.stage(at: w.endsAt), .expired)
        XCTAssertEqual(w.stageChanges(after: sd("2026-12-09T08:25")),
                       [sd("2026-12-09T09:15"), sd("2026-12-09T09:25"), sd("2026-12-09T09:30")])
        XCTAssertEqual(w.stageChanges(after: sd("2026-12-09T09:20")), [sd("2026-12-09T09:25"), sd("2026-12-09T09:30")])
        XCTAssertEqual(w.stageChanges(after: sd("2026-12-09T09:31")), [])
    }

    func testTransfersUsedCountsOnlyFreeTransfersInsideTheWindow() {
        let start = sd("2026-12-09T08:00")
        func act(_ kind: WalletActivity.Kind, _ minutes: Double) -> WalletActivity {
            WalletActivity(id: UUID().uuidString, cardId: "c", cardTitle: "t", title: "", subtitle: "", amountDOP: 0,
                           date: start.addingTimeInterval(minutes * 60), kind: kind)
        }
        let list = [
            act(.transferFree, -5),   // antes de la ventana
            act(.tripSit, 0),         // el pasaje que la abrió
            act(.transferFree, 20),
            act(.topUp, 30),
            act(.transferFree, 60),
            act(.transferFree, 95),   // ya venció
        ]
        XCTAssertEqual(AppState.transfersUsed(in: list, startedAt: start, windowMinutes: 90), 2)
    }

    // MARK: Último tren

    func testBuiltInHoursMatchCommuterAllWeek() {
        // Del domingo 6 al sábado 12 de diciembre de 2026, cada 15 minutos
        let sunday = sd("2026-12-06T00:00")
        for step in 0..<(7 * 24 * 4) {
            let now = sunday.addingTimeInterval(Double(step * 15 * 60))
            let s = Commuter.serviceStatus(now: now)
            XCTAssertEqual(BuiltInHours.lastTrain(.metro, at: now).isOpen, s.metroOpen, "\(now)")
            XCTAssertEqual(BuiltInHours.lastTrain(.teleferico, at: now).isOpen, s.telefericoOpen, "\(now)")
        }
    }

    func testLastTrainTimes() {
        let noon = BuiltInHours.lastTrain(.metro, at: sd("2026-12-09T12:00"))
        XCTAssertTrue(noon.isOpen)
        XCTAssertEqual(noon.lastDeparture, sd("2026-12-09T22:30"))
        XCTAssertNil(noon.opensAt)
        XCTAssertEqual(BuiltInHours.clock(noon.lastDeparture), "10:30 PM")

        let night = BuiltInHours.lastTrain(.metro, at: sd("2026-12-09T23:00"))
        XCTAssertFalse(night.isOpen)
        XCTAssertEqual(night.opensAt, sd("2026-12-10T06:00"))
        XCTAssertEqual(night.lastDeparture, sd("2026-12-10T22:30"))

        let early = BuiltInHours.lastTrain(.metro, at: sd("2026-12-09T05:00"))
        XCTAssertFalse(early.isOpen)
        XCTAssertEqual(early.opensAt, sd("2026-12-09T06:00"))

        // Viernes de noche: el sábado el Metro cierra a las 10:00 PM
        XCTAssertEqual(BuiltInHours.lastTrain(.metro, at: sd("2026-12-11T23:00")).lastDeparture, sd("2026-12-12T22:00"))
        // Sábado de noche: el domingo el Teleférico abre a las 8:00 AM
        let cable = BuiltInHours.lastTrain(.teleferico, at: sd("2026-12-12T21:30"))
        XCTAssertEqual(cable.opensAt, sd("2026-12-13T08:00"))
        XCTAssertEqual(BuiltInHours.clock(cable.lastDeparture), "9:00 PM")
    }

    // MARK: App Group y líneas de tiempo

    func testSnapshotRoundTrip() {
        let suite = "metrosd-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(WidgetSnapshot.load(from: defaults))
        let snapshot = WidgetSnapshot.preview(now: sd("2026-12-09T08:25"))
        snapshot.save(to: defaults)
        XCTAssertEqual(WidgetSnapshot.load(from: defaults), snapshot)
    }

    func testTimelineEntriesChangeOnlyWhenTheWidgetChanges() {
        let now = sd("2026-12-09T08:25")
        let snapshot = WidgetSnapshot.preview(now: now)
        XCTAssertEqual(WidgetTimeline.dates(kind: WidgetKind.favoriteRoute, snapshot: snapshot, now: now), [now])
        XCTAssertEqual(WidgetTimeline.dates(kind: WidgetKind.sitWindow, snapshot: snapshot, now: now),
                       [now, sd("2026-12-09T09:15"), sd("2026-12-09T09:25"), sd("2026-12-09T09:30")])
        XCTAssertEqual(WidgetTimeline.dates(kind: WidgetKind.lastTrain, snapshot: snapshot, now: now),
                       [now, sd("2026-12-09T22:30")])
        XCTAssertEqual(WidgetTimeline.dates(kind: WidgetKind.sitWindow, snapshot: nil, now: now), [now])
        let refresh = WidgetTimeline.refresh(kind: WidgetKind.sitWindow, dates: [now, sd("2026-12-09T09:30")], now: now)
        XCTAssertGreaterThan(refresh, sd("2026-12-09T09:30"))
    }

    func testLiveActivityStateIsCodable() throws {
        let state = SITWindowAttributes.ContentState(
            window: SITWindowInfo(startedAt: sd("2026-12-09T08:00"), windowMinutes: 90, transfersUsed: 2), stage: .warning15)
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(SITWindowAttributes.ContentState.self, from: data), state)
    }

    // MARK: Foto que arma la app

    @MainActor
    func testAppStateSnapshotUsesFavoriteRouteWindowAndStation() {
        let app = AppState()
        let saved = (app.savedRoutes, app.timerStartedAt, app.activity, app.widgetStationId)
        defer { (app.savedRoutes, app.timerStartedAt, app.activity, app.widgetStationId) = saved }

        let start = Date().addingTimeInterval(-25 * 60)
        app.savedRoutes = [SavedRoute(label: "Universidad", originId: "T2_LOS_ALCARRIZOS", destinationId: "L1_AMIN_ABEL",
                                      stepFree: false, busCorridor: false)]
        app.timerStartedAt = start
        app.activity = [
            WalletActivity(id: "a", cardId: "c", cardTitle: "t", title: "", subtitle: "", amountDOP: 0,
                           date: start.addingTimeInterval(10 * 60), kind: .transferFree),
        ]
        app.widgetStationId = nil

        let route = TransitEngine.route(from: "T2_LOS_ALCARRIZOS", to: "L1_AMIN_ABEL", in: app.red)!
        var s = app.widgetSnapshot()
        XCTAssertEqual(s.favorite?.label, "Universidad")
        XCTAssertEqual(s.favorite?.isSaved, true)
        XCTAssertEqual(s.favorite?.fareDOP, route.fareDOP)
        XCTAssertEqual(s.favorite?.lineIds, route.linesUsed)
        XCTAssertEqual(s.favorite?.integrated, route.requires90MinTimer)
        XCTAssertEqual(s.window?.startedAt, start)
        XCTAssertEqual(s.window?.windowMinutes, app.windowMinutes)
        XCTAssertEqual(s.window?.transfersUsed, 1)
        XCTAssertEqual(s.station?.id, "T2_LOS_ALCARRIZOS")
        XCTAssertEqual(s.station?.mode, .teleferico)

        app.widgetStationId = "L1_JUAN_PABLO_DUARTE"
        app.timerStartedAt = nil
        s = app.widgetSnapshot()
        XCTAssertEqual(s.station?.id, "L1_JUAN_PABLO_DUARTE")
        XCTAssertEqual(s.station?.mode, .metro)
        XCTAssertNotNil(s.station?.schedule)
        XCTAssertFalse(s.station?.holidays?.isEmpty ?? true)
        XCTAssertNil(s.window)
    }

    func testBuiltInHoursForStationUsesLineScheduleAndHolidays() {
        let t1Station = WidgetSnapshot.Station(
            id: "T1_GUALEY",
            name: "Gualey",
            lineId: "T1",
            lineColorHex: "#0284C7",
            mode: .teleferico,
            schedule: [
                .init(days: ["weekday"], open: "06:00", close: "22:30"),
                .init(days: ["saturday"], open: "06:00", close: "21:00"),
                .init(days: ["sunday"], open: "08:00", close: "21:00"),
            ],
            holidays: ["2026-12-25"]
        )
        // Viernes 9:15 PM: T1 sigue abierto hasta las 10:30 PM
        let friNight = BuiltInHours.lastTrain(for: t1Station, at: sd("2026-12-11T21:15"))
        XCTAssertTrue(friNight.isOpen)
        XCTAssertEqual(friNight.lastDeparture, sd("2026-12-11T22:30"))

        // Sábado 9:15 PM: T1 cerró 9:00 PM y abre domingo 8:00 AM
        let satNight = BuiltInHours.lastTrain(for: t1Station, at: sd("2026-12-12T21:15"))
        XCTAssertFalse(satNight.isOpen)
        XCTAssertEqual(satNight.opensAt, sd("2026-12-13T08:00"))

        // Viernes feriado 25 dic 9:15 PM: horario de domingo/feriado (cierra 9:00 PM)
        let holidayNight = BuiltInHours.lastTrain(for: t1Station, at: sd("2026-12-25T21:15"))
        XCTAssertFalse(holidayNight.isOpen)
    }
}
