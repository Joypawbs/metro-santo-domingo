import Foundation

/// "Desde donde estoy, ¿cómo llego a…?": conecta la ubicación con el motor sin reescribirlo.
/// Detecta la frase y el destino, y le pide a TransitEngine.route la ruta desde la estación más cercana.
enum HereRouting {
    /// Frases (sin tildes ni mayúsculas) que piden salir desde la ubicación actual
    private static let phrases = [
        "desde donde estoy", "desde aqui", "desde aca", "desde mi ubicacion", "cerca de mi", "donde estoy",
        "estoy aqui", "from here", "where i am", "my location", "near me",
    ]

    static func mentionsHere(_ query: String) -> Bool {
        let q = foldForSearch(query)
        return phrases.contains { q.contains($0) }
    }

    /// Destino nombrado en la consulta: mismo criterio que el motor local (nombre de 4+ letras o alias)
    static func destination(in query: String, red: TransitNetwork, excluding: String? = nil) -> Station? {
        let q = foldForSearch(query)
        for (alias, id) in [("uasd", "L1_AMIN_ABEL"), ("megacentro", "L2_TRINA_DE_MOYA"),
                            ("villa mella", "L1_MAMA_TINGO"), ("la feria", "L1_CENTRO_DE_LOS_HEROES")]
        where q.contains(alias) && id != excluding {
            if let st = red.station(id) { return st }
        }
        // El nombre más largo gana ("Juan Pablo Duarte" antes que "Duarte")
        return red.stations
            .filter { $0.id != excluding }
            .map { st -> (Station, String) in
                (st, foldForSearch(st.officialName)
                    .replacingOccurrences(of: #"\(.*\)"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .filter { $0.1.count >= 4 && q.contains($0.1) }
            .max { $0.1.count < $1.1.count }?.0
    }

    /// Respuesta local cuando la consulta pide salir "desde aquí". nil si la consulta no lo pide.
    /// - requireStepFree: «Ruta sin escalones (Ley 5-13)»; la estación cercana ya viene filtrada así y la ruta también lo respeta
    static func answer(_ query: String, nearest: NearestStation?, red: TransitNetwork, lang: Lang,
                       requireStepFree: Bool = false) -> OfflineAnswer? {
        guard mentionsHere(query) else { return nil }
        guard let nearest else {
            return OfflineAnswer(replyText: lang.pick(
                "Para calcular la ruta **desde donde estás** necesito tu ubicación, y no está disponible (permiso desactivado o sin señal). Actívala en Ajustes › Privacidad › Localización, o dime desde qué estación sales.",
                "To plan **from where you are** I need your location, and it isn't available (permission off or no signal). Turn it on in Settings › Privacy › Location, or tell me which station you're leaving from."),
                matchedRoute: nil)
        }
        let near = nearest.station
        let walk = lang.pick("La estación más cercana es **\(near.officialName)** (\(near.lineId)), a ~\(nearest.distanceMeters) m (\(nearest.walkingMinutes) min a pie).",
                             "Your nearest station is **\(near.officialName)** (\(near.lineId)), ~\(nearest.distanceMeters) m away (\(nearest.walkingMinutes) min walk).")
        guard let dest = destination(in: query, red: red, excluding: near.id) else {
            return OfflineAnswer(replyText: walk + lang.pick("\n\n¿A qué estación vas? Por ejemplo: «desde aquí a la UASD».",
                                                             "\n\nWhich station are you going to? For example: “from here to UASD”."),
                                 matchedRoute: nil)
        }
        let q = foldForSearch(query)
        let includeBus = q.contains("corredor") || q.contains("omsa") || q.contains("integrada")
        guard let r = TransitEngine.route(from: near.id, to: dest.id, options: RouteOptions(requireStepFree: requireStepFree, includeBusCorridor: includeBus), in: red) else {
            return OfflineAnswer(replyText: walk + lang.pick("\n\nNo encontré una ruta hasta **\(dest.officialName)** en la red.",
                                                             "\n\nI couldn't find a route to **\(dest.officialName)** in the network."),
                                 matchedRoute: nil)
        }
        let body = lang.pick(
            "\n\nRuta desde ahí hasta **\(r.destination.officialName)** (\(r.destination.lineId)):\n\n• **Líneas**: \(r.linesUsed.joined(separator: " → ")) · \(r.orderedStations.count) paradas\n• **Tiempo estimado**: ~\(r.totalMinutes) min (más la caminata)\n• **Tarifa**: **RD$\(r.fareDOP).00** — \(r.fareExplanationEs)",
            "\n\nRoute from there to **\(r.destination.officialName)** (\(r.destination.lineId)):\n\n• **Lines**: \(r.linesUsed.joined(separator: " → ")) · \(r.orderedStations.count) stops\n• **Estimated time**: ~\(r.totalMinutes) min (plus the walk)\n• **Fare**: **RD$\(r.fareDOP).00** — \(r.fareExplanation(lang))")
        return OfflineAnswer(replyText: walk + body, matchedRoute: r)
    }
}
