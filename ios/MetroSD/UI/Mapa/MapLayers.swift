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
            ForEach(MapGeometry.visibleStations(app)) { st in
                Annotation(st.officialName, coordinate: st.clCoordinate, anchor: .center) {
                    StationPin(station: st, highlighted: app.mapRoute?.orderedStations.contains(st) ?? false)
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
}

// MARK: iOS 16: MKMapView

/// MKMapView envuelto para SwiftUI. Solo se vuelve a dibujar cuando cambia lo que se ve (filtro,
/// ruta o ruta a pie), no en cada actualización de la vista.
struct LegacyMapLayer: UIViewRepresentable {
    let app: AppState
    let focus: MapFocus
    let walking: MKRoute?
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
        let signature = [app.lineFilter ?? "*", app.contactlessOnly ? "tarjeta" : "-",
                         app.mapRoute.map { $0.orderedStations.map(\.id).joined(separator: ",") } ?? "-",
                         walking.map { "\($0.distance)" } ?? "-",
                         app.lang.rawValue].joined(separator: "|") // las etiquetas de los pines van en el idioma
        if signature != c.signature {
            c.signature = signature
            redraw(map, coordinator: c)
        }
        if focus.tick != c.lastTick {
            c.lastTick = focus.tick
            map.setRegion(focus.region, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    private func redraw(_ map: MKMapView, coordinator c: Coordinator) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })

        let dimmed = app.mapRoute != nil
        for line in app.red.lines where app.lineFilter == nil || app.lineFilter == line.id {
            let coords = MapGeometry.lineCoordinates(line.id, in: app.red)
            guard coords.count > 1 else { continue }
            let p = StyledPolyline(coordinates: coords, count: coords.count)
            p.color = UIColor(Color(hex: line.colorHex)).withAlphaComponent(dimmed ? 0.35 : 0.9)
            p.width = line.mode == .teleferico ? 4 : 6
            p.dashed = line.operationalStatus != .operational
            map.addOverlay(p)
        }
        if let r = app.mapRoute {
            let coords = r.orderedStations.map(\.clCoordinate)
            let p = StyledPolyline(coordinates: coords, count: coords.count)
            p.color = UIColor(Color.accentColor)
            p.width = 8
            map.addOverlay(p)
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
        for st in MapGeometry.visibleStations(app) {
            let highlighted = routeIds.contains(st.id)
            // Origen, destino y cambio con su etiqueta, igual que en iOS 17+
            let role = app.mapRoute?.role(of: st)
            let roleKey = role.map { "\($0)" } ?? "-"
            let badge = app.contactlessOnly && app.acceptsContactless(st.id)
            let key = "\(st.lineId)-\(highlighted)-\(st.operationalStatus.rawValue)-\(roleKey)-\(app.lang.rawValue)-\(badge)"
            if c.pinImages[key] == nil {
                let renderer = ImageRenderer(content: VStack(spacing: 2) {
                    StationPin(station: st, highlighted: highlighted)
                    if let role { PinRoleTag(role: role).fixedSize() }
                }
                .environmentObject(app).padding(badge ? 12 : 4))
                renderer.scale = UIScreen.main.scale
                c.pinImages[key] = renderer.uiImage
            }
            map.addAnnotation(StationAnnotation(station: st, imageKey: key, hasTag: role != nil))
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
            v.accessibilityLabel = "\(a.station.officialName), \(a.station.lineId)"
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
    let imageKey: String
    /// Lleva la etiqueta Origen/Destino/Cambio debajo del pin
    let hasTag: Bool
    var coordinate: CLLocationCoordinate2D { station.clCoordinate }
    var title: String? { station.officialName }

    init(station: Station, imageKey: String, hasTag: Bool = false) {
        self.station = station
        self.imageKey = imageKey
        self.hasTag = hasTag
    }
}

// MARK: Geometría compartida

@MainActor
enum MapGeometry {
    /// Estaciones de una línea en orden de recorrido
    static func lineCoordinates(_ lineId: String, in red: TransitNetwork) -> [CLLocationCoordinate2D] {
        red.stations.filter { $0.lineId == lineId }.sorted { $0.order < $1.order }.map(\.clCoordinate)
    }

    static func visibleStations(_ app: AppState) -> [Station] {
        app.red.stations.filter {
            (app.lineFilter == nil || $0.lineId == app.lineFilter) && (!app.contactlessOnly || app.acceptsContactless($0.id))
        }
    }
}
