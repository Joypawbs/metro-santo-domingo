import XCTest
@testable import MetroSD

/// La app habla con el proxy (proxy/) y nunca con Gemini directo ni con una clave
final class GeminiProxyTests: XCTestCase {
    private let base = URL(string: "https://metro-sd-gemini-proxy.example.workers.dev")!

    private func json(_ req: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
    }

    func testAppBundleCarriesNoGeminiKey() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "MetroGeminiKey"))
    }

    func testProxyURLNeedsHTTPS() {
        XCTAssertNil(AppConfig.parseProxyURL(nil))
        XCTAssertNil(AppConfig.parseProxyURL(""))
        XCTAssertNil(AppConfig.parseProxyURL("$(METRO_PROXY_URL)"))
        XCTAssertNil(AppConfig.parseProxyURL("http://insecure.example"))
        XCTAssertNil(AppConfig.parseProxyURL("not a url"))
        XCTAssertEqual(AppConfig.parseProxyURL("  https://p.example.workers.dev \n")?.host, "p.example.workers.dev")
    }

    func testURLRequestGoesToProxyWithClientIdAndNoKey() throws {
        let req = try Gemini.urlRequest(ProxyRequest(task: "summary", model: Gemini.fastModel, prompt: "Aviso"),
                                        base: base, clientId: "install-1234")
        XCTAssertEqual(req.url?.absoluteString, "https://metro-sd-gemini-proxy.example.workers.dev/v1/generate")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Client-Id"), "install-1234")
        XCTAssertNil(req.value(forHTTPHeaderField: "x-goog-api-key"))
        // Los campos vacíos no se envían: el proxy rechaza los que no conoce o no aplican
        let body = try json(req)
        XCTAssertEqual(Set(body.keys), ["task", "model", "prompt"])
        XCTAssertEqual(body["task"] as? String, "summary")
    }

    func testChatRequestPerMode() throws {
        let here = Coordinates(lat: 18.4735, lng: -69.9116)
        let maps = Gemini.chatRequest(prompt: "P", system: "S", mode: .maps, model: Gemini.groundedModel, location: here)
        XCTAssertEqual(maps.grounding, "maps")
        XCTAssertEqual(maps.latLng, ProxyRequest.LatLng(lat: 18.4735, lng: -69.9116))
        let body = try json(Gemini.urlRequest(maps, base: base, clientId: "install-1234"))
        XCTAssertEqual(body["system"] as? String, "S")
        XCTAssertEqual((body["latLng"] as? [String: Double])?["lng"], -69.9116)

        // Sin ubicación no se inventa una: el proxy pone su punto de referencia
        XCTAssertNil(Gemini.chatRequest(prompt: "P", system: "S", mode: .maps, model: Gemini.groundedModel, location: nil).latLng)
        XCTAssertEqual(Gemini.chatRequest(prompt: "P", system: "S", mode: .search, model: Gemini.fastModel, location: here).grounding, "search")
        let fast = Gemini.chatRequest(prompt: "P", system: "S", mode: .fast, model: Gemini.fastModel, location: here)
        XCTAssertNil(fast.grounding)
        XCTAssertNil(fast.latLng)
    }

    func testDecodesChatAndSpeech() throws {
        let chat = try Gemini.decode(status: 200, data: Data(#"""
            {"text":"Toma la L1.","links":[{"title":"OPRET","uri":"https://opret.gob.do"}],"model":"gemini-4-hydrogen"}
            """#.utf8))
        XCTAssertEqual(chat.text, "Toma la L1.")
        XCTAssertEqual(chat.links, [GroundingLink(title: "OPRET", uri: "https://opret.gob.do")])
        XCTAssertEqual(chat.model, "gemini-4-hydrogen")

        let tts = try Gemini.decode(status: 200, data: Data(#"{"audioBase64":"UklGRg==","mimeType":"audio/wav","model":"gemini-3.8-flash-tts"}"#.utf8))
        XCTAssertEqual(tts.audioBase64, "UklGRg==")
        XCTAssertEqual(tts.mimeType, "audio/wav")
    }

    func testErrorsCarryTheProxyCode() {
        XCTAssertThrowsError(try Gemini.decode(status: 429, data: Data(#"{"error":"rate_limited"}"#.utf8))) {
            XCTAssertEqual($0 as? ProxyHTTPError, ProxyHTTPError(status: 429, error: "rate_limited"))
        }
        XCTAssertThrowsError(try Gemini.decode(status: 502, data: Data("<html>".utf8))) {
            XCTAssertEqual($0 as? ProxyHTTPError, ProxyHTTPError(status: 502, error: nil))
        }
        XCTAssertThrowsError(try Gemini.decode(status: 200, data: Data("not json".utf8))) {
            XCTAssertEqual($0 as? ProxyHTTPError, ProxyHTTPError(status: 502, error: "upstream_error"))
        }
    }

    func testFallbackReasons() {
        let cases: [(ProxyHTTPError, FallbackReason)] = [
            (ProxyHTTPError(status: 429, error: "rate_limited"), .limited),
            (ProxyHTTPError(status: 429, error: "quota"), .quota),
            (ProxyHTTPError(status: 502, error: "upstream_rejected"), .rejected),
            (ProxyHTTPError(status: 503, error: "upstream_busy"), .busy),
            (ProxyHTTPError(status: 503, error: "not_configured"), .noKey),
            (ProxyHTTPError(status: 502, error: "empty"), .empty),
            (ProxyHTTPError(status: 400, error: "bad_request"), .error),
            (ProxyHTTPError(status: 504, error: nil), .busy),
        ]
        for (error, reason) in cases { XCTAssertEqual(FallbackReason.classify(error), reason, "\(error)") }
        XCTAssertEqual(FallbackReason.classify(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(FallbackReason.classify(URLError(.timedOut)), .busy)
    }

    func testOldSavedChatsStillDecode() throws {
        let r = try JSONDecoder().decode([FallbackReason].self, from: Data(#"["noKey","rejected"]"#.utf8))
        XCTAssertEqual(r, [.noKey, .rejected])
    }

    func testChatWithoutProxyAnswersLocallyAndSaysWhy() async throws {
        try XCTSkipIf(Gemini.isAvailable, "Esta compilación tiene METRO_PROXY_URL")
        let reply = await Gemini.chat("¿Cómo voy de Los Alcarrizos a la UASD?", history: [], mode: .fast, location: nil,
                                      red: TransitNetwork.bundled)
        XCTAssertEqual(reply.source, "local")
        XCTAssertEqual(reply.fallback, .noKey)
        XCTAssertFalse(reply.text.isEmpty)
    }
}
