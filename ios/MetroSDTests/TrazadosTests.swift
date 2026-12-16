import CoreLocation
import XCTest
@testable import MetroSD

/// El mapa dibuja cada línea por su recorrido real (trazados.json, sacado de OpenStreetMap)
final class TrazadosTests: XCTestCase {
    private let red = TransitNetwork.bundled

    func testTrazadosLoadWithAttribution() throws {
        let t = try XCTUnwrap(Trazados.bundled, "Falta trazados.json en el bundle o no se puede leer")
        XCTAssertEqual(t.version, 1)
        XCTAssertTrue(t.atribucion.contains("OpenStreetMap"))
        XCTAssertFalse(t.lineas.isEmpty)
    }

    func testEveryLineHasAValidTraceThroughItsStations() throws {
        let t = try XCTUnwrap(Trazados.bundled)
        for line in red.lines {
            let stations = MapGeometry.lineStations(line.id, in: red)
            guard stations.count > 1 else { continue }
            let trace = try XCTUnwrap(t.linea(line.id, estaciones: stations),
                                      "La línea \(line.id) no tiene un trazado que pase por todas sus estaciones")
            // Las estaciones aparecen en orden a lo largo del trazado
            let indices = stations.compactMap { trace.paradas[$0.id] }
            XCTAssertEqual(indices, indices.sorted(), "Estaciones fuera de orden en \(line.id)")
            // El trazado sigue calles o vías: tiene más puntos que estaciones o al menos los mismos
            XCTAssertGreaterThanOrEqual(trace.puntos.count, stations.count)
        }
    }

    func testLineCoordinatesFollowTheTraceAndPassThroughStations() throws {
        let stations = MapGeometry.lineStations("L1", in: red)
        let coords = MapGeometry.lineCoordinates("L1", in: red)
        XCTAssertGreaterThanOrEqual(coords.count, stations.count)
        for st in stations {
            let nearest = coords.map { Trazados.metros(Coordinates(lat: $0.latitude, lng: $0.longitude), st.coordinates) }.min() ?? .infinity
            XCTAssertLessThan(nearest, Trazados.toleranciaMetros, "El trazado de L1 no pasa por \(st.id)")
        }
    }

    func testSegmentFollowsTravelDirection() throws {
        let stations = MapGeometry.lineStations("L1", in: red)
        let a = try XCTUnwrap(stations.first), b = try XCTUnwrap(stations.dropFirst(2).first)
        let ida = MapGeometry.segmentCoordinates(lineId: "L1", from: a, to: b, in: red)
        let vuelta = MapGeometry.segmentCoordinates(lineId: "L1", from: b, to: a, in: red)
        XCTAssertEqual(try XCTUnwrap(ida.first).latitude, a.coordinates.lat, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(ida.last).latitude, b.coordinates.lat, accuracy: 1e-6)
        XCTAssertEqual(ida.count, vuelta.count)
        XCTAssertEqual(try XCTUnwrap(vuelta.first).latitude, b.coordinates.lat, accuracy: 1e-6)
    }

    func testTraceThatMissesAStationFallsBackToStraightLines() {
        let l = Trazados.Linea(puntos: [[18.5, -69.9], [18.51, -69.9]], paradas: ["X": 0])
        let t = Trazados(version: 1, generado: "", atribucion: "", lineas: ["L1": l])
        XCTAssertNil(t.linea("L1", estaciones: MapGeometry.lineStations("L1", in: red)))
    }

    func testZoomTiersHideBusStopsWhenFarAway() throws {
        XCTAssertEqual(MapZoom(latitudeDelta: 0.2), .far)
        XCTAssertEqual(MapZoom(latitudeDelta: 0.05), .mid)
        XCTAssertEqual(MapZoom(latitudeDelta: 0.01), .near)
    }
}
