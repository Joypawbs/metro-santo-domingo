import Foundation

// Modelos de la red oficial. Mismos campos que tools/referencia/data/officialTransitData.ts: red.json se
// exporta de ahí (tools/exportar-datos.ts) y se decodifica tal cual, sin transcribir datos a mano.

enum VerificationStatus: String, Codable, Hashable, Sendable {
    case verified = "VERIFIED"
    case highlighted = "HIGHLIGHTED_5_VALIDATION"
    case toVerify = "TODO_VERIFICAR"
}

enum OperationalStatus: String, Codable, Hashable, Sendable {
    case operational = "OPERATIONAL"
    case phased = "IN_TESTING_OR_PHASED"
    case planned = "PLANNED_FUTURE"
}

enum TransferType: String, Codable, Hashable, Sendable {
    case internalFree = "INTERNAL_FREE"
    case integratedTurnstile = "SIT_INTEGRATED_TURNSTILE"
    case busCorridor = "CORREDOR_OMSA_SIT"
}

struct FareRule: Codable, Hashable, Sendable {
    let id: String
    let nameEs: String
    let nameEn: String
    let amountDOP: Int
    let transferWindowMinutes: Int
    let appliesToModes: [LineMode]
    let requiresIntegratedTurnstile: Bool
    let descriptionEs: String
    let descriptionEn: String
    let verificationStatus: VerificationStatus
    let officialSource: String
    let verifiedAt: String
}

struct FareRules: Codable, Hashable, Sendable {
    let metroSingle: FareRule
    let busSingle: FareRule
    let integratedSit: FareRule
    let uiClarificationBannerEs: String
    let uiClarificationBannerEn: String
}

struct PaymentMethod: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let nameEs: String
    let nameEn: String
    let issuanceCostDOP: Int?
    let supportsIntegratedWindow: Bool
    let notesEs: String
    let notesEn: String
    let verificationStatus: VerificationStatus
}

struct Exemption: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let beneficiaryEs: String
    let beneficiaryEn: String
    let discountPercent: Int
    let conditionEs: String
    let conditionEn: String
    let verificationStatus: VerificationStatus
}

struct Connection: Codable, Hashable, Sendable {
    let targetStationId: String?
    let targetLineId: String
    let transferType: TransferType
    let corridorName: String?
    let walkingMinutes: Double
    let notesEs: String
    let notesEn: String
}

struct Accessibility: Codable, Hashable, Sendable {
    let hasElevator: Bool
    let hasRamp: Bool
    let hasTactilePaving: Bool
    let stepFreeVerified: Bool
    let statusNoteEs: String
    let statusNoteEn: String
    let verificationStatus: VerificationStatus
}

struct Coordinates: Codable, Hashable, Sendable {
    let lat: Double
    let lng: Double
}

struct Station: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let officialName: String
    let lineId: String
    let order: Int
    let coordinates: Coordinates
    let distanceToTrackMeters: Double
    let coordinateSource: String
    let sector: String
    let connections: [Connection]
    let accessibility: Accessibility
    let isHighlightedForValidation: Bool?
    let operationalStatus: OperationalStatus
    let verificationStatus: VerificationStatus

    var isTeleferico: Bool { lineId.hasPrefix("T") }
    var isSit: Bool { lineId.hasPrefix("SIT_") }
    var isOmsa: Bool { lineId.hasPrefix("OMSA_") }
    var isBus: Bool { isSit || isOmsa }
}

enum LineMode: String, Codable, Hashable, CaseIterable, Sendable {
    case metro = "METRO"
    case teleferico = "TELEFERICO"
    case corredorSit = "CORREDOR_SIT"
    case omsa = "OMSA"

    var isBus: Bool { self == .corredorSit || self == .omsa }

    var symbol: String {
        switch self {
        case .metro: "tram.fill"
        case .teleferico: "cablecar.fill"
        case .corredorSit, .omsa: "bus.fill"
        }
    }

    func label(_ lang: Lang) -> String {
        switch self {
        case .metro: "Metro"
        case .teleferico: lang.pick("Teleférico", "Cable Car")
        case .corredorSit: lang.pick("Corredores SIT", "SIT Corridors")
        case .omsa: "OMSA"
        }
    }

    func shortLabel(_ lang: Lang) -> String {
        switch self {
        case .metro: "Metro"
        case .teleferico: lang.pick("Teleférico", "Cable")
        case .corredorSit: "SIT"
        case .omsa: "OMSA"
        }
    }
}

struct Line: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let nameEs: String
    let nameEn: String
    let shortCode: String
    let mode: LineMode
    let colorHex: String
    let corridorDescriptionEs: String
    let corridorDescriptionEn: String
    let operationalStatus: OperationalStatus
    let scheduleSummaryEs: String
    let scheduleSummaryEn: String
    let verificationStatus: VerificationStatus
    let officialSource: String?
    let fareRuleId: String?
}

struct ServiceNotice: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let titleEs: String
    let titleEn: String
    let bodyEs: String
    let bodyEn: String
    let sourceEntity: String
    let sourceUrl: String
    let publishedDate: String
    let category: String
}

struct TransitNetwork: Codable, Hashable, Sendable {
    let schemaVersion: String
    let lastVerifiedDate: String
    let managingEntities: [String]
    let officialSources: [String]
    let fareRules: FareRules
    let paymentMethods: [PaymentMethod]
    let exemptions: [Exemption]
    let lines: [Line]
    let stations: [Station]
    let officialNotices: [ServiceNotice]

    func station(_ id: String) -> Station? { stations.first { $0.id == id } }
    func line(_ id: String) -> Line? { lines.first { $0.id == id } }

    /// La red empaquetada en la app (Resources/red.json)
    static let bundled: TransitNetwork = {
        guard let url = Bundle.main.url(forResource: "red", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let red = try? JSONDecoder().decode(TransitNetwork.self, from: data)
        else { fatalError("Falta red.json o no se pudo leer") }
        return red
    }()
}

/// Idioma de la interfaz (la web permite español e inglés)
enum Lang: String, Codable, CaseIterable, Sendable {
    case es, en

    func pick(_ es: String, _ en: String) -> String { self == .es ? es : en }
}
