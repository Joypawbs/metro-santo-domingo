import SwiftUI
import MapKit

// Las dos capas del mapa dibujan lo mismo (líneas, estaciones, ruta y ruta a pie) y responden a
// los mismos pedidos de cámara (MapFocus). MapaView pone encima el buscador y los botones.

// MARK: iOS 17 o más: MapKit de SwiftUI

@available(iOS 17, *)
struct ModernMapLayer: View {
    let focus: MapFocus
    let walking: MKRoute?
    let onSelect: (String) -> Void
    @EnvironmentObject private var app: AppState
    @State private var position: MapCameraPosition = .region(MapaView.santoDomingo)
    @State private var selection: String?

    var body: some View {
        Map(position: $position, selection: $selection) {
            UserAnnotation()
            ForEach(app.red.lines) { line in
                let coords = MapGeometry.lineCoordinates(line.id, in: app.red)
                let filteredMode = app.modeFilter != nil || app.lineFilter != nil
                if coords.count > 1, MapGeometry.isLineVisible(line, app: app) {
                    let width: CGFloat = switch line.mode {
                    case .metro: 5.5
                    case .teleferico: 4.0
                    case .corridorSit: filteredMode ? 5.0 : 3.5
                    case .omsa: filteredMode ? 5.0 : 3.0
                    }
                    let dash: [CGFloat] = line.operationalStatus != .operational
                        ? [8, 6]
                        : (line.mode == .omsa && !filteredMode ? [6, 4] : [])
                    let alpha: Double = app.mapRoute != nil
                        ? 0.32
                        : (line.mode.isBus && !filteredMode ? 0.72 : 0.92)
                    MapPolyline(coordinates: coords)
                        .stroke(Color(hex: line.colorHex).opacity(alpha),
                                style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
                }
            }
            if let r = app.mapRoute {
                ForEach(Array(MapGeometry.routePolylines(for: r, in: app.red).enumerated()), id: \.offset) { _, leg in
                    MapPolyline(coordinates: leg.coordinates)
                        .stroke(legColor(leg.kind),
                                style: StrokeStyle(lineWidth: leg.kind.isTransfer ? 6 : 8,
                                                   lineCap: .round, lineJoin: .round,
                                                   dash: leg.kind.dashPattern))
                }
            }
            if let walking {
                MapPolyline(walking.polyline).stroke(.blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [2, 7]))
            }
            ForEach(MapGeometry.visibleStations(app)) { st in
                let isRouteStop = app.mapRoute?.orderedStations.contains(st) ?? false
                let isCurrentTripStop = app.activeTrip?.currentStation.id == st.id
                let highlighted = isRouteStop || isCurrentTripStop
                let compactDot = st.isBus && !highlighted && app.modeFilter == nil && app.lineFilter == nil
                Annotation(st.officialName,
                           coordinate: MapGeometry.displayCoordinate(for: st, in: app.red, filter: app.lineFilter),
                           anchor: .center) {
                    StationPin(station: st, highlighted: highlighted, isCurrentTripStop: isCurrentTripStop, compactDot: compactDot)
                        // Origen, destino y trasbordos con nombre propio sobre la ruta
                        .overlay(alignment: .bottom) {
                            if let role = app.mapRoute?.role(of: st) { PinRoleTag(role: role).fixedSize().offset(y: 20) }
                        }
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
            onSelect(id)
            selection = nil
        }
        .onChange(of: focus) { _, f in
            Motion.run { position = .region(f.region) }
        }
    }

    private func legColor(_ kind: MapGeometry.RoutePolyline.Kind) -> Color {
        switch kind {
        case .ride(let lineId): app.color(forLine: lineId)
        case .bus: Brand.warn
        case .walk: Color.secondary
        }
    }
}

// MARK: iOS 16: MKMapView

/// MKMapView envuelto para SwiftUI. Solo se vuelve a dibujar cuando cambia lo que se ve (filtro,
/// ruta o ruta a pie), no en cada actualización de la vista.
struct LegacyMapLayer: UIViewRepresentable {
    let app: AppState
    let focus: MapFocus
    let walking: MKRoute?
    let colorScheme: ColorScheme
    let onSelect: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        map.showsScale = true
        map.pointOfInterestFilter = .excludingAll
        map.setRegion(MapaView.santoDomingo, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.onSelect = onSelect
        let contactlessSig = app.service.contactless.stationIds.sorted().joined(separator: ",")
        let schemeSig = colorScheme == .dark ? "dark" : "light"
        let currentTripSig = app.activeTrip?.currentStation.id ?? "-"
        let signature = [app.modeFilter?.rawValue ?? "*", app.lineFilter ?? "*", app.contactlessOnly ? "tarjeta" : "-",
                         app.mapRoute.map { $0.orderedStations.map(\.id).joined(separator: ",") } ?? "-",
                         walking.map { "\($0.distance)" } ?? "-",
                         app.lang.rawValue, schemeSig, contactlessSig, currentTripSig].joined(separator: "|")
        if signature != c.signature {
            c.signature = signature
            redraw(map, coordinator: c, schemeSig: schemeSig)
        }
        if focus.tick != c.lastTick {
            c.lastTick = focus.tick
            map.setRegion(focus.region, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    private func redraw(_ map: MKMapView, coordinator c: Coordinator, schemeSig: String) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })

        let dimmed = app.mapRoute != nil
        let filteredMode = app.modeFilter != nil || app.lineFilter != nil
        for line in app.red.lines where MapGeometry.isLineVisible(line, app: app) {
            let coords = MapGeometry.lineCoordinates(line.id, in: app.red)
            guard coords.count > 1 else { continue }
            let p = StyledPolyline(coordinates: coords, count: coords.count)
            let alpha: CGFloat = dimmed ? 0.32 : (line.mode.isBus && !filteredMode ? 0.72 : 0.92)
            p.color = UIColor(Color(hex: line.colorHex)).withAlphaComponent(alpha)
            p.width = switch line.mode {
            case .metro: 5.5
            case .teleferico: 4.0
            case .corridorSit: filteredMode ? 5.0 : 3.5
            case .omsa: filteredMode ? 5.0 : 3.0
            }
            p.dashed = line.operationalStatus != .operational || (line.mode == .omsa && !filteredMode)
            map.addOverlay(p)
        }
        if let r = app.mapRoute {
            for leg in MapGeometry.routePolylines(for: r, in: app.red) {
                let p = StyledPolyline(coordinates: leg.coordinates, count: leg.coordinates.count)
                switch leg.kind {
                case .ride(let lineId):
                    p.color = UIColor(app.color(forLine: lineId))
                    p.width = 8
                case .bus:
                    p.color = UIColor(Brand.warn)
                    p.width = 6
                    p.dashed = true
                case .walk:
                    p.color = .secondaryLabel
                    p.width = 5
                    p.dotted = true
                }
                map.addOverlay(p)
            }
        }
        if let walking {
            let p = StyledPolyline(points: walking.polyline.points(), count: walking.polyline.pointCount)
            p.color = .systemBlue
            p.width = 5
            p.dotted = true
            map.addOverlay(p)
        }

        // Pines dibujados con la misma vista de SwiftUI que en iOS 17 (ImageRenderer es de iOS 16)
        let routeIds = Set(app.mapRoute?.orderedStations.map(\.id) ?? [])
        let currentTripId = app.activeTrip?.currentStation.id
        for st in MapGeometry.visibleStations(app) {
            let isCurrent = currentTripId == st.id
            let highlighted = routeIds.contains(st.id) || isCurrent
            let compactDot = st.isBus && !highlighted && app.modeFilter == nil && app.lineFilter == nil
            // Origen, destino y cambio con su etiqueta, igual que en iOS 17+
            let role = app.mapRoute?.role(of: st)
            let roleKey = role.map { "\($0)" } ?? "-"
            let badge = app.contactlessOnly && app.acceptsContactless(st.id)
            let key = "\(st.lineId)-\(highlighted)-\(isCurrent)-\(compactDot)-\(st.operationalStatus.rawValue)-\(roleKey)-\(app.lang.rawValue)-\(badge)-\(schemeSig)"
            if c.pinImages[key] == nil {
                let renderer = ImageRenderer(content: VStack(spacing: 2) {
                    StationPin(station: st, highlighted: highlighted, isCurrentTripStop: isCurrent, compactDot: compactDot)
                    if let role { PinRoleTag(role: role).fixedSize() }
                }
                .environment(\.colorScheme, colorScheme)
                .environmentObject(app).padding(badge ? 12 : 4))
                renderer.scale = UIScreen.main.scale
                c.pinImages[key] = renderer.uiImage
            }
            let coord = MapGeometry.displayCoordinate(for: st, in: app.red, filter: app.lineFilter)
            let contactless = app.acceptsContactless(st.id)
            map.addAnnotation(StationAnnotation(station: st, coordinate: coord, imageKey: key, hasTag: role != nil, contactless: contactless))
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var signature = ""
        var lastTick = 0
        var pinImages: [String: UIImage] = [:]
        var onSelect: (String) -> Void = { _ in }
        /// Alto del pin resaltado (30) más el margen de 4 por lado
        static let pinImageHeight: CGFloat = 38

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let p = overlay as? StyledPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: p)
            r.strokeColor = p.color
            r.lineWidth = p.width
            r.lineCap = .round
            r.lineJoin = .round
            if p.dashed { r.lineDashPattern = [8, 6] }
            if p.dotted { r.lineDashPattern = [2, 7] }
            return r
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let a = annotation as? StationAnnotation else { return nil }
            let v = mapView.dequeueReusableAnnotationView(withIdentifier: "estacion")
                ?? MKAnnotationView(annotation: a, reuseIdentifier: "estacion")
            v.annotation = a
            v.image = pinImages[a.imageKey]
            // Con etiqueta la imagen crece hacia abajo: se baja el centro para que el pin siga sobre la estación
            if a.hasTag, let img = v.image {
                v.centerOffset = CGPoint(x: 0, y: (img.size.height - Self.pinImageHeight) / 2)
            } else {
                v.centerOffset = .zero
            }
            v.canShowCallout = false
            v.accessibilityLabel = a.contactless
                ? "\(a.station.officialName), \(a.station.lineId), acepta tarjeta bancaria"
                : "\(a.station.officialName), \(a.station.lineId)"
            return v
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let a = view.annotation as? StationAnnotation else { return }
            mapView.deselectAnnotation(a, animated: false)
            onSelect(a.station.id)
        }
    }
}

/// Polilínea con su estilo (color, grosor, guiones) para el renderer
final class StyledPolyline: MKPolyline {
    var color: UIColor = .systemBlue
    var width: CGFloat = 5
    var dashed = false
    var dotted = false
}

final class StationAnnotation: NSObject, MKAnnotation {
    let station: Station
    let coordinate: CLLocationCoordinate2D
    let imageKey: String
    /// Lleva la etiqueta Origen/Destino/Cambio debajo del pin
    let hasTag: Bool
    let contactless: Bool
    var title: String? { station.officialName }

    init(station: Station, coordinate: CLLocationCoordinate2D, imageKey: String, hasTag: Bool = false, contactless: Bool = false) {
        self.station = station
        self.coordinate = coordinate
        self.imageKey = imageKey
        self.hasTag = hasTag
        self.contactless = contactless
    }
}

// MARK: Geometría compartida

enum MapGeometry {
    struct RoutePolyline {
        enum Kind: Equatable {
            case ride(String), bus, walk
            var isTransfer: Bool {
                switch self { case .ride: false; case .bus, .walk: true }
            }
            var dashPattern: [CGFloat] {
                switch self {
                case .ride: []
                case .bus: [10, 6]
                case .walk: [2, 6]
                }
            }
        }
        let kind: Kind
        let coordinates: [CLLocationCoordinate2D]
    }

    /// Estaciones de una línea en orden de recorrido (conecta L2C con María Montez L2 para evitar hueco)
    static func lineCoordinates(_ lineId: String, in red: TransitNetwork) -> [CLLocationCoordinate2D] {
        var coords = red.stations.filter { $0.lineId == lineId }.sorted { $0.order < $1.order }.map(\.clCoordinate)
        if lineId == "L2C", let mariaMontez = red.station("L2_MARIA_MONTEZ") {
            coords.insert(mariaMontez.clCoordinate, at: 0)
        }
        return coords
    }

    /// Separa ligeramente los pines de L1 y L2 en Juan Pablo Duarte cuando se ven todas las líneas
    static func displayCoordinate(for station: Station, in red: TransitNetwork, filter: String?) -> CLLocationCoordinate2D {
        guard filter == nil else { return station.clCoordinate }
        switch station.id {
        case "L1_JUAN_PABLO_DUARTE":
            return CLLocationCoordinate2D(latitude: station.coordinates.lat, longitude: station.coordinates.lng - 0.00018)
        case "L2_JUAN_PABLO_DUARTE":
            return CLLocationCoordinate2D(latitude: station.coordinates.lat, longitude: station.coordinates.lng + 0.00018)
        default:
            return station.clCoordinate
        }
    }

    /// Segmentos de la ruta agrupados por línea / corredor / caminata para dibujarlos en su color
    static func routePolylines(for route: TransitRoute, in red: TransitNetwork) -> [RoutePolyline] {
        var result: [RoutePolyline] = []
        for seg in route.segments {
            let kind: RoutePolyline.Kind
            if seg.isTransfer {
                kind = seg.transferType == .busCorridor ? .bus : .walk
            } else {
                kind = .ride(seg.lineId)
            }
            if let last = result.last, last.kind == kind {
                var coords = last.coordinates
                coords.append(seg.to.clCoordinate)
                result[result.count - 1] = RoutePolyline(kind: kind, coordinates: coords)
            } else {
                result.append(RoutePolyline(kind: kind, coordinates: [seg.from.clCoordinate, seg.to.clCoordinate]))
            }
        }
        return result
    }

    @MainActor
    static func isLineVisible(_ line: Line, app: AppState) -> Bool {
        if let lf = app.lineFilter { return line.id == lf }
        if let mf = app.modeFilter { return line.mode == mf }
        return true
    }

    @MainActor
    static func visibleStations(_ app: AppState) -> [Station] {
        let routeIds = Set(app.mapRoute?.orderedStations.map(\.id) ?? [])
        let currentId = app.activeTrip?.currentStation.id
        return app.red.stations.filter { st in
            let matchesMode = app.modeFilter == nil || app.red.line(st.lineId)?.mode == app.modeFilter
            let matchesLine = app.lineFilter == nil || st.lineId == app.lineFilter
            let matchesCard = !app.contactlessOnly || app.acceptsContactless(st.id)
            return (matchesMode && matchesLine && matchesCard) || routeIds.contains(st.id) || currentId == st.id
        }
    }
}
