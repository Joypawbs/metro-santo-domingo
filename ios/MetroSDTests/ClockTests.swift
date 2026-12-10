import XCTest
@testable import MetroSD

/// Clock.display solo cambia cómo se muestra la hora; el dominio sigue con "14:00" (paridad con la web)
final class ClockTests: XCTestCase {
    func testMidnightIsTwelveAM() { XCTAssertEqual(Clock.display("00:00"), "12:00 AM") }
    func testNoonIsTwelvePM() { XCTAssertEqual(Clock.display("12:00"), "12:00 PM") }
    func testAfternoon() { XCTAssertEqual(Clock.display("14:00"), "2:00 PM") }
    func testMorningKeepsMinutes() { XCTAssertEqual(Clock.display("06:05"), "6:05 AM") }
    func testAlreadyTwelveHourPassesThrough() {
        XCTAssertEqual(Clock.display("10:30 PM"), "10:30 PM")
        XCTAssertEqual(Clock.display("9:00 AM"), "9:00 AM")
    }
    func testUnparseablePassesThrough() { XCTAssertEqual(Clock.display("—"), "—") }
}
