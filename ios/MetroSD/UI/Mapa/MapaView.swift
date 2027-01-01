import SwiftUI
import MapKit

/// Mapa a pantalla completa: líneas y estaciones de la red oficial, búsqueda, filtro por línea,
/// estación más cercana, ruta del planificador y ruta a pie. Los controles flotan en Liquid Glass.
struct MapaView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.colorScheme) private var colorScheme
    /// Cámara compartida por las dos capas de mapa: cada pedido sube el contador
    @State private var camera = MapFocus(region: MapaView.santoDomingo, tick: 0)
    @State private var query = ""
    @State private var walking: MKRoute?
    @State private var walkingStation: Station?
    @State private var locating = false
    @FocusState private var searchFocused: Bool

    static let santoDomingo = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 18.498, longitude: -69.920),
        span: MKCoordinateSpan(latitudeDelta: 0.19, longitudeDelta: 0.21))

    private var searching: Bool {
        searchFocused && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        mapLayer
        .onChangeCompat(of: app.mapRoute) { route in
            if let route { focus(on: route.orderedStations) }
        }
        .task(id: app.walkingRequest?.id) {
            await traceWalking(to: app.walkingRequest)
        }
        .safeAreaInset(edge: .top) { topBar }
        // Reservar el alto real del panel deja libres el logotipo y el enlace legal de MapKit.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !searchFocused { floatingControls }
        }
        .onDisappear { searchFocused = false }
        .task {
            #if DEBUG
            // Capturas del CI: acercar el mapa a una zona (-zona 18.4735,-69.9116,0.02) para ver calles y paradas
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-zona"), i + 1 < args.count {
                let v = args[i + 1].split(separator: ",").compactMap { Double($0) }
                if v.count == 3 {
                    move(to: MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: v[0], longitude: v[1]),
                                                span: MKCoordinateSpan(latitudeDelta: v[2], longitudeDelta: v[2])))
                }
            }
            #endif
            if let r = app.mapRoute { focus(on: r.orderedStations) }
        }
    }

    private var floatingControls: some View {
        VStack(alignment: .trailing, spacing: Space.m) {
            if let walking, let st = walkingStation {
                walkingPill(route: walking, station: st)
            }
            bottomPanel
        }
        .overlay(alignment: .topTrailing) {
            // Solo el panel ocupa el ancho del mapa. Los botones flotan sobre el lado derecho.
            if !app.servicePanelExpanded || app.mapRoute != nil {
                fabs.offset(y: -(2 * fabSize + Space.control + Space.m))
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.bottom, Space.control + BottomBars.floatingSIT(active: app.timerStartedAt != nil))
    }

    /// MapKit de SwiftUI desde iOS 17; en iOS 16, MKMapView (UIKit) con las mismas capas
    @ViewBuilder private var mapLayer: some View {
        let select: (String) -> Void = { app.sheet = .station($0) }
        if #available(iOS 17, *) {
            ModernMapLayer(focus: camera, walking: walking, onSelect: select)
        } else {
            LegacyMapLayer(app: app, focus: camera, walking: walking, colorScheme: colorScheme, onSelect: select)
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: Barra superior: buscador + filtros por modo y línea

    private var topBar: some View {
        let suggestions = searching ? Array(StationSearch.results(for: query, in: app.red).prefix(6)) : []
        return VStack(alignment: .leading, spacing: Space.control) {
            GlassGroup(spacing: 8) {
                searchBar(suggestions)
            }
            if searching {
                searchResults(suggestions)
            } else if !searchFocused {
                filters
                ServiceBanner()
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.s)
    }

    private func searchBar(_ suggestions: [Station]) -> some View {
        HStack(spacing: Space.control) {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(Brand.subtle)
                TextField("", text: $query,
                          prompt: Text(app.t("Buscar estación o lugar", "Search stops or places")).foregroundColor(Brand.subtle))
                    .focused($searchFocused)
                    .autocorrectionDisabled()
                    .accessibilityLabel(app.t("Buscar estación, parada o lugar", "Search station, stop or place"))
                    .submitLabel(.search)
                    .onSubmit { if let first = suggestions.first { open(first) } }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.subtle).minTouchTarget() }
                        .accessibilityLabel(app.t("Limpiar búsqueda", "Clear search"))
                }
            }
            .padding(.horizontal, Space.m)
            .frame(minHeight: 52)
            .adaptiveGlass(.regular, in: Capsule())
            Button {
                if searchFocused {
                    query = ""
                    searchFocused = false
                } else {
                    app.sheet = .settings
                }
            } label: {
                Image(systemName: searchFocused ? "xmark" : "gearshape").font(.title3.weight(.medium))
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .adaptiveGlass(.regular.interactive(), in: Circle())
            .accessibilityLabel(searchFocused ? app.t("Cancelar búsqueda", "Cancel search") : app.t("Ajustes", "Settings"))
        }
    }

    private func searchResults(_ suggestions: [Station]) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                if suggestions.isEmpty {
                    SearchEmptyView(text: query, hasFilters: false) { query = "" }
                }
                ForEach(suggestions) { st in
                    Button { open(st) } label: {
                        StationRow(station: st, stepFree: st.accessibility.stepFreeVerified,
                                   contactless: app.acceptsContactless(st.id)).padding(.vertical, Space.xs)
                    }
                    .buttonStyle(.plain)
                    if st.id != suggestions.last?.id { Divider() }
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.xs)
        }
        .id(query)
        .frame(maxHeight: suggestions.isEmpty ? 240 : min(280, CGFloat(suggestions.count) * 94))
        .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    @ViewBuilder private var filters: some View {
        ScrollView(.horizontal) {
            GlassGroup(spacing: 8) {
                HStack(spacing: Space.s) {
                    GlassChip(title: app.t("Todas", "All"),
                              selected: app.modeFilter == nil && app.lineFilter == nil && !app.contactlessOnly) {
                        Motion.run { app.modeFilter = nil; app.lineFilter = nil; app.contactlessOnly = false }
                    }
                    ForEach(LineMode.allCases, id: \.self) { m in
                        GlassChip(title: m.shortLabel(app.lang), systemImage: m.symbol,
                                  selected: app.modeFilter == m, tint: Self.modeColor(m)) {
                            Motion.run {
                                if app.modeFilter == m {
                                    app.modeFilter = nil
                                    app.lineFilter = nil
                                } else {
                                    app.modeFilter = m
                                    app.lineFilter = nil
                                }
                            }
                        }
                    }
                    // Piloto de pago con Visa/Mastercard sin contacto, Apple Pay y Google Pay
                    GlassChip(title: app.t("Tarjeta bancaria", "Bank card"), systemImage: "creditcard.fill",
                              selected: app.contactlessOnly, tint: Color(hex: "#0F5C8C")) {
                        Motion.run { app.contactlessOnly.toggle() }
                    }
                    .accessibilityHint(app.t("Muestra solo las estaciones que aceptan tarjeta bancaria sin contacto",
                                             "Shows only stations that accept contactless bank cards"))
                }
            }
            .padding(.vertical, 4)
            .padding(.leading, Space.gutter)
            .padding(.trailing, Space.xl)
        }
        .scrollIndicators(.hidden)
        .chipRowFade()
        .padding(.horizontal, -Space.gutter)

        if let mode = app.modeFilter {
            let modeLines = app.red.lines.filter { line in
                line.mode == mode && app.red.stations.contains { $0.lineId == line.id }
            }
            ScrollView(.horizontal) {
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(modeLines) { line in
                            GlassChip(title: line.shortCode, lineId: line.id, selected: app.lineFilter == line.id,
                                      tint: Color(hex: line.colorHex)) {
                                Motion.run { app.lineFilter = app.lineFilter == line.id ? nil : line.id }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
                    .padding(.leading, Space.gutter)
                .padding(.trailing, Space.xl)
            }
            .scrollIndicators(.hidden)
            .chipRowFade()
            .padding(.horizontal, -Space.gutter)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    static func modeColor(_ mode: LineMode) -> Color {
        switch mode {
        case .metro: Brand.metro
        case .teleferico: Brand.telefericoBlue
        case .corredorSit: Brand.sit
        case .omsa: Brand.omsa
        }
    }

    // MARK: Botones flotantes y caminata

    private let fabSize: CGFloat = 52

    private var fabs: some View {
        GlassGroup(spacing: 8) {
            VStack(spacing: Space.control) {
                // Botones propios del mapa: registrar entrada en tarjeta y ubicación
                fab("ticket.fill", app.t("Registrar pasaje", "Log ride")) { app.sheet = .nfc }
                Button { Task { await nearest() } } label: {
                    Group {
                        if locating { ProgressView() } else { Image(systemName: "location.fill") }
                    }
                    .font(.title3.weight(.semibold))
                    .frame(width: fabSize, height: fabSize)
                }
                .buttonStyle(.plain)
                .adaptiveGlass(.regular.interactive(), in: Circle())
                .disabled(locating)
                .foregroundStyle(.tint)
                .accessibilityLabel(app.t("Estación más cercana", "Nearest station"))
            }
        }
    }

    private func fab(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.medium)).frame(width: fabSize, height: fabSize)
        }
        .buttonStyle(.plain)
        .adaptiveGlass(.regular.interactive(), in: Circle())
        .accessibilityLabel(label)
    }

    private func walkingPill(route: MKRoute, station: Station) -> some View {
        let meters = Int(route.distance.rounded())
        let distText = meters >= 1000 ? String(format: "%.1f km", route.distance / 1000) : "\(meters) m"
        let mins = max(1, Int((route.expectedTravelTime / 60).rounded()))
        return HStack(spacing: Space.s) {
            Image(systemName: "figure.walk").foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.t("A pie a \(station.officialName)", "Walk to \(station.officialName)"))
                    .font(.caption.weight(.semibold)).lineLimit(1)
                Text("\(distText) · ~\(mins) min")
                    .font(.caption2).foregroundStyle(Brand.subtle).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button(app.t("Mapas", "Maps")) {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: station.clCoordinate))
                item.name = station.officialName
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            }
            .adaptiveGlassButton()
            .font(.caption.weight(.semibold))
            Button {
                Motion.run {
                    walking = nil
                    walkingStation = nil
                    app.walkingRequest = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.t("Quitar ruta a pie", "Clear walking route"))
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .adaptiveGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Ruta dibujada

    /// Con una ruta dibujada, su itinerario; si no, el estado del servicio de cada línea
    @ViewBuilder private var bottomPanel: some View {
        if let r = app.mapRoute {
            // Itinerario planificado: tramos y aclaración de que no es posición en vivo
            RouteItineraryPanel(route: r) { Motion.run { app.mapRoute = nil } }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            LiveServicePanel()
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Acciones

    private func open(_ st: Station) {
        query = ""
        searchFocused = false
        // La búsqueda abarca toda la red. No dejar oculto el pin elegido.
        if let mode = app.modeFilter, app.red.line(st.lineId)?.mode != mode { app.modeFilter = nil }
        if app.lineFilter != st.lineId { app.lineFilter = nil }
        if !app.acceptsContactless(st.id) { app.contactlessOnly = false }
        move(to: MKCoordinateRegion(center: st.clCoordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
        app.sheet = .station(st.id)
    }

    private func focus(on stations: [Station]) {
        guard !stations.isEmpty else { return }
        let lats = stations.map(\.coordinates.lat), lngs = stations.map(\.coordinates.lng)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lngs.min()! + lngs.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.02, (lats.max()! - lats.min()!) * 1.6),
                                    longitudeDelta: max(0.02, (lngs.max()! - lngs.min()!) * 1.6))
        move(to: MKCoordinateRegion(center: center, span: span))
    }

    private func focus(on mkRoute: MKRoute) {
        let rect = mkRoute.polyline.boundingMapRect
        var region = MKCoordinateRegion(rect)
        region.span = MKCoordinateSpan(
            latitudeDelta: max(0.008, region.span.latitudeDelta * 1.45),
            longitudeDelta: max(0.008, region.span.longitudeDelta * 1.45)
        )
        move(to: region)
    }

    private func move(to region: MKCoordinateRegion) {
        camera = MapFocus(region: region, tick: camera.tick + 1)
    }

    private func nearest() async {
        guard !locating else { return }
        locating = true
        defer { locating = false }
        let previous = app.walkingRequest?.id
        guard let res = await app.nearestToMeWithLocation(), app.tab == .mapa, app.sheet == nil,
              app.walkingRequest?.id == previous, !Task.isCancelled else { return }
        let n = res.nearest
        app.originWalk = OriginWalk(stationId: n.station.id, distanceMeters: n.distanceMeters, walkingMinutes: n.walkingMinutes)
        app.showToast(app.t("\(n.station.officialName): \(n.distanceMeters) m · \(n.walkingMinutes) min a pie",
                            "\(n.station.officialName): \(n.distanceMeters) m · \(n.walkingMinutes) min walk"))
        app.walkingRequest = WalkingRequest(station: n.station, from: res.coordinates)
        app.sheet = .station(n.station.id)
    }

    private func traceWalking(to request: WalkingRequest?) async {
        walking = nil
        walkingStation = nil
        guard let request else { return }
        let sourceCoord: CLLocationCoordinate2D
        if let from = request.from {
            sourceCoord = CLLocationCoordinate2D(latitude: from.lat, longitude: from.lng)
        } else {
            let location = await LocationProvider.shared.current()
            guard !Task.isCancelled, app.walkingRequest?.id == request.id else { return }
            guard let location else {
                app.walkingRequest = nil
                app.showToast(app.t("Activa la ubicación para trazar la ruta a pie", "Turn on location to draw the walking route"))
                return
            }
            sourceCoord = location.coordinate
        }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: sourceCoord))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: request.station.clCoordinate))
        req.transportType = .walking
        let response = try? await MKDirections(request: req).calculate()
        guard !Task.isCancelled, app.walkingRequest?.id == request.id, app.tab == .mapa else { return }
        guard let route = response?.routes.first else {
            app.walkingRequest = nil
            app.showToast(app.t("No se pudo calcular la ruta a pie", "Couldn't calculate the walking route"))
            return
        }
        walking = route
        walkingStation = request.station
        focus(on: route)
    }
}

struct StationPin: View {
    let station: Station
    let highlighted: Bool
    var isCurrentTripStop = false
    var style: StationPinStyle = .pin
    @EnvironmentObject private var app: AppState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let contactless = app.acceptsContactless(station.id)
        let hex = app.red.line(station.lineId)?.colorHex ?? "#64748B"
        let fg = Brand.badgeForeground(forHex: hex)
        Group {
            switch style {
            case .dot where !station.isBus:
                // Como en un plano de Metro: punto claro con borde del color de la línea; los trasbordos,
                // más grandes y con borde oscuro
                let interchange = MapGeometry.isInterchange(station)
                Circle()
                    .fill(colorScheme == .dark ? Color(white: 0.12) : .white)
                    .frame(width: interchange ? 13 : 10, height: interchange ? 13 : 10)
                    .overlay {
                        Circle().strokeBorder(interchange ? Color.primary : Color(hex: hex), lineWidth: interchange ? 3 : 2.5)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                    .overlay(alignment: .topTrailing) { badge(contactless) }
            case .dot, .tinyDot:
                let size: CGFloat = style == .tinyDot ? 8 : 12
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: size, height: size)
                    .overlay { Circle().strokeBorder(colorScheme == .dark ? Color(white: 0.12) : .white, lineWidth: style == .tinyDot ? 1.5 : 2) }
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                    .overlay(alignment: .topTrailing) { badge(contactless) }
            case .pin:
                ZStack {
                    if isCurrentTripStop {
                        Circle().stroke(.tint, lineWidth: 3).frame(width: 38, height: 38)
                    }
                    Circle().fill(Color(hex: hex).gradient)
                    LineGlyph(lineId: station.lineId, size: highlighted ? 14 : 12).foregroundStyle(fg)
                }
                .frame(width: highlighted ? 30 : 24, height: highlighted ? 30 : 24)
                .overlay { Circle().strokeBorder(.white, lineWidth: highlighted ? 3 : 2) }
                // Con el filtro de tarjeta bancaria, el distintivo en cada estación del piloto
                .overlay(alignment: .topTrailing) { badge(contactless) }
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            }
        }
        // Área de toque cómoda aunque el punto sea pequeño
        .frame(minWidth: 28, minHeight: 28)
        .contentShape(Circle())
        .opacity(station.operationalStatus == .operational ? 1 : 0.7)
        .accessibilityLabel(contactless ? app.t("\(station.officialName), \(station.lineId), acepta tarjeta bancaria",
                                                "\(station.officialName), \(station.lineId), accepts bank cards")
                                        : "\(station.officialName), \(station.lineId)")
    }

    @ViewBuilder private func badge(_ contactless: Bool) -> some View {
        if app.contactlessOnly && contactless { ContactlessBadge(compact: true).offset(x: 10, y: -8) }
    }
}

/// Pedido de cámara: región y un contador para que pedir la misma región dos veces también mueva el mapa
struct MapFocus: Equatable {
    var region: MKCoordinateRegion
    var tick: Int
    static func == (a: MapFocus, b: MapFocus) -> Bool { a.tick == b.tick }
}

extension Station {
    var clCoordinate: CLLocationCoordinate2D { .init(latitude: coordinates.lat, longitude: coordinates.lng) }
}
