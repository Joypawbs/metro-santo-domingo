import Foundation

/// Recorrido real de cada línea sobre el mapa (Resources/trazados.json), sacado de OpenStreetMap por
/// tools/trazados/generar.py: vías del Metro, cables del Teleférico y calles de los corredores.
/// Antes el mapa unía las estaciones con rectas que cruzaban manzanas. Si falta el archivo, una línea
/// o una estación, o una estación se movió en red.json, esa línea vuelve a las rectas.
struct Trazados: Decodable, Sendable {
    struct Linea: Decodable, Sendable {
        /// [lat, lng] en orden de recorrido
        let puntos: [[Double]]
        /// Índice en `puntos` de cada estación de la línea
        let paradas: [String: Int]
    }

    let version: Int
    let generado: String
    let atribucion: String
    let lineas: [String: Linea]

    static let bundled: Trazados? = {
        guard let url = Bundle.main.url(forResource: "trazados", withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(Trazados.self, from: data)
    }()

    /// Una estación cuenta como bien enganchada si su punto del trazado está a menos de esto (metros)
    static let toleranciaMetros = 60.0

    /// El trazado de la línea, solo si contiene todas las estaciones dadas en su sitio
    func linea(_ id: String, estaciones: [Station]) -> Linea? {
        guard let l = lineas[id], l.puntos.count > 1, !estaciones.isEmpty else { return nil }
        for st in estaciones {
            guard let i = l.paradas[st.id], l.puntos.indices.contains(i), l.puntos[i].count == 2 else { return nil }
            let p = Coordinates(lat: l.puntos[i][0], lng: l.puntos[i][1])
            if Trazados.metros(p, st.coordinates) > Self.toleranciaMetros { return nil }
        }
        return l
    }

    /// Puntos entre dos estaciones de la misma línea, en el sentido del viaje (de `desde` a `hasta`)
    static func tramo(_ l: Linea, desde: String, hasta: String) -> [Coordinates]? {
        guard let i = l.paradas[desde], let j = l.paradas[hasta], i != j,
              l.puntos.indices.contains(i), l.puntos.indices.contains(j) else { return nil }
        let rango = l.puntos[min(i, j)...max(i, j)].compactMap { $0.count == 2 ? Coordinates(lat: $0[0], lng: $0[1]) : nil }
        return i < j ? Array(rango) : Array(rango.reversed())
    }

    static func metros(_ a: Coordinates, _ b: Coordinates) -> Double {
        let lat = (a.lat + b.lat) / 2 * .pi / 180
        let dy = (a.lat - b.lat) * 111_320
        let dx = (a.lng - b.lng) * 111_320 * cos(lat)
        return (dx * dx + dy * dy).squareRoot()
    }
}
