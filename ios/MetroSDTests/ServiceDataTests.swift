import XCTest
@testable import MetroSD

/// servicio.json y lo que se calcula con él. Hora de Santo Domingo (UTC-4):
/// 9 dic 2026 es miércoles, 12 dic sábado y 13 dic domingo.
final class ServiceDataTests: XCTestCase {
    private let red = TransitNetwork.bundled
    private let data = ServiceData.bundled

    private func sd(_ day: Int, _ hhmm: String) -> Date {
        ISO8601DateFormatter().date(from: String(format: "2026-12-%02dT%@:00-04:00", day, hhmm))!
    }
    private func line(_ id: String) -> LineService { data.line(id)! }

    private func variant(_ edit: (inout [String: Any]) -> Void) -> ServiceData {
        var obj = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(data)) as! [String: Any]
        edit(&obj)
        return try! JSONDecoder().decode(ServiceData.self, from: JSONSerialization.data(withJSONObject: obj))
    }

    // MARK: Datos empaquetados

    func testBundledIsUsableWithNetwork() {
        XCTAssertTrue(data.isUsable(with: red))
        let required = [
            "L1", "L2", "L2C", "T1", "T2",
            "SIT_NC", "SIT_WC", "SIT_CG", "SIT_IN",
            "OMSA_27", "OMSA_JFK", "OMSA_LUP", "OMSA_LIN", "OMSA_CJB", "OMSA_NB", "OMSA_DS", "OMSA_EBUS",
        ]
        for id in required { XCTAssertNotNil(data.line(id), id) }
    }

    func testContactlessPilotStationsExist() {
        XCTAssertEqual(data.contactless.stationIds.count, 11)
        for id in data.contactless.stationIds { XCTAssertNotNil(red.station(id), id) }
        XCTAssertTrue(data.acceptsContactless("T1_CHARLES_DE_GAULLE"))
        XCTAssertFalse(data.acceptsContactless("L1_JUAN_PABLO_DUARTE"))
    }

    func testReferencedStationsAndSourcesExist() {
        for l in data.lines {
            XCTAssertNotNil(data.source(l.hoursSource), l.hoursSource)
            for h in l.headways { XCTAssertNotNil(data.source(h.source), h.source) }
            for t in l.lastTrains {
                XCTAssertNotNil(red.station(t.stationId), t.stationId)
                XCTAssertNotNil(red.station(t.towardsStationId), t.towardsStationId)
            }
        }
        for s in data.fares.sources + data.contactless.sources { XCTAssertNotNil(data.source(s), s) }
    }

    /// La tarifa de servicio.json y la del motor de rutas (red.json) no pueden contradecirse
    func testFaresAgreeWithNetwork() {
        XCTAssertEqual(data.fares.metroSingleDOP, 20)
        XCTAssertEqual(data.fares.metroSingleDOP, red.fareRules.metroSingle.amountDOP)
        XCTAssertEqual(data.fares.integratedCapDOP, 35)
        XCTAssertEqual(data.fares.integratedCapDOP, red.fareRules.integratedSit.amountDOP)
        XCTAssertEqual(data.fares.integratedWindowMinutes, red.fareRules.integratedSit.transferWindowMinutes)
        XCTAssertEqual(data.fares.integratedMaxEntries, 3)
    }

    // MARK: Abierta / cerrada

    func testMetroWeekdayHours() {
        XCTAssertTrue(LiveService.status(of: line("L1"), at: sd(9, "06:30")).isOpen)
        let early = LiveService.status(of: line("L1"), at: sd(9, "05:59"))
        XCTAssertFalse(early.isOpen)
        XCTAssertEqual(early.minutesToOpen, 1)
        XCTAssertEqual(early.opensAt, "06:00")
        XCTAssertFalse(LiveService.status(of: line("L1"), at: sd(9, "22:30")).isOpen)
        XCTAssertEqual(LiveService.status(of: line("L1"), at: sd(9, "22:00")).minutesToClose, 30)
    }

    func testWeekendClosesAtTen() {
        XCTAssertFalse(LiveService.status(of: line("L2"), at: sd(12, "22:15")).isOpen)
        XCTAssertTrue(LiveService.status(of: line("L2"), at: sd(12, "21:59")).isOpen)
    }

    func testCableCarSundayOpensAtEight() {
        let s = LiveService.status(of: line("T1"), at: sd(13, "07:00"))
        XCTAssertFalse(s.isOpen)
        XCTAssertEqual(s.minutesToOpen, 60)
        XCTAssertTrue(LiveService.status(of: line("T2"), at: sd(13, "08:00")).isOpen)
    }

    func testAfterCloseOpensNextDay() {
        let wed = LiveService.status(of: line("L1"), at: sd(9, "23:30"))
        XCTAssertEqual(wed.minutesToOpen, 30 + 6 * 60)
        // Sábado 23:00 → el domingo el Teleférico abre a las 8:00
        let sat = LiveService.status(of: line("T1"), at: sd(12, "23:00"))
        XCTAssertEqual(sat.minutesToOpen, 60 + 8 * 60)
        XCTAssertEqual(sat.opensAt, "08:00")
    }

    // MARK: Intervalos

    func testPeakIntervalIsOfficial() {
        let peak = LiveService.status(of: line("L1"), at: sd(9, "08:00"))
        XCTAssertEqual(peak.headway?.seconds, 160)
        XCTAssertEqual(peak.headway?.status, .official)
        XCTAssertEqual(peak.maxWaitMinutes, 3)
        let midday = LiveService.status(of: line("L1"), at: sd(9, "12:00"))
        XCTAssertEqual(midday.headway?.status, .estimated)
        XCTAssertEqual(LiveService.status(of: line("L2"), at: sd(12, "12:00")).headway?.status, .estimated)
    }

    func testCableCarIsContinuous() {
        let s = LiveService.status(of: line("T1"), at: sd(9, "12:00"))
        XCTAssertTrue(s.continuous)
        XCTAssertNil(s.maxWaitMinutes)
        XCTAssertTrue(LiveService.passes(at: red.station("T1_GUALEY")!, line: line("T1"), red: red, now: sd(9, "12:00")).isEmpty)
    }

    // MARK: Próximos pasos estimados

    func testPassesBothDirectionsInOrder() {
        let now = sd(9, "08:00")
        let p = LiveService.passes(at: red.station("L1_JUAN_PABLO_DUARTE")!, line: line("L1"), red: red, now: now)
        XCTAssertEqual(Set(p.map(\.towards.id)), ["L1_CENTRO_DE_LOS_HEROES", "L1_MAMA_TINGO"])
        for d in p {
            XCTAssertEqual(d.times.count, 3)
            XCTAssertGreaterThanOrEqual(d.times[0], DayClock.seconds(now))
            XCTAssertEqual(d.times, d.times.sorted())
            XCTAssertEqual(d.times[1] - d.times[0], 160)
        }
    }

    func testTerminalHasOneDirection() {
        let p = LiveService.passes(at: red.station("L1_MAMA_TINGO")!, line: line("L1"), red: red, now: sd(9, "12:00"))
        XCTAssertEqual(p.map(\.towards.id), ["L1_CENTRO_DE_LOS_HEROES"])
    }

    func testPassesStopAtPublishedLastTrain() {
        let p = LiveService.passes(at: red.station("L1_JUAN_PABLO_DUARTE")!, line: line("L1"), red: red, now: sd(9, "22:46"))
        let south = p.first { $0.towards.id == "L1_CENTRO_DE_LOS_HEROES" }!
        XCTAssertEqual(south.lastTrain?.time, "22:49")
        XCTAssertTrue(south.times.allSatisfy { $0 <= (22 * 60 + 49) * 60 })
        let north = p.first { $0.towards.id == "L1_MAMA_TINGO" }!
        XCTAssertTrue(north.times.isEmpty, "el último hacia Mamá Tingó sale 22:44")
    }

    // MARK: Tarifa del viaje

    func testMetroOnlyBreakdown() {
        let r = TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES", options: RouteOptions(), in: red)!
        let b = FareCalculator.breakdown(for: r, fares: data.fares)
        XCTAssertFalse(b.integrated)
        XCTAssertEqual(b.totalDOP, 20)
        XCTAssertEqual(b.items.map(\.amountDOP), [20])
        XCTAssertEqual(b.multi10PerTripDOP, 18.5)
        XCTAssertEqual(b.multi20PerTripDOP, 18)
    }

    func testIntegratedBreakdownNeverPassesTheCap() {
        let r = TransitEngine.route(from: "T2_LOS_ALCARRIZOS", to: "L1_AMIN_ABEL", options: RouteOptions(), in: red)!
        let b = FareCalculator.breakdown(for: r, fares: data.fares)
        XCTAssertTrue(b.integrated)
        XCTAssertEqual(b.totalDOP, 35)
        XCTAssertEqual(b.items.reduce(0) { $0 + $1.amountDOP }, 35)
        XCTAssertEqual(b.items.map(\.amountDOP), [20, 15])
    }

    /// "Corredor SIT" en una ruta solo de Metro: los buses alimentadores completan el tope
    func testFeederCorridorBreakdown() {
        let r = TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES",
                                    options: RouteOptions(includeBusCorridor: true), in: red)!
        let b = FareCalculator.breakdown(for: r, fares: data.fares)
        XCTAssertTrue(b.integrated)
        XCTAssertEqual(b.items.map(\.amountDOP), [20, 15])
    }

    // MARK: Antigüedad de los datos

    func testFreshnessWarnsAfterSixtyDays() {
        XCTAssertEqual(DataFreshness.days(since: "2026-12-11", now: sd(11, "23:59")), 0)
        XCTAssertFalse(DataFreshness.isStale("2026-12-11", now: ISO8601DateFormatter().date(from: "2027-02-09T12:00:00-04:00")!, after: 60))
        XCTAssertTrue(DataFreshness.isStale("2026-12-11", now: ISO8601DateFormatter().date(from: "2027-02-10T12:00:00-04:00")!, after: 60))
        XCTAssertEqual(DataFreshness.display("2026-12-11", lang: .es), "11 dic 2026")
    }

    // MARK: Avisos y actualización remota

    func testRemoteNoticeWindowAndBanner() {
        let withNotice = variant { o in
            o["notices"] = [[
                "id": "t2-mant", "severity": "closure", "lineIds": ["T2"],
                "titleEs": "Teleférico T2 en mantenimiento", "titleEn": "T2 under maintenance",
                "bodyEs": "Buses OMSA cubren la ruta.", "bodyEn": "OMSA buses cover the route.",
                "startsAt": "2026-12-12T06:00:00-04:00", "endsAt": "2026-12-14T00:00:00-04:00",
            ]]
        }
        XCTAssertTrue(LiveService.activeNotices(withNotice, at: sd(9, "12:00")).isEmpty)
        XCTAssertEqual(LiveService.activeNotices(withNotice, lines: ["T2"], at: sd(12, "12:00")).map(\.id), ["t2-mant"])
        XCTAssertTrue(LiveService.activeNotices(withNotice, lines: ["L1"], at: sd(12, "12:00")).isEmpty)
        let a = ServiceAlert.make(now: sd(12, "12:00"), lang: .es, lines: ["T2", "L2C"], service: withNotice)
        XCTAssertEqual(a?.kind, .notice(.closure))
        XCTAssertEqual(a?.title, "Teleférico T2 en mantenimiento")
    }

    func testOMSAHolidayNoticesJanuary2027() throws {
        let parse: (String) -> Date = { ISO8601DateFormatter().date(from: $0)! }
        let newYear = LiveService.activeNotices(data, lines: ["OMSA_27"], at: parse("2027-01-01T12:00:00-04:00"))
        XCTAssertEqual(newYear.map(\.id), ["horario-navidad-2026"])
        XCTAssertTrue(try XCTUnwrap(newYear.first).bodyEs.contains("autobuses de la OMSA, 7:00 a. m. a 9:00 p. m."))

        let reyesDay = parse("2027-01-04T12:00:00-04:00")
        let reyes = LiveService.activeNotices(data, lines: ["OMSA_27", "OMSA_EBUS"], at: reyesDay)
        XCTAssertEqual(reyes.map(\.id), ["horario-omsa-reyes-2027"])
        XCTAssertEqual(ServiceAlert.make(now: reyesDay, lang: .es, lines: ["L1", "OMSA_27"], service: data)?.kind, .notice(.warning))
        XCTAssertTrue(LiveService.activeNotices(data, lines: ["L1"], at: reyesDay).isEmpty)
        XCTAssertTrue(LiveService.activeNotices(data, at: parse("2027-01-02T00:00:00-04:00")).isEmpty)
        XCTAssertTrue(LiveService.activeNotices(data, at: parse("2027-01-05T00:00:00-04:00")).isEmpty)
    }

    func testWeekendLastTrainAndHolidaysAndStationNotices() {
        let weekendNorth = line("L1").lastTrains.first {
            $0.stationId == "L1_JUAN_PABLO_DUARTE" && $0.towardsStationId == "L1_MAMA_TINGO" && $0.days.contains(.saturday)
        }
        XCTAssertEqual(weekendNorth?.time, "22:14")

        // 25 dic 2026 (viernes feriado) debe usar horario de domingo/feriado
        let christmas = ISO8601DateFormatter().date(from: "2026-12-25T19:00:00-04:00")!
        let holidays = data.holidays ?? []
        let metroStatus = LiveService.status(of: line("L1"), at: christmas, holidays: holidays)
        XCTAssertTrue(metroStatus.isHoliday)
        XCTAssertEqual(metroStatus.today?.close, "22:00")
        let t1Status = LiveService.status(of: line("T1"), at: christmas, holidays: holidays)
        XCTAssertEqual(t1Status.today?.close, "21:00")

        // Aviso específico de estación y prioridad de cierre urgente sobre cierre parcial nocturno
        let withStationClosure = variant { o in
            o["notices"] = [[
                "id": "l1-jpd", "severity": "closure", "lineIds": ["L1"], "stationIds": ["L1_JUAN_PABLO_DUARTE"],
                "titleEs": "Acceso cerrado en Duarte", "titleEn": "Entrance closed at Duarte",
                "bodyEs": "Usa entrada sur.", "bodyEn": "Use south entrance.",
            ]]
        }
        XCTAssertEqual(LiveService.activeNotices(withStationClosure, lines: ["L1"], stationId: "L1_JUAN_PABLO_DUARTE", at: sd(9, "22:15")).count, 1)
        XCTAssertTrue(LiveService.activeNotices(withStationClosure, lines: ["L1"], stationId: "L1_MAMA_TINGO", at: sd(9, "22:15")).isEmpty)
        let alert = ServiceAlert.make(now: sd(9, "22:15"), lang: .es, service: withStationClosure)
        XCTAssertEqual(alert?.kind, .notice(.closure))
    }

    func testSyncAcceptsOnlyNewerUsableData() throws {
        // Incrementa la revisión del feed empaquetado (yyyy.MM.dd-revisión)
        // para no depender de una fecha concreta de servicio.json.
        let parts = data.version.split(separator: "-", maxSplits: 1)
        XCTAssertEqual(parts.count, 2)
        let revision = try XCTUnwrap(parts.count == 2 ? Int(parts[1]) : nil,
                                     "Versión de servicio inválida: \(data.version)")
        let (nextRevision, overflow) = revision.addingReportingOverflow(1)
        XCTAssertFalse(overflow, "No se puede incrementar la revisión del feed")
        let newerVersion = "\(parts[0])-\(nextRevision)"

        let newer = variant { $0["version"] = newerVersion }
        XCTAssertTrue(ServiceSync.accepts(service: newer, over: data, red: red))
        XCTAssertFalse(ServiceSync.accepts(service: data, over: newer, red: red))
        XCTAssertFalse(ServiceSync.accepts(service: data, over: data, red: red))

        let futureSchema = variant { $0["version"] = newerVersion; $0["schema"] = ServiceData.supportedSchema + 1 }
        XCTAssertTrue(futureSchema.isNewer(than: data))
        XCTAssertFalse(ServiceSync.accepts(service: futureSchema, over: data, red: red))
        let unknownLine = variant { o in
            o["version"] = newerVersion
            var lines = o["lines"] as! [[String: Any]]
            lines[0]["lineId"] = "L9"
            o["lines"] = lines
        }
        XCTAssertTrue(unknownLine.isNewer(than: data))
        XCTAssertFalse(ServiceSync.accepts(service: unknownLine, over: data, red: red))
        XCTAssertFalse(ServiceSync.accepts(network: red, over: red), "misma fecha de verificación: no se reemplaza")
    }
}
