import UIKit
import XCTest
@testable import MetroSD

final class AppFixesTests: XCTestCase {
    private let red = TransitNetwork.bundled

    func testOldChatMessagesDecodeAndMetroRouteKeeps20DOP() throws {
        let legacyJSON = Data(#"[{"id":"5F1B7C2E-8D3A-4B6F-9E21-0A1B2C3D4E5F","fromUser":false,"text":"Hola","links":[],"date":0}]"#.utf8)
        let decoded = try JSONDecoder().decode([ChatMessage].self, from: legacyJSON)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertNil(decoded[0].routeIncludeBusCorridor)
        XCTAssertNil(decoded[0].routeRequireStepFree)

        let metroRoute = try XCTUnwrap(TransitEngine.route(
            from: "L1_MAMA_TINGO", to: "L1_AMIN_ABEL",
            options: RouteOptions(requireStepFree: false, includeBusCorridor: false), in: red
        ))
        XCTAssertEqual(metroRoute.fareDOP, 20)
        XCTAssertFalse(metroRoute.externalBusCorridorUsed)
    }

    @MainActor
    func testExpiredCommunityReportDoesNotResurrectElevatorIssue() {
        let app = AppState(red: red, service: .bundled)
        let oldReports = app.reports
        defer { app.reports = oldReports }

        let id = "L1_JUAN_PABLO_DUARTE"
        app.reports[id] = CommunityReport(
            crowdOverride: .horaPico,
            elevatorIssue: true,
            reportedAt: Date().addingTimeInterval(-3600)
        )
        XCTAssertNil(app.activeReport(id))

        app.report(id, crowd: .fluido)
        let fresh = app.activeReport(id)
        XCTAssertEqual(fresh?.crowdOverride, .fluido)
        XCTAssertEqual(fresh?.elevatorIssue, false)
    }

    func testBankCardTapCustomTopUpAndCardUpdate() {
        let bank = WalletLogic.newCard(title: "Mi Visa", last4: "4242", type: .bank, theme: .obsidian, balance: 500, lang: .en)
        XCTAssertEqual(bank.balanceDOP, 0)

        let tapRes = WalletLogic.tap(cards: [bank], cardId: bank.id, scenario: .sit, stationName: "Pedro Mir",
                                     fares: ServiceData.bundled.fares, lang: .en)
        XCTAssertTrue(tapRes.success)
        XCTAssertTrue(tapRes.startsTimer)
        XCTAssertEqual(tapRes.cards.first?.balanceDOP, 0)

        let metro = WalletLogic.newCard(title: "", last4: "12", type: .metro, theme: .blue, balance: 40, lang: .en)
        XCTAssertEqual(metro.title, "My SIT Card")
        XCTAssertEqual(metro.last4, "0012")

        let lowCustom = WalletLogic.topUpCustom(cards: [metro], cardId: metro.id, amountDOP: 5, lang: .en)
        XCTAssertEqual(lowCustom.cards.first?.balanceDOP, 60)

        let updated = WalletLogic.updateCard(cards: lowCustom.cards, cardId: metro.id, title: "Trabajo",
                                             last4: "9876", type: .sit, theme: .emerald, balance: 120, lang: .es)
        XCTAssertEqual(updated.first?.title, "Trabajo")
        XCTAssertEqual(updated.first?.last4, "9876")
        XCTAssertEqual(updated.first?.type, .sit)
        XCTAssertEqual(updated.first?.balanceDOP, 120)

        let enOptions = TopUpOption.options(fares: ServiceData.bundled.fares, lang: .en)
        XCTAssertEqual(enOptions.first?.badge, "5 rides · RD$20 each")
    }

    @MainActor
    func testL2ToL2CTransferCalloutIsMariaMontezNotAlcarrizos() throws {
        let mariaMontez = try XCTUnwrap(red.station("L2_MARIA_MONTEZ"))
        let pedroMartinez = try XCTUnwrap(red.station("L2C_PEDRO_MARTINEZ"))
        let info = TransferCallout.info(from: mariaMontez, to: pedroMartinez, lang: .es)
        XCTAssertTrue(info.title.contains("María Montez"), info.title)
        XCTAssertFalse(info.title.contains("Los Alcarrizos"), info.title)
    }

    func testSpeakerCleanForSpeechStripsLinksAndUrls() {
        let input = "Consulta **tarifas** en [OPRET](https://www.opret.gob.do) o https://fitram.gob.do ahora."
        let clean = Speaker.cleanForSpeech(input)
        XCTAssertFalse(clean.contains("https://"), clean)
        XCTAssertFalse(clean.contains("**"), clean)
        XCTAssertTrue(clean.contains("OPRET"), clean)
    }

    func testActiveTripCalculations() throws {
        let route = try XCTUnwrap(TransitEngine.route(from: "T2_LOS_ALCARRIZOS", to: "L1_AMIN_ABEL", in: red))
        var trip = ActiveTrip(route: route, currentIndex: 0)
        XCTAssertEqual(trip.remainingStops, route.orderedStations.count - 1)
        XCTAssertEqual(trip.remainingMinutes, route.totalMinutes)
        XCTAssertNotNil(trip.nextTransferStopIndex)
        trip.currentIndex = route.orderedStations.count - 1
        XCTAssertEqual(trip.remainingStops, 0)
        XCTAssertEqual(trip.remainingMinutes, 0)
    }

    func testMapGeometryConnectsL2CAndSeparatesDuartePins() throws {
        let l2c = MapGeometry.lineCoordinates("L2C", in: red)
        let mariaMontez = try XCTUnwrap(red.station("L2_MARIA_MONTEZ"))
        // El trazado real empieza exactamente en la estación (comparación con margen por ser Double)
        XCTAssertEqual(try XCTUnwrap(l2c.first?.latitude), mariaMontez.coordinates.lat, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(l2c.first?.longitude), mariaMontez.coordinates.lng, accuracy: 1e-6)

        let jpd1 = try XCTUnwrap(red.station("L1_JUAN_PABLO_DUARTE"))
        let jpd2 = try XCTUnwrap(red.station("L2_JUAN_PABLO_DUARTE"))
        let c1 = MapGeometry.displayCoordinate(for: jpd1, in: red, filter: nil)
        let c2 = MapGeometry.displayCoordinate(for: jpd2, in: red, filter: nil)
        XCTAssertNotEqual(c1.longitude, c2.longitude)
    }

    @MainActor
    func testDeepLinksSupportMovilizateAndLegacyScheme() throws {
        let app = AppState(red: red, service: .bundled)
        let saved = (app.tab, app.sheet)
        defer { (app.tab, app.sheet) = saved }

        app.handleDeepLink(try XCTUnwrap(URL(string: "movilizaterd://ruta")))
        XCTAssertEqual(app.tab, .ruta)

        app.handleDeepLink(try XCTUnwrap(URL(string: "movilizaterd://estacion/L1_AMIN_ABEL")))
        XCTAssertEqual(app.tab, .mapa)
        XCTAssertEqual(app.sheet, .station("L1_AMIN_ABEL"))

        app.handleDeepLink(try XCTUnwrap(URL(string: "metrosd://billetera")))
        XCTAssertEqual(app.tab, .billetera)
    }

    func testCloudAssistantRespectsAllowCloudFalse() async {
        let reply = await Gemini.chat("¿Cómo voy a la UASD?", history: [], mode: .fast, location: nil, allowCloud: false, red: red)
        XCTAssertEqual(reply.source, "local")
        XCTAssertNil(reply.fallback)
        XCTAssertFalse(reply.text.isEmpty)
    }

    func testPrivacyManifestAndRebrandAssets() {
        XCTAssertNotNil(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        XCTAssertNotNil(UIImage(named: "AppLogo"))
        XCTAssertNotNil(UIImage(named: "BrandMark"))
        XCTAssertNil(UIImage(named: "MetroM"))
        XCTAssertNil(UIImage(named: "TelefericoT"))
    }

    func testSpeechAndSummarizeRespectAllowCloudFalse() async {
        let wav = await Gemini.speech("Hola Santo Domingo", allowCloud: false)
        XCTAssertNil(wav)

        let summary = await Gemini.summarize("Servicio operando con normalidad en toda la red.", lang: .es, allowCloud: false)
        XCTAssertTrue(summary.hasPrefix("Resumen claro: "))
    }

    func testOmsaAndSitMultimodalRouting() throws {
        let busRule = red.fareRules.busSingle
        let sitRule = red.fareRules.integratedSit
        XCTAssertEqual(busRule.appliesToModes, [.omsa])

        // Solo OMSA estándar -> RD$15 (busSingle)
        let lincolnOnly = try XCTUnwrap(TransitEngine.route(from: "OMSA_LIN_BOTANICO", to: "OMSA_LIN_FERIA", in: red))
        XCTAssertEqual(lincolnOnly.linesUsed, ["OMSA_LIN"])
        XCTAssertEqual(lincolnOnly.fareDOP, busRule.amountDOP)
        XCTAssertEqual(lincolnOnly.fareRuleAppliedId, busRule.id)
        XCTAssertFalse(lincolnOnly.requires90MinTimer)
        let lincolnBreakdown = FareCalculator.breakdown(for: lincolnOnly, fares: ServiceData.bundled.fares)
        XCTAssertFalse(lincolnBreakdown.integrated)
        XCTAssertEqual(lincolnBreakdown.totalDOP, busRule.amountDOP)
        XCTAssertNil(lincolnBreakdown.multi10PerTripDOP)
        XCTAssertTrue(SiriAnswers.fare(lincolnOnly, in: red, lang: .es).contains("tarifa sencilla del autobús"))

        // Solo corredor SIT -> RD$35 (integratedSit)
        let sitChurchill = try XCTUnwrap(TransitEngine.route(from: "SIT_WC_ARROYO_HONDO", to: "SIT_WC_FERIA", in: red))
        XCTAssertEqual(sitChurchill.linesUsed, ["SIT_WC"])
        XCTAssertEqual(sitChurchill.fareDOP, 35)
        XCTAssertEqual(sitChurchill.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(sitChurchill.requires90MinTimer)
        let sitBreakdown = FareCalculator.breakdown(for: sitChurchill, fares: ServiceData.bundled.fares)
        XCTAssertTrue(sitBreakdown.integrated)
        XCTAssertEqual(sitBreakdown.totalDOP, 35)
        XCTAssertEqual(sitBreakdown.items.count, 1)

        let sitIndependencia = try XCTUnwrap(TransitEngine.route(from: "SIT_IN_PARQUE", to: "SIT_IN_KM12", in: red))
        XCTAssertEqual(sitIndependencia.linesUsed, ["SIT_IN"])
        XCTAssertEqual(sitIndependencia.fareDOP, 35)
        XCTAssertEqual(sitIndependencia.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(sitIndependencia.requires90MinTimer)

        // Solo OMSA EBus Cultural -> RD$35 (integratedSit)
        let ebusOnly = try XCTUnwrap(TransitEngine.route(from: "OMSA_EBUS_CULTURA", to: "OMSA_EBUS_ALCAZAR", in: red))
        XCTAssertEqual(ebusOnly.linesUsed, ["OMSA_EBUS"])
        XCTAssertEqual(ebusOnly.fareDOP, 35)
        XCTAssertEqual(ebusOnly.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(ebusOnly.requires90MinTimer)
        let ebusBreakdown = FareCalculator.breakdown(for: ebusOnly, fares: ServiceData.bundled.fares)
        XCTAssertTrue(ebusBreakdown.integrated)
        XCTAssertEqual(ebusBreakdown.totalDOP, 35)
        XCTAssertEqual(ebusBreakdown.items.count, 1)

        // Solo OMSA 27 de Febrero -> RD$35 (integratedSit)
        let omsa27Only = try XCTUnwrap(TransitEngine.route(from: "OMSA_27_LAS_CAOBAS", to: "OMSA_27_MAXIMO_GOMEZ", in: red))
        XCTAssertEqual(omsa27Only.linesUsed, ["OMSA_27"])
        XCTAssertEqual(omsa27Only.fareDOP, 35)
        XCTAssertEqual(omsa27Only.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(omsa27Only.requires90MinTimer)

        // OMSA estándar + Metro -> RD$35 (integratedSit)
        let omsaPlusMetro = try XCTUnwrap(TransitEngine.route(from: "OMSA_JFK_LOS_MINA", to: "L1_AMIN_ABEL", in: red))
        XCTAssertTrue(omsaPlusMetro.linesUsed.contains("OMSA_JFK"))
        XCTAssertTrue(omsaPlusMetro.linesUsed.contains("L1"))
        XCTAssertEqual(omsaPlusMetro.fareDOP, 35)
        XCTAssertEqual(omsaPlusMetro.fareDOP, sitRule.amountDOP)
        XCTAssertEqual(omsaPlusMetro.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(omsaPlusMetro.requires90MinTimer)

        let cjb = try XCTUnwrap(TransitEngine.route(from: "L1_CENTRO_DE_LOS_HEROES", to: "OMSA_CJB_PARQUE", in: red))
        XCTAssertTrue(cjb.linesUsed.contains("OMSA_CJB"))
        XCTAssertEqual(cjb.fareDOP, 35)
        XCTAssertEqual(cjb.fareRuleAppliedId, sitRule.id)
        XCTAssertTrue(cjb.requires90MinTimer)

        let railOnly = try XCTUnwrap(TransitEngine.route(from: "L1_MAMA_TINGO", to: "L2_CONCEPCION_BONA", in: red))
        XCTAssertEqual(railOnly.fareDOP, red.fareRules.metroSingle.amountDOP)
        XCTAssertFalse(railOnly.requires90MinTimer)

        XCTAssertEqual(TransitEngine.evaluateFare(linesUsed: ["OMSA_LIN"], integratedTurnstileTransfers: 0, busCorridorUsed: true, in: red).fareRuleAppliedId, busRule.id)
        XCTAssertEqual(TransitEngine.evaluateFare(linesUsed: ["SIT_WC"], integratedTurnstileTransfers: 0, busCorridorUsed: true, in: red).fareRuleAppliedId, sitRule.id)
        XCTAssertEqual(TransitEngine.evaluateFare(linesUsed: ["OMSA_EBUS"], integratedTurnstileTransfers: 0, busCorridorUsed: true, in: red).fareRuleAppliedId, sitRule.id)
        XCTAssertEqual(TransitEngine.evaluateFare(linesUsed: ["OMSA_LIN", "L1"], integratedTurnstileTransfers: 1, busCorridorUsed: true, in: red).fareRuleAppliedId, sitRule.id)
        XCTAssertEqual(TransitEngine.evaluateFare(linesUsed: ["T2", "L1"], integratedTurnstileTransfers: 1, busCorridorUsed: false, in: red).fareRuleAppliedId, sitRule.id)
    }

    func testAllSitAndOmsaLinesHaveOfficialSourceOrToVerify() {
        let busLines = red.lines.filter(\.mode.isBus)
        XCTAssertEqual(busLines.count, 12)
        for line in busLines {
            if line.verificationStatus == .toVerify { continue }
            let source = line.officialSource?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            XCTAssertFalse(source.isEmpty, "\(line.id) debe tener officialSource o ser TODO_VERIFICAR")
        }
    }

    func testChatStepParserExtractsNumberedStepsAndBullets() {
        let sample = """
        Con mucho gusto te guío:

        1. **Aborda en BlueMall**: recorre 3 paradas.
        2. **Transborda en La Feria**: valida en [OPRET](https://www.opret.gob.do).
        • **Tarifa integrada**: RD$35.00 en 90 minutos.
        """
        let blocks = ChatStepParser.parse(sample)
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks[0], .paragraph(tokens: [.text("Con mucho gusto te guío:")]))
        XCTAssertEqual(blocks[1], .numberedStep(number: 1, tokens: [.bold("Aborda en BlueMall"), .text(": recorre 3 paradas.")]))
        XCTAssertEqual(blocks[2], .numberedStep(number: 2, tokens: [
            .bold("Transborda en La Feria"), .text(": valida en "), .link(label: "OPRET", url: "https://www.opret.gob.do"), .text(".")
        ]))
        XCTAssertEqual(blocks[3], .bullet(tokens: [.bold("Tarifa integrada"), .text(": RD$35.00 en 90 minutos.")]))
    }

    func testRemasteredGeminiPromptAndOfflineSteps() {
        let sys = Gemini.systemInstruction(red)
        XCTAssertTrue(sys.contains("OMSA"))
        XCTAssertTrue(sys.contains("Corredores SIT"))
        XCTAssertTrue(sys.contains("pasos numerados"))
        XCTAssertTrue(sys.contains("18"))

        let offline = TransitEngine.offlineAnswer("¿Cómo voy de BlueMall a la Zona Colonial?", in: red)
        XCTAssertNotNil(offline.matchedRoute)
        XCTAssertTrue(offline.replyText.contains("Con mucho gusto"))
        XCTAssertTrue(offline.replyText.contains("1. **"))
    }
}
