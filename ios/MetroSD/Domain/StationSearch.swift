import Foundation

/// Búsqueda para el mapa, el directorio y los selectores de ruta.
/// Conserva el orden de relevancia de Siri y acepta también códigos como O27 o EBus.
enum StationSearch {
    static func results(for query: String, in red: TransitNetwork) -> [Station] {
        let key = foldForSearch(query).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !key.isEmpty else { return red.stations }
        if let line = red.lines.first(where: { foldForSearch($0.shortCode) == key || foldForSearch($0.id) == key }) {
            return red.stations.filter { $0.lineId == line.id }
        }
        let ranked = SiriAnswers.stations(matching: key, in: red)
        let found = Set(ranked.map(\.id))
        let extra = red.stations.filter { station in
            !found.contains(station.id) &&
                (foldForSearch(station.officialName).contains(key)
                 || foldForSearch(station.sector).contains(key)
                 || foldForSearch(station.lineId).contains(key))
        }
        return ranked + extra
    }
}
