import Foundation

// Port de tools/referencia/utils/commuterUtils.ts: horario de servicio (hora de Santo Domingo), afluencia
// estimada, puntos de referencia, mensaje de llegada para WhatsApp, markdown del chat y atajos.

struct SDTimeParts: Sendable {
    let hour: Int
    let minute: Int
    /// 0 = domingo … 6 = sábado (como Date.getDay en JavaScript)
    let dayOfWeek: Int
    var formatted: String { String(format: "%02d:%02d", hour, minute) }

    static let timeZone = TimeZone(identifier: "America/Santo_Domingo") ?? TimeZone(secondsFromGMT: -4 * 3600)!

    init(_ date: Date) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.timeZone
        let c = cal.dateComponents([.hour, .minute, .weekday], from: date)
        hour = (c.hour ?? 0) % 24
        minute = c.minute ?? 0
        dayOfWeek = (c.weekday ?? 2) - 1
    }
}

enum DayType: String, Sendable { case weekday = "WEEKDAY", saturday = "SATURDAY", sunday = "SUNDAY" }

struct ServiceStatus: Sendable {
    let astTimeFormatted: String
    let dayType: DayType
    let metroOpen: Bool
    let metroClosingLabel: String
    let metroRemainingText: String
    let telefericoOpen: Bool
    let telefericoClosingLabel: String
    let telefericoRemainingText: String
    let telefericoWeatherNoticeEs: String
    let telefericoWeatherNoticeEn: String
}

enum CrowdLevel: String, Codable, Sendable, CaseIterable {
    case fluido = "FLUIDO", moderado = "MODERADO", horaPico = "HORA_PICO"
}

struct CrowdInfo: Sendable {
    let level: CrowdLevel
    let labelEs: String
    let labelEn: String
    let waitMinutesEst: String
    let isCommunityReported: Bool
    let elevatorIssue: Bool
}

/// Reporte de un usuario sobre una estación (se guarda solo en el teléfono)
struct CommunityReport: Codable, Hashable, Sendable {
    var crowdOverride: CrowdLevel?
    var elevatorIssue: Bool
    var reportedAt: Date
}

struct UrbanContext: Hashable, Sendable {
    let landmarks: [String]
    let corridors: [String]
}

enum Commuter {
    private static func duration(_ totalMins: Int) -> String {
        let safe = max(0, totalMins)
        let h = safe / 60, m = safe % 60
        return h <= 0 ? "\(m)m" : "\(h)h \(String(format: "%02d", m))m"
    }

    private static func remaining(open: Bool, now: Int, openMin: Int, closeMin: Int, lang: Lang) -> String {
        if open { return lang.pick("Cierra en ", "Closes in ") + duration(closeMin - now) }
        let untilOpen = now < openMin ? openMin - now : 24 * 60 - now + openMin
        return lang.pick("Abre en ", "Opens in ") + duration(untilOpen)
    }

    static func serviceStatus(now: Date = .now, lang: Lang = .es) -> ServiceStatus {
        let p = SDTimeParts(now)
        let current = p.hour * 60 + p.minute
        let dayType: DayType = p.dayOfWeek == 0 ? .sunday : (p.dayOfWeek == 6 ? .saturday : .weekday)

        // Horas en ios/Shared/BuiltInHours.swift (las mismas que usa el widget de último tren)
        let (metroOpenMin, metroCloseMin) = BuiltInHours.span(.metro, dayOfWeek: p.dayOfWeek)
        let metroOpen = current >= metroOpenMin && current < metroCloseMin

        let (teleOpenMin, teleCloseMin) = BuiltInHours.span(.teleferico, dayOfWeek: p.dayOfWeek)
        let teleOpen = current >= teleOpenMin && current < teleCloseMin

        return ServiceStatus(
            astTimeFormatted: p.formatted, dayType: dayType,
            metroOpen: metroOpen,
            metroClosingLabel: dayType == .weekday ? "10:30 PM" : "10:00 PM",
            metroRemainingText: remaining(open: metroOpen, now: current, openMin: metroOpenMin, closeMin: metroCloseMin, lang: lang),
            telefericoOpen: teleOpen,
            telefericoClosingLabel: "9:00 PM",
            telefericoRemainingText: remaining(open: teleOpen, now: current, openMin: teleOpenMin, closeMin: teleCloseMin, lang: lang),
            telefericoWeatherNoticeEs: "Aviso preventivo: el Teleférico suspende temporalmente cabinas ante descargas eléctricas o vientos > 60 km/h.",
            telefericoWeatherNoticeEn: "Weather advisory: Teleférico temporarily pauses cabins during lightning storms or winds > 60 km/h.")
    }

    static let highDemandHubs: Set<String> = [
        "L1_MAMA_TINGO", "L1_JUAN_PABLO_DUARTE", "L2_JUAN_PABLO_DUARTE", "L2_MARIA_MONTEZ",
        "L1_CENTRO_DE_LOS_HEROES", "L2_EDUARDO_BRITO", "T1_GUALEY", "T2_LOS_ALCARRIZOS", "L2_CONCEPCION_BONA",
    ]

    /// "¿Cómo está la fila?": estimación por franja horaria (no es un dato en vivo)
    static func crowd(at station: Station, now: Date = .now, report: CommunityReport? = nil) -> CrowdInfo {
        let p = SDTimeParts(now)
        let weekday = (1...5).contains(p.dayOfWeek)
        let hub = highDemandHubs.contains(station.id)
        let h = p.hour
        let peak = weekday && ((h >= 7 && h < 9) || (h >= 17 && h < 20))
        let shoulder = (weekday && ((h >= 6 && h < 7) || (h >= 12 && h < 14) || (h >= 16 && h < 17)))
            || (!weekday && h >= 10 && h < 18)

        var level = CrowdLevel.fluido
        if let override = report?.crowdOverride { level = override }
        else if peak && hub { level = .horaPico }
        else if peak || (shoulder && hub) { level = .moderado }

        let labels: [CrowdLevel: (String, String, String)] = [
            .fluido: ("Fluido", "Smooth", "1–3 min"),
            .moderado: ("Moderado", "Moderate", "4–8 min"),
            .horaPico: ("Fila Larga · Hora Pico", "Long Queue · Peak", "10–18 min"),
        ]
        let l = labels[level]!
        return CrowdInfo(level: level, labelEs: l.0, labelEn: l.1, waitMinutesEst: l.2,
                         isCommunityReported: report?.crowdOverride != nil,
                         elevatorIssue: report?.elevatorIssue ?? false)
    }

    private static let urbanByStation: [String: UrbanContext] = [
        "L1_MAMA_TINGO": .init(landmarks: ["Villa Mella", "Av. Hermanas Mirabal", "Parque Mirador Norte"],
                               corridors: ["Corredor Charles de Gaulle", "Rutas alimentadoras SDN"]),
        "L1_JUAN_PABLO_DUARTE": .init(landmarks: ["Centro Olímpico Juan Pablo Duarte", "Sambil Santo Domingo", "Av. John F. Kennedy"],
                                      corridors: ["Transbordo Gratis L1 ↔ L2", "Corredor Kennedy / OMSA"]),
        "L2_JUAN_PABLO_DUARTE": .init(landmarks: ["Centro Olímpico", "Sambil Santo Domingo", "Av. Máximo Gómez"],
                                      corridors: ["Transbordo Gratis L2 ↔ L1", "Corredor Kennedy / OMSA"]),
        "L1_AMIN_ABEL": .init(landmarks: ["UASD (Universidad Autónoma de Santo Domingo)", "Av. Correa y Cidrón"],
                              corridors: ["OMSA Corredor Independencia / Correa y Cidrón"]),
        "L1_CENTRO_DE_LOS_HEROES": .init(landmarks: ["La Feria", "Congreso Nacional", "Suprema Corte", "Malecón"],
                                         corridors: ["Corredor Independencia", "OMSA Churchill / Jiménez Moya"]),
        "L1_CASANDRA_DAMIRON": .init(landmarks: ["Teatro Nacional", "Plaza de la Cultura", "Museo de Arte Moderno"],
                                     corridors: ["Av. Máximo Gómez · Rutas OMSA"]),
        "L2_PEDRO_MIR": .init(landmarks: ["Ágora Mall", "Galería 360", "Av. Abraham Lincoln / Kennedy"],
                              corridors: ["Corredor Churchill", "Corredor Lincoln"]),
        "L2_FRANCISCO_ALBERTO_CAAMANO": .init(landmarks: ["Av. Winston Churchill", "BlueMall (conexión)", "Ágora Mall"],
                                              corridors: ["Corredor Winston Churchill (SIT)", "OMSA Kennedy"]),
        "L2_ULISES_FRANCISCO_ESPAILLAT": .init(landmarks: ["Av. Núñez de Cáceres", "Ensanche Quisqueya"],
                                               corridors: ["Corredor Núñez de Cáceres (SIT)"]),
        "L2_MARIA_MONTEZ": .init(landmarks: ["Km 9 Autopista Duarte", "Terminal Cibao"],
                                 corridors: ["Corredor Núñez de Cáceres", "Enlace L2C hacia Los Alcarrizos"]),
        "L2_EDUARDO_BRITO": .init(landmarks: ["Puente Francisco del Rosario Sánchez (La 17)", "Gualey"],
                                  corridors: ["Transbordo Gratis Metro L2 ↔ Teleférico T1"]),
        "T1_GUALEY": .init(landmarks: ["Gualey", "Río Ozama", "Puente de la 17"],
                           corridors: ["Transbordo Gratis Teleférico T1 ↔ Metro L2"]),
        "L2_TRINA_DE_MOYA": .init(landmarks: ["Megacentro", "Av. San Vicente de Paúl", "Santo Domingo Este"],
                                  corridors: ["Corredor Charles de Gaulle", "OMSA San Vicente"]),
        "L2_CONCEPCION_BONA": .init(landmarks: ["Carretera Mella", "Megacentro (1 parada)", "Santo Domingo Este"],
                                    corridors: ["Corredor Charles de Gaulle", "Rutas SDE"]),
        "T1_CHARLES_DE_GAULLE": .init(landmarks: ["Av. Charles de Gaulle", "Sabana Perdida"],
                                      corridors: ["Corredor Charles de Gaulle (SIT)"]),
        "T2_LOS_ALCARRIZOS": .init(landmarks: ["Los Alcarrizos", "Av. Duarte", "Hospital Dr. Vinicio Calventi"],
                                   corridors: ["Enlace SIT con Metro L2C (Pablo Adón Guzmán)", "OMSA Duarte"]),
        "OMSA_EBUS_ALCAZAR": .init(landmarks: ["Alcázar de Colón", "Plaza España", "Ciudad Colonial"],
                                   corridors: ["OMSA EBus Cultural Eléctrico"]),
        "OMSA_EBUS_CULTURA": .init(landmarks: ["Plaza de la Cultura", "Teatro Nacional", "Gazcue"],
                                   corridors: ["OMSA EBus Cultural Eléctrico", "Metro L1 Casandra Damirón"]),
        "OMSA_27_PLAZA_BANDERA": .init(landmarks: ["Plaza de la Bandera", "Junta Central Electoral", "Av. 27 de Febrero esq. Luperón"],
                                       corridors: ["OMSA Corredor 27 de Febrero", "OMSA Corredor Gregorio Luperón"]),
        "OMSA_LUP_PLAZA_BANDERA": .init(landmarks: ["Plaza de la Bandera", "Av. Gregorio Luperón", "Ministerio de Defensa"],
                                        corridors: ["OMSA Corredor Gregorio Luperón", "OMSA 27 de Febrero"]),
        "OMSA_CJB_PARQUE": .init(landmarks: ["Ciudad Juan Bosch", "Parque Central", "Santo Domingo Este"],
                                 corridors: ["OMSA Corredor Ciudad Juan Bosch"]),
        "SIT_WC_BLUEMALL": .init(landmarks: ["BlueMall Santo Domingo", "Piantini", "Av. Winston Churchill"],
                                 corridors: ["Corredor Winston Churchill (SIT)", "OMSA 27 de Febrero"]),
        "SIT_NC_DOWNTOWN": .init(landmarks: ["Downtown Center", "Bella Vista", "Av. Rómulo Betancourt"],
                                 corridors: ["Corredor Núñez de Cáceres (SIT)"]),
        "OMSA_LIN_BOTANICO": .init(landmarks: ["Jardín Botánico Nacional", "Arroyo Hondo", "INTEC"],
                                   corridors: ["OMSA Corredor Abraham Lincoln", "Corredor Núñez de Cáceres"]),
        "OMSA_NB_BARQUITA": .init(landmarks: ["La Nueva Barquita", "Teleférico T1 Sabana Perdida"],
                                  corridors: ["OMSA Corredor La Nueva Barquita", "Enlace Teleférico T1"]),
        "OMSA_DS_PASEO_RIO": .init(landmarks: ["Nuevo Domingo Savio", "Paseo del Río", "Los Guandules"],
                                   corridors: ["OMSA Corredor Domingo Savio", "Enlace Teleférico T1"]),
    ]

    static func urbanContext(_ st: Station) -> UrbanContext {
        if let exact = urbanByStation[st.id] { return exact }
        let corridors = st.connections.map { $0.corridorName ?? "Conexión Línea \($0.targetLineId)" }.prefix(2)
        let stopLabel = st.isBus ? "Parada" : "Estación"
        return UrbanContext(landmarks: [st.sector, "\(stopLabel) #\(st.order) · \(st.lineId)"],
                            corridors: corridors.isEmpty ? ["Rutas urbanas alimentadoras OMSA / SIT"] : Array(corridors))
    }

    static func whatsAppArrival(_ st: Station, route: TransitRoute?, lang: Lang) -> (text: String, url: URL) {
        let vehicle: String
        if st.isOmsa {
            vehicle = lang.pick("el autobús OMSA", "the OMSA bus")
        } else if st.isSit {
            vehicle = lang.pick("el Corredor SIT", "the SIT Bus Corridor")
        } else if st.isTeleferico {
            vehicle = lang.pick("el Teleférico", "the Cable Car")
        } else {
            vehicle = lang.pick("el Metro", "the Metro")
        }
        let stopWordEs = st.isBus ? "la parada" : "la estación"
        let stopWordEn = st.isBus ? "stop" : "station"
        let text: String
        if let r = route, r.destination.id != st.id {
            let est = max(4, jsRound(Double(r.totalMinutes) * 0.65))
            text = lang.pick(
                "Voy en \(vehicle) por \(stopWordEs) \(st.officialName) rumbo a \(r.destination.officialName), llego en aprox. \(est) min.",
                "I'm on \(vehicle) passing \(st.officialName) \(stopWordEn) heading to \(r.destination.officialName), arriving in approx. \(est) min.")
        } else {
            text = lang.pick(
                "Estoy en \(vehicle), \(st.isBus ? "parada" : "estación") \(st.officialName) (\(st.lineId) · \(st.sector)). Te aviso al salir.",
                "I'm at \(vehicle) \(stopWordEn) \(st.officialName) (\(st.lineId) · \(st.sector)). I'll message when exiting.")
        }
        var c = URLComponents(string: "https://wa.me/")!
        c.queryItems = [URLQueryItem(name: "text", value: text)]
        return (text, c.url!)
    }
}

// MARK: - Atajos frecuentes (Casa / Trabajo / Universidad)

struct FrequentShortcut: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case casa = "CASA", trabajo = "TRABAJO", universidad = "UNIVERSIDAD" }
    let id: Kind
    let labelEs: String
    let labelEn: String
    var originId: String
    var destinationId: String
    // Las versiones anteriores solo guardaban los extremos del trayecto.
    var stepFree: Bool? = nil
    var busCorridor: Bool? = nil

    func matches(origin: String, destination: String, options: RouteOptions) -> Bool {
        originId == origin && destinationId == destination
            && (stepFree == nil || stepFree == options.requireStepFree)
            && (busCorridor ?? false) == options.includeBusCorridor
    }

    var symbol: String {
        switch id { case .casa: "house.fill"; case .trabajo: "briefcase.fill"; case .universidad: "graduationcap.fill" }
    }

    static let defaults: [FrequentShortcut] = [
        .init(id: .casa, labelEs: "Casa", labelEn: "Home", originId: "L1_JUAN_PABLO_DUARTE", destinationId: "L1_MAMA_TINGO"),
        .init(id: .trabajo, labelEs: "Trabajo", labelEn: "Work", originId: "T2_LOS_ALCARRIZOS", destinationId: "L1_CENTRO_DE_LOS_HEROES"),
        .init(id: .universidad, labelEs: "Universidad", labelEn: "University", originId: "T2_LOS_ALCARRIZOS", destinationId: "L1_AMIN_ABEL"),
    ]
}

// MARK: - Markdown del chat (negritas, enlaces sin repetir, párrafos)

enum ChatToken: Hashable, Sendable {
    case text(String)
    case bold(String)
    case link(label: String, url: String)
}

enum ChatMarkdown {
    private static let pattern = try! NSRegularExpression(
        pattern: #"(\*\*([^*]+)\*\*)|(\[([^\]]+)\]\((https?://[^\s)]+)\))|(https?://[^\s)<>]+)"#)
    private static let bullet = try! NSRegularExpression(pattern: #"^[-*•]\s+"#)
    private static let trailing = try! NSRegularExpression(pattern: #"[.,;]+$"#)

    private static func trimTrailing(_ s: String) -> String {
        trailing.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
    }

    /// Cada elemento es un párrafo (una línea no vacía)
    static func parse(_ raw: String) -> [[ChatToken]] {
        guard !raw.isEmpty else { return [] }
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var seen = Set<String>()
        return lines.map { line in
            let ns = line as NSString
            let clean = bullet.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "• ")
            let cs = clean as NSString
            var tokens: [ChatToken] = []
            var last = 0
            for m in pattern.matches(in: clean, range: NSRange(location: 0, length: cs.length)) {
                if m.range.location > last {
                    let plain = cs.substring(with: NSRange(location: last, length: m.range.location - last))
                        .replacingOccurrences(of: "**", with: "")
                    if !plain.isEmpty { tokens.append(.text(plain)) }
                }
                func group(_ i: Int) -> String? {
                    let r = m.range(at: i)
                    return r.location == NSNotFound ? nil : cs.substring(with: r)
                }
                if group(1) != nil, let b = group(2) {
                    tokens.append(.bold(b.trimmingCharacters(in: .whitespacesAndNewlines)))
                } else if group(3) != nil, let label = group(4), let u = group(5) {
                    let url = trimTrailing(u)
                    if seen.insert(url).inserted {
                        tokens.append(.link(label: label.trimmingCharacters(in: .whitespacesAndNewlines), url: url))
                    } else {
                        tokens.append(.text(label.trimmingCharacters(in: .whitespacesAndNewlines)))
                    }
                } else if let u = group(6) {
                    let url = trimTrailing(u)
                    if seen.insert(url).inserted {
                        var label = "Ver enlace"
                        if let host = URL(string: url)?.host() {
                            label = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                        }
                        tokens.append(.link(label: label, url: url))
                    }
                }
                last = m.range.location + m.range.length
            }
            if last < cs.length {
                let rest = cs.substring(from: last).replacingOccurrences(of: "**", with: "")
                if !rest.isEmpty { tokens.append(.text(rest)) }
            }
            return tokens
        }
    }
}
