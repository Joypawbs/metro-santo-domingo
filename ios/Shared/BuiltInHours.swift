import Foundation

// Horario de servicio por modo, en hora de Santo Domingo. Lo comparten Commuter.serviceStatus (app)
// y el widget de último tren, que no lee red.json. Las pruebas de paridad con la web (golden.json)
// pasan por Commuter, así que cambiar una hora aquí se nota allí.

enum ServiceMode: String, Codable, Hashable, Sendable {
    case metro, teleferico, bus
}

enum BuiltInHours {
    static let timeZone = TimeZone(identifier: "America/Santo_Domingo") ?? TimeZone(secondsFromGMT: -4 * 3600)!

    /// Apertura y cierre en minutos desde medianoche. dayOfWeek: 0 = domingo … 6 = sábado
    static func span(_ mode: ServiceMode, dayOfWeek: Int) -> (open: Int, close: Int) {
        switch mode {
        // Metro: L-V 6:00 AM – 10:30 PM; sábado y domingo 6:00 AM – 10:00 PM
        case .metro: return (6 * 60, (1...5).contains(dayOfWeek) ? 22 * 60 + 30 : 22 * 60)
        // Teleférico: L-S 6:00 AM – 9:00 PM; domingo 8:00 AM – 9:00 PM
        case .teleferico: return (dayOfWeek == 0 ? 8 * 60 : 6 * 60, 21 * 60)
        // Corredores SIT / OMSA: 5:30 AM – 10:00 PM referencial
        case .bus: return (5 * 60 + 30, 22 * 60)
        }
    }

    /// Último tren: si hay servicio, el cierre de hoy; si no, la próxima apertura y el cierre de ese día
    struct LastTrain: Hashable, Sendable {
        let isOpen: Bool
        let lastDeparture: Date
        /// Solo cuando está cerrado
        let opensAt: Date?
    }

    static func lastTrain(_ mode: ServiceMode, at now: Date) -> LastTrain {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let today = cal.startOfDay(for: now)
        let c = cal.dateComponents([.hour, .minute, .weekday], from: now)
        let current = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let dow = (c.weekday ?? 2) - 1

        func at(_ minutes: Int, dayOffset: Int) -> Date {
            let day = cal.date(byAdding: .day, value: dayOffset, to: today) ?? today
            return cal.date(byAdding: .minute, value: minutes, to: day) ?? day
        }

        let s = span(mode, dayOfWeek: dow)
        if current >= s.open && current < s.close {
            return LastTrain(isOpen: true, lastDeparture: at(s.close, dayOffset: 0), opensAt: nil)
        }
        if current < s.open {
            return LastTrain(isOpen: false, lastDeparture: at(s.close, dayOffset: 0), opensAt: at(s.open, dayOffset: 0))
        }
        let next = span(mode, dayOfWeek: (dow + 1) % 7)
        return LastTrain(isOpen: false, lastDeparture: at(next.close, dayOffset: 1), opensAt: at(next.open, dayOffset: 1))
    }

    /// Último tren para la estación del widget usando los horarios exactos de su línea (T1, T2, L1, L2, L2C)
    /// y feriados de servicio.json si la app ya los dejó en el snapshot; si no, usa el respaldo integrado.
    static func lastTrain(for station: WidgetSnapshot.Station, at now: Date) -> LastTrain {
        guard let schedule = station.schedule, !schedule.isEmpty else {
            return lastTrain(station.mode, at: now)
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let today = cal.startOfDay(for: now)
        let c = cal.dateComponents([.hour, .minute], from: now)
        let current = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let holidays = Set(station.holidays ?? [])

        func parseMin(_ hhmm: String) -> Int {
            let parts = hhmm.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return 0 }
            return h * 60 + m
        }

        func at(_ minutes: Int, dayOffset: Int) -> Date {
            let day = cal.date(byAdding: .day, value: dayOffset, to: today) ?? today
            return cal.date(byAdding: .minute, value: minutes, to: day) ?? day
        }

        func span(dayOffset: Int) -> (open: Int, close: Int)? {
            let day = cal.date(byAdding: .day, value: dayOffset, to: today) ?? today
            let comps = cal.dateComponents([.year, .month, .day, .weekday], from: day)
            let iso = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 1, comps.day ?? 1)
            let key: String
            if holidays.contains(iso) {
                key = "sunday"
            } else {
                let dow = (comps.weekday ?? 2) - 1
                key = dow == 0 ? "sunday" : (dow == 6 ? "saturday" : "weekday")
            }
            guard let item = schedule.first(where: { $0.days.contains(key) }) else { return nil }
            return (parseMin(item.open), parseMin(item.close))
        }

        if let s = span(dayOffset: 0) {
            if current >= s.open && current < s.close {
                return LastTrain(isOpen: true, lastDeparture: at(s.close, dayOffset: 0), opensAt: nil)
            }
            if current < s.open {
                return LastTrain(isOpen: false, lastDeparture: at(s.close, dayOffset: 0), opensAt: at(s.open, dayOffset: 0))
            }
        }
        for offset in 1...7 {
            if let s = span(dayOffset: offset) {
                return LastTrain(isOpen: false, lastDeparture: at(s.close, dayOffset: offset), opensAt: at(s.open, dayOffset: offset))
            }
        }
        return lastTrain(station.mode, at: now)
    }

    /// "10:30 PM" en hora de Santo Domingo, el mismo formato de los cierres oficiales
    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}
