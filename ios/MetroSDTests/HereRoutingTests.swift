import XCTest
@testable import MetroSD

/// "Desde donde estoy…": la ubicación solo cambia el origen; la ruta la calcula el motor de siempre
final class HereRoutingTests: XCTestCase {
    private let red = TransitNetwork.bundled

    func testDetectsPhrases() {
        XCTAssertTrue(HereRouting.mentionsHere("Desde donde estoy, ¿cómo llego a la UASD?"))
        XCTAssertTrue(HereRouting.mentionsHere("from here to UASD"))
        XCTAssertFalse(HereRouting.mentionsHere("¿Cómo voy de Los Alcarrizos a la UASD?"))
    }

    func testOtherQueriesUntouched() {
        XCTAssertNil(HereRouting.answer("¿Cuánto cuesta el pasaje?", nearest: nil, red: red, lang: .es))
    }

    func testWithoutLocationAsksInsteadOfInventing() {
        let a = HereRouting.answer("Desde donde estoy, ¿cómo llego a la UASD?", nearest: nil, red: red, lang: .es)
        XCTAssertNotNil(a)
        XCTAssertNil(a?.matchedRoute)
        XCTAssertTrue(a!.replyText.contains("ubicación"))
    }

    func testRoutesFromNearestStationWithTheEngine() throws {
        let origin = try XCTUnwrap(red.station("L1_JUAN_PABLO_DUARTE"))
        let near = NearestStation(station: origin, distanceMeters: 300, walkingMinutes: 4)
        let a = try XCTUnwrap(HereRouting.answer("Desde donde estoy, ¿cómo llego a la UASD?", nearest: near, red: red, lang: .es))
        let r = try XCTUnwrap(a.matchedRoute)
        XCTAssertEqual(r.origin.id, origin.id)
        XCTAssertEqual(r.destination.id, "L1_AMIN_ABEL")
        // Misma ruta que el motor da directamente (no se reescribe nada)
        let direct = try XCTUnwrap(TransitEngine.route(from: origin.id, to: "L1_AMIN_ABEL", options: RouteOptions(), in: red))
        XCTAssertEqual(r.fareDOP, direct.fareDOP)
        XCTAssertEqual(r.totalMinutes, direct.totalMinutes)
    }
}
