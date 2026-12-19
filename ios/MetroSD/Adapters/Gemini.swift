import Foundation

/// La app no lleva clave de Gemini: habla con el proxy de proxy/ (Cloudflare Worker), que la guarda.
/// Su URL (no es secreta) llega de la variable METRO_PROXY_URL al Info.plist al compilar.
enum AppConfig {
    static let proxyURL: URL? = parseProxyURL(Bundle.main.object(forInfoDictionaryKey: "MetroProxyURL") as? String)

    static func parseProxyURL(_ raw: String?) -> URL? {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Sin variable, Xcode deja el texto "$(METRO_PROXY_URL)" o nada
        guard !s.hasPrefix("$("), let url = URL(string: s), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// UUID aleatorio de esta instalación para el límite por minuto del proxy; no identifica a nadie
    static let clientId: String = {
        let key = "metro.proxyClientId"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()
}

/// Modos del asistente, los mismos de la web (server.ts → /api/ai/chat)
enum AssistantMode: String, CaseIterable, Codable, Sendable {
    case fast, search, maps, general

    var model: String { self == .fast ? Gemini.fastModel : Gemini.groundedModel }

    func label(_ lang: Lang) -> String {
        switch self {
        case .fast: lang.pick("Rápido", "Fast")
        case .search: lang.pick("Buscar en red", "Search network")
        case .maps: lang.pick("Mapas SD", "Maps SD")
        case .general: lang.pick("General", "General")
        }
    }
    var symbol: String {
        switch self { case .fast: "bolt.fill"; case .search: "magnifyingglass"; case .maps: "map.fill"; case .general: "sparkles" }
    }
}

struct GroundingLink: Codable, Hashable, Sendable {
    let title: String
    let uri: String
}

struct AssistantReply: Sendable {
    let text: String
    let links: [GroundingLink]
    let route: TransitRoute?
    /// Modelo que respondió, o "local" si respondió el motor sin conexión
    let source: String
    /// Por qué respondió el motor local (nil si respondió Gemini)
    var fallback: FallbackReason? = nil
}

/// Motivo corto y honesto de que respondiera el motor local.
/// `noKey` conserva su nombre para leer chats guardados; hoy significa "sin proxy".
enum FallbackReason: String, Codable, Sendable {
    case noKey, offline, busy, quota, rejected, empty, error, limited

    func label(_ lang: Lang) -> String {
        switch self {
        case .noKey: lang.pick("asistente en la nube no configurado en esta instalación", "cloud assistant not set up in this install")
        case .offline: lang.pick("sin conexión a internet", "no internet connection")
        case .busy: lang.pick("Gemini está saturado ahora", "Gemini is overloaded right now")
        case .quota: lang.pick("se agotó la cuota de Gemini", "Gemini quota exhausted")
        case .rejected: lang.pick("el servidor del asistente no tiene una clave válida", "the assistant server's key was rejected")
        case .empty: lang.pick("Gemini no devolvió texto", "Gemini returned no text")
        case .error: lang.pick("error de Gemini", "Gemini error")
        case .limited: lang.pick("muchas preguntas en un minuto; prueba en un momento", "too many questions this minute; try again shortly")
        }
    }

    /// Clasifica el error de una llamada. Los pasajeros (saturación, red lenta) se reintentan.
    static func classify(_ error: Error) -> FallbackReason {
        if let h = error as? ProxyHTTPError {
            switch h.error ?? "" {
            case "rate_limited": return .limited
            case "quota": return .quota
            case "upstream_rejected": return .rejected
            case "upstream_busy": return .busy
            case "not_configured": return .noKey
            case "empty": return .empty
            default: break
            }
            switch h.status {
            case 429: return .quota
            case 500, 502, 503, 504: return .busy
            default: return .error
            }
        }
        if let u = error as? URLError {
            switch u.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dataNotAllowed, .internationalRoamingOff: return .offline
            case .timedOut: return .busy
            default: return .error
            }
        }
        return .error
    }

    var isTransient: Bool { self == .busy }
}

/// Respuesta del proxy que no es 2xx: el código HTTP y el código de error del proxy (proxy/src/proxy.ts)
struct ProxyHTTPError: Error, Equatable {
    let status: Int
    let error: String?
}

/// Lo que la app le pide al proxy (POST /v1/generate). Los opcionales en nil no se envían.
struct ProxyRequest: Encodable, Equatable {
    struct LatLng: Encodable, Equatable { let lat: Double; let lng: Double }
    let task: String
    var model: String? = nil
    let prompt: String
    var system: String? = nil
    var grounding: String? = nil
    var latLng: LatLng? = nil
}

/// Respuesta del proxy: texto y fuentes (chat, resumen) o audio (tts)
struct ProxyReply: Decodable, Equatable {
    var text: String? = nil
    var links: [GroundingLink]? = nil
    var model: String? = nil
    var audioBase64: String? = nil
    var mimeType: String? = nil
}

/// Cliente del proxy de Gemini (proxy/). Misma instrucción de sistema y mismos modelos que server.ts,
/// y el mismo respaldo al motor local si no hay proxy, conexión o cuota.
enum Gemini {
    static let fastModel = "gemini-3.1-flash-lite"
    static let groundedModel = "gemini-4-hydrogen"
    static let ttsModel = "gemini-3.8-flash-tts"

    static var isAvailable: Bool { AppConfig.proxyURL != nil }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 60
        return URLSession(configuration: c)
    }()

    static func systemInstruction(_ red: TransitNetwork) -> String {
        let lines = red.lines.map { "\($0.shortCode): \($0.nameEs) (\($0.corridorDescriptionEs)) [\($0.operationalStatus.rawValue)]" }
            .joined(separator: " | ")
        return """
        Eres el asistente de movilidad de **Movilízate RD**, una guía ciudadana independiente del transporte público del Gran Santo Domingo (Metro, Teleférico, Corredores SIT y OMSA; no estás afiliado a OPRET, FITRAM, INTRANT ni OMSA).

        TONO Y ESTILO DE COMUNICACIÓN:
        - Trata al usuario con calidez, respeto, amabilidad y profesionalismo («Con mucho gusto…», «Claro que sí…», «Te comparto la mejor opción…»). Evita tonos secos o robóticos.
        - SIEMPRE estructura las rutas, indicaciones o explicaciones en **pasos numerados** con encabezados en negrita usando exactamente el formato:
          1. **Acción principal**: descripción clara, amable y concreta.
          2. **Siguiente paso**: detalle útil de transbordo, corredor o llegada.
        - Responde en el mismo idioma que el usuario (español por defecto, con naturalidad y claridad dominicana).

        REGLAS ESTRICTAS DE VERACIDAD Y CERO ALUCINACIÓN:
        1. **Fuentes verificadas**: basa cada estación, parada, corredor, tiempo estimado y tarifa exclusivamente en los DATOS OFICIALES cargados a continuación y en el cálculo del grafo local.
        2. **Tarifas vigentes verificadas**:
           - Metro y Teleférico (L1, L2, L2C, T1, T2) con transbordos internos gratuitos (L1↔L2 en Juan Pablo Duarte y L2↔T1 en Eduardo Brito/Gualey): **RD$\(red.fareRules.metroSingle.amountDOP).00** por viaje.
           - Solo autobús OMSA estándar (Kennedy, Luperón, Lincoln, Ciudad Juan Bosch, La Nueva Barquita y Domingo Savio) sin combinar con Metro ni Teleférico: **RD$\(red.fareRules.busSingle.amountDOP).00** por viaje.
           - Tarifa Integrada SIT: **RD$\(red.fareRules.integratedSit.amountDOP).00** con ventana de **\(red.fareRules.integratedSit.transferWindowMinutes) minutos** (hasta 3 entradas con la misma tarjeta recargable Metro/SIT) en Corredores SIT (Churchill, Núñez de Cáceres, Charles de Gaulle, Independencia), OMSA EBus Cultural, OMSA 27 de Febrero y cualquier combinación entre autobús y Metro o Teleférico (o Teleférico L2 con Metro). Multi 10 y Multi 20 no aplican a la tarifa integrada.
        3. **Transparencia ante datos en vivo o pendientes**: si falta un dato, está marcado como TODO_VERIFICAR, o preguntan por la posición exacta en vivo de un tren/autobús, dilo con amabilidad y remite a los canales oficiales: https://www.opret.gob.do , https://fitram.gob.do , https://omsa.gob.do o https://www.intrant.gob.do .

        RESUMEN DE LA RED CARGADA:
        - Versión: \(red.schemaVersion) (Verificada: \(red.lastVerifiedDate))
        - Líneas y corredores activos (\(red.lines.count)): \(lines)
        - Total de estaciones y paradas georreferenciadas: \(red.stations.count)

        """
    }

    struct Turn: Codable, Hashable, Sendable {
        let fromUser: Bool
        let text: String
    }

    /// Chat del asistente. Nunca lanza error: si Gemini falla o falta consentimiento, responde el motor local.
    static func chat(_ message: String, history: [Turn], mode: AssistantMode, location: Coordinates?,
                     nearest: NearestStation? = nil, lang: Lang = .es, requireStepFree: Bool = false,
                     allowCloud: Bool = true, red: TransitNetwork) async -> AssistantReply {
        // "Desde donde estoy…" sale de la estación más cercana; si no, el motor local de siempre
        let local = HereRouting.answer(message, nearest: nearest, red: red, lang: lang, requireStepFree: requireStepFree)
            ?? TransitEngine.offlineAnswer(message, in: red, requireStepFree: requireStepFree)
        guard allowCloud else {
            print("ASISTENTE_FUENTE=local motivo=consent")
            return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local", fallback: nil)
        }
        guard isAvailable else {
            print("ASISTENTE_FUENTE=local motivo=noKey")
            return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local", fallback: .noKey)
        }

        let routeContext: String
        if let r = local.matchedRoute {
            let steps = TransitEngine.formatRouteStepsEs(r, in: red)
            routeContext = "\nCÁLCULO DETERMINISTA DEL GRAFO OFICIAL PARA ESTA CONSULTA:\n- Origen: \(r.origin.officialName) (\(r.origin.lineId))\n- Destino: \(r.destination.officialName) (\(r.destination.lineId))\n- Paradas: \(r.orderedStations.map(\.officialName).joined(separator: " -> "))\n- Tiempo estimado: \(r.totalMinutes) min\n- Tarifa o importe parcial: \(r.farePrefix)RD$\(r.fareDOP).00 (\(r.fareExplanationEs))\n- Pasos sugeridos:\n\(steps)"
        } else {
            routeContext = "\nRESPUESTA BASE DEL MOTOR OFICIAL LOCAL:\n\(local.replyText)"
        }
        let sys = systemInstruction(red)
        // Recortes para quedar bajo el tope de largo del proxy (LIMITS en proxy/src/proxy.ts)
        let recent = history.suffix(4).map { "\($0.fromUser ? "user" : "assistant"): \($0.text.prefix(1200))" }.joined(separator: "\n")
        let asked = message.prefix(2000)
        var locationContext = ""
        if let location {
            locationContext = "\nUBICACIÓN ACTUAL DEL USUARIO (compartida para esta consulta): lat \(String(format: "%.5f", location.lat)), lng \(String(format: "%.5f", location.lng))"
            if let n = nearest {
                locationContext += "\n- Estación o parada más cercana: \(n.station.officialName) (\(n.station.lineId)), a ~\(n.distanceMeters) m (\(n.walkingMinutes) min a pie). Úsala como origen si pide salir desde donde está."
            }
        } else if HereRouting.mentionsHere(message) {
            locationContext = "\nUBICACIÓN DEL USUARIO: no disponible (sin permiso o sin señal). No inventes una; pídele con amabilidad la estación o parada de salida."
        }
        let prompt = "\(routeContext)\(locationContext)\n\nHISTORIAL RECIENTE:\n\(recent)\n\nCONSULTA DEL USUARIO: \(asked)"

        // Modelo del modo y los otros dos como respaldo (antes el modo Rápido probaba uno solo y un 503
        // pasajero lo mandaba al motor local). Un error pasajero se reintenta una vez tras una pausa.
        var reason: FallbackReason = .error
        for model in Array([mode.model, fastModel, groundedModel].uniqued()) {
            let req = chatRequest(prompt: prompt, system: sys, mode: mode, model: model, location: location)
            for attempt in 0..<2 {
                do {
                    let res = try await send(req)
                    let text = res.text ?? ""
                    if !text.isEmpty {
                        let source = res.model ?? model
                        print("ASISTENTE_FUENTE=\(source)")
                        return AssistantReply(text: text, links: res.links ?? [], route: local.matchedRoute, source: source)
                    }
                    print("GEMINI_VACIO model=\(model)")
                    reason = .empty
                    break
                } catch {
                    reason = FallbackReason.classify(error)
                    print("GEMINI_ERROR model=\(model) intento=\(attempt + 1) motivo=\(reason.rawValue)")
                    // Sin red, sin clave válida en el proxy o límite por minuto: otro modelo no lo arregla
                    if [.offline, .rejected, .noKey, .limited].contains(reason) {
                        print("ASISTENTE_FUENTE=local motivo=\(reason.rawValue)")
                        return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local", fallback: reason)
                    }
                    guard reason.isTransient, attempt == 0 else { break }
                    try? await Task.sleep(for: .milliseconds(1200))
                }
            }
        }
        print("ASISTENTE_FUENTE=local motivo=\(reason.rawValue)")
        return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local", fallback: reason)
    }

    /// Resumen de un aviso en 2 pasos numerados claros y amables (como /api/ai/quick-summary)
    static func summarize(_ text: String, lang: Lang, allowCloud: Bool = true) async -> String {
        guard allowCloud, isAvailable else { return lang.pick("Resumen claro: ", "Plain summary: ") + String(text.prefix(220)) + "..." }
        let prompt = lang == .es
            ? "Resume con tono cercano, amable y profesional este aviso oficial de transporte de Santo Domingo en 2 pasos claros numerados (1. **...**: ... y 2. **...**: ...), sin agregar datos que no estén en el texto:\n\n\(text)"
            : "Warmly and clearly summarize this official Santo Domingo transit notice in 2 numbered points (1. **...**: ... and 2. **...**: ...), without adding any unstated facts:\n\n\(text)"
        let req = ProxyRequest(task: "summary", model: fastModel, prompt: String(prompt.prefix(10_000)))
        if let res = try? await send(req), let summary = res.text, !summary.isEmpty { return summary }
        return text
    }

    /// Voz de Gemini TTS como WAV listo para reproducir, o nil (entonces se usa la voz del sistema)
    static func speech(_ text: String, allowCloud: Bool = true) async -> Data? {
        guard allowCloud, isAvailable else { return nil }
        let cleaned = text
            .replacingOccurrences(of: #"\[([^\]]+)\]\(https?://[^\s)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"https?://[^\s)<>]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[*#_`]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = String(cleaned.prefix(650))
        guard !clean.isEmpty,
              let res = try? await send(ProxyRequest(task: "tts", model: ttsModel, prompt: clean)),
              let b64 = res.audioBase64, let pcm = Data(base64Encoded: b64)
        else { return nil }
        let mime = res.mimeType ?? ""
        if mime.contains("wav") { return pcm }
        // audio/L16;rate=24000: PCM de 16 bits mono; se le pone la cabecera WAV
        let rate = Int(mime.components(separatedBy: "rate=").last?.prefix { $0.isNumber } ?? "") ?? 24000
        return wav(pcm: pcm, sampleRate: rate)
    }

    // MARK: - Proxy

    /// Petición de chat para un modelo: Buscar usa Google Search; Mapas, Google Maps con la ubicación
    /// si la hay (sin ella, el proxy usa la Plaza de la Bandera, igual que la web)
    static func chatRequest(prompt: String, system: String, mode: AssistantMode, model: String,
                            location: Coordinates?) -> ProxyRequest {
        var req = ProxyRequest(task: "chat", model: model, prompt: prompt, system: system)
        switch mode {
        case .search: req.grounding = "search"
        case .maps:
            req.grounding = "maps"
            req.latLng = location.map { ProxyRequest.LatLng(lat: $0.lat, lng: $0.lng) }
        case .fast, .general: break
        }
        return req
    }

    static func urlRequest(_ body: ProxyRequest, base: URL, clientId: String) throws -> URLRequest {
        var req = URLRequest(url: base.appendingPathComponent("v1/generate"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(clientId, forHTTPHeaderField: "X-Client-Id")
        req.httpBody = try JSONEncoder().encode(body)
        return req
    }

    /// La respuesta del proxy, o ProxyHTTPError con su código de error si no es 2xx
    static func decode(status: Int, data: Data) throws -> ProxyReply {
        guard (200..<300).contains(status) else {
            let code = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw ProxyHTTPError(status: status, error: code)
        }
        do {
            return try JSONDecoder().decode(ProxyReply.self, from: data)
        } catch {
            throw ProxyHTTPError(status: 502, error: "upstream_error")
        }
    }

    private static func send(_ body: ProxyRequest) async throws -> ProxyReply {
        guard let base = AppConfig.proxyURL else { throw ProxyHTTPError(status: 503, error: "not_configured") }
        let (data, response) = try await session.data(for: urlRequest(body, base: base, clientId: AppConfig.clientId))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        do {
            return try decode(status: status, data: data)
        } catch let e as ProxyHTTPError {
            print("GEMINI_HTTP task=\(body.task) model=\(body.model ?? "-") code=\(e.status) error=\(e.error ?? "-")")
            throw e
        }
    }

    private static func wav(pcm: Data, sampleRate: Int) -> Data {
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(Data("RIFF".utf8)); u32(36 + pcm.count); d.append(Data("WAVE".utf8))
        d.append(Data("fmt ".utf8)); u32(16); u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        d.append(Data("data".utf8)); u32(pcm.count); d.append(pcm)
        return d
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
