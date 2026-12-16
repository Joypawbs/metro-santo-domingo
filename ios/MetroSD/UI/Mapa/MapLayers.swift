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
    @Environment(\.colorScheme) private var colorScheme
    @State private var position: MapCameraPosition = .region(MapaView.santoDomingo)
    @State private var selection: String?
    /// Cuánto se acerca el mapa: decide qué estaciones se ven y cómo
    @State private var zoom = MapZoom(latitudeDelta: MapaView.santoDomingo.span.latitudeDelta)

    var body: some View {
        Map(position: $position, selection: $selection) {
            UserAnnotation()
            // Primero los corredores de autobús y encima Metro y Teleférico, cada uno con su borde
            ForEach(MapGeometry.linesInDrawOrder(app)) { line in
                let coords = MapGeometry.lineCoordinates(line.id, in: app.red)
                if coords.count > 1 {
                    let style = MapGeometry.lineStyle(line, app: app, zoom: zoom)
                    if style.casingOpacity > 0 {
                        MapPolyline(coordinates: coords)
                            .stroke(MapGeometry.casingColor(colorScheme).opacity(style.casingOpacity),
                                    style: StrokeStyle(lineWidth: style.width + 3, lineCap: .round, lineJoin: .round))
                    }
                    MapPolyline(coordinates: coords)
                        .stroke(Color(hex: line.colorHex).opacity(style.opacity),
                                style: StrokeStyle(lineWidth: style.width, lineCap: .round, lineJoin: .round, dash: style.dash))
                }
            }
            if let r = app.mapRoute {
                ForEach(Array(MapGeometry.routePolylines(for: r, in: app.red).enumerated()), id: \.offset) { _, leg in
                    MapPolyline(coordinates: leg.coordinates)
                        .stroke(MapGeometry.casingColor(colorScheme),
                                style: StrokeStyle(lineWidth: (leg.kind.isTransfer ? 6 : 8) + 4, lineCap: .round, lineJoin: .round))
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
                if let pin = MapGeometry.pinStyle(for: st, app: app, zoom: zoom, highlighted: highlighted) {
                    Annotation(st.officialName,
                               coordinate: MapGeometry.displayCoordinate(for: st, in: app.red, filter: app.lineFilter),
                               anchor: .center) {
                        StationPin(station: st, highlighted: highlighted, isCurrentTripStop: isCurrentTripStop, style: pin)
                            // Origen, destino y trasbordos con nombre propio sobre la ruta
                            .overlay(alignment: .bottom) {
                                if let role = app.mapRoute?.role(of: st) { PinRoleTag(role: role).fixedSize().offset(y: 20) }
                            }
                            // Las anotaciones que MapKit crea al acercar el mapa no heredan el entorno:
                            // sin esto, la app se cerraba al aparecer los pines de cerca
                            .environmentObject(app)
                    }
                    .tag(st.id)
                    // De cerca, el nombre de cada estación de Metro y Teleférico (MapKit oculta los que chocan)
                    .annotationTitles(MapGeometry.showsTitle(st, zoom: zoom, highlighted: highlighted) ? .automatic : .hidden)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { ctx in
            let z = MapZoom(latitudeDelta: ctx.region.span.latitudeDelta)
            if z != zoom { Motion.run(Motion.fade) { zoom = z } }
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
        // Al cambiar de nivel de acercamiento se vuelven a poner las estaciones y el grosor de las líneas
        c.requestRedraw = { [weak map] in
            guard let map else { return }
            c.signature = ""
            self.updateUIView(map, context: context)
        }
        let signature = ["\(c.zoom)", app.modeFilter?.rawValue ?? "*", app.lineFilter ?? "*", app.contactlessOnly ? "tarjeta" : "-",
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

        for line in MapGeometry.linesInDrawOrder(app) {
            let coords = MapGeometry.lineCoordinates(line.id, in: app.red)
            guard coords.count > 1 else { continue }
            let style = MapGeometry.lineStyle(line, app: app, zoom: c.zoom)
            // Borde claro (u oscuro en modo oscuro) debajo de cada línea para que se lea sobre el mapa
            if style.casingOpacity > 0 {
                let casing = StyledPolyline(coordinates: coords, count: coords.count)
                let base = UIColor(MapGeometry.casingColor(colorScheme))
                casing.color = base.withAlphaComponent(base.cgColor.alpha * style.casingOpacity)
                casing.width = style.width + 3
                map.addOverlay(casing)
            }
            let p = StyledPolyline(coordinates: coords, count: coords.count)
            p.color = UIColor(Color(hex: line.colorHex)).withAlphaComponent(style.opacity)
            p.width = style.width
            p.dashed = !style.dash.isEmpty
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
            guard let pin = MapGeometry.pinStyle(for: st, app: app, zoom: c.zoom, highlighted: highlighted) else { continue }
            // Origen, destino y cambio con su etiqueta, igual que en iOS 17+
            let role = app.mapRoute?.role(of: st)
            let roleKey = role.map { "\($0)" } ?? "-"
            let badge = app.contactlessOnly && app.acceptsContactless(st.id)
            let key = "\(st.lineId)-\(highlighted)-\(isCurrent)-\(pin)-\(MapGeometry.isInterchange(st))-\(st.operationalStatus.rawValue)-\(roleKey)-\(app.lang.rawValue)-\(badge)-\(schemeSig)"
            if c.pinImages[key] == nil {
                let renderer = ImageRenderer(content: VStack(spacing: 2) {
                    StationPin(station: st, highlighted: highlighted, isCurrentTripStop: isCurrent, style: pin)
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
        var zoom = MapZoom(latitudeDelta: MapaView.santoDomingo.span.latitudeDelta)
        var requestRedraw: () -> Void = {}
        /// Alto del pin resaltado (30) más el margen de 4 por lado
        static let pinImageHeight: CGFloat = 38

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let z = MapZoom(latitudeDelta: mapView.region.span.latitudeDelta)
            guard z != zoom else { return }
            zoom = z
            requestRedraw()
        }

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

    /// Estaciones de una línea en orden de recorrido. La 2C empieza en María Montez (L2) para que no
    /// quede un hueco entre las dos.
    static func lineStations(_ lineId: String, in red: TransitNetwork) -> [Station] {
        var stations = red.stations.filter { $0.lineId == lineId }.sorted { $0.order < $1.order }
        if lineId == "L2C", let mariaMontez = red.station("L2_MARIA_MONTEZ") {
            stations.insert(mariaMontez, at: 0)
        }
        return stations
    }

    /// Trazado de la línea por sus vías, cables o calles reales (trazados.json). Si no hay trazado
    /// válido para la red de ahora, rectas entre estaciones como respaldo.
    static func lineCoordinates(_ lineId: String, in red: TransitNetwork) -> [CLLocationCoordinate2D] {
        let key = "\(red.lastVerifiedDate)|\(red.stations.count)|\(lineId)"
        if let hit = TraceCache.shared.lines[key] { return hit }
        let stations = lineStations(lineId, in: red)
        let coords: [CLLocationCoordinate2D]
        if let trace = Trazados.bundled?.linea(lineId, estaciones: stations) {
            coords = trace.puntos.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
        } else {
            coords = stations.map(\.clCoordinate)
        }
        TraceCache.shared.lines[key] = coords
        return coords
    }

    /// Puntos del trazado entre dos estaciones seguidas de una línea, en el sentido del viaje
    static func segmentCoordinates(lineId: String, from: Station, to: Station, in red: TransitNetwork) -> [CLLocationCoordinate2D] {
        let stations = lineStations(lineId, in: red)
        if let trace = Trazados.bundled?.linea(lineId, estaciones: stations),
           let pts = Trazados.tramo(trace, desde: from.id, hasta: to.id), pts.count > 1 {
            return pts.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
        }
        return [from.clCoordinate, to.clCoordinate]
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
            // Los tramos en tren, cable o bus siguen el trazado real de su línea; los trasbordos van rectos
            let piece: [CLLocationCoordinate2D] = seg.isTransfer
                ? [seg.from.clCoordinate, seg.to.clCoordinate]
                : segmentCoordinates(lineId: seg.lineId, from: seg.from, to: seg.to, in: red)
            if let last = result.last, last.kind == kind {
                var coords = last.coordinates
                coords.append(contentsOf: piece.dropFirst())
                result[result.count - 1] = RoutePolyline(kind: kind, coordinates: coords)
            } else {
                result.append(RoutePolyline(kind: kind, coordinates: piece))
            }
        }
        return result
    }

    // MARK: Estilo según el acercamiento

    /// Lejos se ve la red entera: solo líneas y puntos pequeños de Metro y Teleférico. Al acercarse
    /// aparecen las paradas de autobús, y de cerca los pines con ícono y el nombre de cada estación.
    @MainActor
    static func linesInDrawOrder(_ app: AppState) -> [Line] {
        let visible = app.red.lines.filter { isLineVisible($0, app: app) }
        return visible.filter { $0.mode.isBus } + visible.filter { !$0.mode.isBus }
    }

    struct LineStyle {
        let width: CGFloat
        let opacity: Double
        let casingOpacity: Double
        let dash: [CGFloat]
    }

    @MainActor
    static func lineStyle(_ line: Line, app: AppState, zoom: MapZoom) -> LineStyle {
        let filtered = app.modeFilter != nil || app.lineFilter != nil
        let dimmed = app.mapRoute != nil
        var width: CGFloat
        var opacity: Double
        switch line.mode {
        case .metro:
            width = zoom.pick(4.5, 6, 7.5)
            opacity = 1
        case .teleferico:
            width = zoom.pick(3.5, 4.5, 5.5)
            opacity = 1
        case .corredorSit, .omsa:
            width = zoom.pick(2.5, 3.5, 4.5)
            // Sin filtro, los corredores quedan detrás del Metro y el Teleférico
            opacity = filtered ? 0.95 : zoom.pick(0.55, 0.75, 0.85)
            if filtered { width += 1 }
        }
        if dimmed { opacity = 0.3 }
        return LineStyle(width: width, opacity: opacity,
                         // De lejos, los corredores sin borde: con él la maraña del centro se ve como una mancha
                         casingOpacity: dimmed ? 0.4 : (line.mode.isBus && !filtered ? zoom.pick(0, 0.35, 0.6) : 0.95),
                         dash: line.operationalStatus != .operational ? [8, 6] : [])
    }

    static func casingColor(_ scheme: ColorScheme) -> Color {
        // En oscuro, un halo claro y tenue: el azul de la L1 sobre el mapa oscuro casi no se veía
        scheme == .dark ? Color.white.opacity(0.3) : Color.white
    }

    /// Estación con trasbordo a otra línea de Metro o Teleférico
    static func isInterchange(_ station: Station) -> Bool {
        !station.isBus && station.connections.contains { !$0.targetLineId.hasPrefix("SIT_") && !$0.targetLineId.hasPrefix("OMSA_") }
    }

    /// Cómo se dibuja cada estación, o nil si a ese acercamiento no se muestra
    @MainActor
    static func pinStyle(for station: Station, app: AppState, zoom: MapZoom, highlighted: Bool) -> StationPinStyle? {
        if highlighted { return .pin }
        let filtered = app.modeFilter != nil || app.lineFilter != nil || app.contactlessOnly
        if filtered {
            return zoom == .far ? .dot : .pin
        }
        if station.isBus {
            switch zoom {
            case .far: return nil
            case .mid: return .tinyDot
            case .near: return .dot
            }
        }
        return zoom == .near ? .pin : .dot
    }

    @MainActor
    static func showsTitle(_ station: Station, zoom: MapZoom, highlighted: Bool) -> Bool {
        zoom == .near && (!station.isBus || highlighted)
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

/// Nivel de acercamiento del mapa, por el alto de lo que se ve (grados de latitud)
enum MapZoom: Hashable {
    case far, mid, near

    init(latitudeDelta: Double) {
        if latitudeDelta > 0.085 { self = .far } else if latitudeDelta > 0.03 { self = .mid } else { self = .near }
    }

    func pick<T>(_ far: T, _ mid: T, _ near: T) -> T {
        switch self {
        case .far: far
        case .mid: mid
        case .near: near
        }
    }
}

/// Forma del pin de una estación
enum StationPinStyle: Hashable, CustomStringConvertible {
    /// Círculo con el ícono de la línea
    case pin
    /// Punto con borde, como en un plano de Metro
    case dot
    /// Punto pequeño (paradas de autobús a media distancia)
    case tinyDot

    var description: String {
        switch self {
        case .pin: "pin"
        case .dot: "dot"
        case .tinyDot: "tiny"
        }
    }
}

/// Trazados ya convertidos a coordenadas, para no rehacerlos en cada dibujo del mapa
final class TraceCache: @unchecked Sendable {
    static let shared = TraceCache()
    var lines: [String: [CLLocationCoordinate2D]] = [:]
}
