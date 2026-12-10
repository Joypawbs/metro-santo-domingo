import XCTest
@testable import MetroSD

/// PendingNote solo cambia cómo se muestra "TODO_VERIFICAR"; los datos no cambian
final class PendingNoteTests: XCTestCase {
    func testParentheticalWithColon() {
        let n = PendingNote.split("Válida 90 minutos. (TODO_VERIFICAR: costo del cartón unitario).")
        XCTAssertEqual(n.text, "Válida 90 minutos.")
        XCTAssertEqual(n.pending, "costo del cartón unitario")
    }
    func testParentheticalWithoutColon() {
        let n = PendingNote.split("Sun 8:00 AM – 9:00 PM (TODO_VERIFICAR scheduled maintenance)")
        XCTAssertEqual(n.text, "Sun 8:00 AM – 9:00 PM")
        XCTAssertEqual(n.pending, "scheduled maintenance")
    }
    func testDashMarkInsideParentheses() {
        let n = PendingNote.split("Cambios (Santo Domingo Oeste / Haina — TODO_VERIFICAR)")
        XCTAssertEqual(n.text, "Cambios (Santo Domingo Oeste / Haina)")
        XCTAssertEqual(n.pending, "")
    }
    func testLeadingMark() {
        let n = PendingNote.split("TODO_VERIFICAR: En fase de planificación por FITRAM.")
        XCTAssertEqual(n.text, "")
        XCTAssertEqual(n.pending, "En fase de planificación por FITRAM.")
    }
    func testPlainTextPassesThrough() {
        let n = PendingNote.split("Lun–Vie 6:00 AM – 10:30 PM")
        XCTAssertEqual(n.text, "Lun–Vie 6:00 AM – 10:30 PM")
        XCTAssertNil(n.pending)
    }
}
