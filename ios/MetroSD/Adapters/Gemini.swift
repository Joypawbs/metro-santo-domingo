import Foundation

/// La clave llega del secreto GEMINI_API_KEY del CI al Info.plist; nunca está en el repositorio.
enum AppConfig {
    static let geminiKey: String = {
        let k = (Bundle.main.object(forInfoDictionaryKey: "MetroGeminiKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Sin secreto, Xcode deja el texto "$(GEMINI_API_KEY)" o nada
        return k.hasPrefix("$(") ? "" : k
    }()
}

/// Modos del asistente, los mismos de la web (server.ts → /api/ai/chat)
enum AssistantMode: String, CaseIterable, Codable, Sendable {
    case fast, search, maps, general

    var model: String { self == .fast ? Gemini.fastModel : Gemini.groundedModel }

    func label(_ lang: Lang) -> String {
        switch self {
        case .fast: lang.pick("Rápido", "Fast")
        case .search: lang.pick("Buscar OPRET", "Search OPRET")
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
}

/// Cliente REST de Gemini. Port de server.ts: misma instrucción de sistema, mismos modelos y el
/// mismo respaldo al motor local si no hay clave, conexión o cuota.
enum Gemini {
    static let fastModel = "gemini-3.1-flash-lite"
    static let groundedModel = "gemini-4-hydrogen"
    static let ttsModel = "gemini-3.8-flash-tts"

    static var isAvailable: Bool { !AppConfig.geminiKey.isEmpty }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 60
        return URLSession(configuration: c)
    }()

    static func systemInstruction(_ red: TransitNetwork) -> String {
        let lines = red.lines.map { "\($0.shortCode): \($0.nameEs) (\($0.corridorDescriptionEs)) [\($0.operationalStatus.rawValue)]" }
            .joined(separator: " | ")
        return """
        Eres un asistente inteligente de movilidad para el Metro de Santo Domingo y el Teleférico de Santo Domingo, dentro de una app independiente que NO es oficial ni está afiliada a OPRET, FITRAM ni al SIT. Hablas en español dominicano claro, respetuoso, cercano y preciso.

        REGLAS ESTRICTAS DE VERACIDAD Y CERO ALUCINACIÓN:
        1. SOLO responde con base en los DATOS OFICIALES JSON cargados a continuación y el cálculo determinista del grafo de estaciones.
        2. Tarifa oficial vigente:
           - Metro y Teleférico / Red interna (incluye transferencias internas gratuitas L1<->L2 en Juan Pablo Duarte y L2<->T1 en Eduardo Brito/Gualey): RD$35.00 por viaje.
           - Tarifa Integrada SIT: RD$35.00 válida durante 90 minutos combinando Metro, Teleférico (incluyendo Línea 2 Los Alcarrizos), OMSA y corredores de autobuses incorporados (Winston Churchill, Núñez de Cáceres, Charles de Gaulle, Luperón, 27 de Febrero, Kennedy) usando tarjeta recargable Metro/SIT o tarjeta bancaria sin contacto.
           - Aclara siempre que el precio oficial es RD$35.00 por pasaje y que la ventana de transbordo multimodal de 90 minutos aplica en estaciones y corredores con lectores del Sistema Integrado usando pago electrónico.
        3. Si un dato está marcado como TODO_VERIFICAR o no existe en el JSON oficial (por ejemplo, frecuencia en vivo al segundo, estado de un ascensor específico en este minuto o horarios de días feriados no publicados), DILO EXPLÍCITAMENTE y remite a los canales oficiales: https://www.opret.gob.do o https://fitram.gob.do. NUNCA inventes horarios, estados de servicio en tiempo real ni cifras.

        RESUMEN DEL JSON OFICIAL CARGADO:
        - Versión: \(red.schemaVersion) (Verificado: \(red.lastVerifiedDate))
        - Líneas: \(lines)
        - Estaciones totales: \(red.stations.count) estaciones georreferenciadas.

        """
    }

    struct Turn: Codable, Hashable, Sendable {
        let fromUser: Bool
        let text: String
    }

    /// Chat del asistente. Nunca lanza error: si Gemini falla, responde el motor local.
    static func chat(_ message: String, history: [Turn], mode: AssistantMode, location: Coordinates?,
                     red: TransitNetwork) async -> AssistantReply {
        let local = TransitEngine.offlineAnswer(message, in: red)
        guard isAvailable else { return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local") }

        let routeContext: String
        if let r = local.matchedRoute {
            routeContext = "\nCÁLCULO DETERMINISTA DEL GRAFO OFICIAL PARA ESTA CONSULTA:\n- Origen: \(r.origin.officialName) (\(r.origin.lineId))\n- Destino: \(r.destination.officialName) (\(r.destination.lineId))\n- Paradas: \(r.orderedStations.map(\.officialName).joined(separator: " -> "))\n- Tiempo estimado: \(r.totalMinutes) min\n- Tarifa exacta aplicable: RD$\(r.fareDOP).00 (\(r.fareExplanationEs))"
        } else {
            routeContext = "\nRESPUESTA BASE DEL MOTOR OFICIAL LOCAL:\n\(local.replyText)"
        }
        let sys = systemInstruction(red)
        let recent = history.suffix(4).map { "\($0.fromUser ? "user" : "assistant"): \($0.text)" }.joined(separator: "\n")
        let prompt = "\(sys)\n\(routeContext)\n\nHISTORIAL RECIENTE:\n\(recent)\n\nCONSULTA DEL USUARIO: \(message)"

        var body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "systemInstruction": ["parts": [["text": sys]]],
        ]
        switch mode {
        case .search: body["tools"] = [["googleSearch": [String: Any]()]]
        case .maps:
            body["tools"] = [["googleMaps": [String: Any]()]]
            // Sin ubicación, la Plaza de la Bandera aproximada (igual que la web)
            body["toolConfig"] = ["retrievalConfig": ["latLng": [
                "latitude": location?.lat ?? 18.48028, "longitude": location?.lng ?? -69.91167]]]
        case .fast, .general: break
        }

        // Modelo del modo y, si falla, el rápido; si ambos fallan, el motor local
        for model in Array([mode.model, fastModel].uniqued()) {
            do {
                let res = try await generate(model: model, body: body)
                if !res.0.isEmpty {
                    print("ASISTENTE_FUENTE=\(model)")
                    return AssistantReply(text: res.0, links: res.1, route: local.matchedRoute, source: model)
                }
                print("GEMINI_VACIO model=\(model)")
            } catch {
                // Solo el tipo de error (nunca la clave) para el registro del CI
                print("GEMINI_ERROR model=\(model) \((error as NSError).domain) \((error as NSError).code)")
            }
        }
        print("ASISTENTE_FUENTE=local")
        return AssistantReply(text: local.replyText, links: [], route: local.matchedRoute, source: "local")
    }

    /// Resumen de un aviso en 2 puntos (como /api/ai/quick-summary)
    static func summarize(_ text: String, lang: Lang) async -> String {
        guard isAvailable else { return lang.pick("Resumen claro: ", "Plain summary: ") + String(text.prefix(220)) + "..." }
        let prompt = lang == .es
            ? "Resume este aviso oficial de transporte de Santo Domingo en 2 puntos breves y muy fáciles de entender para cualquier ciudadano, sin agregar datos que no estén en el texto:\n\n\(text)"
            : "Summarize this official Santo Domingo transit notice into 2 short, easy-to-understand bullet points without adding any unstated facts:\n\n\(text)"
        let body: [String: Any] = ["contents": [["role": "user", "parts": [["text": prompt]]]]]
        if let res = try? await generate(model: fastModel, body: body), !res.0.isEmpty { return res.0 }
        return text
    }

    /// Voz de Gemini TTS como WAV listo para reproducir, o nil (entonces se usa la voz del sistema)
    static func speech(_ text: String) async -> Data? {
        guard isAvailable else { return nil }
        let clean = String(text.replacingOccurrences(of: #"[*#_`]"#, with: "", options: .regularExpression).prefix(650))
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": "Locutor: \(clean)"]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": "Kore"]]],
            ],
        ]
        guard let root = try? await request(model: ttsModel, body: body),
              let part = parts(root).first(where: { $0["inlineData"] != nil }),
              let inline = part["inlineData"] as? [String: Any],
              let b64 = inline["data"] as? String, let pcm = Data(base64Encoded: b64)
        else { return nil }
        let mime = inline["mimeType"] as? String ?? ""
        if mime.contains("wav") { return pcm }
        // audio/L16;rate=24000: PCM de 16 bits mono; se le pone la cabecera WAV
        let rate = Int(mime.components(separatedBy: "rate=").last?.prefix { $0.isNumber } ?? "") ?? 24000
        return wav(pcm: pcm, sampleRate: rate)
    }

    // MARK: - REST

    private static func request(model: String, body: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(AppConfig.geminiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let motivo = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]).flatMap { $0["error"] as? [String: Any] }?["message"] as? String ?? ""
            print("GEMINI_HTTP model=\(model) code=\(code) \(motivo.prefix(140))")
            throw URLError(.badServerResponse)
        }
        return root
    }

    private static func candidate(_ root: [String: Any]) -> [String: Any]? {
        (root["candidates"] as? [[String: Any]])?.first
    }

    private static func parts(_ root: [String: Any]) -> [[String: Any]] {
        ((candidate(root)?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
    }

    private static func generate(model: String, body: [String: Any]) async throws -> (String, [GroundingLink]) {
        let root = try await request(model: model, body: body)
        let text = parts(root).filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        var links: [GroundingLink] = []
        let chunks = (candidate(root)?["groundingMetadata"] as? [String: Any])?["groundingChunks"] as? [[String: Any]] ?? []
        for c in chunks {
            if let w = c["web"] as? [String: Any], let uri = w["uri"] as? String {
                links.append(GroundingLink(title: w["title"] as? String ?? "Fuente Web Google Search", uri: uri))
            }
            if let m = c["maps"] as? [String: Any], let uri = m["uri"] as? String {
                links.append(GroundingLink(title: m["title"] as? String ?? "Ubicación en Google Maps", uri: uri))
            }
        }
        return (text, links)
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
