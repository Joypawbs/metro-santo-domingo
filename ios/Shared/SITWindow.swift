import Foundation

/// Etapa de la ventana SIT. Mismos umbrales que TransitEngine.transferWindow (15 y 5 minutos).
enum SITStage: String, Codable, Hashable, Sendable {
    case normal, warning15, critical5, expired
}

/// Ventana SIT de 90 minutos tal como la ven el widget y la Live Activity
struct SITWindowInfo: Codable, Hashable, Sendable {
    var startedAt: Date
    var windowMinutes: Int
    /// Transbordos gratuitos registrados desde que empezó la ventana
    var transfersUsed: Int

    static let warningMinutes = [15, 5]

    var endsAt: Date { startedAt.addingTimeInterval(Double(windowMinutes * 60)) }

    func warningDate(minutesLeft: Int) -> Date { endsAt.addingTimeInterval(-Double(minutesLeft * 60)) }

    func remainingSeconds(at now: Date) -> Int {
        let elapsed = Int(now.timeIntervalSince(startedAt).rounded(.down))
        return max(0, windowMinutes * 60 - elapsed)
    }

    func isActive(at now: Date) -> Bool { remainingSeconds(at: now) > 0 }

    func stage(at now: Date) -> SITStage {
        let r = remainingSeconds(at: now)
        if r <= 0 { return .expired }
        if r <= 300 { return .critical5 }
        if r <= 900 { return .warning15 }
        return .normal
    }

    /// Momentos en que cambia la etapa (avisos de 15 y 5 minutos y el final), después de `now`
    func stageChanges(after now: Date) -> [Date] {
        (Self.warningMinutes.map { warningDate(minutesLeft: $0) } + [endsAt]).filter { $0 > now }
    }
}
