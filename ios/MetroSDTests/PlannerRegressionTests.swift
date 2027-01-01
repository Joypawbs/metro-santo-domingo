import XCTest
@testable import MetroSD

final class PlannerRegressionTests: XCTestCase {
    private let red = TransitNetwork.bundled

    func testStationSearchUsesExactLineCodesBeforePartialMatches() {
        for (query, line) in [(" l2 ", "L2"), ("o27", "OMSA_27"), ("EBus", "OMSA_EBUS")] {
            let results = StationSearch.results(for: query, in: red)
            XCTAssertFalse(results.isEmpty)
            XCTAssertEqual(results, red.stations.filter { $0.lineId == line })
        }
        XCTAssertEqual(StationSearch.results(for: " \n ", in: red), red.stations)
        XCTAssertTrue(StationSearch.results(for: "zzzzzzzzz", in: red).isEmpty)
    }

    func testStationSearchPreservesAliasesAndRelevanceWithoutDuplicates() {
        XCTAssertEqual(StationSearch.results(for: "UASD", in: red).first?.id, "L1_AMIN_ABEL")
        XCTAssertEqual(StationSearch.results(for: " Mama   Tingo ", in: red).first?.id, "L1_MAMA_TINGO")
        let matches = StationSearch.results(for: "Juan Pablo Duarte", in: red).map(\.id)
        XCTAssertTrue(matches.contains("L1_JUAN_PABLO_DUARTE"))
        XCTAssertTrue(matches.contains("L2_JUAN_PABLO_DUARTE"))
        XCTAssertEqual(matches.count, Set(matches).count)
    }

    @MainActor
    func testLegacyShortcutAndRoundTripWithOptions() throws {
        let legacy = Data(#"{"id":"CASA","labelEs":"Casa","labelEn":"Home","originId":"L1_MAMA_TINGO","destinationId":"L1_AMIN_ABEL"}"#.utf8)
        let shortcut = try JSONDecoder().decode(FrequentShortcut.self, from: legacy)
        let app = AppState(red: red)
        let previous = (app.originId, app.destinationId, app.requireStepFree, app.includeBusCorridor, app.shortcuts)
        defer {
            app.originId = previous.0
            app.destinationId = previous.1
            app.requireStepFree = previous.2
            app.includeBusCorridor = previous.3
            app.shortcuts = previous.4
        }
        app.shortcuts = [shortcut]
        app.requireStepFree = true
        app.includeBusCorridor = true
        app.apply(shortcut)
        XCTAssertTrue(app.requireStepFree)
        XCTAssertFalse(app.includeBusCorridor)
        XCTAssertEqual(app.currentRoute?.fareDOP, 20)

        app.includeBusCorridor = true
        app.updateShortcut(shortcut)
        let data = try JSONEncoder().encode(app.shortcuts)
        let restored = try XCTUnwrap(JSONDecoder().decode([FrequentShortcut].self, from: data).first)
        app.requireStepFree = false
        app.includeBusCorridor = false
        XCTAssertFalse(restored.matches(origin: app.originId, destination: app.destinationId, options: app.routeOptions))
        app.apply(restored)
        XCTAssertTrue(app.requireStepFree)
        XCTAssertTrue(app.includeBusCorridor)
        XCTAssertTrue(restored.matches(origin: app.originId, destination: app.destinationId, options: app.routeOptions))
    }

    @MainActor
    func testIdenticalEndpointsCannotStartTrip() throws {
        let app = AppState(red: red)
        let route = try XCTUnwrap(TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_MAMA_TINGO", in: red))
        app.startTrip(route)
        XCTAssertNil(app.activeTrip)
        XCTAssertNil(app.mapRoute)
    }

    @MainActor
    func testDelayedLocationCannotUndoProgressOrReviveTrip() throws {
        let app = AppState(red: red)
        let route = try XCTUnwrap(TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_AMIN_ABEL", in: red))
        app.startTrip(route)
        let start = try XCTUnwrap(app.activeTrip)
        app.advanceTrip()
        app.startTrip(route)
        app.applyTripLocation(route.origin.coordinates, requestedFor: start)
        XCTAssertEqual(app.activeTrip?.currentIndex, 1)
        let current = try XCTUnwrap(app.activeTrip)
        app.endTrip()
        app.applyTripLocation(route.destination.coordinates, requestedFor: current)
        XCTAssertNil(app.activeTrip)
    }

    @MainActor
    func testDuarteTransferKeepsSelectedPlatformAtSharedCoordinates() throws {
        let app = AppState(red: red)
        let route = try XCTUnwrap(TransitEngine.route(from: "L1_JUAN_PABLO_DUARTE", to: "L2_JUAN_PABLO_DUARTE", in: red))
        app.startTrip(route)
        app.advanceTrip()
        let current = try XCTUnwrap(app.activeTrip)
        app.applyTripLocation(route.destination.coordinates, requestedFor: current)
        XCTAssertEqual(app.activeTrip?.currentStation.id, route.destination.id)
    }

    func testWalletRejectsInvalidBalancesAndBankTopUps() throws {
        for invalid in [Double.nan, .infinity, .greatestFiniteMagnitude, -1] {
            XCTAssertFalse(WalletLogic.validBalance(invalid))
            XCTAssertEqual(WalletLogic.normalizedBalance(invalid), 0)
        }
        XCTAssertEqual(WalletLogic.normalizedBalance(35.528), 35.53, accuracy: 0.001)
        let bank = WalletLogic.newCard(title: "Test", last4: "1234", type: .bank, theme: .blue, balance: 0)
        let quick = WalletLogic.topUp(cards: [bank], cardId: bank.id, option: try XCTUnwrap(TopUpOption.all.first))
        let custom = WalletLogic.topUpCustom(cards: [bank], cardId: bank.id, amountDOP: 100)
        XCTAssertNil(quick.activity)
        XCTAssertNil(custom.activity)
        XCTAssertEqual(quick.cards, [bank])
        XCTAssertEqual(custom.cards, [bank])
    }
}
