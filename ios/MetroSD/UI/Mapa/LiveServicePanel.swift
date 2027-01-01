import SwiftUI

/// Panel "Servicio ahora" al pie del mapa: estado de cada línea según el horario, cada cuánto pasa
/// (oficial en hora pico, estimado el resto) y la fecha de los datos. Se recalcula cada 5 s.
/// No muestra trenes en vivo: no hay un feed oficial de posiciones.
struct LiveServicePanel: View {
    @EnvironmentObject private var app: AppState
    @State private var panelGroup: PanelGroup = .all

    private enum PanelGroup: CaseIterable {
        case all, rail, sit, omsa
        func label(_ lang: Lang) -> String {
            switch self {
            case .all: lang.pick("Todas", "All")
            case .rail: lang.pick("Metro / Cable", "Metro / Cable")
            case .sit: "SIT"
            case .omsa: "OMSA"
            }
        }
        func matches(_ mode: LineMode?) -> Bool {
            switch self {
            case .all: true
            case .rail: mode == .metro || mode == .teleferico
            case .sit: mode == .corredorSit
            case .omsa: mode == .omsa
            }
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let now = app.now(ctx.date)
            let baseLines = app.servicedLines.filter { svc in
                let modeOk = app.modeFilter == nil || app.red.line(svc.lineId)?.mode == app.modeFilter
                let lineOk = app.lineFilter == nil || svc.lineId == app.lineFilter
                return modeOk && lineOk
            }
            let allStates = baseLines.map { LiveService.status(of: $0, at: now, holidays: app.service.holidays ?? []) }
            let filteredLines = baseLines.filter {
                (app.modeFilter != nil || app.lineFilter != nil) ? true : panelGroup.matches(app.red.line($0.lineId)?.mode)
            }
            let filteredStates = filteredLines.map { LiveService.status(of: $0, at: now, holidays: app.service.holidays ?? []) }
            VStack(alignment: .leading, spacing: Space.control) {
                header(now: now, states: allStates)
                if app.servicePanelExpanded {
                    if app.modeFilter == nil && app.lineFilter == nil && baseLines.count > 5 {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(PanelGroup.allCases, id: \.self) { g in
                                    Button {
                                        Motion.run(Motion.snappy) { panelGroup = g }
                                    } label: {
                                        Text(g.label(app.lang))
                                            .font(.caption.weight(panelGroup == g ? .bold : .medium))
                                            .foregroundStyle(panelGroup == g ? .white : .primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(panelGroup == g ? Color.accentColor : Color.secondary.opacity(0.14),
                                                        in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    ScrollView {
                        VStack(spacing: Space.s) {
                            ForEach(filteredLines.indices, id: \.self) { i in
                                LineServiceRow(line: filteredLines[i], state: filteredStates[i])
                                if i < filteredLines.count - 1 { Divider() }
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    footer
                        .transition(.opacity)
                } else {
                    compactStrip(allStates)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
            .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        }
    }

    private func header(now: Date, states: [LineNow]) -> some View {
        let open = states.filter(\.isOpen).count
        return Button {
            Motion.run(Motion.snappy) { app.servicePanelExpanded.toggle() }
        } label: {
            HStack(spacing: Space.s) {
                LiveDot(open: open > 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.t("Servicio ahora", "Service now")).font(.headline)
                    Text(states.isEmpty ? app.t("Sin horarios disponibles", "No schedules available")
                         : open == states.count ? app.t("Todas las líneas abiertas (\(states.count))", "All lines open (\(states.count))")
                         : open == 0 ? app.t("Red cerrada", "Network closed")
                         : app.t("\(open) de \(states.count) líneas abiertas", "\(open) of \(states.count) lines open"))
                        .font(.caption).foregroundStyle(Brand.subtle)
                        .contentTransition(.opacity)
                }
                Spacer(minLength: 0)
                Text(Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60)))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(Motion.smooth, value: DayClock.seconds(now) / 60)
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
                    .background(.quaternary, in: Circle())
                    .foregroundStyle(Brand.subtle)
                    .rotationEffect(.degrees(app.servicePanelExpanded ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.t("Servicio ahora. \(open) de \(states.count) líneas abiertas. Hora de Santo Domingo \(Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60)))",
                                  "Service now. \(open) of \(states.count) lines open. Santo Domingo time \(Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60)))"))
        .accessibilityHint(app.servicePanelExpanded ? app.t("Toca para plegar", "Tap to collapse")
                                                    : app.t("Toca para ver cada línea y corredor", "Tap to see every line and corridor"))
    }

    private func compactStrip(_ states: [LineNow]) -> some View {
        let unfiltered = app.modeFilter == nil && app.lineFilter == nil
        let shown = (unfiltered && states.count > 5) ? Array(states.prefix(5)) : states
        return ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(shown, id: \.lineId) { s in
                    HStack(spacing: 5) {
                        LineBadge(lineId: s.lineId, compact: true)
                        Text(s.isOpen ? (s.continuous ? app.t("continuo", "continuous") : s.maxWaitMinutes.map { "~\($0) min" } ?? "—")
                                      : app.t("cerrada", "closed"))
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(s.isOpen ? Color.primary : Brand.subtle)
                            .contentTransition(.numericText())
                    }
                    .padding(.trailing, Space.xs)
                    .accessibilityElement(children: .combine)
                }
                if unfiltered && states.count > shown.count {
                    Button {
                        Motion.run(Motion.snappy) { app.servicePanelExpanded = true }
                    } label: {
                        Text(app.t("+\(states.count - shown.count) SIT · OMSA", "+\(states.count - shown.count) SIT · OMSA"))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, Space.l)
        }
        .scrollIndicators(.hidden)
        .chipRowFade()
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(app.t("Estimado según el horario · no es posición en vivo", "Estimated from the timetable · not live positions"),
                  systemImage: "info.circle")
                .font(.caption2).foregroundStyle(Brand.subtle)
            DataFreshnessLabel(compact: true)
        }
    }
}

/// Una línea en el panel: estado, frecuencia de este momento y de dónde sale el dato
struct LineServiceRow: View {
    let line: LineService
    let state: LineNow
    @EnvironmentObject private var app: AppState
    @ScaledMetric(relativeTo: .caption) private var badgeWidth: CGFloat = 68

    var body: some View {
        let modelLine = app.red.line(line.lineId)
        HStack(alignment: .top, spacing: Space.s) {
            LineBadge(lineId: line.lineId)
                .frame(minWidth: badgeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let modelLine, modelLine.mode.isBus {
                    Text(app.t(modelLine.nameEs, modelLine.nameEn))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Text(state.headline(app.lang))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.isOpen ? Color.primary : Brand.subtle)
                    .contentTransition(.opacity)
                if let f = state.frequency(app.lang) {
                    HStack(spacing: Space.xs) {
                        Text(f).font(.caption).foregroundStyle(Brand.subtle)
                        if let h = state.headway { DataStatusTag(status: h.status) }
                    }
                }
                if let t = state.today {
                    Text(app.t("Hoy \(Clock.display(t.open))–\(Clock.display(t.close))", "Today \(Clock.display(t.open))–\(Clock.display(t.close))"))
                        .font(.caption2).foregroundStyle(Brand.subtle)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
