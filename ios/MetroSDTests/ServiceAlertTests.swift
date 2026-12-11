import XCTest
@testable import MetroSD

/// Hora de Santo Domingo (UTC-4). El 9 de diciembre de 2026 es miércoles. Horarios de servicio.json:
/// Metro y Teleférico T1 hasta 10:30 PM entre semana (OPRET); Teleférico T2 hasta 10:00 PM (EMT).
final class ServiceAlertTests: XCTestCase {
    private func sd(_ hhmm: String) -> Date {
        ISO8601DateFormatter().date(from: "2026-12-09T\(hhmm):00-04:00")!
    }

    func testNightIsClosed() {
        let n = ServiceAlert.make(now: sd("23:30"), lang: .es)
        XCTAssertEqual(n?.kind, .closed)
        XCTAssertEqual(n?.title, "Servicio cerrado ahora")
    }
    func testEveningAllClosingSoon() {
        // 21:45: T2 cierra 10:00 PM y el resto 10:30 PM: nada cerrado todavía
        let n = ServiceAlert.make(now: sd("21:45"), lang: .es)
        XCTAssertEqual(n?.kind, .closingSoon)
        XCTAssertEqual(n?.detail, "L1 · L2 · L2C · T1: cierra en 45 min — T2: cierra en 15 min")
    }
    func testCableT2ClosedWhileMetroClosingSoon() {
        let n = ServiceAlert.make(now: sd("22:15"), lang: .es)
        XCTAssertEqual(n?.kind, .closed)
        XCTAssertEqual(n?.title, "Parte del servicio está cerrada")
        XCTAssertEqual(n?.detail, "T2: abre en 7 h 45 min — L1 · L2 · L2C · T1: cierra en 15 min")
    }
    func testMetroOnlyTripClosingSoon() {
        let n = ServiceAlert.make(now: sd("21:45"), lang: .es, lines: ["L1", "L2"])
        XCTAssertEqual(n?.kind, .closingSoon)
    }
    func testMiddayNoBannerOnMap() {
        XCTAssertNil(ServiceAlert.make(now: sd("12:00"), lang: .es))
    }
    func testMiddayWeatherOnlyForCableTrips() {
        XCTAssertEqual(ServiceAlert.make(now: sd("12:00"), lang: .es, lines: ["T2", "L2"], includeWeather: true)?.kind, .weather)
        XCTAssertNil(ServiceAlert.make(now: sd("12:00"), lang: .es, lines: ["L1"], includeWeather: true))
    }
}
