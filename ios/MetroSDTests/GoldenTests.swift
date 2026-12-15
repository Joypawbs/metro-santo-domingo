import XCTest
@testable import MetroSD

/// Compara el motor Swift con el motor TypeScript original. golden.json lo genera
/// tools/exportar-datos.ts en CI justo antes de los tests, a partir de tools/referencia/.
final class GoldenTests: XCTestCase {
    private static let red = TransitNetwork.bundled
    private static let golden: [String: Any] = {
        let url = Bundle(for: GoldenTests.self).url(forResource: "golden", withExtension: "json")!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()

    private var red: TransitNetwork { Self.red }
    private func list(_ key: String) -> [[String: Any]] { Self.golden[key] as! [[String: Any]] }

    func testRutas() {
        let opciones = [RouteOptions(), RouteOptions(includeBusCorridor: true), RouteOptions(requireStepFree: true)]
        let casos = list("rutas")
        XCTAssertGreaterThan(casos.count, 4000)
        var fallos = 0
        for c in casos {
            let o = red.stations[c["o"] as! Int], d = red.stations[c["d"] as! Int]
            let r = TransitEngine.route(from: o.id, to: d.id, options: opciones[c["op"] as! Int], in: red)
            let etiqueta = "\(o.id) → \(d.id) op\(c["op"]!)"
            guard let g = c["r"] as? [String: Any] else {
                if r != nil { fallos += 1; XCTFail("\(etiqueta): Swift encontró ruta y TS no") }
                continue
            }
            guard let r else { fallos += 1; XCTFail("\(etiqueta): TS encontró ruta y Swift no"); continue }
            let paradas = (g["paradas"] as! [Int]).map { red.stations[$0].id }
            let tramos = (g["tramos"] as! [[Any]]).map { t in
                "\(t[0])|\(t[1])|\(t[2] is NSNull ? "-" : t[2])|\(t[3] is NSNull ? "-" : t[3])|\(t[4])"
            }
            let tramosSwift = r.segments.map {
                "\($0.lineId)|\($0.isTransfer ? 1 : 0)|\($0.transferType?.rawValue ?? "-")|\($0.corridorName ?? "-")|\(NSNumber(value: $0.minutes))"
            }
            let ok = r.orderedStations.map(\.id) == paradas
                && tramosSwift == tramos
                && r.linesUsed == g["lineas"] as! [String]
                && r.internalTransfersCount == g["internos"] as! Int
                && r.integratedTurnstileTransfersCount == g["integrados"] as! Int
                && r.externalBusCorridorUsed == g["corredor"] as! Bool
                && r.corridorNames == g["corredores"] as! [String]
                && r.totalMinutes == g["minutos"] as! Int
                && r.fareDOP == g["tarifa"] as! Int
                && r.fareRuleAppliedId == g["regla"] as! String
                && r.requires90MinTimer == g["temporizador"] as! Bool
                && r.isFullyStepFree == g["aNivel"] as! Bool
                && r.hasPhasedOrTestingStations == g["enPruebas"] as! Bool
            if !ok {
                fallos += 1
                if fallos <= 10 {
                    XCTFail("\(etiqueta) difiere.\n Swift: \(r.orderedStations.map(\.id)) \(tramosSwift) \(r.totalMinutes) min RD$\(r.fareDOP)\n TS:    \(paradas) \(tramos) \(g["minutos"]!) min RD$\(g["tarifa"]!)")
                }
            }
        }
        print("GOLDEN rutas=\(casos.count) fallos=\(fallos)")
    }

    func testExplicacionesDeTarifa() {
        for g in list("explicaciones") {
            let regla = g["regla"] as! String
            let r: TransitRoute
            if regla == red.fareRules.busSingle.id {
                r = TransitEngine.route(from: "OMSA_27_LAS_CAOBAS", to: "OMSA_27_MAXIMO_GOMEZ", in: red)!
            } else if regla == red.fareRules.metroSingle.id {
                r = TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES",
                                        options: RouteOptions(includeBusCorridor: false), in: red)!
            } else {
                r = TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES",
                                        options: RouteOptions(includeBusCorridor: true), in: red)!
            }
            XCTAssertEqual(r.fareExplanationEs, g["es"] as? String)
            XCTAssertEqual(r.fareExplanationEn, g["en"] as? String)
        }
    }

    func testEstacionMasCercana() {
        for g in list("cercanas") {
            let r = TransitEngine.nearestStation(lat: g["lat"] as! Double, lng: g["lng"] as! Double, in: red,
                                                 onlyStepFree: g["soloANivel"] as! Bool)
            XCTAssertEqual(r?.station.id, g["id"] as? String)
            XCTAssertEqual(r?.distanceMeters, g["metros"] as? Int)
            XCTAssertEqual(r?.walkingMinutes, g["minutos"] as? Int)
        }
    }

    func testVentanaDe90Minutos() {
        let inicio = Date(timeIntervalSince1970: 1_800_000_000)
        for g in list("ventana") {
            let seg = g["seg"] as? Int
            let s = TransitEngine.transferWindow(startedAt: seg == nil ? nil : inicio,
                                                 now: inicio.addingTimeInterval(Double(seg ?? 0)), windowMinutes: 90)
            XCTAssertEqual(s.isActive, g["isActive"] as? Bool, "seg \(String(describing: seg))")
            XCTAssertEqual(s.remainingSeconds, g["remainingSeconds"] as? Int)
            XCTAssertEqual(s.remainingFormatted, g["remainingFormatted"] as? String)
            XCTAssertEqual(s.progressPercent, g["progressPercent"] as? Int)
            XCTAssertEqual(s.urgency.rawValue, g["urgencyLevel"] as? String)
        }
    }

    func testAsistenteSinConexion() {
        for g in list("asistente") {
            let r = TransitEngine.offlineAnswer(g["q"] as! String, in: red)
            XCTAssertEqual(r.replyText, g["texto"] as? String, g["q"] as! String)
            XCTAssertEqual(r.matchedRoute?.orderedStations.map(\.id), g["ruta"] as? [String])
        }
    }

    private func fecha(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testHorarioDeServicio() {
        for g in list("horario") {
            let lang = Lang(rawValue: g["lang"] as! String)!
            let s = Commuter.serviceStatus(now: fecha(g["f"] as! String), lang: lang)
            XCTAssertEqual(s.astTimeFormatted, g["astTimeFormatted"] as? String)
            XCTAssertEqual(s.dayType.rawValue, g["dayType"] as? String)
            XCTAssertEqual(s.metroOpen, g["metroOpen"] as? Bool)
            XCTAssertEqual(s.metroClosingLabel, g["metroClosingLabel"] as? String)
            XCTAssertEqual(s.metroRemainingText, g["metroRemainingText"] as? String)
            XCTAssertEqual(s.telefericoOpen, g["telefericoOpen"] as? Bool)
            XCTAssertEqual(s.telefericoRemainingText, g["telefericoRemainingText"] as? String)
        }
    }

    func testAfluencia() {
        for g in list("afluencia") {
            let st = red.station(g["id"] as! String)!
            let c = Commuter.crowd(at: st, now: fecha(g["f"] as! String))
            XCTAssertEqual(c.level.rawValue, g["nivel"] as? String, "\(st.id) \(g["f"]!)")
            XCTAssertEqual(c.waitMinutesEst, g["espera"] as? String)
        }
    }

    func testContextoUrbano() {
        for g in list("contexto") {
            let c = Commuter.urbanContext(red.station(g["id"] as! String)!)
            XCTAssertEqual(c.landmarks, g["landmarks"] as? [String])
            XCTAssertEqual(c.corridors, g["corridors"] as? [String])
        }
    }

    func testMarkdownDelChat() {
        for g in list("markdown") {
            let esperado = (g["p"] as! [[String: Any]]).map { p in
                (p["tokens"] as! [[String: String]]).map { t -> ChatToken in
                    switch t["type"] {
                    case "bold": .bold(t["value"]!)
                    case "link": .link(label: t["label"]!, url: t["url"]!)
                    default: .text(t["value"]!)
                    }
                }
            }
            XCTAssertEqual(ChatMarkdown.parse(g["t"] as! String), esperado, g["t"] as! String)
        }
    }

    /// Los mismos casos de tools/referencia/utils/transitEngine.test.ts
    func testCasosDeLaWeb() {
        let r = TransitEngine.route(from: "L1_MAMA_TINGO", to: "L1_CENTRO_DE_LOS_HEROES", in: red)!
        XCTAssertEqual(r.fareDOP, 20)
        XCTAssertFalse(r.requires90MinTimer)
        XCTAssertEqual(r.orderedStations.count, 16)
        XCTAssertEqual(red.stations.count, 115)
        XCTAssertEqual(red.stations.filter { !$0.isBus }.count, 47)
        XCTAssertEqual(red.lines.count, 18)
    }
}
