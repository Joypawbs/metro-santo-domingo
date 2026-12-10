import SwiftUI

/// Directorio de estaciones: búsqueda sin tildes, filtro por línea y por acceso sin escalones
struct EstacionesView: View {
    @EnvironmentObject private var app: AppState
    @State private var query = ""
    @State private var onlyStepFree = false

    private var results: [Station] {
        let q = foldForSearch(query.trimmingCharacters(in: .whitespaces))
        return app.red.stations.filter { st in
            (app.lineFilter == nil || st.lineId == app.lineFilter)
            && (!onlyStepFree || st.accessibility.stepFreeVerified)
            && (q.isEmpty || foldForSearch(st.officialName).contains(q) || foldForSearch(st.sector).contains(q))
        }
    }

    private static let endMarker = "fin-de-lista"

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                ScrollView(.horizontal) {
                    GlassGroup(spacing: 8) {
                        HStack(spacing: 8) {
                            GlassChip(title: app.t("Todas", "All"), selected: app.lineFilter == nil) { Motion.run { app.lineFilter = nil } }
                            ForEach(app.red.lines.filter { l in app.red.stations.contains { $0.lineId == l.id } }) { line in
                                GlassChip(title: line.shortCode, lineId: line.id, selected: app.lineFilter == line.id,
                                          tint: Color(hex: line.colorHex)) {
                                    Motion.run { app.lineFilter = app.lineFilter == line.id ? nil : line.id }
                                }
                            }
                            GlassChip(title: app.t("Sin escalones", "Step-free"), systemImage: "figure.roll", selected: onlyStepFree, tint: .blue) {
                                Motion.run { onlyStepFree.toggle() }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, Space.xl)
                }
                .scrollIndicators(.hidden)
                .chipRowFade()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: Space.m, bottom: 0, trailing: Space.m))
            }

            ForEach(app.red.lines) { line in
                let stations = results.filter { $0.lineId == line.id }
                if !stations.isEmpty {
                    Section {
                        ForEach(stations) { st in
                            Button { app.sheet = .station(st.id) } label: {
                                StationRow(station: st, stepFree: st.accessibility.stepFreeVerified)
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
        .searchable(text: $query, prompt: app.t("Estación o sector", "Station or area"))
        .navigationTitle(app.t("Estaciones", "Stations"))
        .toolbar { SettingsToolbarButton() }
    }
}
