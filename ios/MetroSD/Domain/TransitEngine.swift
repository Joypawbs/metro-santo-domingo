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

    var partialFare: Bool { fareRuleAppliedId == "SIT_PARTIAL" }
    var farePrefix: String { partialFare ? "≥" : "" }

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

    static func isBusLine(_ lineId: String) -> Bool {
        lineId.hasPrefix("SIT_") || lineId.hasPrefix("OMSA_")
    }

    /// Tarifa según las reglas del JSON oficial (nunca constantes sueltas)
    static func evaluateFare(linesUsed: [String], integratedTurnstileTransfers: Int, busCorridorUsed: Bool,
                             in red: TransitNetwork) -> FareEvaluation {
        let single = red.fareRules.metroSingle
        let bus = red.fareRules.busSingle
        let integrated = red.fareRules.integratedSit
        // La tarifa integrada aplica en corredores SIT/EBus/27 de Febrero (regla en dataset) o al combinar modos
        let usedLines = linesUsed.compactMap { red.line($0) }
        let usesBus = linesUsed.contains(where: isBusLine)
        let usesRailOrCable = linesUsed.contains { !isBusLine($0) }
        let usesT2Multimodal = linesUsed.contains("T2") && linesUsed.count > 1
        let usesIntegratedBusLine = usedLines.contains { line in
            line.fareRuleId == integrated.id || (isBusLine(line.id) && !bus.appliesToModes.contains(line.mode))
        }
        let triggersIntegrated =
            usesIntegratedBusLine
            || (usesBus && usesRailOrCable)
            || usesT2Multimodal
            || (usesRailOrCable && (busCorridorUsed || integratedTurnstileTransfers > 0))
        if triggersIntegrated {
            return FareEvaluation(
                fareDOP: integrated.amountDOP, fareRuleAppliedId: integrated.id, requires90MinTimer: true,
                fareExplanationEs: "Aplica \(integrated.nameEs) (RD$\(integrated.amountDOP).00) válida por \(integrated.transferWindowMinutes) minutos al combinar Metro, Teleférico, OMSA o Corredores SIT con tu tarjeta recargable.",
                fareExplanationEn: "Applies \(integrated.nameEn) (RD$\(integrated.amountDOP).00) valid for \(integrated.transferWindowMinutes) minutes when combining Metro, Cable Car, OMSA, or SIT Corridors with your reloadable card.")
        }
        if usesBus {
            return FareEvaluation(
                fareDOP: bus.amountDOP, fareRuleAppliedId: bus.id, requires90MinTimer: false,
                fareExplanationEs: "Aplica \(bus.nameEs) (RD$\(bus.amountDOP).00). La tarifa integrada de RD$\(integrated.amountDOP).00 aplica en Corredores SIT, EBus Cultural, Corredor 27 de Febrero y al combinar autobús con Metro o Teleférico.",
                fareExplanationEn: "Applies \(bus.nameEn) (RD$\(bus.amountDOP).00). The RD$\(integrated.amountDOP).00 integrated fare applies on SIT Corridors, the Cultural EBus, the 27 de Febrero Corridor, and when combining bus with Metro or Cable Car.")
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
        let originRaw = red.station(originId)
        let destRaw = red.station(destinationId)
        let allowBusNodes = options.includeBusCorridor
            || (originRaw.map { isBusLine($0.lineId) } ?? false)
            || (destRaw.map { isBusLine($0.lineId) } ?? false)

        // Estaciones habilitadas, en el orden del JSON (el mismo que Object.keys en la web)
        let nodes = red.stations.filter { st in
            if !options.allowPhasedLines && st.operationalStatus != .operational { return false }
            if options.requireStepFree && !st.accessibility.stepFreeVerified { return false }
            if !allowBusNodes && isBusLine(st.lineId) { return false }
            return true
        }
        var index: [String: Int] = [:]
        for (i, st) in nodes.enumerated() { index[st.id] = i }
        guard let o = index[originId], let d = index[destinationId] else { return nil }
        let origin = nodes[o], destination = nodes[d]

        if originId == destinationId {
            return TransitRoute(
                origin: origin, destination: destination, orderedStations: [origin], segments: [],
                linesUsed: [origin.lineId], internalTransfersCount: 0, integratedTurnstileTransfersCount: 0,
                externalBusCorridorUsed: false, corridorNames: [], totalMinutes: 0,
                fareDOP: 0, fareRuleAppliedId: "NO_TRIP",
                fareExplanationEs: "Sin desplazamiento.", fareExplanationEn: "No travel.",
                requires90MinTimer: false,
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
                    let mins = lineId.hasPrefix("T") ? 4.0 : (isBusLine(lineId) ? 5.0 : 2.5)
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
        var busUsed = options.includeBusCorridor || linesUsed.contains(where: isBusLine)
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
        if corridors.isEmpty {
            for lineId in linesUsed where isBusLine(lineId) {
                if let lineName = red.line(lineId)?.nameEs, !corridors.contains(lineName) {
                    corridors.append(lineName)
                }
            }
        }

        // Un enlace de autobús entre dos estaciones ferroviarias puede incluir
        // una validación intermedia además del acceso al destino.
        let feeder = segments.contains {
            $0.transferType == .busCorridor && !isBusLine($0.from.lineId) && !isBusLine($0.to.lineId)
        }
        let partial = integratedTransfers + (feeder ? 1 : 0) > 2
        let fare = evaluateFare(linesUsed: linesUsed, integratedTurnstileTransfers: integratedTransfers,
                                busCorridorUsed: busUsed, in: red)
        return TransitRoute(
            origin: origin, destination: destination, orderedStations: ordered, segments: segments,
            linesUsed: linesUsed, internalTransfersCount: internalTransfers,
            integratedTurnstileTransfersCount: integratedTransfers, externalBusCorridorUsed: busUsed,
            corridorNames: corridors, totalMinutes: Int(dist[d].rounded(.up)),
            fareDOP: fare.fareDOP, fareRuleAppliedId: partial ? "SIT_PARTIAL" : fare.fareRuleAppliedId,
            fareExplanationEs: partial ? "El viaje puede superar las tres entradas en 90 minutos. RD$35 cubre solo la primera ventana. Confirma el total al validar." : fare.fareExplanationEs,
            fareExplanationEn: partial ? "This trip may exceed three entries in 90 minutes. RD$35 covers only the first window. Confirm the total when validating." : fare.fareExplanationEn,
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

    private static func lineDisplayName(_ lineId: String, in red: TransitNetwork) -> String {
        red.line(lineId)?.nameEs ?? "Línea \(lineId)"
    }

    /// Pasos numerados en formato claro y amable para mostrar con bolitas y negritas
    static func formatRouteStepsEs(_ route: TransitRoute, in red: TransitNetwork) -> String {
        if route.segments.isEmpty {
            return "1. **Ya te encuentras en \(route.origin.officialName)**: no necesitas abordar otra unidad."
        }
        var steps: [String] = []
        var stepNum = 1
        var legFrom: Station?
        var legTo: Station?
        var legLine = ""
        var legStops = 0
        var legMinutes = 0.0

        func flushLeg(isContinuation: Bool) {
            guard let from = legFrom, let to = legTo, legStops > 0 else { return }
            let mins = max(1, Int(legMinutes.rounded(.up)))
            let verb = isContinuation ? "Continúa" : "Aborda"
            let stopsText = "\(legStops) \(legStops == 1 ? "parada" : "paradas")"
            steps.append(
                "\(stepNum). **\(verb) en \(from.officialName) (\(lineDisplayName(legLine, in: red)))**: recorre \(stopsText) hasta **\(to.officialName)** (~\(mins) min)."
            )
            stepNum += 1
            legFrom = nil
            legTo = nil
            legLine = ""
            legStops = 0
            legMinutes = 0
        }

        var hadTransfer = false
        for seg in route.segments {
            if seg.isTransfer {
                flushLeg(isContinuation: hadTransfer)
                hadTransfer = true
                let walkMins = max(1, jsRound(seg.minutes))
                switch seg.transferType {
                case .internalFree:
                    steps.append(
                        "\(stepNum). **Transbordo interno gratuito en \(seg.from.officialName)**: camina ~\(walkMins) min hacia el andén de **\(lineDisplayName(seg.to.lineId, in: red))** sin pagar pasaje adicional."
                    )
                case .busCorridor:
                    let target = (seg.corridorName?.isEmpty == false ? seg.corridorName! : nil)
                        ?? lineDisplayName(seg.to.lineId, in: red)
                    steps.append(
                        "\(stepNum). **Conexión integrada hacia \(target)**: camina ~\(walkMins) min hasta la parada **\(seg.to.officialName)** y valida tu tarjeta dentro de la ventana de 90 minutos."
                    )
                default:
                    steps.append(
                        "\(stepNum). **Conexión integrada en \(seg.to.officialName)**: camina ~\(walkMins) min hacia **\(lineDisplayName(seg.to.lineId, in: red))** y valida en el torniquete SIT."
                    )
                }
                stepNum += 1
            } else {
                if legFrom == nil { legFrom = seg.from }
                legTo = seg.to
                legLine = seg.lineId
                legStops += 1
                legMinutes += seg.minutes
            }
        }
        flushLeg(isContinuation: hadTransfer)

        steps.append(
            "\(stepNum). **Llegada a \(route.destination.officialName)**: descenso en el sector **\(route.destination.sector)**."
        )
        return steps.joined(separator: "\n")
    }

    /// Asistente local de respaldo (sin conexión o sin cuota de Gemini)
    static func offlineAnswer(_ rawQuery: String, in red: TransitNetwork, requireStepFree: Bool = false) -> OfflineAnswer {
        let q = foldForSearch(rawQuery)

        if q.contains("alcarrizos") && (q.contains("plaza de la bandera") || q.contains("luperon")) {
            let plaza = q.range(of: "plaza de la bandera") ?? q.range(of: "luperon")
            let reverse = plaza!.lowerBound < q.range(of: "alcarrizos")!.lowerBound
            let a = "T2_LOS_ALCARRIZOS", b = "OMSA_LUP_PLAZA_BANDERA"
            if let route = self.route(from: reverse ? b : a, to: reverse ? a : b,
                                      options: RouteOptions(requireStepFree: requireStepFree, includeBusCorridor: true), in: red) {
                return OfflineAnswer(replyText:
                    "Con mucho gusto. Aquí tienes cómo llegar desde **\(route.origin.officialName)** hasta **\(route.destination.officialName)** (~\(route.totalMinutes) min · **\(route.farePrefix)RD$\(route.fareDOP).00**):\n\n" +
                    "\(formatRouteStepsEs(route, in: red))\n\n" +
                    "• **Tarifa integrada**: \(route.fareExplanationEs)\n" +
                    "• **Resumen**: \(route.orderedStations.count) paradas (\(route.linesUsed.joined(separator: " → "))).",
                    matchedRoute: route)
            }
        }

        func cleanName(_ name: String) -> String {
            foldForSearch(name)
                .replacingOccurrences(of: #"\(.*\)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Estaciones mencionadas en la consulta, preservando orden de aparición
        var matches: [(station: Station, pos: Int, clean: String)] = []
        for st in red.stations {
            let clean = cleanName(st.officialName)
            guard clean.count >= 4, let range = q.range(of: clean) else { continue }
            let pos = q.distance(from: q.startIndex, to: range.lowerBound)
            if !matches.contains(where: { $0.clean == clean }) {
                matches.append((st, pos, clean))
            }
        }

        // Alias populares dominicanos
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
            ("km 9", "L2_MARIA_MONTEZ"),
            ("kilometro 9", "L2_MARIA_MONTEZ"),
        ]
        for (alias, id) in aliases {
            guard let range = q.range(of: alias), !matches.contains(where: { $0.station.id == id }),
                  let st = red.station(id) else { continue }
            let pos = q.distance(from: q.startIndex, to: range.lowerBound)
            matches.append((st, pos, cleanName(st.officialName)))
        }
        matches = matches.enumerated()
            .sorted { ($0.element.pos, $0.offset) < ($1.element.pos, $1.offset) }
            .map(\.element)

        if matches.count >= 2 {
            let words = Set(q.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            let includeBus = !words.isDisjoint(with: ["corredor", "omsa", "sit", "integrada", "autobus", "guagua"])
            if let r = route(from: matches[0].station.id, to: matches[1].station.id,
                             options: RouteOptions(requireStepFree: requireStepFree, includeBusCorridor: includeBus), in: red) {
                return OfflineAnswer(replyText:
                    "Con mucho gusto. Aquí tienes tu ruta recomendada desde **\(r.origin.officialName)** hasta **\(r.destination.officialName)** (~\(r.totalMinutes) min · **\(r.farePrefix)RD$\(r.fareDOP).00**):\n\n" +
                    "\(formatRouteStepsEs(r, in: red))\n\n" +
                    "• **Resumen del viaje**: \(r.orderedStations.count) paradas (\(r.linesUsed.joined(separator: " → ")))\n" +
                    "• **Tarifa aplicada**: **\(r.farePrefix)RD$\(r.fareDOP).00** — \(r.fareExplanationEs)",
                    matchedRoute: r)
            }
            if requireStepFree {
                return OfflineAnswer(replyText: "No encuentro una ruta sin escalones verificada entre esas estaciones.", matchedRoute: nil)
            }
        }

        if ["tarifa", "precio", "cuanto cuesta", "35", "20", "90 minuto"].contains(where: q.contains) {
            let f = red.fareRules
            return OfflineAnswer(replyText:
                "Con gusto te detallo las tarifas vigentes del sistema integrado de transporte (datos verificados al \(red.lastVerifiedDate)):\n\n" +
                "1. **Viaje sencillo en Metro y Teleférico (RD$\(f.metroSingle.amountDOP).00)**: válido por trayecto, con transbordos internos gratuitos sin salir de torniquetes (L1↔L2 en Juan Pablo Duarte y L2↔T1 en Eduardo Brito/Gualey).\n" +
                "2. **Viaje sencillo en autobús OMSA estándar (RD$\(f.busSingle.amountDOP).00)**: aplica cuando tu recorrido usa corredores estándar de OMSA sin combinar con Metro ni Teleférico.\n" +
                "3. **Tarifa Integrada SIT (RD$\(f.integratedSit.amountDOP).00 en \(f.integratedSit.transferWindowMinutes) minutos)**: aplica en Corredores SIT, OMSA EBus Cultural, OMSA 27 de Febrero y hasta tres validaciones consecutivas con la misma tarjeta recargable al combinar autobús con Metro o Teleférico (o Teleférico L2 con el Metro).\n" +
                "4. **Tarjeta bancaria sin contacto**: puedes pagar directamente en torniquetes habilitados del Metro con tarjeta Visa o Mastercard contactless (RD$\(f.metroSingle.amountDOP).00 en trayectos ferroviarios).\n\n" +
                "*Recordatorio*: \(f.uiClarificationBannerEs)",
                matchedRoute: nil)
        }

        if q.contains("horario") || q.contains("hora") || q.contains("abierto") {
            return OfflineAnswer(replyText:
                "Con gusto te comparto los horarios habituales de operación en Santo Domingo:\n\n" +
                "1. **Metro de Santo Domingo (L1, L2 y L2C)**: lunes a viernes de 6:00 AM a 10:30 PM; sábados, domingos y feriados sujetos a cierre general a las 10:00 PM.\n" +
                "2. **Teleférico de Santo Domingo (T1 y T2)**: lunes a viernes de 6:00 AM a 10:30 PM; sábados de 6:00 AM a 9:00 PM; domingos de 8:00 AM a 9:00 PM (sujeto a mantenimiento preventivo).\n" +
                "3. **Corredores de Autobuses SIT**: operación habitual de 5:30 AM a 10:30 PM u 11:00 PM según el corredor (desde las 5:00 AM en Charles de Gaulle).\n" +
                "4. **Corredores OMSA y EBus Cultural**: rutas troncales OMSA de 5:30 AM a 10:00 PM; **EBus Cultural** en Zona Colonial de 7:00 AM a 9:00 PM (domingos desde las 8:00 AM).\n\n" +
                "Para avisos especiales o días feriados, consulta siempre las fuentes oficiales en [opret.gob.do](https://www.opret.gob.do), [fitram.gob.do](https://fitram.gob.do) y [omsa.gob.do](https://omsa.gob.do).",
                matchedRoute: nil)
        }

        return OfflineAnswer(replyText:
            "¡Hola! Con mucho gusto te ayudo a planificar tu traslado por Santo Domingo. Puedo orientarte con **rutas, tarifas y horarios** del **Metro, Teleférico, Corredores SIT y OMSA** usando nuestra guía local verificada.\n\n" +
            "Por ejemplo, puedes preguntarme:\n" +
            "1. **Rutas multimodales**: *\"¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?\"*\n" +
            "2. **Autobuses SIT y OMSA**: *\"¿Cómo voy de BlueMall a la Zona Colonial?\"*\n" +
            "3. **Tarifas y transbordos**: *\"¿Cómo funciona la tarifa integrada de RD$35 en 90 minutos?\"*\n" +
            "4. **Horarios de servicio**: *\"¿A qué hora abren y cierran las líneas y corredores?\"*",
            matchedRoute: nil)
    }
}
