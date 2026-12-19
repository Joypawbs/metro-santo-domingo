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
        let aliases: [(String, String)] = [
            ("uasd", "L1_AMIN_ABEL"),
            ("megacentro", "L2_TRINA_DE_MOYA"),
            ("villa mella", "L1_MAMA_TINGO"),
            ("la feria", "L1_CENTRO_DE_LOS_HEROES"),
            ("ciudad juan bosch", "OMSA_CJB_PARQUE"),
            ("zona colonial", "OMSA_EBUS_COLON"),
            ("ciudad colonial", "OMSA_EBUS_COLON"),
            ("el conde", "OMSA_EBUS_COLON"),
            ("alcazar", "OMSA_EBUS_ALCAZAR"),
            ("palacio nacional", "OMSA_EBUS_PALACIO"),
            ("plaza de la cultura", "OMSA_EBUS_CULTURA"),
            ("bluemall", "SIT_WC_BLUEMALL"),
            ("blue mall", "SIT_WC_BLUEMALL"),
            ("downtown", "SIT_NC_DOWNTOWN"),
            ("intec", "SIT_NC_LOS_RIOS"),
            ("jardin botanico", "OMSA_LIN_BOTANICO"),
            ("botanico", "OMSA_LIN_BOTANICO"),
            ("agora", "L2_PEDRO_MIR"),
            ("sambil", "L1_JUAN_PABLO_DUARTE"),
            ("nueva barquita", "OMSA_NB_BARQUITA"),
            ("domingo savio", "OMSA_DS_PASEO_RIO"),
            ("los tres ojos", "OMSA_27_TRES_OJOS"),
            ("plaza de la bandera", "OMSA_LUP_PLAZA_BANDERA"),
        ]
        for (alias, id) in aliases where q.contains(alias) && id != excluding {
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
                "Con gusto te ayudo a salir **desde donde estás**. Para calcular tu punto de partida necesito acceder a tu ubicación; actívala en Ajustes › Privacidad › Localización o indícame desde qué estación o parada sales.",
                "I'd be happy to plan a route **from where you are**. Please enable Location Services in Settings › Privacy › Location, or tell me your starting station or stop."),
                matchedRoute: nil)
        }
        let near = nearest.station
        let stopEs = near.isBus ? "tu parada" : "tu estación"
        let stopEn = near.isBus ? "your nearest stop" : "your nearest station"
        guard let dest = destination(in: query, red: red, excluding: near.id) else {
            return OfflineAnswer(replyText: lang.pick(
                "Con mucho gusto. \(stopEs.capitalized) más cercana es **\(near.officialName)** (\(near.lineId)), a ~\(nearest.distanceMeters) m (\(nearest.walkingMinutes) min a pie).\n\n1. **Indícame tu destino**: por ejemplo, *«desde aquí a la UASD»* o *«desde aquí a la Zona Colonial»*.",
                "Glad to help. \(stopEn.capitalized) is **\(near.officialName)** (\(near.lineId)), ~\(nearest.distanceMeters) m away (\(nearest.walkingMinutes) min walk).\n\n1. **Tell me your destination**: for example, *“from here to UASD”* or *“from here to Zona Colonial”*."),
                matchedRoute: nil)
        }
        let q = foldForSearch(query)
        let includeBus = q.contains("corredor") || q.contains("omsa") || q.contains("sit") || q.contains("integrada") || q.contains("autobus")
        guard let r = TransitEngine.route(from: near.id, to: dest.id, options: RouteOptions(requireStepFree: requireStepFree, includeBusCorridor: includeBus), in: red) else {
            return OfflineAnswer(replyText: lang.pick(
                "Tu punto más cercano es **\(near.officialName)** (\(near.lineId)), a ~\(nearest.distanceMeters) m, pero por ahora no encontré una ruta disponible hasta **\(dest.officialName)**.",
                "Your nearest stop is **\(near.officialName)** (\(near.lineId)), ~\(nearest.distanceMeters) m away, though I couldn't find an available route to **\(dest.officialName)**."),
                matchedRoute: nil)
        }

        if lang == .es {
            let routeSteps = numberedFrom(2, text: TransitEngine.formatRouteStepsEs(r, in: red))
            let totalDoor = nearest.walkingMinutes + r.totalMinutes
            let text = """
            Con mucho gusto. Aquí tienes tu ruta **desde tu ubicación actual** hasta **\(r.destination.officialName)** (~\(totalDoor) min puerta a puerta · **\(r.farePrefix)RD$\(r.fareDOP).00**):

            1. **Camina hasta \(near.officialName) (\(red.line(near.lineId)?.nameEs ?? near.lineId))**: ~\(nearest.walkingMinutes) min a pie (~\(nearest.distanceMeters) m).
            \(routeSteps)

            • **Resumen del viaje**: \(r.orderedStations.count) paradas (\(r.linesUsed.joined(separator: " → ")))
            • **Tarifa aplicada**: **\(r.farePrefix)RD$\(r.fareDOP).00** — \(r.fareExplanationEs)
            """
            return OfflineAnswer(replyText: text, matchedRoute: r)
        } else {
            let totalDoor = nearest.walkingMinutes + r.totalMinutes
            let legSummary = numberedEnglishSteps(r, in: red, startAt: 2)
            let text = """
            Glad to help! Here is your route **from your current location** to **\(r.destination.officialName)** (~\(totalDoor) min door-to-door · **\(r.farePrefix)RD$\(r.fareDOP).00**):

            1. **Walk to \(near.officialName) (\(red.line(near.lineId)?.nameEn ?? near.lineId))**: ~\(nearest.walkingMinutes) min walk (~\(nearest.distanceMeters) m).
            \(legSummary)

            • **Trip summary**: \(r.orderedStations.count) stops (\(r.linesUsed.joined(separator: " → ")))
            • **Applicable fare**: **\(r.farePrefix)RD$\(r.fareDOP).00** — \(r.fareExplanationEn)
            """
            return OfflineAnswer(replyText: text, matchedRoute: r)
        }
    }

    private static func numberedFrom(_ start: Int, text: String) -> String {
        var n = start
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let s = String(line)
            guard let dot = s.firstIndex(of: "."), Int(s[..<dot]) != nil else { return s }
            let out = "\(n)" + s[dot...]
            n += 1
            return out
        }.joined(separator: "\n")
    }

    private static func numberedEnglishSteps(_ route: TransitRoute, in red: TransitNetwork, startAt: Int) -> String {
        var n = startAt
        var out: [String] = []
        for leg in route.legs {
            switch leg.kind {
            case .ride:
                let name = red.line(leg.lineId)?.nameEn ?? leg.lineId
                let verb = n == startAt ? "Board" : "Continue on"
                out.append("\(n). **\(verb) \(name) at \(leg.from.officialName)**: ride \(leg.stops) stop(s) to **\(leg.to.officialName)**.")
            case .bus(let corridor):
                out.append("\(n). **Transfer to \(corridor)**: walk to **\(leg.to.officialName)** and tap your card within the 90-minute window.")
            case .transfer:
                let name = red.line(leg.to.lineId)?.nameEn ?? leg.to.lineId
                out.append("\(n). **Transfer at \(leg.from.officialName)**: walk to **\(name)** platform.")
            }
            n += 1
        }
        out.append("\(n). **Arrive at \(route.destination.officialName)**: exit at **\(route.destination.sector)**.")
        return out.joined(separator: "\n")
    }
}
