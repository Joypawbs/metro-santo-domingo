import SwiftUI

/// Directorio de estaciones: búsqueda inteligente (sin tildes ni relleno, y por lugares como UASD/Megacentro),
/// filtros independientes del Mapa, estaciones fijadas con próximas salidas, acceso sin escalones y pago bancario.
struct EstacionesView: View {
    @EnvironmentObject private var app: AppState
    @State private var query = ""
    @State private var modeFilter: LineMode? = nil
    @State private var lineFilter: String? = nil
    @State private var onlyStepFree = false
    @State private var contactlessOnly = false

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var pinnedStations: [Station] {
        app.pinnedStationIds.compactMap { app.red.station($0) }.filter { matchesFilters($0) }
    }

    private var results: [Station] {
        let base: [Station]
        if trimmedQuery.isEmpty {
            base = app.red.stations
        } else {
            let smart = SiriAnswers.stations(matching: trimmedQuery, in: app.red)
            let q = foldForSearch(trimmedQuery)
            let extra = app.red.stations.filter { st in
                !smart.contains(where: { $0.id == st.id }) &&
                (foldForSearch(st.officialName).contains(q) || foldForSearch(st.sector).contains(q) || foldForSearch(st.lineId).contains(q))
            }
            base = smart + extra
        }
        return base.filter { matchesFilters($0) }
    }

    private func matchesFilters(_ st: Station) -> Bool {
        let modeOk = modeFilter == nil || app.red.line(st.lineId)?.mode == modeFilter
        let lineOk = lineFilter == nil || st.lineId == lineFilter
        return modeOk && lineOk
            && (!onlyStepFree || st.accessibility.stepFreeVerified)
            && (!contactlessOnly || app.acceptsContactless(st.id))
    }

    private static let endMarker = "fin-de-lista"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        ScrollView(.horizontal) {
                            GlassGroup(spacing: 8) {
                                HStack(spacing: 8) {
                                    GlassChip(title: app.t("Todas", "All"),
                                              selected: modeFilter == nil && lineFilter == nil && !onlyStepFree && !contactlessOnly) {
                                        Motion.run { modeFilter = nil; lineFilter = nil; onlyStepFree = false; contactlessOnly = false }
                                    }
                                    ForEach(LineMode.allCases, id: \.self) { m in
                                        GlassChip(title: m.shortLabel(app.lang), systemImage: m.symbol,
                                                  selected: modeFilter == m, tint: MapaView.modeColor(m)) {
                                            Motion.run {
                                                if modeFilter == m {
                                                    modeFilter = nil
                                                    lineFilter = nil
                                                } else {
                                                    modeFilter = m
                                                    lineFilter = nil
                                                }
                                            }
                                        }
                                    }
                                    GlassChip(title: app.t("Tarjeta bancaria", "Bank card"), systemImage: "creditcard.fill",
                                              selected: contactlessOnly, tint: Color(hex: "#0F5C8C")) {
                                        Motion.run { contactlessOnly.toggle() }
                                    }
                                    GlassChip(title: app.t("Sin escalones", "Step-free"), systemImage: "figure.roll",
                                              selected: onlyStepFree, tint: .blue) {
                                        Motion.run { onlyStepFree.toggle() }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .padding(.trailing, Space.xl)
                        }
                        .scrollIndicators(.hidden)
                        .chipRowFade()

                        if let mode = modeFilter {
                            let lines = app.red.lines.filter { l in
                                l.mode == mode && app.red.stations.contains { $0.lineId == l.id }
                            }
                            ScrollView(.horizontal) {
                                GlassGroup(spacing: 8) {
                                    HStack(spacing: 8) {
                                        ForEach(lines) { line in
                                            GlassChip(title: line.shortCode, lineId: line.id, selected: lineFilter == line.id,
                                                      tint: Color(hex: line.colorHex)) {
                                                Motion.run { lineFilter = lineFilter == line.id ? nil : line.id }
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                                .padding(.trailing, Space.xl)
                            }
                            .scrollIndicators(.hidden)
                            .chipRowFade()
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: Space.m, bottom: 0, trailing: Space.m))
                }

                if trimmedQuery.isEmpty && !pinnedStations.isEmpty {
                    Section {
                        TimelineView(.periodic(from: .now, by: 30)) { ctx in
                            let now = app.now(ctx.date)
                            ForEach(pinnedStations) { st in
                                Button { app.sheet = .station(st.id) } label: {
                                    PinnedStationRow(station: st, now: now)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    } header: {
                        Label(app.t("Estaciones fijadas", "Pinned stations"), systemImage: "star.fill")
                    }
                }

                if trimmedQuery.isEmpty {
                    ForEach(app.red.lines) { line in
                        let stations = results.filter { $0.lineId == line.id }
                        if !stations.isEmpty {
                            Section {
                                ForEach(stations) { st in
                                    Button { app.sheet = .station(st.id) } label: {
                                        StationRow(station: st, stepFree: st.accessibility.stepFreeVerified,
                                                   contactless: app.acceptsContactless(st.id))
                                    }
                                    .foregroundStyle(.primary)
                                }
                            } header: {
                                HStack(spacing: 6) {
                                    LineGlyph(lineId: line.id, size: 14).foregroundStyle(Color(hex: line.colorHex))
                                    Text(app.t(line.nameEs, line.nameEn))
                                    if line.operationalStatus != .operational {
                                        Text(app.t("· por fases", "· phased")).foregroundStyle(Brand.warn)
                                    }
                                }
                            } footer: {
                                NoteText(raw: app.t(line.scheduleSummaryEs, line.scheduleSummaryEn), font: .footnote)
                            }
                        }
                    }
                } else if !results.isEmpty {
                    Section(app.t("Resultados (\(results.count))", "Results (\(results.count))")) {
                        ForEach(results) { st in
                            Button { app.sheet = .station(st.id) } label: {
                                StationRow(station: st, stepFree: st.accessibility.stepFreeVerified,
                                           contactless: app.acceptsContactless(st.id))
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }

                // Marca invisible después de la última nota de horario: el final real de la lista
                Color.clear.frame(height: 1)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .accessibilityHidden(true)
                    .id(Self.endMarker)
            }
            // Solo CI (-alFinal): un List es perezoso y no respeta defaultScrollAnchor; se baja a la última fila
            .task {
                guard ScrolledToEndForCI.on else { return }
                try? await Task.sleep(for: .milliseconds(300))
                proxy.scrollTo(Self.endMarker, anchor: .bottom)
            }
        }
        .overlay {
            if results.isEmpty {
                SearchEmptyView(text: query)
            }
        }
        .tabBarClearance()
        .searchable(text: $query, prompt: app.t("Estación, parada o lugar (ej. UASD, BlueMall)", "Station, stop or place (e.g. UASD, BlueMall)"))
        .navigationTitle(app.t("Estaciones", "Stations"))
        .toolbar { SettingsToolbarButton() }
    }
}

private struct PinnedStationRow: View {
    let station: Station
    let now: Date
    @EnvironmentObject private var app: AppState

    var body: some View {
        let holidays = app.service.holidays ?? []
        let lineSvc = app.service.line(station.lineId)
        let state = lineSvc.map { LiveService.status(of: $0, at: now, holidays: holidays) }
        let nextText: String? = {
            guard let lineSvc, let state else { return nil }
            if !state.isOpen {
                return state.opensAt.map { app.t("Abre \(Clock.display($0))", "Opens \(Clock.display($0))") }
                    ?? app.t("Cerrada", "Closed")
            }
            if lineSvc.continuous { return app.t("Cabinas continuas", "Continuous cabins") }
            let passes = LiveService.passes(at: station, line: lineSvc, red: app.red, now: now, holidays: holidays, count: 1)
            let soonest = passes.compactMap { $0.times.first }.min()
            guard let t = soonest else {
                return station.isBus ? app.t("Últimos buses", "Last buses") : app.t("Últimos trenes", "Last trains")
            }
            let mins = max(0, Int((Double(t - DayClock.seconds(now)) / 60).rounded(.up)))
            return mins == 0 ? app.t("Llegando", "Arriving") : app.t("En ~\(mins) min", "In ~\(mins) min")
        }()
        StationRow(station: station, trailing: nextText,
                   stepFree: station.accessibility.stepFreeVerified,
                   contactless: app.acceptsContactless(station.id))
    }
}
