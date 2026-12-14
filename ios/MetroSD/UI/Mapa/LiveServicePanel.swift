import SwiftUI

/// Panel "Servicio ahora" al pie del mapa: estado de cada línea según el horario, cada cuánto pasa
/// (oficial en hora pico, estimado el resto) y la fecha de los datos. Se recalcula cada 5 s.
/// No muestra trenes en vivo: no hay un feed oficial de posiciones.
struct LiveServicePanel: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let now = app.now(ctx.date)
            let lines = app.servicedLines.filter { app.lineFilter == nil || $0.lineId == app.lineFilter }
            let states = lines.map { LiveService.status(of: $0, at: now, holidays: app.service.holidays ?? []) }
            VStack(alignment: .leading, spacing: Space.s) {
                header(now: now, states: states)
                if app.servicePanelExpanded {
                    VStack(spacing: Space.s) {
                        ForEach(lines.indices, id: \.self) { i in
                            LineServiceRow(line: lines[i], state: states[i])
                            if i < lines.count - 1 { Divider() }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    footer
                        .transition(.opacity)
                } else {
                    compactStrip(states)
                        .transition(.opacity)
                }
            }
            .padding(Space.m)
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.t("Servicio ahora", "Service now")).font(.subheadline.bold())
                    Text(open == states.count ? app.t("Todas las líneas abiertas", "All lines open")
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
                    .foregroundStyle(Brand.subtle)
                    .rotationEffect(.degrees(app.servicePanelExpanded ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.t("Servicio ahora. \(open) de \(states.count) líneas abiertas. Hora de Santo Domingo \(Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60)))",
                                  "Service now. \(open) of \(states.count) lines open. Santo Domingo time \(Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60)))"))
        .accessibilityHint(app.servicePanelExpanded ? app.t("Toca para plegar", "Tap to collapse")
                                                    : app.t("Toca para ver cada línea", "Tap to see each line"))
    }

    private func compactStrip(_ states: [LineNow]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(states, id: \.lineId) { s in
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
    @ScaledMetric(relativeTo: .caption) private var badgeWidth: CGFloat = 66

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            LineBadge(lineId: line.lineId)
                .frame(minWidth: badgeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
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
