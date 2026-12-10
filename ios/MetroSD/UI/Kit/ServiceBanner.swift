import SwiftUI

/// Aviso de servicio: sistema cerrado, cierre en menos de una hora o clima del Teleférico.
/// Solo lee los horarios que ya calcula Commuter.serviceStatus; no hay datos en vivo.
struct ServiceAlert: Equatable {
    enum Kind: Equatable { case closed, closingSoon, weather }
    let kind: Kind
    let title: String
    let detail: String

    /// Minutos antes del cierre en que se avisa
    static let warnMinutes = 60

    /// - lines: líneas del viaje (Ruta). Vacío = toda la red (Mapa).
    /// - includeWeather: el aviso de clima solo tiene sentido si el viaje usa el Teleférico.
    static func make(now: Date, lang: Lang, lines: [String] = [], includeWeather: Bool = false) -> ServiceAlert? {
        let usesMetro = lines.isEmpty || lines.contains { $0.hasPrefix("L") }
        let usesCable = lines.isEmpty || lines.contains { $0.hasPrefix("T") }
        let s = Commuter.serviceStatus(now: now, lang: lang)
        // "¿Cierra pronto?" sin tocar el dominio: ¿seguirá abierto dentro de una hora?
        let later = Commuter.serviceStatus(now: now.addingTimeInterval(Double(warnMinutes) * 60), lang: lang)

        var closed: [String] = [], closing: [String] = []
        let metro = lang.pick("Metro", "Metro"), cable = lang.pick("Teleférico", "Cable car")
        if usesMetro {
            if !s.metroOpen { closed.append("\(metro): \(s.metroRemainingText.lowercasedFirst)") }
            else if !later.metroOpen { closing.append("\(metro): \(s.metroRemainingText.lowercasedFirst)") }
        }
        if usesCable {
            if !s.telefericoOpen { closed.append("\(cable): \(s.telefericoRemainingText.lowercasedFirst)") }
            else if !later.telefericoOpen { closing.append("\(cable): \(s.telefericoRemainingText.lowercasedFirst)") }
        }

        if !closed.isEmpty {
            let all = closed.count == (usesMetro ? 1 : 0) + (usesCable ? 1 : 0)
            return ServiceAlert(kind: .closed,
                                 title: all ? lang.pick("Servicio cerrado ahora", "Service closed now")
                                            : lang.pick("Parte del servicio está cerrada", "Part of the service is closed"),
                                 detail: (closed + closing).joined(separator: " · "))
        }
        if !closing.isEmpty {
            return ServiceAlert(kind: .closingSoon, title: lang.pick("Cierra pronto", "Closing soon"),
                                 detail: closing.joined(separator: " · "))
        }
        if includeWeather, usesCable, !lines.isEmpty {
            return ServiceAlert(kind: .weather, title: lang.pick("Teleférico: aviso por clima", "Cable car: weather advisory"),
                                 detail: lang.pick(s.telefericoWeatherNoticeEs, s.telefericoWeatherNoticeEn))
        }
        return nil
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// Franja de aviso reutilizable (Mapa y Ruta). Se recalcula cada minuto y desaparece sola.
struct ServiceBanner: View {
    var lines: [String] = []
    var includeWeather = false
    @EnvironmentObject private var app: AppState
    @Environment(\.dynamicTypeSize) private var typeSize
    /// El aviso de clima se abre completo al tocarlo
    @State private var expanded = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            if let n = ServiceAlert.make(now: ctx.date, lang: app.lang, lines: lines, includeWeather: includeWeather) {
                let (icon, color): (String, Color) = switch n.kind {
                case .closed: ("moon.zzz.fill", Brand.danger)
                case .closingSoon: ("clock.badge.exclamationmark", Brand.warn)
                case .weather: ("cloud.bolt.fill", .accentColor)
                }
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: icon).foregroundStyle(color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.title).font(.subheadline.weight(.semibold))
                        // Aviso de seguridad: con letra grande (115 % o más) siempre completo; con letra normal,
                        // 2 líneas que se abren completas al tocar
                        let clipped = n.kind == .weather && !expanded && typeSize < .xLarge
                        Text(n.detail).font(.footnote).foregroundStyle(Brand.subtle)
                            .lineLimit(clipped ? 2 : nil)
                            .fixedSize(horizontal: false, vertical: !clipped)
                        if clipped {
                            Text(app.t("Toca para leer completo", "Tap to read it all"))
                                .font(.caption2.weight(.semibold)).foregroundStyle(.tint)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { if n.kind == .weather { Motion.run { expanded.toggle() } } }
                // VoiceOver lee siempre el texto completo (el recorte es solo visual)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(n.title). \(n.detail)")
            }
        }
    }
}
