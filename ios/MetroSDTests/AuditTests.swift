import XCTest
@testable import MetroSD

final class AuditTests: XCTestCase {
    private let red = TransitNetwork.bundled

    func testAccessibleLocalAssistant() async {
        let accessible = await Gemini.chat("De Mamá Tingó a BlueMall", history: [], mode: .fast, location: nil,
                                          requireStepFree: true, allowCloud: false, red: red)
        XCTAssertEqual(accessible.route?.isFullyStepFree, true)
        for query in ["De Mamá Tingó a Jardín Botánico", "De Plaza de la Bandera a Los Alcarrizos"] {
            XCTAssertNotNil(TransitEngine.offlineAnswer(query, in: red).matchedRoute)
            let reply = await Gemini.chat(query, history: [], mode: .fast, location: nil,
                                          requireStepFree: true, allowCloud: false, red: red)
            XCTAssertNil(reply.route?.destination.id)
        }
    }

    func testFares() throws {
        let fares = ServiceData.bundled.fares
        let bus = try XCTUnwrap(TransitEngine.route(from: "OMSA_LIN_FERIA", to: "L1_CENTRO_DE_LOS_HEROES", in: red))
        XCTAssertEqual(FareCalculator.breakdown(for: bus, fares: fares).items.map(\.amountDOP), [15, 20])
        let same = try XCTUnwrap(TransitEngine.route(from: bus.origin.id, to: bus.origin.id, in: red))
        XCTAssertEqual(FareCalculator.breakdown(for: same, fares: fares).totalDOP, 0)
        XCTAssertFalse(same.requires90MinTimer)
        let long = try XCTUnwrap(TransitEngine.route(from: "L1_MAMA_TINGO", to: "T2_LOS_ALCARRIZOS",
                                                     options: RouteOptions(includeBusCorridor: true), in: red))
        XCTAssertTrue(long.partialFare)
        XCTAssertTrue(FareCalculator.breakdown(for: long, fares: fares).partial)
        let express = try XCTUnwrap(red.station("T2_LOS_ALCARRIZOS")?.connections.first {
            $0.targetStationId == "L2_MARIA_MONTEZ"
        })
        XCTAssertTrue(express.corridorName?.contains("→") == true)
        XCTAssertEqual(long.integratedTurnstileTransfersCount, 3)
        XCTAssertTrue(long.fareExplanationEs.contains("Confirma"))
    }

    @MainActor
    func testEraseAndReload() {
        let app = AppState()
        app.originId = "L1_MAMA_TINGO"
        app.destinationId = "L2_MARIA_MONTEZ"
        app.eraseAll()
        let restored = AppState()
        XCTAssertEqual(restored.originId, "T2_LOS_ALCARRIZOS")
        XCTAssertEqual(restored.destinationId, "L1_AMIN_ABEL")
    }

    func testRoutingCost() {
        let start = Date()
        for station in red.stations {
            _ = TransitEngine.route(from: "L1_MAMA_TINGO", to: station.id,
                                    options: RouteOptions(includeBusCorridor: true), in: red)
        }
        print("GOLDEN benchmark routes=\(red.stations.count) seconds=\(Date().timeIntervalSince(start))")
    }
}
