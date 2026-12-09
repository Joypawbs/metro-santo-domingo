import SwiftUI
import MapKit

/// Mapa a pantalla completa: líneas y estaciones de la red oficial, búsqueda, filtro por línea,
/// estación más cercana, ruta del planificador y ruta a pie. Los controles flotan en Liquid Glass.
struct MapaView: View {
    @Environment(AppState.self) private var app
    @State private var position: MapCameraPosition = .region(MapaView.santoDomingo)
    @State private var selection: String?
    @State private var query = ""
    @State private var walking: MKRoute?
    @State private var locating = false
    @FocusState private var searchFocused: Bool

    static let santoDomingo = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 18.505, longitude: -69.93),
        span: MKCoordinateSpan(latitudeDelta: 0.17, longitudeDelta: 0.17))

    private var visibleStations: [Station] {
        app.red.stations.filter { app.lineFilter == nil || $0.lineId == app.lineFilter }
    }

    private var suggestions: [Station] {
        let q = foldForSearch(query.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        return app.red.stations.filter {
            foldForSearch($0.officialName).contains(q) || foldForSearch($0.sector).contains(q) || foldForSearch($0.lineId).contains(q)
        }.prefix(6).map { $0 }
    }

    var body: some View {
        Map(position: $position, selection: $selection) {
            UserAnnotation()
            ForEach(app.red.lines) { line in
                let coords = app.red.stations.filter { $0.lineId == line.id }.sorted { $0.order < $1.order }.map(\.clCoordinate)
                if coords.count > 1, app.lineFilter == nil || app.lineFilter == line.id {
                    MapPolyline(coordinates: coords)
                        .stroke(Color(hex: line.colorHex).opacity(app.mapRoute == nil ? 0.9 : 0.35),
                                style: StrokeStyle(lineWidth: line.mode == .teleferico ? 4 : 6, lineCap: .round,
                                                   dash: line.operationalStatus == .operational ? [] : [8, 6]))
                }
            }
            if let r = app.mapRoute {
                MapPolyline(coordinates: r.orderedStations.map(\.clCoordinate))
                    .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }
            if let walking {
                MapPolyline(walking.polyline).stroke(.blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [2, 7]))
            }
            ForEach(visibleStations) { st in
                Annotation(st.officialName, coordinate: st.clCoordinate, anchor: .center) {
                    StationPin(station: st, highlighted: app.mapRoute?.orderedStations.contains(st) ?? false)
                }
                .tag(st.id)
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onChange(of: selection) { _, id in
            guard let id else { return }
            app.sheet = .station(id)
            selection = nil
        }
        .onChange(of: app.mapRoute) { _, route in
            if let route { focus(on: route.orderedStations) }
        }
        .onChange(of: app.walkingTarget) { _, target in
            Task { await traceWalking(to: target) }
        }
        .safeAreaInset(edge: .top) { topBar }
        .overlay(alignment: .bottomTrailing) { fabs }
        .overlay(alignment: .bottom) { routeBanner }
        .task {
            if let r = app.mapRoute { focus(on: r.orderedStations) }
        }
    }

    // MARK: Barra superior: buscador + chips de línea

    private var topBar: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                MetroGlassBadge(size: 44)
                HStack(spacing: Space.s) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(app.t("Buscar Metro o Teleférico…", "Search Metro or Cable Car…"), text: $query)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { if let first = suggestions.first { open(first) } }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .accessibilityLabel(app.t("Limpiar búsqueda", "Clear search"))
                    }
                }
                .padding(.horizontal, Space.m)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: .capsule)
                Button { app.sheet = .settings } label: {
                    Image(systemName: "gearshape").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(app.t("Ajustes", "Settings"))
            }
            if !suggestions.isEmpty && searchFocused {
                VStack(spacing: 0) {
                    ForEach(suggestions) { st in
                        Button { open(st) } label: { StationRow(station: st).padding(.vertical, Space.xs) }
                            .buttonStyle(.plain)
                        if st.id != suggestions.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xs)
                .glassEffect(.regular, in: .rect(cornerRadius: Radius.card, style: .continuous))
            }
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        GlassChip(title: app.t("Todas (\(app.red.stations.count))", "All (\(app.red.stations.count))"),
                                  selected: app.lineFilter == nil) { Motion.run { app.lineFilter = nil } }
                        ForEach(app.red.lines.filter { line in app.red.stations.contains { $0.lineId == line.id } }) { line in
                            GlassChip(title: line.shortCode, lineId: line.id, selected: app.lineFilter == line.id,
                                      tint: Color(hex: line.colorHex)) {
                                Motion.run { app.lineFilter = app.lineFilter == line.id ? nil : line.id }
                            }
                        }
                    }
                }
                .padding(.horizontal, Space.m)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .padding(.horizontal, -Space.m)
        }
        .padding(.horizontal, Space.m)
        .padding(.top, Space.xs)
    }

    // MARK: Botones flotantes

    private var fabs: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 12) {
                fab("sparkles", app.t("Preguntar al asistente", "Ask the assistant")) { app.tab = .asistente }
                fab("wave.3.right", app.t("Pago NFC (simulación)", "NFC payment (simulation)")) { app.sheet = .nfc }
                Button { Task { await nearest() } } label: {
                    Group {
                        if locating { ProgressView() } else { Image(systemName: "location.fill") }
                    }
                    .font(.title3.weight(.semibold))
                    .frame(width: 56, height: 56)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
                .foregroundStyle(.white)
                .accessibilityLabel(app.t("Estación más cercana", "Nearest station"))
            }
        }
        .padding(.trailing, Space.m)
        .padding(.bottom, app.mapRoute == nil ? Space.l : 120)
    }

    private func fab(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 46, height: 46)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    // MARK: Ruta dibujada

    @ViewBuilder private var routeBanner: some View {
        if let r = app.mapRoute {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(r.origin.officialName) → \(r.destination.officialName)").font(.subheadline.bold()).lineLimit(1)
                    Text("\(Money.rd(r.fareDOP)) · ~\(r.totalMinutes) min · \(r.linesUsed.joined(separator: " → "))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { Motion.run { app.mapRoute = nil } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.glass)
                    .accessibilityLabel(app.t("Quitar ruta del mapa", "Clear route from map"))
            }
            .padding(Space.m)
            .glassEffect(.regular, in: .rect(cornerRadius: Radius.panel, style: .continuous))
            .padding(.horizontal, Space.m)
            .padding(.bottom, Space.s)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Acciones

    private func open(_ st: Station) {
        query = ""
        searchFocused = false
        Motion.run { position = .region(MKCoordinateRegion(center: st.clCoordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)) }
        app.sheet = .station(st.id)
    }

    private func focus(on stations: [Station]) {
        guard !stations.isEmpty else { return }
        let lats = stations.map(\.coordinates.lat), lngs = stations.map(\.coordinates.lng)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lngs.min()! + lngs.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.02, (lats.max()! - lats.min()!) * 1.6),
                                    longitudeDelta: max(0.02, (lngs.max()! - lngs.min()!) * 1.6))
        Motion.run { position = .region(MKCoordinateRegion(center: center, span: span)) }
    }

    private func nearest() async {
        locating = true
        defer { locating = false }
        guard let loc = await LocationProvider.shared.current() else {
            app.showToast(app.t("Activa la ubicación para buscar la estación más cercana", "Turn on location to find the nearest station"))
            return
        }
        guard let n = TransitEngine.nearestStation(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude,
                                                   in: app.red, onlyStepFree: app.requireStepFree) else { return }
        app.showToast(app.t("\(n.station.officialName): \(n.distanceMeters) m · \(n.walkingMinutes) min a pie",
                            "\(n.station.officialName): \(n.distanceMeters) m · \(n.walkingMinutes) min walk"))
        app.walkingTarget = n.station
        app.sheet = .station(n.station.id)
    }

    private func traceWalking(to target: Station?) async {
        guard let target else { walking = nil; return }
        guard let loc = await LocationProvider.shared.current() else {
            app.showToast(app.t("Activa la ubicación para trazar la ruta a pie", "Turn on location to draw the walking route"))
            return
        }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: loc.coordinate))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: target.clCoordinate))
        req.transportType = .walking
        guard let route = try? await MKDirections(request: req).calculate().routes.first else {
            app.showToast(app.t("No se pudo calcular la ruta a pie", "Couldn't calculate the walking route"))
            return
        }
        walking = route
        app.tab = .mapa
        focus(on: [target])
    }
}

private struct StationPin: View {
    let station: Station
    let highlighted: Bool
    @Environment(AppState.self) private var app

    var body: some View {
        ZStack {
            Circle().fill(app.color(forLine: station.lineId).gradient)
            LineGlyph(lineId: station.lineId, size: 13).foregroundStyle(.white)
        }
        .frame(width: highlighted ? 30 : 24, height: highlighted ? 30 : 24)
        .overlay { Circle().strokeBorder(.white, lineWidth: highlighted ? 3 : 2) }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .opacity(station.operationalStatus == .operational ? 1 : 0.7)
        .accessibilityLabel("\(station.officialName), \(station.lineId)")
    }
}

extension Station {
    var clCoordinate: CLLocationCoordinate2D { .init(latitude: coordinates.lat, longitude: coordinates.lng) }
}
