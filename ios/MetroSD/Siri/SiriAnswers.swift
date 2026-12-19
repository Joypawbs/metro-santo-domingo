import Foundation

/// Respuestas de Siri y Atajos: frases cortas para leer en voz alta (sin markdown, sin "RD$",
/// sin códigos de línea ni símbolos) calculadas solo con los datos del teléfono, sin conexión.
enum SiriAnswers {
    /// Idioma de la respuesta: el del teléfono entre los que tiene la app (Siri habla en ese idioma)
    static var deviceLang: Lang {
        (Bundle.main.preferredLocalizations.first ?? "es").hasPrefix("en") ? .en : .es
    }

    // MARK: Texto para la voz

    /// Quita lo que la voz lee mal: paréntesis, flechas, barras y códigos sueltos
    static func speakable(_ s: String) -> String {
        var clean = s.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: " ↔ ", with: " – ")
            .replacingOccurrences(of: " → ", with: " – ")
            .replacingOccurrences(of: " / ", with: ", ")
            .replacingOccurrences(of: " · ", with: ", ")
            .replacingOccurrences(of: "_", with: " ")
        clean = clean
            .replacingOccurrences(of: #"\bL2C\b"#, with: "Línea 2C", options: .regularExpression)
            .replacingOccurrences(of: #"\bL([12])\b"#, with: "Línea $1", options: .regularExpression)
            .replacingOccurrences(of: #"\bT([123])\b"#, with: "Línea $1", options: .regularExpression)
        return clean.trimmingCharacters(in: .whitespaces)
    }

    /// "Gualey (T1)" → "Gualey"
    static func spokenName(_ st: Station) -> String { speakable(st.officialName) }

    /// "la Línea 1 del Metro", "el Teleférico Línea 2", "el Corredor Winston Churchill", "el EBus Cultural de la OMSA"
    static func spokenLine(_ lineId: String, in red: TransitNetwork, lang: Lang) -> String {
        if let line = red.line(lineId) {
            switch line.mode {
            case .corredorSit:
                let clean = speakable(lang.pick(line.nameEs, line.nameEn))
                return lang.pick("el \(clean)", "the \(clean)")
            case .omsa:
                if lineId == "OMSA_EBUS" {
                    return lang.pick("el EBus Cultural de la OMSA", "the OMSA Cultural EBus")
                }
                let raw = speakable(lang.pick(line.nameEs, line.nameEn))
                let trimmed = raw
                    .replacingOccurrences(of: "OMSA Corredor ", with: "")
                    .replacingOccurrences(of: "OMSA ", with: "")
                    .replacingOccurrences(of: " Corridor", with: "")
                return lang.pick("el corredor OMSA \(trimmed)", "the OMSA \(trimmed) corridor")
            case .teleferico, .metro:
                break
            }
        }
        let number = lineId.dropFirst()
        let cable = red.line(lineId).map { $0.mode == .teleferico } ?? lineId.hasPrefix("T")
        return cable ? lang.pick("el Teleférico Línea \(number)", "Cable Car Line \(number)")
                     : lang.pick("la Línea \(number) del Metro", "Metro Line \(number)")
    }

    /// "3 horas y 5 minutos", "1 hour and 1 minute"
    static func spokenDuration(minutes total: Int, lang: Lang) -> String {
        let h = max(0, total) / 60, m = max(0, total) % 60
        func unit(_ n: Int, _ es: String, _ en: String) -> String {
            "\(n) " + (n == 1 ? lang.pick(es, en) : lang.pick(es + "s", en + "s"))
        }
        let hours = unit(h, "hora", "hour"), mins = unit(m, "minuto", "minute")
        if h == 0 { return mins }
        if m == 0 { return hours }
        return hours + lang.pick(" y ", " and ") + mins
    }

    /// "a las 3:15 PM", pero "a la 1:15 PM"
    private static func atTime(_ clock: String, lang: Lang) -> String {
        lang == .en ? "at \(clock)" : (clock.hasPrefix("1:") ? "a la \(clock)" : "a las \(clock)")
    }

    /// "Te queda 1 hora", "Te quedan 10 minutos"
    private static func youHaveLeft(_ left: String) -> String {
        left.hasPrefix("1 ") || left.hasPrefix("menos") ? "Te queda \(left)" : "Te quedan \(left)"
    }

    private static func capitalizedFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private static func pesos(_ amount: Int) -> String { "\(amount) pesos" }

    // MARK: Ventana SIT

    static func window(startedAt: Date?, now: Date = .now, windowMinutes: Int, lang: Lang) -> String {
        let s = TransitEngine.transferWindow(startedAt: startedAt, now: now, windowMinutes: windowMinutes)
        if s.urgency == .expired {
            return lang.pick(
                "Tu ventana SIT de \(windowMinutes) minutos ya venció. El próximo viaje se cobra como un pasaje nuevo.",
                "Your \(windowMinutes)-minute SIT window has expired. Your next trip will be charged as a new fare.")
        }
        guard s.isActive else {
            return lang.pick(
                "No tienes una ventana SIT activa. Empieza cuando pagas la tarifa integrada en un torniquete del SIT y dura \(windowMinutes) minutos.",
                "You don't have an active SIT window. It starts when you pay the integrated fare at a SIT turnstile and lasts \(windowMinutes) minutes.")
        }
        let minutes = s.remainingSeconds / 60
        let left = minutes == 0 ? lang.pick("menos de un minuto", "less than a minute")
                                : spokenDuration(minutes: minutes, lang: lang)
        let ends = Clock.display(SDTimeParts(now.addingTimeInterval(Double(s.remainingSeconds))).formatted)
        let text = lang.pick("\(youHaveLeft(left)) de tu ventana SIT. Vence \(atTime(ends, lang: lang)).",
                             "You have \(left) left in your SIT window. It ends \(atTime(ends, lang: lang)).")
        guard s.urgency == .critical5 else { return text }
        return lang.pick("Date prisa, ", "Hurry, ") + text.prefix(1).lowercased() + text.dropFirst()
    }

    // MARK: Último tren

    /// Minutos de un texto corto del horario ("Cierra en 3h 05m", "Opens in 45m")
    static func minutes(fromCompact text: String) -> Int {
        func grab(_ pattern: String) -> Int {
            guard let r = text.range(of: pattern, options: .regularExpression) else { return 0 }
            return Int(text[r].filter(\.isNumber)) ?? 0
        }
        return grab(#"\d+h"#) * 60 + grab(#"\d+m"#)
    }

    static func lastTrain(from st: Station, now: Date = .now, in red: TransitNetwork,
                          service: ServiceData = .bundled, lang: Lang) -> String {
        let name = spokenName(st)
        let line = spokenLine(st.lineId, in: red, lang: lang)
        if st.operationalStatus == .planned {
            return lang.pick("\(name) todavía no tiene servicio.", "\(name) doesn't have service yet.")
        }
        let open: Bool
        let closing: String
        let wait: String
        let isHoliday: Bool
        if let lineSvc = service.line(st.lineId) {
            let status = LiveService.status(of: lineSvc, at: now, holidays: service.holidays ?? [])
            open = status.isOpen
            closing = Clock.display(status.today?.close ?? "22:00")
            let waitMin = open ? (status.minutesToClose ?? 0) : (status.minutesToOpen ?? 0)
            wait = spokenDuration(minutes: waitMin, lang: lang)
            isHoliday = status.isHoliday
        } else if st.isBus {
            let lt = BuiltInHours.lastTrain(.bus, at: now)
            open = lt.isOpen
            closing = Clock.display("22:00")
            let target = open ? lt.lastDeparture : (lt.opensAt ?? lt.lastDeparture)
            let waitMin = max(0, Int((target.timeIntervalSince(now) / 60).rounded()))
            wait = spokenDuration(minutes: waitMin, lang: lang)
            isHoliday = false
        } else {
            let s = Commuter.serviceStatus(now: now, lang: lang)
            let cable = st.isTeleferico
            open = cable ? s.telefericoOpen : s.metroOpen
            closing = Clock.display(cable ? s.telefericoClosingLabel : s.metroClosingLabel)
            wait = spokenDuration(minutes: minutes(fromCompact: cable ? s.telefericoRemainingText : s.metroRemainingText),
                                  lang: lang)
            isHoliday = false
        }
        var text: String
        if open {
            text = lang.pick(
                "\(capitalizedFirst(line)) cierra hoy \(atTime(closing, lang: lang)), así que la última salida desde \(name) es antes de esa hora. \(youHaveLeft(wait)).",
                "\(line) closes \(atTime(closing, lang: lang)) today, so the last departure from \(name) is before then. That's \(wait) from now.")
        } else {
            text = lang.pick("Ahora no hay servicio en \(line). Vuelve a abrir en \(wait).",
                             "\(line) isn't running right now. It opens again in \(wait).")
        }
        if isHoliday {
            text += lang.pick(" Hoy aplica horario de feriado.", " A holiday schedule applies today.")
        }
        if st.operationalStatus == .phased {
            text += lang.pick(" Ojo: esta estación está en fase de prueba y su horario puede cambiar.",
                              " Note: this station is in a testing phase and its hours may change.")
        }
        return text
    }

    // MARK: Estación de partida

    enum StartSource: Equatable {
        case chosen
        case nearby(walkingMinutes: Int)
        case planner
    }

    /// Frase que explica desde dónde se calcula cuando no se dijo el origen
    static func startIntro(_ st: Station, _ source: StartSource, lang: Lang) -> String {
        let name = spokenName(st)
        switch source {
        case .chosen:
            return ""
        case .nearby(let walk):
            return lang.pick("Tu estación más cercana es \(name), a unos \(walk) minutos a pie. ",
                             "Your nearest station is \(name), about a \(walk)-minute walk. ")
        case .planner:
            return lang.pick("Salgo desde \(name), el origen de tu planificador. ",
                             "Starting from \(name), your planner's origin. ")
        }
    }

    static func noRoute(from o: Station, to d: Station, lang: Lang) -> String {
        lang.pick("No encontré una ruta de \(spokenName(o)) a \(spokenName(d)) con los datos del teléfono.",
                  "I couldn't find a route from \(spokenName(o)) to \(spokenName(d)) with the data on this phone.")
    }

    // MARK: Ruta

    enum Leg: Equatable {
        case ride(lineId: String, from: Station, to: Station, stops: Int)
        case transfer(RouteSegment)
    }

    /// Tramos para decir en voz alta: las paradas seguidas de una línea se juntan, y el cambio
    /// gratuito al inicio o al final dentro de la misma estación (Juan Pablo Duarte L1 ↔ L2) se omite.
    static func legs(_ r: TransitRoute) -> [Leg] {
        var out: [Leg] = []
        for seg in r.segments {
            if seg.isTransfer { out.append(.transfer(seg)); continue }
            if case let .ride(line, from, _, stops)? = out.last, line == seg.lineId {
                out[out.count - 1] = .ride(lineId: line, from: from, to: seg.to, stops: stops + 1)
            } else {
                out.append(.ride(lineId: seg.lineId, from: seg.from, to: seg.to, stops: 1))
            }
        }
        func sameStationTransfer(_ leg: Leg?) -> Bool {
            guard case let .transfer(seg)? = leg else { return false }
            return seg.transferType == .internalFree && spokenName(seg.from) == spokenName(seg.to)
        }
        while sameStationTransfer(out.first) { out.removeFirst() }
        while sameStationTransfer(out.last) { out.removeLast() }
        return out
    }

    private static func terminal(of lineId: String, from: Station, to: Station, in red: TransitNetwork) -> Station? {
        let line = red.stations.filter { $0.lineId == lineId }
        return to.order > from.order ? line.max { $0.order < $1.order } : line.min { $0.order < $1.order }
    }

    private static func rideSentence(lineId: String, from: Station, to: Station, stops: Int, first: Bool,
                                     in red: TransitNetwork, lang: Lang) -> String {
        let line = spokenLine(lineId, in: red, lang: lang)
        let verb = first ? lang.pick("toma", "take") : lang.pick("Luego toma", "Then take")
        let dest = spokenName(to)
        if let end = terminal(of: lineId, from: from, to: to, in: red), end.id == to.id {
            return lang.pick("\(verb) \(line) hasta el final de la línea, en \(dest).",
                             "\(verb) \(line) to the end of the line, \(dest).")
        }
        let direction = terminal(of: lineId, from: from, to: to, in: red).map(spokenName) ?? dest
        let getOff = stops == 1
            ? lang.pick("bájate en la próxima parada, \(dest)", "get off at the next stop, \(dest)")
            : lang.pick("bájate en \(dest), \(stops) paradas después", "get off at \(dest), \(stops) stops later")
        return lang.pick("\(verb) \(line) en dirección \(direction) y \(getOff).",
                         "\(verb) \(line) toward \(direction) and \(getOff).")
    }

    /// `atOrigin`: el viaje empieza con este cambio, así que no se repite el nombre del origen
    private static func transferSentence(_ seg: RouteSegment, atOrigin: Bool, lang: Lang) -> String {
        let from = spokenName(seg.from), to = spokenName(seg.to)
        let walk = max(1, Int(seg.minutes.rounded()))
        switch seg.transferType {
        case .busCorridor:
            let corridor = speakable(seg.corridorName ?? lang.pick("corredor del SIT", "SIT corridor"))
            let ride = lang.pick("toma el \(corridor) hasta \(to), unos \(walk) minutos.",
                                 "take the \(corridor) to \(to), about \(walk) minutes.")
            return atOrigin ? ride : lang.pick("En \(from), ", "At \(from), ") + ride
        case .integratedTurnstile:
            return from == to
                ? lang.pick("En \(from), pasa por el torniquete del SIT.", "At \(from), go through the SIT turnstile.")
                : lang.pick("En \(from), pasa por el torniquete del SIT y camina unos \(walk) minutos hasta \(to).",
                            "At \(from), go through the SIT turnstile and walk about \(walk) minutes to \(to).")
        case .internalFree, nil:
            return from == to
                ? lang.pick("En \(from), cambia de línea por dentro de la estación, sin pagar otra vez.",
                            "At \(from), change lines inside the station at no extra cost.")
                : lang.pick("En \(from), camina por dentro unos \(walk) minutos hasta \(to), sin pagar otra vez.",
                            "At \(from), walk inside about \(walk) minutes to \(to) at no extra cost.")
        }
    }

    static func route(_ r: TransitRoute, in red: TransitNetwork, lang: Lang) -> String {
        let origin = spokenName(r.origin), destination = spokenName(r.destination)
        let parts = legs(r)
        guard !parts.isEmpty, origin != destination else {
            return lang.pick("Ya estás en \(destination).", "You're already at \(destination).")
        }
        var sentences: [String] = []
        for leg in parts {
            switch leg {
            case let .ride(lineId, from, to, stops):
                sentences.append(rideSentence(lineId: lineId, from: from, to: to, stops: stops,
                                              first: sentences.isEmpty, in: red, lang: lang))
            case let .transfer(seg):
                sentences.append(transferSentence(seg, atOrigin: sentences.isEmpty, lang: lang))
            }
        }
        // La primera frase sigue al encabezado ("Para ir de A a B, toma…")
        sentences[0] = sentences[0].prefix(1).lowercased() + sentences[0].dropFirst()
        var text = lang.pick("Para ir de \(origin) a \(destination), ", "To go from \(origin) to \(destination), ")
            + sentences.joined(separator: " ")
        if r.partialFare { return text + " " + r.fareExplanation(lang) }
        text += lang.pick(" En total son unos \(r.totalMinutes) minutos y el pasaje cuesta \(pesos(r.fareDOP)).",
                          " It takes about \(r.totalMinutes) minutes in total and the fare is \(pesos(r.fareDOP)).")
        if r.requires90MinTimer {
            let w = red.fareRules.integratedSit.transferWindowMinutes
            text += lang.pick(" Es la tarifa integrada: tienes \(w) minutos para transbordar.",
                              " That's the integrated fare: you have \(w) minutes to transfer.")
        }
        if r.hasPhasedOrTestingStations {
            text += lang.pick(" Ojo: parte de esta ruta está en fase de prueba.",
                              " Note: part of this route is in a testing phase.")
        }
        return text
    }

    // MARK: Tarifa

    static func fare(_ r: TransitRoute, in red: TransitNetwork, lang: Lang) -> String {
        let origin = spokenName(r.origin), destination = spokenName(r.destination)
        if r.partialFare || r.segments.isEmpty { return r.fareExplanation(lang) }
        let amount = pesos(r.fareDOP)
        if origin == destination {
            return lang.pick("Ya estás en \(destination), así que no hay viaje que pagar. Un pasaje cuesta \(amount).",
                             "You're already at \(destination), so there's no trip to pay for. A fare costs \(amount).")
        }
        var text = lang.pick("Ir de \(origin) a \(destination) cuesta \(amount).",
                             "A trip from \(origin) to \(destination) costs \(amount).")
        if r.requires90MinTimer {
            let w = red.fareRules.integratedSit.transferWindowMinutes
            text += lang.pick(" Es la tarifa integrada del SIT, válida por \(w) minutos para transbordar.",
                              " That's the SIT integrated fare, valid for \(w) minutes of transfers.")
        } else if !r.linesUsed.isEmpty && r.linesUsed.allSatisfy(TransitEngine.isBusLine) {
            text += lang.pick(" Es la tarifa sencilla del autobús.",
                              " That's the single bus fare.")
        } else {
            text += lang.pick(" Es el pasaje del Metro y el Teleférico; los cambios de línea por dentro de las estaciones son gratis.",
                              " That's the Metro and Cable Car fare; line changes inside stations are free.")
        }
        return text
    }

    // MARK: Estación o lugar dicho en voz alta

    /// Lugares populares que no son el nombre de una estación (los mismos del asistente sin conexión)
    static let placeAliases: [(alias: String, stationId: String)] = [
        ("uasd", "L1_AMIN_ABEL"),
        ("megacentro", "L2_TRINA_DE_MOYA"),
        ("villa mella", "L1_MAMA_TINGO"),
        ("la feria", "L1_CENTRO_DE_LOS_HEROES"),
        ("agora mall", "L2_PEDRO_MIR"),
        ("agora", "L2_PEDRO_MIR"),
        ("bluemall", "SIT_WC_BLUEMALL"),
        ("blue mall", "SIT_WC_BLUEMALL"),
        ("zona colonial", "OMSA_EBUS_COLON"),
        ("ciudad colonial", "OMSA_EBUS_COLON"),
        ("ciudad juan bosch", "OMSA_CJB_PARQUE"),
        ("jardin botanico", "OMSA_LIN_BOTANICO"),
        ("intec", "SIT_NC_LOS_RIOS"),
        ("downtown", "SIT_NC_DOWNTOWN"),
        ("nueva barquita", "OMSA_NB_BARQUITA"),
        ("domingo savio", "OMSA_DS_PASEO_RIO"),
        ("los tres ojos", "OMSA_27_TRES_OJOS"),
        ("plaza de la bandera", "OMSA_LUP_PLAZA_BANDERA"),
    ]

    private static let fillers = ["la estacion de ", "la estacion ", "estacion de ", "estacion ", "parada ",
                                  "the station ", "station ", "la ", "el ", "the "]

    /// Estaciones que coinciden con lo que se dijo (nombre, lugar conocido o sector), la mejor primero
    static func stations(matching raw: String, in red: TransitNetwork) -> [Station] {
        let folded = foldForSearch(raw).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !folded.isEmpty else { return [] }
        var queries = [folded]
        if let f = fillers.first(where: { folded.hasPrefix($0) && folded.count > $0.count + 2 }) {
            queries.append(String(folded.dropFirst(f.count)))
        }

        func score(_ st: Station, _ q: String) -> Int {
            let name = foldForSearch(speakable(st.officialName))
            if name == q { return 100 }
            if name.count >= 4 && q.contains(name) { return 90 }
            if placeAliases.contains(where: { $0.stationId == st.id && q.contains($0.alias) }) { return 85 }
            if q.count >= 3 && name.contains(q) { return 80 }
            let landmarks = Commuter.urbanContext(st).landmarks.map { foldForSearch(speakable($0)) }
            if landmarks.contains(where: { (q.count >= 3 && $0.contains(q)) || ($0.count >= 4 && q.contains($0)) }) {
                return 60
            }
            if q.count >= 4 && foldForSearch(st.sector).contains(q) { return 40 }
            return 0
        }

        let ranked: [(station: Station, index: Int, score: Int)] = red.stations.enumerated()
            .filter { $0.element.operationalStatus != .planned }
            .map { item in (item.element, item.offset, queries.map { score(item.element, $0) }.max() ?? 0) }
        return ranked
            .filter { $0.score > 0 }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .map { $0.station }
    }
}
