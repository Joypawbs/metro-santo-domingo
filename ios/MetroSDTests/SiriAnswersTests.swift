import XCTest
@testable import MetroSD

/// Respuestas de Siri y Atajos: se leen en voz alta y salen solo de los datos del teléfono.
/// Las tarifas y la ventana se leen de red.json para que un cambio de tarifas no rompa las pruebas.
final class SiriAnswersTests: XCTestCase {
    private let red = TransitNetwork.bundled
    private var window: Int { red.fareRules.integratedSit.transferWindowMinutes }

    private func route(_ o: String, _ d: String) -> TransitRoute {
        TransitEngine.route(from: o, to: d, in: red)!
    }

    /// Lo que la voz lee mal o no debe decir: markdown, "RD$", códigos de línea, ids, paréntesis, flechas, barras
    private func assertSpeakable(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(text.isEmpty, file: file, line: line)
        for bad in ["**", "RD$", "(", ")", "↔", "→", " / ", "_", "`", "TODO"] {
            XCTAssertFalse(text.contains(bad), "\"\(bad)\" en: \(text)", file: file, line: line)
        }
        XCTAssertNil(text.range(of: #"\b(L1|L2|L2C|T1|T2|T3)\b"#, options: .regularExpression),
                     "Código de línea en: \(text)", file: file, line: line)
    }

    // MARK: Lugares dichos en voz alta

    func testLugaresPopularesLlevanALaEstacion() {
        XCTAssertEqual(SiriAnswers.stations(matching: "UASD", in: red).first?.id, "L1_AMIN_ABEL")
        XCTAssertEqual(SiriAnswers.stations(matching: "la UASD", in: red).first?.id, "L1_AMIN_ABEL")
        XCTAssertEqual(SiriAnswers.stations(matching: "Megacentro", in: red).first?.id, "L2_TRINA_DE_MOYA")
        XCTAssertEqual(SiriAnswers.stations(matching: "Ágora Mall", in: red).first?.id, "L2_PEDRO_MIR")
        XCTAssertEqual(SiriAnswers.stations(matching: "La Feria", in: red).first?.id, "L1_CENTRO_DE_LOS_HEROES")
    }

    func testNombreDeEstacionSinTildesNiPalabrasDeRelleno() {
        XCTAssertEqual(SiriAnswers.stations(matching: "mama tingo", in: red).first?.id, "L1_MAMA_TINGO")
        XCTAssertEqual(SiriAnswers.stations(matching: "la estación Pedro Mir", in: red).first?.id, "L2_PEDRO_MIR")
        XCTAssertEqual(SiriAnswers.stations(matching: "¿Los Alcarrizos?", in: red).first?.id, "T2_LOS_ALCARRIZOS")
        let duarte = SiriAnswers.stations(matching: "Juan Pablo Duarte", in: red).prefix(2).map(\.id)
        XCTAssertEqual(Set(duarte), ["L1_JUAN_PABLO_DUARTE", "L2_JUAN_PABLO_DUARTE"])
    }

    func testSinCoincidenciasNoInventaEstaciones() {
        XCTAssertTrue(SiriAnswers.stations(matching: "zzzz", in: red).isEmpty)
        XCTAssertTrue(SiriAnswers.stations(matching: "la", in: red).isEmpty)
        XCTAssertTrue(SiriAnswers.stations(matching: "  ", in: red).isEmpty)
    }

    func testNombresParaLaVoz() {
        XCTAssertEqual(SiriAnswers.spokenName(red.station("T1_GUALEY")!), "Gualey")
        XCTAssertEqual(SiriAnswers.spokenName(red.station("L2_JUAN_PABLO_DUARTE")!), "Juan Pablo Duarte")
        XCTAssertEqual(SiriAnswers.spokenLine("L1", in: red, lang: .es), "la Línea 1 del Metro")
        XCTAssertEqual(SiriAnswers.spokenLine("T2", in: red, lang: .es), "el Teleférico Línea 2")
        XCTAssertEqual(SiriAnswers.spokenLine("L2C", in: red, lang: .en), "Metro Line 2C")
        XCTAssertEqual(SiriAnswers.spokenDuration(minutes: 192, lang: .es), "3 horas y 12 minutos")
        XCTAssertEqual(SiriAnswers.spokenDuration(minutes: 61, lang: .en), "1 hour and 1 minute")
        XCTAssertEqual(SiriAnswers.spokenDuration(minutes: 120, lang: .es), "2 horas")
        XCTAssertEqual(SiriAnswers.minutes(fromCompact: "Cierra en 3h 05m"), 185)
        XCTAssertEqual(SiriAnswers.minutes(fromCompact: "Opens in 45m"), 45)
    }

    // MARK: Ruta (planificador sin conexión)

    func testRutaConTransbordoDiceDondeCambiar() {
        let r = route("L1_MAMA_TINGO", "L2_CONCEPCION_BONA")
        let es = SiriAnswers.route(r, in: red, lang: .es)
        XCTAssertTrue(es.hasPrefix("Para ir de Mamá Tingó a Concepción Bona, toma la Línea 1 del Metro en dirección Centro de los Héroes"), es)
        XCTAssertTrue(es.contains("En Juan Pablo Duarte, cambia de línea por dentro de la estación"), es)
        XCTAssertTrue(es.contains("Luego toma la Línea 2 del Metro"), es)
        XCTAssertTrue(es.contains("unos \(r.totalMinutes) minutos y el pasaje cuesta \(r.fareDOP) pesos."), es)
        let en = SiriAnswers.route(r, in: red, lang: .en)
        XCTAssertTrue(en.hasPrefix("To go from Mamá Tingó to Concepción Bona, take Metro Line 1 toward Centro de los Héroes"), en)
        XCTAssertTrue(en.contains("At Juan Pablo Duarte, change lines inside the station"), en)
    }

    func testRutaDeUnaParada() {
        let es = SiriAnswers.route(route("L1_AMIN_ABEL", "L1_JOAQUIN_BALAGUER"), in: red, lang: .es)
        XCTAssertTrue(es.contains("bájate en la próxima parada, Joaquín Balaguer."), es)
    }

    func testCambioEnLaMismaEstacionNoSeDice() {
        // Juan Pablo Duarte L1 → Pedro Mir (L2): el planificador empieza con el túnel L1 ↔ L2
        let r = route("L1_JUAN_PABLO_DUARTE", "L2_PEDRO_MIR")
        XCTAssertTrue(r.segments.first?.isTransfer ?? false)
        let es = SiriAnswers.route(r, in: red, lang: .es)
        XCTAssertTrue(es.hasPrefix("Para ir de Juan Pablo Duarte a Pedro Mir, toma la Línea 2 del Metro"), es)
        XCTAssertEqual(SiriAnswers.route(route("L1_JUAN_PABLO_DUARTE", "L2_JUAN_PABLO_DUARTE"), in: red, lang: .es),
                       "Ya estás en Juan Pablo Duarte.")
    }

    func testRutaConTarifaIntegradaMencionaLaVentana() {
        let r = route("T2_LOS_ALCARRIZOS", "L1_AMIN_ABEL")
        XCTAssertTrue(r.requires90MinTimer)
        let es = SiriAnswers.route(r, in: red, lang: .es)
        XCTAssertTrue(es.hasPrefix("Para ir de Los Alcarrizos a Amín Abel Hasbún, toma el "), es)
        XCTAssertTrue(es.contains("tienes \(window) minutos para transbordar"), es)
    }

    /// Todas las rutas desde varias estaciones, en los dos idiomas, se pueden leer en voz alta
    func testTodasLasRespuestasSeLeenBien() {
        let origins = ["L1_MAMA_TINGO", "L2_MARIA_MONTEZ", "T1_CHARLES_DE_GAULLE", "T2_LOS_AMERICANOS", "L2C_PEDRO_MARTINEZ"]
        var checked = 0
        for o in origins {
            for d in red.stations where d.operationalStatus != .planned {
                guard let r = TransitEngine.route(from: o, to: d.id, in: red) else { continue }
                for lang in Lang.allCases {
                    assertSpeakable(SiriAnswers.route(r, in: red, lang: lang))
                    assertSpeakable(SiriAnswers.fare(r, in: red, lang: lang))
                }
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 100)
        for st in red.stations {
            for lang in Lang.allCases { assertSpeakable(SiriAnswers.lastTrain(from: st, in: red, lang: lang)) }
        }
    }

    // MARK: Tarifa

    func testTarifaSaleDelPlanificador() {
        let sencilla = route("L1_MAMA_TINGO", "L1_AMIN_ABEL")
        XCTAssertFalse(sencilla.requires90MinTimer)
        XCTAssertEqual(SiriAnswers.fare(sencilla, in: red, lang: .es),
                       "Ir de Mamá Tingó a Amín Abel Hasbún cuesta \(red.fareRules.metroSingle.amountDOP) pesos. Es el pasaje del Metro y el Teleférico; los cambios de línea por dentro de las estaciones son gratis.")
        let integrada = route("T2_LOS_ALCARRIZOS", "L1_AMIN_ABEL")
        XCTAssertEqual(SiriAnswers.fare(integrada, in: red, lang: .en),
                       "A trip from Los Alcarrizos to Amín Abel Hasbún costs \(red.fareRules.integratedSit.amountDOP) pesos. That's the SIT integrated fare, valid for \(window) minutes of transfers.")
        XCTAssertTrue(SiriAnswers.fare(route("L1_JUAN_PABLO_DUARTE", "L2_JUAN_PABLO_DUARTE"), in: red, lang: .es)
            .hasPrefix("Ya estás en Juan Pablo Duarte"))
    }

    // MARK: Ventana SIT

    /// 1_800_000_000 = 15 de enero de 2027, 4:00 AM en Santo Domingo
    private let inicio = Date(timeIntervalSince1970: 1_800_000_000)

    func testVentanaSinIniciar() {
        XCTAssertEqual(SiriAnswers.window(startedAt: nil, now: inicio, windowMinutes: window, lang: .es),
                       "No tienes una ventana SIT activa. Empieza cuando pagas la tarifa integrada en un torniquete del SIT y dura \(window) minutos.")
    }

    func testVentanaActivaDiceCuantoQuedaYAQueHoraVence() {
        let fin = Clock.display(SDTimeParts(inicio.addingTimeInterval(Double(window * 60))).formatted)
        let es = SiriAnswers.window(startedAt: inicio, now: inicio.addingTimeInterval(20 * 60), windowMinutes: window, lang: .es)
        XCTAssertTrue(es.hasPrefix("Te queda"), es)
        XCTAssertTrue(es.contains(SiriAnswers.spokenDuration(minutes: window - 20, lang: .es)), es)
        XCTAssertTrue(es.hasSuffix("\(fin)."), es)
        let en = SiriAnswers.window(startedAt: inicio, now: inicio.addingTimeInterval(20 * 60), windowMinutes: window, lang: .en)
        XCTAssertEqual(en, "You have \(SiriAnswers.spokenDuration(minutes: window - 20, lang: .en)) left in your SIT window. It ends at \(fin).")
    }

    func testVentanaPorVencerYVencida() {
        let casiFin = inicio.addingTimeInterval(Double(window * 60 - 30))
        XCTAssertTrue(SiriAnswers.window(startedAt: inicio, now: casiFin, windowMinutes: window, lang: .es)
            .hasPrefix("Date prisa, te queda menos de un minuto"))
        XCTAssertTrue(SiriAnswers.window(startedAt: inicio, now: casiFin, windowMinutes: window, lang: .en)
            .hasPrefix("Hurry, you have less than a minute"))
        let despues = inicio.addingTimeInterval(Double(window * 60 + 60))
        XCTAssertEqual(SiriAnswers.window(startedAt: inicio, now: despues, windowMinutes: window, lang: .en),
                       "Your \(window)-minute SIT window has expired. Your next trip will be charged as a new fare.")
    }

    // MARK: Último tren

    private func fecha(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testUltimoTrenConServicio() {
        let ahora = fecha("2026-12-11T19:18:00-04:00")
        let s = Commuter.serviceStatus(now: ahora)
        XCTAssertTrue(s.metroOpen)
        let es = SiriAnswers.lastTrain(from: red.station("L1_MAMA_TINGO")!, now: ahora, in: red, lang: .es)
        XCTAssertTrue(es.hasPrefix("La Línea 1 del Metro cierra hoy a las 10:30 PM"), es)
        XCTAssertTrue(es.contains("la última salida desde Mamá Tingó"), es)
        let cableT1 = SiriAnswers.lastTrain(from: red.station("T1_GUALEY")!, now: ahora, in: red, lang: .en)
        XCTAssertTrue(cableT1.hasPrefix("Cable Car Line 1 closes at 10:30 PM today"), cableT1)
        let cableT2 = SiriAnswers.lastTrain(from: red.station("T2_LOS_ALCARRIZOS")!, now: ahora, in: red, lang: .en)
        XCTAssertTrue(cableT2.hasPrefix("Cable Car Line 2 closes at 10:00 PM today"), cableT2)

        // Sábado de noche: Teleférico T1 cierra 9:00 PM y el domingo abre 8:00 AM (10 h 30 min)
        let satNight = fecha("2026-12-12T21:30:00-04:00")
        let t1Closed = SiriAnswers.lastTrain(from: red.station("T1_GUALEY")!, now: satNight, in: red, lang: .es)
        XCTAssertTrue(t1Closed.contains("10 horas y 30 minutos"), t1Closed)
        assertSpeakable(t1Closed)

        // Feriado oficial (25 dic 2026 es viernes, pero usa horario de domingo/feriado)
        let christmas = fecha("2026-12-25T19:00:00-04:00")
        let holidayReply = SiriAnswers.lastTrain(from: red.station("L1_MAMA_TINGO")!, now: christmas, in: red, lang: .es)
        XCTAssertTrue(holidayReply.contains("10:00 PM"), holidayReply)
        XCTAssertTrue(holidayReply.contains("feriado"), holidayReply)
        assertSpeakable(holidayReply)
    }

    func testUltimoTrenSinServicioDiceCuandoAbre() {
        let madrugada = fecha("2026-12-13T05:10:00-04:00")
        XCTAssertFalse(Commuter.serviceStatus(now: madrugada).metroOpen)
        let es = SiriAnswers.lastTrain(from: red.station("L1_MAMA_TINGO")!, now: madrugada, in: red, lang: .es)
        XCTAssertTrue(es.hasPrefix("Ahora no hay servicio en la Línea 1 del Metro. Vuelve a abrir en "), es)
    }

    func testUltimoTrenEnEstacionEnPruebaLoAdvierte() throws {
        guard let st = red.stations.first(where: { $0.operationalStatus == .phased }) else {
            throw XCTSkip("La red actual no tiene estaciones en fase de prueba")
        }
        let es = SiriAnswers.lastTrain(from: st, now: fecha("2026-12-11T19:18:00-04:00"), in: red, lang: .es)
        XCTAssertTrue(es.hasSuffix("Ojo: esta estación está en fase de prueba y su horario puede cambiar."), es)
    }

    // MARK: Estación de partida

    func testExplicaDesdeDondeSale() {
        let st = red.station("L1_MAMA_TINGO")!
        XCTAssertEqual(SiriAnswers.startIntro(st, .chosen, lang: .es), "")
        XCTAssertEqual(SiriAnswers.startIntro(st, .nearby(walkingMinutes: 6), lang: .es),
                       "Tu estación más cercana es Mamá Tingó, a unos 6 minutos a pie. ")
        XCTAssertEqual(SiriAnswers.startIntro(st, .planner, lang: .en), "Starting from Mamá Tingó, your planner's origin. ")
    }

    func testBusLinesSpeakCleanlyInSiri() throws {
        XCTAssertEqual(SiriAnswers.stations(matching: "BlueMall", in: red).first?.id, "SIT_WC_BLUEMALL")
        XCTAssertEqual(SiriAnswers.stations(matching: "Zona Colonial", in: red).first?.id, "OMSA_EBUS_COLON")
        XCTAssertEqual(SiriAnswers.stations(matching: "Ciudad Juan Bosch", in: red).first?.id, "OMSA_CJB_PARQUE")

        let ebusRoute = route("SIT_WC_BLUEMALL", "OMSA_EBUS_COLON")
        let cjbRoute = route("L1_CENTRO_DE_LOS_HEROES", "OMSA_CJB_PARQUE")
        for r in [ebusRoute, cjbRoute] {
            for lang in Lang.allCases {
                assertSpeakable(SiriAnswers.route(r, in: red, lang: lang))
                assertSpeakable(SiriAnswers.fare(r, in: red, lang: lang))
            }
        }
        let ebusStop = try XCTUnwrap(red.station("OMSA_EBUS_COLON"))
        for lang in Lang.allCases {
            assertSpeakable(SiriAnswers.lastTrain(from: ebusStop, in: red, lang: lang))
        }
    }
}

/// Frases de Siri en inglés: una por cada frase en español, con los mismos parámetros
final class SiriPhrasesTests: XCTestCase {
    func testFrasesEnInglesCompletas() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AppShortcuts", withExtension: "strings",
                                                subdirectory: nil, localization: "en"))
        let phrases = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        XCTAssertEqual(phrases.count, 19)
        func params(_ s: String) -> [String] {
            let re = try! NSRegularExpression(pattern: #"\$\{(\w+)\}"#)
            return re.matches(in: s, range: NSRange(s.startIndex..., in: s))
                .map { (s as NSString).substring(with: $0.range(at: 1)) }.sorted()
        }
        for (es, en) in phrases {
            XCTAssertTrue(en.contains("${applicationName}"), en)
            XCTAssertEqual(params(es), params(en), "\(es) → \(en)")
        }
    }
}
