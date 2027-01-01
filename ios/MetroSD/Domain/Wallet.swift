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

    func subtitle(_ lang: Lang) -> String {
        switch self {
        case .metro: lang.pick("Metro y Teleférico", "Metro & Cable Car")
        case .sit: lang.pick("SIT Integrada · Ventana 90 min", "Integrated SIT · 90-min window")
        case .bank: lang.pick("Contactless · Visa / Mastercard", "Contactless · Visa / Mastercard")
        }
    }

    var subtitle: String { subtitle(.es) }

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

    func label(_ lang: Lang) -> String {
        switch self {
        case .blue: lang.pick("Azul", "Blue")
        case .emerald: lang.pick("Esmeralda", "Emerald")
        case .obsidian: lang.pick("Obsidiana", "Obsidian")
        case .crimson: lang.pick("Carmesí", "Crimson")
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

    /// Costo según las tarifas actualizables de servicio.json
    func cost(fares: FareTable) -> Double {
        switch self {
        case .metro: Double(fares.metroSingleDOP)
        case .freeTransfer: 0
        case .sit: Double(fares.integratedCapDOP)
        }
    }

    /// Mismo cobro que la web: Metro/Teleférico RD$20; tope integrado SIT RD$35 (desde el 13 jul 2026)
    var cost: Double { cost(fares: ServiceData.bundled.fares) }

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

    /// Opciones de recarga calculadas desde servicio.json y en el idioma elegido
    static func options(fares: FareTable, lang: Lang) -> [TopUpOption] {
        let single = max(1, fares.metroSingleDOP)
        let m10Paid = Double(fares.multi10DOP)
        let m10Credit = Double(single * 10)
        let m10Save = max(0, Int(m10Credit - m10Paid))
        let m20Paid = Double(fares.multi20DOP)
        let m20Credit = Double(single * 20)
        let m20Save = max(0, Int(m20Credit - m20Paid))
        return [
            .init(id: "TOP_100", label: "RD$100", paidDOP: 100, creditedDOP: 100,
                  badge: lang.pick("\(100 / single) viajes · RD$\(single) c/u", "\(100 / single) rides · RD$\(single) each")),
            .init(id: "TOP_200", label: "RD$200", paidDOP: 200, creditedDOP: 200,
                  badge: lang.pick("\(200 / single) viajes · RD$\(single) c/u", "\(200 / single) rides · RD$\(single) each")),
            .init(id: "MULTI_10", label: "Multi 10 · RD$\(fares.multi10DOP)", paidDOP: m10Paid, creditedDOP: m10Credit,
                  badge: lang.pick("10 viajes · Ahorras RD$\(m10Save)", "10 rides · Save RD$\(m10Save)")),
            .init(id: "MULTI_20", label: "Multi 20 · RD$\(fares.multi20DOP)", paidDOP: m20Paid, creditedDOP: m20Credit,
                  badge: lang.pick("20 viajes · Ahorras RD$\(m20Save)", "20 rides · Save RD$\(m20Save)")),
        ]
    }

    static let all: [TopUpOption] = options(fares: ServiceData.bundled.fares, lang: .es)
}

enum WalletLogic {
    /// El importe debe poder redondearse a centavos y representarse antes de guardarlo.
    static func validBalance(_ amount: Double) -> Bool {
        amount >= 0 && Int(exactly: (amount * 100).rounded()) != nil
    }

    static func normalizedBalance(_ amount: Double) -> Double {
        validBalance(amount) ? (amount * 100).rounded() / 100 : 0
    }

    struct TapResult {
        var success: Bool
        var error: String?
        var cards: [WalletCard]
        var activity: WalletActivity?
        var startsTimer: Bool
        var charged: Double
    }

    static func tap(cards: [WalletCard], cardId: String, scenario: NfcScenario, stationName: String,
                    fares: FareTable = ServiceData.bundled.fares, lang: Lang = .es, now: Date = .now) -> TapResult {
        guard let card = cards.first(where: { $0.id == cardId }) else {
            return TapResult(success: false, error: lang.pick("Tarjeta no encontrada.", "Card not found."),
                             cards: cards, startsTimer: false, charged: 0)
        }
        let cost = scenario.cost(fares: fares)
        let isBank = card.type == .bank
        if !isBank, card.balanceDOP < cost {
            return TapResult(success: false,
                             error: lang.pick(
                                "Saldo insuficiente en \(card.title) (RD$\(String(format: "%.2f", card.balanceDOP))). Realiza una recarga rápida.",
                                "Insufficient balance on \(card.title) (RD$\(String(format: "%.2f", card.balanceDOP))). Record a top-up first."),
                             cards: cards, startsTimer: false, charged: 0)
        }
        let updated: [WalletCard] = isBank ? cards : cards.map { c in
            var c = c
            if c.id == cardId { c.balanceDOP = ((c.balanceDOP - cost) * 100).rounded() / 100 }
            return c
        }
        let costInt = Int(cost.rounded())
        let titles: [NfcScenario: String] = [
            .metro: lang.pick("Torniquete Metro · \(stationName)", "Metro Gate · \(stationName)"),
            .freeTransfer: lang.pick("Transbordo Gratuito · \(stationName)", "Free Transfer · \(stationName)"),
            .sit: lang.pick("Corredor SIT Integrado · \(stationName)", "Integrated SIT Corridor · \(stationName)"),
        ]
        let subtitles: [NfcScenario: String] = [
            .metro: isBank
                ? lang.pick("Paso contactless anotado · RD$\(costInt) (sin saldo en app)", "Contactless ride logged · RD$\(costInt) (no balance tracked)")
                : lang.pick("Pasaje anotado · RD$\(costInt)", "Ride logged · RD$\(costInt)"),
            .freeTransfer: lang.pick("Transferencia sin costo adicional (RD$0)", "No extra fare transfer (RD$0)"),
            .sit: isBank
                ? lang.pick("Ventana integrada de \(fares.integratedWindowMinutes) min (contactless)", "\(fares.integratedWindowMinutes)-min integrated window (contactless)")
                : lang.pick("Ventana integrada de \(fares.integratedWindowMinutes) min activada", "\(fares.integratedWindowMinutes)-min integrated window started"),
        ]
        let kinds: [NfcScenario: WalletActivity.Kind] = [.metro: .tripMetro, .freeTransfer: .transferFree, .sit: .tripSit]
        let act = WalletActivity(id: "act_\(UUID().uuidString)", cardId: card.id, cardTitle: card.title,
                                 title: titles[scenario]!, subtitle: subtitles[scenario]!, amountDOP: -cost,
                                 date: now, kind: kinds[scenario]!)
        return TapResult(success: true, cards: updated, activity: act, startsTimer: scenario == .sit, charged: cost)
    }

    static func topUp(cards: [WalletCard], cardId: String, option: TopUpOption, lang: Lang = .es, now: Date = .now)
        -> (cards: [WalletCard], activity: WalletActivity?) {
        guard let card = cards.first(where: { $0.id == cardId }), card.type != .bank,
              option.creditedDOP > 0, validBalance(card.balanceDOP + option.creditedDOP) else { return (cards, nil) }
        let updated = cards.map { c in
            var c = c
            if c.id == cardId { c.balanceDOP = ((c.balanceDOP + option.creditedDOP) * 100).rounded() / 100 }
            return c
        }
        let act = WalletActivity(id: "topup_\(UUID().uuidString)", cardId: card.id, cardTitle: card.title,
                                 title: lang.pick("Recarga \(option.label)", "Top-up \(option.label)"),
                                 subtitle: lang.pick("Acreditado RD$\(Int(option.creditedDOP)).00 · registro en este teléfono",
                                                     "Credited RD$\(Int(option.creditedDOP)).00 · recorded on this phone"),
                                 amountDOP: option.creditedDOP, date: now, kind: .topUp)
        return (updated, act)
    }

    /// Recarga de monto libre (OPRET permite de RD$20 a RD$7,000)
    static func topUpCustom(cards: [WalletCard], cardId: String, amountDOP: Double, lang: Lang = .es, now: Date = .now)
        -> (cards: [WalletCard], activity: WalletActivity?) {
        guard amountDOP.isFinite, amountDOP > 0 else { return (cards, nil) }
        let clamped = min(7000, max(20, (amountDOP * 100).rounded() / 100))
        guard let card = cards.first(where: { $0.id == cardId }), card.type != .bank,
              validBalance(card.balanceDOP + clamped) else { return (cards, nil) }
        let updated = cards.map { c in
            var c = c
            if c.id == cardId { c.balanceDOP = ((c.balanceDOP + clamped) * 100).rounded() / 100 }
            return c
        }
        let label = clamped.rounded() == clamped ? "RD$\(Int(clamped))" : String(format: "RD$%.2f", clamped)
        let act = WalletActivity(id: "topup_\(UUID().uuidString)", cardId: card.id, cardTitle: card.title,
                                 title: lang.pick("Recarga libre · \(label)", "Custom top-up · \(label)"),
                                 subtitle: lang.pick("Acreditado \(label) · registro en este teléfono",
                                                     "Credited \(label) · recorded on this phone"),
                                 amountDOP: clamped, date: now, kind: .topUp)
        return (updated, act)
    }

    static func updateCard(cards: [WalletCard], cardId: String, title: String, last4: String,
                           type: WalletCardType, theme: CardTheme, balance: Double, lang: Lang = .es) -> [WalletCard] {
        let digits = String(last4.filter(\.isNumber).suffix(4))
        let padded = String(repeating: "0", count: max(0, 4 - digits.count)) + digits
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard type == .bank || validBalance(balance) else { return cards }
        let cleanBalance = type == .bank ? 0 : normalizedBalance(balance)
        return cards.map { c in
            guard c.id == cardId else { return c }
            var copy = c
            copy.title = name.isEmpty ? lang.pick("Mi Tarjeta SIT", "My SIT Card") : name
            copy.last4 = padded
            copy.type = type
            copy.theme = theme
            copy.balanceDOP = cleanBalance
            return copy
        }
    }

    static func newCard(title: String, last4: String, type: WalletCardType, theme: CardTheme, balance: Double,
                        lang: Lang = .es, now: Date = .now) -> WalletCard {
        let digits = String(last4.filter(\.isNumber).suffix(4))
        let padded = String(repeating: "0", count: max(0, 4 - digits.count)) + digits
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return WalletCard(id: "card_\(UUID().uuidString)", type: type,
                          title: name.isEmpty ? lang.pick("Mi Tarjeta SIT", "My SIT Card") : name, last4: padded,
                          balanceDOP: type == .bank ? 0 : normalizedBalance(balance), theme: theme)
    }
}
