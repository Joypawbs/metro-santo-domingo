import SwiftUI

/// Aviso de servicio: líneas cerradas, cierre en menos de una hora, avisos publicados en
/// servicio.json (cierres, mantenimientos) o clima del Teleférico. Lee el horario de servicio.json;
/// no hay datos en vivo.
struct ServiceAlert: Equatable {
    enum Kind: Equatable { case closed, closingSoon, notice(RemoteNotice.Severity), weather }
    let kind: Kind
    let title: String
    let detail: String

    /// Minutos antes del cierre en que se avisa
    static let warnMinutes = 60
    private static let coreLines: Set<String> = ["L1", "L2", "L2C", "T1", "T2"]

    /// - lines: líneas del viaje (Ruta). Vacío = red troncal rail/cable (Mapa).
    /// - stationId: estación concreta si aplica (StationSheet).
    /// - includeWeather: el aviso de clima solo tiene sentido si el viaje usa el Teleférico.
    static func make(now: Date, lang: Lang, lines: [String] = [], stationId: String? = nil,
                     includeWeather: Bool = false, service: ServiceData = .bundled) -> ServiceAlert? {
        let relevant = service.lines.filter { lines.isEmpty ? Self.coreLines.contains($0.lineId) : lines.contains($0.lineId) }
        let holidays = service.holidays ?? []
        let states = relevant.map { LiveService.status(of: $0, at: now, holidays: holidays) }
        let closed = states.filter { !$0.isOpen }
        let closing = states.filter { $0.isOpen && ($0.minutesToClose ?? .max) <= warnMinutes }
        let notices = LiveService.activeNotices(service, lines: lines, stationId: stationId, at: now)

        if let closure = notices.first(where: { $0.severity == .closure }) {
            return notice(closure, lang: lang)
        }
        if !closed.isEmpty {
            return ServiceAlert(kind: .closed,
                                title: closed.count == states.count ? lang.pick("Servicio cerrado ahora", "Service closed now")
                                                                    : lang.pick("Parte del servicio está cerrada", "Part of the service is closed"),
                                detail: summary(closed + closing, lang: lang))
        }
        if let warning = notices.first(where: { $0.severity == .warning }) {
            return notice(warning, lang: lang)
        }
        if !closing.isEmpty {
            return ServiceAlert(kind: .closingSoon, title: lang.pick("Cierra pronto", "Closing soon"),
                                detail: summary(closing, lang: lang))
        }
        if let info = notices.first { return notice(info, lang: lang) }
        let usesCable = lines.contains { $0.hasPrefix("T") }
        if includeWeather, usesCable {
            let s = Commuter.serviceStatus(now: now, lang: lang)
            return ServiceAlert(kind: .weather, title: lang.pick("Teleférico: aviso por clima", "Cable car: weather advisory"),
                                detail: lang.pick(s.telefericoWeatherNoticeEs, s.telefericoWeatherNoticeEn))
        }
        return nil
    }

    private static func notice(_ n: RemoteNotice, lang: Lang) -> ServiceAlert {
        ServiceAlert(kind: .notice(n.severity), title: lang.pick(n.titleEs, n.titleEn), detail: lang.pick(n.bodyEs, n.bodyEn))
    }

    /// "L1 · L2: cierra en 45 min · T2: abre en 8 h" (las líneas con el mismo estado van juntas)
    static func summary(_ states: [LineNow], lang: Lang) -> String {
        var groups: [(text: String, lines: [String])] = []
        for s in states {
            let text: String
            if s.isOpen { text = lang.pick("cierra en ", "closes in ") + Durations.short(s.minutesToClose ?? 0) }
            else if let m = s.minutesToOpen { text = lang.pick("abre en ", "opens in ") + Durations.short(m) }
            else { text = lang.pick("sin servicio", "no service") }
            if let i = groups.firstIndex(where: { $0.text == text }) { groups[i].lines.append(s.lineId) }
            else { groups.append((text, [s.lineId])) }
        }
        return groups.map { "\($0.lines.joined(separator: " · ")): \($0.text)" }.joined(separator: " — ")
    }
}

enum Durations {
    /// 45 → "45 min"; 450 → "7 h 30 min"; 120 → "2 h"
    static func short(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}

/// Franja de aviso reutilizable (Mapa y Ruta). Se recalcula cada 30 s y desaparece sola.
struct ServiceBanner: View {
    var lines: [String] = []
    var stationId: String? = nil
    var includeWeather = false
    @EnvironmentObject private var app: AppState
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Los avisos largos se abren completos al tocarlos
    @State private var expanded = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            if let n = ServiceAlert.make(now: app.now(ctx.date), lang: app.lang, lines: lines,
                                         stationId: stationId, includeWeather: includeWeather, service: app.service) {
                let (icon, color): (String, Color) = switch n.kind {
                case .closed: ("moon.zzz.fill", Brand.danger)
                case .closingSoon: ("clock.badge.exclamationmark", Brand.warn)
                case .notice(.closure): ("exclamationmark.octagon.fill", Brand.danger)
                case .notice(.warning): ("exclamationmark.triangle.fill", Brand.warn)
                case .notice(.info): ("info.circle.fill", .accentColor)
                case .weather: ("cloud.bolt.fill", .accentColor)
                }
                let long = n.kind == .weather || n.kind == .notice(.info) || n.kind == .notice(.warning) || n.kind == .notice(.closure)
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: icon).foregroundStyle(color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.kind == .weather ? app.t("Clima y teleférico", "Cable car weather") : n.title)
                            .font(.subheadline.weight(.semibold))
                        // Con letra grande (115 % o más) siempre completo; con letra normal, 2 líneas que se abren al tocar
                        let clipped = long && !expanded && typeSize < .xLarge
                        if n.kind != .weather || expanded {
                            Text(n.detail).font(.footnote).foregroundStyle(Brand.subtle)
                                .lineLimit(clipped ? 2 : nil)
                                .fixedSize(horizontal: false, vertical: !clipped)
                        }
                    }
                    Spacer(minLength: 0)
                    if long {
                        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(Brand.subtle)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .frame(minHeight: 44)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { if long { Motion.run { expanded.toggle() } } }
                .transition(.move(edge: .top).combined(with: .opacity))
                // VoiceOver lee siempre el texto completo (el recorte es solo visual)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(long ? .isButton : [])
                .accessibilityLabel("\(n.title). \(n.detail)")
            }
        }
    }
}
