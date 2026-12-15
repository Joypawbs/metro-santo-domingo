import SwiftUI

/// "Datos verificados el 11 dic 2026" y, si pasaron más días de los que dice servicio.json (60),
/// un aviso para confirmar con la EMT antes de viajar.
struct DataFreshnessLabel: View {
    var compact = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        let s = app.service
        let date = DataFreshness.display(s.verifiedAt, lang: app.lang)
        let days = DataFreshness.days(since: s.verifiedAt, now: app.now()) ?? 0
        let stale = app.dataIsStale
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(stale ? app.t("Datos de hace \(days) días (\(date))", "Data is \(days) days old (\(date))")
                           : app.t("Datos verificados el \(date)", "Data verified \(date)"))
                    .font((compact ? Font.caption2 : .caption).weight(.semibold))
                if stale {
                    Text(app.t("Pueden haber cambiado: confirma horarios y tarifas con la EMT (OPRET).",
                               "They may have changed: check hours and fares with EMT (OPRET)."))
                        .font(.caption2)
                } else if !compact {
                    Text(app.t("Versión \(s.version) · se actualiza sola con conexión",
                               "Version \(s.version) · updates itself when online"))
                        .font(.caption2)
                }
            }
        } icon: {
            Image(systemName: stale ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                .foregroundStyle(stale ? Brand.warn : Brand.ok)
        }
        .foregroundStyle(stale ? Brand.warn : Brand.subtle)
        .accessibilityElement(children: .combine)
    }
}

/// Etiqueta corta del origen de un dato: verificado (oficial o EMT en prensa) o estimado
struct DataStatusTag: View {
    let status: DataStatus
    @EnvironmentObject private var app: AppState

    var body: some View {
        let (text, icon, color): (String, String, Color) = switch status {
        case .official: (app.t("Oficial", "Official"), "checkmark.seal.fill", Brand.ok)
        case .press: (app.t("EMT en prensa", "EMT via press"), "newspaper.fill", .blue)
        case .estimated: (app.t("Estimado", "Estimated"), "wand.and.stars", Brand.warn)
        }
        Label(text, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }
}

/// Distintivo "Tarjeta bancaria" (Visa/Mastercard sin contacto, Apple Pay, Google Pay)
struct ContactlessBadge: View {
    var compact = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "creditcard.fill")
            if !compact { Text(app.t("Tarjeta bancaria", "Bank card")) }
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 5 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(Color(hex: "#0F5C8C").gradient, in: Capsule()) // texto blanco a 7:1
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.t("Acepta tarjeta bancaria sin contacto y Apple Pay", "Accepts contactless bank cards and Apple Pay"))
    }
}

/// Punto de estado que late mientras la línea está abierta
struct LiveDot: View {
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var pulse = false

    var body: some View {
        ZStack {
            if open && !reduce {
                Circle().fill(Brand.ok.opacity(0.35))
                    .scaleEffect(pulse ? 2.1 : 1)
                    .opacity(pulse ? 0 : 1)
            }
            Circle().fill(open ? Brand.ok : Color.secondary)
        }
        .frame(width: 8, height: 8)
        .onAppear { syncPulse() }
        .onChangeCompat(of: open) { _ in syncPulse() }
        .accessibilityHidden(true)
    }

    private func syncPulse() {
        guard open, !reduce else {
            pulse = false
            return
        }
        pulse = false
        withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
    }
}

extension LineNow {
    /// "Abierta · cierra 10:30 PM" / "Cerrada · abre 6:00 AM"
    func headline(_ lang: Lang) -> String {
        let holidayTag = isHoliday ? lang.pick(" · Feriado", " · Holiday") : ""
        if isOpen, let t = today {
            return lang.pick("Abierta · cierra ", "Open · closes ") + Clock.display(t.close) + holidayTag
        }
        if let m = minutesToOpen, let at = opensAt {
            // Dentro de las próximas 24 h basta la hora; más lejos, cuánto falta
            return (m < 24 * 60 ? lang.pick("Cerrada · abre ", "Closed · opens ") + Clock.display(at)
                                : lang.pick("Cerrada · abre en ", "Closed · opens in ") + Durations.short(m)) + holidayTag
        }
        return lang.pick("Sin servicio", "No service") + holidayTag
    }

    /// "Tren cada ~3 min" / "Autobús cada ~5 min" / "Cabinas continuas"
    func frequency(_ lang: Lang) -> String? {
        guard isOpen else { return nil }
        if continuous { return lang.pick("Cabinas continuas", "Continuous cabins") }
        guard let w = maxWaitMinutes else { return nil }
        if lineId.hasPrefix("SIT_") || lineId.hasPrefix("OMSA_") {
            return lang.pick("Autobús cada ~\(w) min", "Bus every ~\(w) min")
        }
        return lang.pick("Tren cada ~\(w) min", "Train every ~\(w) min")
    }
}
