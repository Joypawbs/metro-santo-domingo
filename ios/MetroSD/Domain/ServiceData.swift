import Foundation

// Datos de servicio actualizables sin publicar la app: horarios por línea, intervalos por franja,
// tarifas, estaciones con pago bancario sin contacto y avisos. Viajan en Resources/servicio.json
// (copia empaquetada) y la app busca una versión más nueva en el repositorio (ServiceSync).
// No hay posiciones en vivo: todo lo que se calcula aquí es una estimación a partir del horario.

/// Qué tan firme es un dato: publicado por la entidad, dicho por la entidad en prensa, o estimado
enum DataStatus: String, Codable, Hashable, Sendable {
    case official = "OFFICIAL"
    case press = "PRESS"
    case estimated = "ESTIMATED"

    var isVerified: Bool { self != .estimated }
}

/// Tipo de día del horario (los feriados usan el horario de fin de semana en el Metro)
enum ServiceDay: String, Codable, Hashable, Sendable, CaseIterable {
    case weekday, saturday, sunday

    init(_ date: Date) {
        let d = SDTimeParts(date).dayOfWeek
        self = d == 0 ? .sunday : (d == 6 ? .saturday : .weekday)
    }

    /// Los días feriados oficiales usan el horario de domingo/feriado
    init(_ date: Date, holidays: [String]) {
        if !holidays.isEmpty, holidays.contains(DayClock.isoDate(date)) {
            self = .sunday
        } else {
            self.init(date)
        }
    }
}

struct ServiceHours: Codable, Hashable, Sendable {
    let days: [ServiceDay]
    let open: String
    let close: String

    var openMinute: Int { DayClock.minutes(open) }
    var closeMinute: Int { DayClock.minutes(close) }
}

struct HeadwayBand: Codable, Hashable, Sendable {
    let days: [ServiceDay]
    let from: String
    let to: String
    let seconds: Int
    let status: DataStatus
    let source: String
    var noteEs: String? = nil
    var noteEn: String? = nil

    func note(_ lang: Lang) -> String? { lang == .es ? noteEs : noteEn }
}

struct LastTrain: Codable, Hashable, Sendable {
    let stationId: String
    let towardsStationId: String
    let days: [ServiceDay]
    let time: String
    let status: DataStatus
    let source: String
    var noteEs: String? = nil
    var noteEn: String? = nil
}

struct LineService: Codable, Hashable, Sendable, Identifiable {
    let lineId: String
    let hours: [ServiceHours]
    let hoursStatus: DataStatus
    let hoursSource: String
    /// Teleférico: cabinas que no paran de llegar (no hay "próximo tren")
    let continuous: Bool
    let headways: [HeadwayBand]
    let endToEndMinutes: Int
    let endToEndStatus: DataStatus
    let lastTrains: [LastTrain]
    var noteEs: String? = nil
    var noteEn: String? = nil

    var id: String { lineId }

    func hours(on day: ServiceDay) -> ServiceHours? { hours.first { $0.days.contains(day) } }
}

struct FareTable: Codable, Hashable, Sendable {
    let metroSingleDOP: Int
    let integratedCapDOP: Int
    let integratedWindowMinutes: Int
    let integratedMaxEntries: Int
    let cardDOP: Int
    let multi10DOP: Int
    let multi20DOP: Int
    let cartonSingleDOP: Int
    let cartonRoundTripDOP: Int
    let carton24hDOP: Int
    let status: DataStatus
    let sources: [String]
    let noteEs: String
    let noteEn: String
}

struct ContactlessInfo: Codable, Hashable, Sendable {
    let stationIds: [String]
    let status: DataStatus
    let since: String
    let sources: [String]
    let noteEs: String
    let noteEn: String
}

/// Aviso de servicio publicado en servicio.json (cierres, mantenimientos, cambios de horario)
struct RemoteNotice: Codable, Hashable, Sendable, Identifiable {
    enum Severity: String, Codable, Sendable { case info, warning, closure }
    let id: String
    let severity: Severity
    /// Vacío = toda la red
    let lineIds: [String]
    var stationIds: [String]? = nil
    let titleEs: String
    let titleEn: String
    let bodyEs: String
    let bodyEn: String
    /// ISO 8601 con zona (2026-12-12T06:00:00-04:00); sin fecha = desde ya / sin fin
    var startsAt: String? = nil
    var endsAt: String? = nil
    var sourceUrl: String? = nil

    func isActive(at date: Date) -> Bool {
        if let s = startsAt.flatMap(Self.parse), date < s { return false }
        if let e = endsAt.flatMap(Self.parse), date >= e { return false }
        return true
    }

    func applies(to lines: [String], stationId: String? = nil) -> Bool {
        let lineMatches = lineIds.isEmpty || lines.isEmpty || lineIds.contains { lines.contains($0) }
        guard lineMatches else { return false }
        if let sids = stationIds, !sids.isEmpty, let stationId {
            return sids.contains(stationId)
        }
        return true
    }

    private static func parse(_ s: String) -> Date? { ISO8601DateFormatter().date(from: s) }
}

struct DataSource: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let title: String
    let url: String
    let date: String
    let official: Bool
}

struct ServiceData: Codable, Hashable, Sendable {
    let schema: Int
    let version: String
    let verifiedAt: String
    let staleAfterDays: Int
    let lines: [LineService]
    let fares: FareTable
    let contactless: ContactlessInfo
    let notices: [RemoteNotice]
    var holidays: [String]? = nil
    let sources: [DataSource]

    /// La versión de servicio.json que esta app sabe leer
    static let supportedSchema = 1

    func line(_ id: String) -> LineService? { lines.first { $0.lineId == id } }
    func source(_ id: String) -> DataSource? { sources.first { $0.id == id } }
    func acceptsContactless(_ stationId: String) -> Bool { contactless.stationIds.contains(stationId) }
    func isHoliday(_ date: Date) -> Bool { (holidays ?? []).contains(DayClock.isoDate(date)) }

    /// true si esta versión es más nueva que la otra ("2026.12.11-2" > "2026.12.11-1")
    func isNewer(than other: ServiceData) -> Bool {
        version.compare(other.version, options: .numeric) == .orderedDescending
    }

    /// Se puede usar con esta red: esquema conocido y líneas que existen
    func isUsable(with red: TransitNetwork) -> Bool {
        schema <= Self.supportedSchema && !lines.isEmpty
            && lines.allSatisfy { red.line($0.lineId) != nil }
            && fares.metroSingleDOP > 0 && fares.integratedCapDOP >= fares.metroSingleDOP
    }

    static func decode(_ data: Data) -> ServiceData? { try? JSONDecoder().decode(ServiceData.self, from: data) }

    /// La copia empaquetada en la app (Resources/servicio.json)
    static let bundled: ServiceData = {
        guard let url = Bundle.main.url(forResource: "servicio", withExtension: "json"),
              let data = try? Data(contentsOf: url), let s = decode(data)
        else { fatalError("Falta servicio.json o no se pudo leer") }
        return s
    }()
}

// MARK: - Hora del día en Santo Domingo

enum DayClock {
    /// "06:30" → 390
    static func minutes(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return 0 }
        return h * 60 + m
    }

    /// Segundos desde la medianoche en Santo Domingo
    static func seconds(_ date: Date) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = SDTimeParts.timeZone
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        return ((c.hour ?? 0) % 24) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
    }

    /// "2026-12-14" en hora de Santo Domingo
    static func isoDate(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = SDTimeParts.timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 1, c.day ?? 1)
    }

    /// 400 → "06:40" (pasa de las 24 h si hace falta: 1450 → "00:10")
    static func hhmm(minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

// MARK: - Estado de una línea ahora

struct LineNow: Hashable, Sendable {
    let lineId: String
    let isOpen: Bool
    /// Abierta: minutos hasta que cierran los accesos
    let minutesToClose: Int?
    /// Cerrada: minutos hasta que abre y a qué hora ("06:00")
    let minutesToOpen: Int?
    var opensAt: String? = nil
    /// Horario de hoy (nil si hoy no opera)
    let today: ServiceHours?
    /// Franja de intervalo de este momento (solo si está abierta)
    let headway: HeadwayBand?
    let continuous: Bool
    var isHoliday: Bool = false

    /// Espera máxima estimada en minutos (redondeada hacia arriba); nil si cerrada o continua
    var maxWaitMinutes: Int? {
        guard isOpen, !continuous, let h = headway else { return nil }
        return Int((Double(h.seconds) / 60).rounded(.up))
    }
}

/// Una dirección de la línea en una estación y sus próximos pasos estimados
struct EstimatedPasses: Hashable, Sendable {
    let towards: Station
    /// Segundos desde la medianoche de hoy (hora de Santo Domingo)
    let times: [Int]
    /// Último tren publicado para esta estación y dirección, si existe
    let lastTrain: LastTrain?
}

enum LiveService {
    static func status(of line: LineService, at date: Date, holidays: [String] = []) -> LineNow {
        let holiday = !holidays.isEmpty && holidays.contains(DayClock.isoDate(date))
        let day = ServiceDay(date, holidays: holidays)
        let nowMin = DayClock.seconds(date) / 60
        let today = line.hours(on: day)
        if let t = today, nowMin >= t.openMinute, nowMin < t.closeMinute {
            return LineNow(lineId: line.lineId, isOpen: true, minutesToClose: t.closeMinute - nowMin, minutesToOpen: nil,
                           today: t, headway: headway(of: line, day: day, minute: nowMin), continuous: line.continuous,
                           isHoliday: holiday)
        }
        var toOpen: Int?
        var opensAt: String?
        if let t = today, nowMin < t.openMinute {
            toOpen = t.openMinute - nowMin
            opensAt = t.open
        } else {
            // El próximo día que opere (normalmente mañana)
            for offset in 1...7 {
                let d = ServiceDay(date.addingTimeInterval(Double(offset) * 86_400), holidays: holidays)
                if let h = line.hours(on: d) { toOpen = (offset - 1) * 1440 + (1440 - nowMin) + h.openMinute; opensAt = h.open; break }
            }
        }
        return LineNow(lineId: line.lineId, isOpen: false, minutesToClose: nil, minutesToOpen: toOpen, opensAt: opensAt,
                       today: today, headway: nil, continuous: line.continuous, isHoliday: holiday)
    }

    static func headway(of line: LineService, day: ServiceDay, minute: Int) -> HeadwayBand? {
        line.headways.first { $0.days.contains(day) && minute >= DayClock.minutes($0.from) && minute < DayClock.minutes($0.to) }
            ?? line.headways.last { $0.days.contains(day) }
    }

    /// Próximos pasos estimados por una estación en cada dirección: salidas desde la cabecera cada
    /// intervalo desde la apertura, más el tiempo de recorrido proporcional. No es un horario oficial.
    static func passes(at station: Station, line: LineService, red: TransitNetwork, now date: Date,
                       holidays: [String] = [], count: Int = 3) -> [EstimatedPasses] {
        guard !line.continuous else { return [] }
        let stations = red.stations.filter { $0.lineId == line.lineId }.sorted { $0.order < $1.order }
        guard stations.count > 1, let index = stations.firstIndex(where: { $0.id == station.id }),
              let first = stations.first, let last = stations.last else { return [] }
        let day = ServiceDay(date, holidays: holidays)
        guard let hours = line.hours(on: day) else { return [] }
        let now = DayClock.seconds(date)
        let hop = Double(line.endToEndMinutes * 60) / Double(stations.count - 1)
        let directions: [(Station, Int)] = [(last, Int(Double(index) * hop)),
                                            (first, Int(Double(stations.count - 1 - index) * hop))]
        return directions.compactMap { (pair: (Station, Int)) -> EstimatedPasses? in
            let (towards, offset) = pair
            if towards.id == station.id { return nil }
            let lastTrain = line.lastTrains.first { $0.stationId == station.id && $0.towardsStationId == towards.id && $0.days.contains(day) }
            let limit = lastTrain.map { DayClock.minutes($0.time) * 60 } ?? hours.closeMinute * 60 + offset
            var times: [Int] = []
            var t = max(now, hours.openMinute * 60 + offset)
            while times.count < count {
                let band = headway(of: line, day: day, minute: max(0, t - offset) / 60)
                let step = max(60, band?.seconds ?? 600)
                let base = hours.openMinute * 60 + offset
                let k = Int((Double(t - base) / Double(step)).rounded(.up))
                let next = base + max(0, k) * step
                guard next <= limit else { break }
                times.append(next)
                t = next + 1
            }
            return EstimatedPasses(towards: towards, times: times, lastTrain: lastTrain)
        }
    }

    /// Avisos de servicio vigentes para estas líneas (vacío = toda la red)
    static func activeNotices(_ data: ServiceData, lines: [String] = [], stationId: String? = nil, at date: Date) -> [RemoteNotice] {
        data.notices.filter { $0.isActive(at: date) && $0.applies(to: lines, stationId: stationId) }
    }
}

// MARK: - Antigüedad de los datos

enum DataFreshness {
    /// Días desde la fecha "yyyy-MM-dd" (hora de Santo Domingo); nil si no se puede leer
    static func days(since iso: String, now: Date) -> Int? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = SDTimeParts.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(iso.prefix(10))) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = SDTimeParts.timeZone
        return cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day
    }

    static func isStale(_ iso: String, now: Date, after limit: Int) -> Bool {
        (days(since: iso, now: now) ?? Int.max) > limit
    }

    /// "11 dic 2026" / "Dec 11, 2026"
    static func display(_ iso: String, lang: Lang) -> String {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return iso }
        let es = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        let en = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let (year, month, day) = (parts[0], parts[1] - 1, parts[2])
        return lang == .es ? "\(day) \(es[month]) \(year)" : "\(en[month]) \(day), \(year)"
    }
}

// MARK: - Desglose de la tarifa de un viaje

struct FareItem: Hashable, Sendable {
    let labelEs: String
    let labelEn: String
    let amountDOP: Int
    func label(_ lang: Lang) -> String { lang.pick(labelEs, labelEn) }
}

struct FareBreakdown: Hashable, Sendable {
    var partial: Bool = false
    let items: [FareItem]
    let totalDOP: Int
    let integrated: Bool
    /// Costo por viaje con los planes del Metro (no aplican si el viaje integra)
    let multi10PerTripDOP: Double?
    let multi20PerTripDOP: Double?
}

enum FareCalculator {
    /// El total siempre es el del motor (route.fareDOP); aquí solo se explica cómo se cobra
    static func breakdown(for route: TransitRoute, fares: FareTable, red: TransitNetwork = .bundled) -> FareBreakdown {
        if route.segments.isEmpty || route.partialFare || route.integratedTurnstileTransfersCount >= fares.integratedMaxEntries {
            return FareBreakdown(partial: !route.segments.isEmpty, items: [FareItem(labelEs: route.fareExplanationEs, labelEn: route.fareExplanationEn,
                                                 amountDOP: route.fareDOP)],
                                 totalDOP: route.fareDOP, integrated: route.requires90MinTimer,
                                 multi10PerTripDOP: nil, multi20PerTripDOP: nil)
        }
        let integrated = route.requires90MinTimer
        let isBusOnly = !route.linesUsed.isEmpty && route.linesUsed.allSatisfy(TransitEngine.isBusLine)
        guard integrated else {
            if isBusOnly {
                return FareBreakdown(
                    items: [FareItem(labelEs: "Viaje sencillo en autobús OMSA", labelEn: "Single OMSA bus ride", amountDOP: route.fareDOP)],
                    totalDOP: route.fareDOP, integrated: false,
                    multi10PerTripDOP: nil, multi20PerTripDOP: nil)
            }
            return FareBreakdown(
                items: [FareItem(labelEs: "Viaje en Metro / Teleférico", labelEn: "Metro / Cable Car ride", amountDOP: route.fareDOP)],
                totalDOP: route.fareDOP, integrated: false,
                multi10PerTripDOP: Double(fares.multi10DOP) / 10, multi20PerTripDOP: Double(fares.multi20DOP) / 20)
        }
        if isBusOnly && route.segments.allSatisfy({ !$0.isTransfer }) {
            return FareBreakdown(
                items: [FareItem(labelEs: "Tarifa integrada del corredor", labelEn: "Integrated corridor fare", amountDOP: route.fareDOP)],
                totalDOP: route.fareDOP, integrated: true,
                multi10PerTripDOP: nil, multi20PerTripDOP: nil)
        }
        // Los corredores alternativos del mismo punto no son viajes realizados.
        let entries = max(2, 1 + route.integratedTurnstileTransfersCount)
        let first = TransitEngine.evaluateFare(linesUsed: [route.origin.lineId],
                                               integratedTurnstileTransfers: 0, busCorridorUsed: false, in: red)
        var items: [FareItem] = []
        var charged = 0
        for i in 0..<entries {
            let amount = i == 0 ? min(first.fareDOP, route.fareDOP) : max(0, route.fareDOP - charged)
            charged += amount
            items.append(i == 0
                ? FareItem(labelEs: "Primera entrada", labelEn: "First entry", amountDOP: amount)
                : FareItem(labelEs: i == 1 ? "Segunda entrada (completa el tope)" : "Tercera entrada",
                           labelEn: i == 1 ? "Second entry (completes the cap)" : "Third entry", amountDOP: amount))
        }
        if charged != route.fareDOP {
            items = [FareItem(labelEs: "Tarifa integrada", labelEn: "Integrated fare", amountDOP: route.fareDOP)]
        }
        return FareBreakdown(items: items, totalDOP: route.fareDOP, integrated: true,
                             multi10PerTripDOP: nil, multi20PerTripDOP: nil)
    }
}
