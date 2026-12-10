import XCTest
@testable import MetroSD

/// Hora de Santo Domingo (UTC-4). El 9 de diciembre de 2026 es miércoles.
final class ServiceNoticeTests: XCTestCase {
    private func sd(_ hhmm: String) -> Date {
        ISO8601DateFormatter().date(from: "2026-12-09T\(hhmm):00-04:00")!
    }

    func testNightIsClosed() {
        let n = ServiceNotice.make(now: sd("23:30"), lang: .es)
        XCTAssertEqual(n?.kind, .closed)
        XCTAssertEqual(n?.title, "Servicio cerrado ahora")
    }
    func testMetroClosingSoonWhileCableAlreadyClosed() {
        // 21:45: Teleférico cerrado (9:00 PM), Metro cierra 10:30 PM
        let n = ServiceNotice.make(now: sd("21:45"), lang: .es)
        XCTAssertEqual(n?.kind, .closed)
        XCTAssertEqual(n?.title, "Parte del servicio está cerrada")
    }
    func testMetroOnlyTripClosingSoon() {
        let n = ServiceNotice.make(now: sd("21:45"), lang: .es, lines: ["L1", "L2"])
        XCTAssertEqual(n?.kind, .closingSoon)
    }
    func testMiddayNoBannerOnMap() {
        XCTAssertNil(ServiceNotice.make(now: sd("12:00"), lang: .es))
    }
    func testMiddayWeatherOnlyForCableTrips() {
        XCTAssertEqual(ServiceNotice.make(now: sd("12:00"), lang: .es, lines: ["T2", "L2"], includeWeather: true)?.kind, .weather)
        XCTAssertNil(ServiceNotice.make(now: sd("12:00"), lang: .es, lines: ["L1"], includeWeather: true))
    }
}
