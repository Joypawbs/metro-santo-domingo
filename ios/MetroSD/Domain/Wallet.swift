import Foundation

// Billetera SIT (port de la parte "wallet" de commuterUtils.ts). Diferencia con la web: no trae
// tarjetas ni saldos inventados. Empieza vacía y el usuario agrega sus tarjetas con el saldo que
// conoce. Pagar con NFC es una SIMULACIÓN: una app sin firmar no puede leer tarjetas reales.

enum WalletCardType: String, Codable, CaseIterable, Sendable {
    case metro = "METRO_OPRET", sit = "SIT_INTEGRADA", bank = "BANK_CONTACTLESS"

    func label(_ lang: Lang) -> String {
        switch self {
        case .metro: lang.pick("Tarjeta Metro", "Metro card")
        case .sit: lang.pick("Tarjeta SIT", "SIT card")
        case .bank: lang.pick("Bancaria sin contacto", "Contactless bank card")
        }
    }
    var subtitle: String {
        switch self {
        case .metro: "Metro y Teleférico"
        case .sit: "SIT Integrada · Ventana 90 min"
        case .bank: "Contactless · Visa / Mastercard"
        }
    }
    var network: String {
        switch self { case .metro: "METRO"; case .sit: "SIT RD"; case .bank: "CARD" }
    }
}

enum CardTheme: String, Codable, CaseIterable, Sendable {
    case blue = "BLUE", emerald = "EMERALD", obsidian = "OBSIDIAN", crimson = "CRIMSON"
    /// Degradado (desde, hasta) y acento, los mismos de la web
    var colors: (from: String, to: String, accent: String) {
        switch self {
        case .blue: ("#0055A5", "#0A1E3D", "#38BDF8")
        case .emerald: ("#0D9488", "#082F2E", "#34D399")
        case .obsidian: ("#272C3D", "#0A0D14", "#F59E0B")
        case .crimson: ("#B91C1C", "#3B0A12", "#FB7185")
        }
    }
}

struct WalletCard: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var type: WalletCardType
    var title: String
    var last4: String
    var balanceDOP: Double
    var theme: CardTheme

    var maskedSerial: String { "•••• \(last4)" }
}

struct WalletActivity: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case tripMetro = "TRIP_METRO", tripSit = "TRIP_SIT", transferFree = "TRANSFER_FREE", topUp = "TOP_UP" }
    var id: String
    var cardId: String
    var cardTitle: String
    var title: String
    var subtitle: String
    var amountDOP: Double
    var date: Date
    var kind: Kind
}

/// Escenario del torniquete en la simulación NFC
enum NfcScenario: String, CaseIterable, Sendable {
    case metro = "METRO_20", freeTransfer = "FREE_TRANSFER_0", sit = "SIT_35"

    /// Mismo cobro que la web: Metro/Teleférico RD$20; tope integrado SIT RD$35 (desde el 13 jul 2026)
    var cost: Double {
        switch self {
        case .metro: 20
        case .freeTransfer: 0
        case .sit: 35
        }
    }

    func title(_ lang: Lang) -> String {
        switch self {
        case .metro: lang.pick("Torniquete Metro / Teleférico", "Metro / Cable Car Gate")
        case .freeTransfer: lang.pick("Transbordo gratuito", "Free transfer")
        case .sit: lang.pick("Corredor SIT (90 min)", "SIT corridor (90 min)")
        }
    }
}

struct TopUpOption: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let paidDOP: Double
    let creditedDOP: Double
    let badge: String

    static let all: [TopUpOption] = [
        // Precios OPRET (diciembre 2026): viaje RD$20, Multi 10 RD$185, Multi 20 RD$360
        .init(id: "TOP_100", label: "RD$100", paidDOP: 100, creditedDOP: 100, badge: "5 viajes · RD$20 c/u"),
        .init(id: "TOP_200", label: "RD$200", paidDOP: 200, creditedDOP: 200, badge: "10 viajes · RD$20 c/u"),
        .init(id: "MULTI_10", label: "Multi 10 · RD$185", paidDOP: 185, creditedDOP: 200, badge: "10 viajes · Ahorras RD$15"),
        .init(id: "MULTI_20", label: "Multi 20 · RD$360", paidDOP: 360, creditedDOP: 400, badge: "20 viajes · Ahorras RD$40"),
    ]
}

enum WalletLogic {
    struct TapResult {
        var success: Bool
        var error: String?
        var cards: [WalletCard]
        var activity: WalletActivity?
        var startsTimer: Bool
        var charged: Double
    }

    static func tap(cards: [WalletCard], cardId: String, scenario: NfcScenario, stationName: String,
                    now: Date = .now) -> TapResult {
        guard let card = cards.first(where: { $0.id == cardId }) else {
            return TapResult(success: false, error: "Tarjeta no encontrada.", cards: cards, startsTimer: false, charged: 0)
        }
        let cost = scenario.cost
        if card.balanceDOP < cost {
            return TapResult(success: false,
                             error: "Saldo insuficiente en \(card.title) (RD$\(String(format: "%.2f", card.balanceDOP))). Realiza una recarga rápida.",
                             cards: cards, startsTimer: false, charged: 0)
        }
        let updated = cards.map { c in
            var c = c
            if c.id == cardId { c.balanceDOP = ((c.balanceDOP - cost) * 100).rounded() / 100 }
            return c
        }
        let titles: [NfcScenario: String] = [
            .metro: "Torniquete Metro · \(stationName)",
            .freeTransfer: "Transbordo Gratuito · \(stationName)",
            .sit: "Corredor SIT Integrado · \(stationName)",
        ]
        let subtitles: [NfcScenario: String] = [
            .metro: "Pago NFC simulado · RD$20",
            .freeTransfer: "Transferencia sin costo adicional (RD$0)",
            .sit: "Ventana integrada de 90 min activada",
        ]
        let kinds: [NfcScenario: WalletActivity.Kind] = [.metro: .tripMetro, .freeTransfer: .transferFree, .sit: .tripSit]
        let act = WalletActivity(id: "act_\(Int(now.timeIntervalSince1970 * 1000))", cardId: card.id, cardTitle: card.title,
                                 title: titles[scenario]!, subtitle: subtitles[scenario]!, amountDOP: -cost,
                                 date: now, kind: kinds[scenario]!)
        return TapResult(success: true, cards: updated, activity: act, startsTimer: scenario == .sit, charged: cost)
    }

    static func topUp(cards: [WalletCard], cardId: String, option: TopUpOption, now: Date = .now)
        -> (cards: [WalletCard], activity: WalletActivity?) {
        guard let card = cards.first(where: { $0.id == cardId }) else { return (cards, nil) }
        let updated = cards.map { c in
            var c = c
            if c.id == cardId { c.balanceDOP = ((c.balanceDOP + option.creditedDOP) * 100).rounded() / 100 }
            return c
        }
        let act = WalletActivity(id: "topup_\(Int(now.timeIntervalSince1970 * 1000))", cardId: card.id, cardTitle: card.title,
                                 title: "Recarga \(option.label)",
                                 subtitle: "Acreditado RD$\(Int(option.creditedDOP)).00 · registro en este teléfono",
                                 amountDOP: option.creditedDOP, date: now, kind: .topUp)
        return (updated, act)
    }

    static func newCard(title: String, last4: String, type: WalletCardType, theme: CardTheme, balance: Double,
                        now: Date = .now) -> WalletCard {
        let digits = String(last4.filter(\.isNumber).suffix(4))
        let padded = String(repeating: "0", count: max(0, 4 - digits.count)) + digits
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return WalletCard(id: "card_\(Int(now.timeIntervalSince1970 * 1000))", type: type,
                          title: name.isEmpty ? "Mi Tarjeta SIT" : name, last4: padded,
                          balanceDOP: max(0, balance), theme: theme)
    }
}
