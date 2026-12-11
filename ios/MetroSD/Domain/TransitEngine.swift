import Foundation

// Port exacto de tools/referencia/utils/transitEngine.ts. Los tests comparan cada resultado con el motor
// TypeScript (golden.json), así que el orden de recorrido y los desempates deben ser los mismos:
// las estaciones se recorren en el orden del JSON y las comparaciones son estrictas (<).

struct RouteSegment: Hashable, Sendable {
    let from: Station
    let to: Station
    let lineId: String
    let isTransfer: Bool
    let transferType: TransferType?
    let corridorName: String?
    let minutes: Double
}

struct TransitRoute: Hashable, Sendable {
    let origin: Station
    let destination: Station
    let orderedStations: [Station]
    let segments: [RouteSegment]
    let linesUsed: [String]
    let internalTransfersCount: Int
    let integratedTurnstileTransfersCount: Int
    let externalBusCorridorUsed: Bool
    let corridorNames: [String]
    let totalMinutes: Int
    let fareDOP: Int
    let fareRuleAppliedId: String
    let fareExplanationEs: String
    let fareExplanationEn: String
    let requires90MinTimer: Bool
    let isFullyStepFree: Bool
    let hasPhasedOrTestingStations: Bool

    func fareExplanation(_ lang: Lang) -> String { lang.pick(fareExplanationEs, fareExplanationEn) }
}

struct RouteOptions: Hashable, Sendable {
    var requireStepFree = false
    var includeBusCorridor = false
    var allowPhasedLines = true
}

struct FareEvaluation: Hashable, Sendable {
    let fareDOP: Int
    let fareRuleAppliedId: String
    let requires90MinTimer: Bool
    let fareExplanationEs: String
    let fareExplanationEn: String
}

struct NearestStation: Hashable, Sendable {
    let station: Station
    let distanceMeters: Int
    let walkingMinutes: Int
}

enum WindowUrgency: String, Sendable {
    case normal = "NORMAL"
    case warning15 = "WARNING_15M"
    case critical5 = "CRITICAL_5M"
    case expired = "EXPIRED"
}

struct TransferWindowStatus: Hashable, Sendable {
    let isActive: Bool
    let remainingSeconds: Int
    let remainingFormatted: String
    let progressPercent: Int
    let urgency: WindowUrgency
}

struct OfflineAnswer: Sendable {
    let replyText: String
    let matchedRoute: TransitRoute?
}

/// Math.round de JavaScript (redondea .5 hacia arriba)
@inline(__always) func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }

/// Minúsculas y sin tildes, igual que `.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')`
func foldForSearch(_ s: String) -> String {
    let scalars = s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars
        .filter { !(0x300...0x36F).contains($0.value) }
    return String(String.UnicodeScalarView(scalars))
}

enum TransitEngine {
    static func haversineMeters(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Int {
        let r = 6_371_000.0
        func rad(_ d: Double) -> Double { d * .pi / 180 }
        let dLat = rad(lat2 - lat1)
        let dLng = rad(lng2 - lng1)
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(rad(lat1)) * cos(rad(lat2)) * sin(dLng / 2) * sin(dLng / 2)
        let c = 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
        return jsRound(r * c)
    }

    static func nearestStation(lat: Double, lng: Double, in red: TransitNetwork, onlyStepFree: Bool = false) -> NearestStation? {
        let candidates = red.stations.filter { onlyStepFree ? $0.accessibility.stepFreeVerified : true }
        guard var best = candidates.first else { return nil }
        var bestDistance = haversineMeters(lat, lng, best.coordinates.lat, best.coordinates.lng)
        for st in candidates.dropFirst() {
            let d = haversineMeters(lat, lng, st.coordinates.lat, st.coordinates.lng)
            if d < bestDistance { bestDistance = d; best = st }
        }
        // Velocidad peatonal promedio: 75 metros por minuto
        return NearestStation(station: best, distanceMeters: bestDistance,
                              walkingMinutes: max(1, jsRound(Double(bestDistance) / 75)))
    }

    /// Tarifa según las reglas del JSON oficial (nunca constantes sueltas)
    static func evaluateFare(linesUsed: [String], integratedTurnstileTransfers: Int, busCorridorUsed: Bool,
                             in red: TransitNetwork) -> FareEvaluation {
        let single = red.fareRules.metroSingle
        let integrated = red.fareRules.integratedSit
        // La tarifa integrada aplica con transbordo por torniquete SIT, corredor de autobuses o T2 combinado
        let usesT2Multimodal = linesUsed.contains("T2") && linesUsed.count > 1
        if integratedTurnstileTransfers > 0 || busCorridorUsed || usesT2Multimodal {
            return FareEvaluation(
                fareDOP: integrated.amountDOP, fareRuleAppliedId: integrated.id, requires90MinTimer: true,
                fareExplanationEs: "Aplica \(integrated.nameEs) (RD$\(integrated.amountDOP).00) válida por \(integrated.transferWindowMinutes) minutos al combinar modos con validación en torniquetes del Sistema Integrado (SIT / Corredores / Teleférico L2).",
                fareExplanationEn: "Applies \(integrated.nameEn) (RD$\(integrated.amountDOP).00) valid for \(integrated.transferWindowMinutes) minutes when combining modes across Integrated System (SIT) turnstiles.")
        }
        return FareEvaluation(
            fareDOP: single.amountDOP, fareRuleAppliedId: single.id, requires90MinTimer: false,
            fareExplanationEs: "Aplica \(single.nameEs) (RD$\(single.amountDOP).00). Los transbordos internos por túnel o pasarela (L1↔L2 en Juan Pablo Duarte o L2↔T1 en Eduardo Brito/Gualey) no tienen costo adicional.",
            fareExplanationEn: "Applies \(single.nameEn) (RD$\(single.amountDOP).00). Internal tunnel/walkway transfers (L1↔L2 at Juan Pablo Duarte or L2↔T1 at Eduardo Brito/Gualey) have no extra cost.")
    }

    private struct Edge {
        let to: Int
        let minutes: Double
        let lineId: String
        let isTransfer: Bool
        let transferType: TransferType?
        let corridorName: String?
    }

    /// Ruta óptima (Dijkstra) entre dos estaciones sobre el grafo local
    static func route(from originId: String, to destinationId: String, options: RouteOptions = .init(),
                      in red: TransitNetwork) -> TransitRoute? {
        // Estaciones habilitadas, en el orden del JSON (el mismo que Object.keys en la web)
        let nodes = red.stations.filter { st in
            if !options.allowPhasedLines && st.operationalStatus != .operational { return false }
            if options.requireStepFree && !st.accessibility.stepFreeVerified { return false }
            return true
        }
        var index: [String: Int] = [:]
        for (i, st) in nodes.enumerated() { index[st.id] = i }
        guard let o = index[originId], let d = index[destinationId] else { return nil }
        let origin = nodes[o], destination = nodes[d]

        if originId == destinationId {
            let fare = evaluateFare(linesUsed: [origin.lineId], integratedTurnstileTransfers: 0,
                                    busCorridorUsed: options.includeBusCorridor, in: red)
            return TransitRoute(
                origin: origin, destination: destination, orderedStations: [origin], segments: [],
                linesUsed: [origin.lineId], internalTransfersCount: 0, integratedTurnstileTransfersCount: 0,
                externalBusCorridorUsed: options.includeBusCorridor, corridorNames: [], totalMinutes: 0,
                fareDOP: fare.fareDOP, fareRuleAppliedId: fare.fareRuleAppliedId,
                fareExplanationEs: fare.fareExplanationEs, fareExplanationEn: fare.fareExplanationEn,
                requires90MinTimer: fare.requires90MinTimer,
                isFullyStepFree: origin.accessibility.stepFreeVerified,
                hasPhasedOrTestingStations: origin.operationalStatus != .operational)
        }

        var adj = Array(repeating: [Edge](), count: nodes.count)

        // 1. Estaciones consecutivas de la misma línea (líneas en orden de primera aparición)
        var lineOrder: [String] = []
        var byLine: [String: [Int]] = [:]
        for (i, st) in nodes.enumerated() {
            if byLine[st.lineId] == nil { lineOrder.append(st.lineId); byLine[st.lineId] = [] }
            byLine[st.lineId]!.append(i)
        }
        for lineId in lineOrder {
            // Orden estable, como Array.prototype.sort
            let list = byLine[lineId]!.enumerated()
                .sorted { (nodes[$0.element].order, $0.offset) < (nodes[$1.element].order, $1.offset) }
                .map(\.element)
            for k in 0..<max(0, list.count - 1) {
                let a = list[k], b = list[k + 1]
                if nodes[b].order - nodes[a].order == 1 {
                    let mins = lineId.hasPrefix("T") ? 4.0 : 2.5
                    adj[a].append(Edge(to: b, minutes: mins, lineId: lineId, isTransfer: false, transferType: nil, corridorName: nil))
                    adj[b].append(Edge(to: a, minutes: mins, lineId: lineId, isTransfer: false, transferType: nil, corridorName: nil))
                }
            }
        }

        // 2. Transbordos entre líneas
        for (i, st) in nodes.enumerated() {
            for c in st.connections {
                if let target = c.targetStationId, let t = index[target] {
                    adj[i].append(Edge(to: t, minutes: c.walkingMinutes, lineId: c.targetLineId, isTransfer: true,
                                       transferType: c.transferType, corridorName: c.corridorName))
                }
            }
        }

        // Dijkstra con selección lineal, igual que la web (desempate: primera en orden del JSON)
        var dist = Array(repeating: Double.infinity, count: nodes.count)
        var prev = Array<(from: Int, edge: Edge)?>(repeating: nil, count: nodes.count)
        var visited = Array(repeating: false, count: nodes.count)
        dist[o] = 0
        while true {
            var u: Int?
            var best = Double.infinity
            for i in nodes.indices where !visited[i] && dist[i] < best { best = dist[i]; u = i }
            guard let cur = u, cur != d else { break }
            visited[cur] = true
            for e in adj[cur] {
                let alt = dist[cur] + e.minutes
                if alt < dist[e.to] { dist[e.to] = alt; prev[e.to] = (cur, e) }
            }
        }
        guard dist[d].isFinite else { return nil }

        // Reconstrucción del camino
        var segments: [RouteSegment] = []
        var ordered: [Station] = [destination]
        var cur = d
        while let step = prev[cur] {
            segments.insert(RouteSegment(from: nodes[step.from], to: nodes[cur], lineId: step.edge.lineId,
                                         isTransfer: step.edge.isTransfer, transferType: step.edge.transferType,
                                         corridorName: step.edge.corridorName, minutes: step.edge.minutes), at: 0)
            ordered.insert(nodes[step.from], at: 0)
            cur = step.from
        }

        var linesUsed: [String] = []
        for st in ordered where !linesUsed.contains(st.lineId) { linesUsed.append(st.lineId) }

        var internalTransfers = 0, integratedTransfers = 0
        var busUsed = options.includeBusCorridor
        var corridors: [String] = []
        for seg in segments where seg.isTransfer {
            switch seg.transferType {
            case .internalFree: internalTransfers += 1
            case .integratedTurnstile: integratedTransfers += 1
            case .busCorridor:
                integratedTransfers += 1
                busUsed = true
                if let name = seg.corridorName, !corridors.contains(name) { corridors.append(name) }
            case nil: break
            }
        }
        // Corredor SIT/OMSA activado a mano: se suman los corredores del origen y del destino
        if options.includeBusCorridor {
            for c in origin.connections + destination.connections
            where c.transferType == .busCorridor {
                if let name = c.corridorName, !corridors.contains(name) { corridors.append(name) }
            }
        }

        let fare = evaluateFare(linesUsed: linesUsed, integratedTurnstileTransfers: integratedTransfers,
                                busCorridorUsed: busUsed, in: red)
        return TransitRoute(
            origin: origin, destination: destination, orderedStations: ordered, segments: segments,
            linesUsed: linesUsed, internalTransfersCount: internalTransfers,
            integratedTurnstileTransfersCount: integratedTransfers, externalBusCorridorUsed: busUsed,
            corridorNames: corridors, totalMinutes: Int(dist[d].rounded(.up)),
            fareDOP: fare.fareDOP, fareRuleAppliedId: fare.fareRuleAppliedId,
            fareExplanationEs: fare.fareExplanationEs, fareExplanationEn: fare.fareExplanationEn,
            requires90MinTimer: fare.requires90MinTimer,
            isFullyStepFree: ordered.allSatisfy(\.accessibility.stepFreeVerified),
            hasPhasedOrTestingStations: ordered.contains { $0.operationalStatus != .operational })
    }

    /// Estado de la ventana de transbordo (90 minutos)
    static func transferWindow(startedAt: Date?, now: Date = .now, windowMinutes: Int) -> TransferWindowStatus {
        let total = windowMinutes * 60
        // En la web `!startedAtEpochMs` también trata 0 como "sin iniciar"
        guard let start = startedAt, start.timeIntervalSince1970 != 0 else {
            return TransferWindowStatus(isActive: false, remainingSeconds: total, remainingFormatted: "\(windowMinutes):00",
                                        progressPercent: 100, urgency: .normal)
        }
        let elapsedMs = (now.timeIntervalSince1970 - start.timeIntervalSince1970) * 1000
        let elapsed = Int((elapsedMs / 1000).rounded(.down))
        let remaining = max(0, total - elapsed)
        if remaining <= 0 {
            return TransferWindowStatus(isActive: false, remainingSeconds: 0, remainingFormatted: "00:00",
                                        progressPercent: 0, urgency: .expired)
        }
        let formatted = String(format: "%02d:%02d", remaining / 60, remaining % 60)
        let urgency: WindowUrgency = remaining <= 300 ? .critical5 : (remaining <= 900 ? .warning15 : .normal)
        return TransferWindowStatus(isActive: true, remainingSeconds: remaining, remainingFormatted: formatted,
                                    progressPercent: jsRound(Double(remaining) / Double(total) * 100), urgency: urgency)
    }

    /// Asistente local de respaldo (sin conexión o sin cuota de Gemini)
    static func offlineAnswer(_ rawQuery: String, in red: TransitNetwork) -> OfflineAnswer {
        let q = foldForSearch(rawQuery)

        if q.contains("alcarrizos") && (q.contains("plaza de la bandera") || q.contains("luperon")) {
            let route = self.route(from: "T2_LOS_ALCARRIZOS", to: "L2_MARIA_MONTEZ",
                                   options: RouteOptions(includeBusCorridor: true), in: red)
            return OfflineAnswer(replyText:
                "Para ir desde **Los Alcarrizos hasta la Plaza de la Bandera**:\n\n" +
                "1. Aborda en **Los Alcarrizos (Teleférico Línea 2 / Terminal SIT)** hacia la estación **María Montez (Km 9 de la Autopista Duarte)** vía enlace integrado SIT / Extensión L2C.\n" +
                "2. En **María Montez (Km 9)**, toma el **Corredor Av. Gregorio Luperón (OMSA / SIT)** en dirección sur directo hasta la **Plaza de la Bandera**.\n\n" +
                "• **Tarifa**: hasta **RD$35.00** (Tarifa Integrada: hasta tres entradas en **90 minutos** con la misma tarjeta recargable Metro/SIT).\n" +
                "• **Tiempo estimado**: ~22 minutos en el tramo troncal + ~12 minutos por Av. Luperón.",
                matchedRoute: route)
        }

        // Estaciones mencionadas en la consulta
        var mentioned: [Station] = []
        for st in red.stations {
            let clean = foldForSearch(st.officialName)
                .replacingOccurrences(of: #"\(.*\)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.count >= 4 && q.contains(clean) { mentioned.append(st) }
        }
        // Alias populares dominicanos
        for (alias, id) in [("uasd", "L1_AMIN_ABEL"), ("megacentro", "L2_TRINA_DE_MOYA"),
                            ("villa mella", "L1_MAMA_TINGO"), ("la feria", "L1_CENTRO_DE_LOS_HEROES")]
        where q.contains(alias) && !mentioned.contains(where: { $0.id == id }) {
            if let st = red.station(id) { mentioned.append(st) }
        }

        if mentioned.count >= 2 {
            let includeBus = q.contains("corredor") || q.contains("omsa") || q.contains("integrada")
            if let r = route(from: mentioned[0].id, to: mentioned[1].id,
                             options: RouteOptions(includeBusCorridor: includeBus), in: red) {
                return OfflineAnswer(replyText:
                    "Ruta oficial calculada desde **\(r.origin.officialName)** (\(r.origin.lineId)) hasta **\(r.destination.officialName)** (\(r.destination.lineId)):\n\n" +
                    "• **Estaciones en ruta**: \(r.orderedStations.count) paradas (\(r.linesUsed.joined(separator: " → ")))\n" +
                    "• **Tiempo estimado**: ~\(r.totalMinutes) minutos\n" +
                    "• **Costo Oficial**: **RD$\(r.fareDOP).00** — \(r.fareExplanationEs)",
                    matchedRoute: r)
            }
        }

        if ["tarifa", "precio", "cuanto cuesta", "35", "20", "90 minuto"].contains(where: q.contains) {
            let f = red.fareRules
            return OfflineAnswer(replyText:
                "Según los datos oficiales configurados (OPRET / FITRAM, verificados el \(red.lastVerifiedDate)):\n\n" +
                "1. **Pasaje Metro / Teleférico**: **RD$\(f.metroSingle.amountDOP).00** por viaje. Incluye transbordos internos gratuitos sin salir de los torniquetes (L1↔L2 en Juan Pablo Duarte y L2↔T1 en Eduardo Brito/Gualey).\n" +
                "2. **Tarifa Integrada SIT (90 Minutos)**: tope de **RD$\(f.integratedSit.amountDOP).00** por trayecto durante **\(f.integratedSit.transferWindowMinutes) minutos** (hasta tres entradas con la misma tarjeta recargable), combinando Metro, Teleférico (L1 y L2 Los Alcarrizos), OMSA y corredores de autobuses incorporados. Los planes Multi 10 y Multi 20 no aplican.\n\n" +
                "*Nota importante*: \(f.uiClarificationBannerEs)",
                matchedRoute: nil)
        }

        if q.contains("horario") || q.contains("hora") || q.contains("abierto") {
            return OfflineAnswer(replyText:
                "Horarios referenciales en el sistema oficial:\n" +
                "• **Metro L1 y L2**: Lunes a Viernes 6:00 AM – 10:30 PM | Fines de semana 6:00 AM – 10:00 PM.\n" +
                "• **Teleférico L1 y L2**: Lunes a Viernes 6:00 AM – 10:30 PM | Domingos sujeto a mantenimiento programado.\n" +
                "• *Aviso de transparencia*: Los horarios en días feriados están marcados como `TODO_VERIFICAR`. Para avisos de último minuto consulta los canales oficiales de **OPRET (`opret.gob.do`)** y **FITRAM (`fitram.gob.do`)**.",
                matchedRoute: nil)
        }

        return OfflineAnswer(replyText:
            "Soy un asistente independiente (no oficial) para el Metro y Teleférico de Santo Domingo. Solo respondo con base en los datos publicados por OPRET y FITRAM.\n\n" +
            "Puedes preguntarme:\n" +
            "• *\"¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?\"*\n" +
            "• *\"¿Cuánto cuesta ir de Mamá Tingó a la UASD?\"*\n" +
            "• *\"¿Cuánto cuesta el Metro y cómo funciona la tarifa integrada de 90 minutos?\"*\n" +
            "• Si necesitas un dato que no figure en el registro oficial verificado, te remitiré directamente a `opret.gob.do`.",
            matchedRoute: nil)
    }
}
