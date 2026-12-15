import SwiftUI

/// En la ficha de estación: si la línea está abierta, cada cuánto pasa y los próximos pasos
/// estimados en cada dirección, el último tren publicado y la fuente. Se recalcula cada 5 s.
struct StationLiveCard: View {
    let station: Station
    @EnvironmentObject private var app: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let now = app.now(ctx.date)
            if let line = app.service.line(station.lineId) {
                let holidays = app.service.holidays ?? []
                let state = LiveService.status(of: line, at: now, holidays: holidays)
                // Cerrada, solo si aún quedan pasos: antes de abrir (primer tren) o los últimos trenes publicados
                let passes = LiveService.passes(at: station, line: line, red: app.red, now: now, holidays: holidays)
                    .filter { state.isOpen || !$0.times.isEmpty }
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        LiveDot(open: state.isOpen)
                        Text(state.headline(app.lang)).font(.headline)
                        Spacer(minLength: 0)
                        if let h = state.headway { DataStatusTag(status: h.status) }
                    }
                    .accessibilityElement(children: .combine)
                    if state.isOpen && line.continuous {
                        Text(app.t("Cabinas continuas: la espera suele ser de menos de un minuto (estimado).",
                                   "Continuous cabins: the wait is usually under a minute (estimated)."))
                            .font(.subheadline)
                    }
                    ForEach(passes, id: \.towards.id) { p in
                        PassesRow(passes: p, nowSeconds: DayClock.seconds(now), isBus: station.isBus)
                    }
                    let day = ServiceDay(now, holidays: holidays)
                    let lastTrains = line.lastTrains.filter { $0.stationId == station.id && $0.days.contains(day) }
                    ForEach(lastTrains, id: \.self) { lt in
                        HStack(spacing: Space.xs) {
                            Image(systemName: "moon.stars.fill").foregroundStyle(.indigo)
                            Text(app.t("Último hacia \(name(lt.towardsStationId)): \(Clock.display(lt.time))",
                                       "Last towards \(name(lt.towardsStationId)): \(Clock.display(lt.time))"))
                                .font(.footnote.weight(.semibold))
                            Spacer(minLength: 0)
                            DataStatusTag(status: lt.status)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text(footnote(state: state, line: line))
                        .font(.caption).foregroundStyle(Brand.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Space.m)
                .surface()
                .animation(Motion.smooth, value: state)
            }
        }
    }

    private func name(_ id: String) -> String { app.red.station(id)?.officialName ?? id }

    private func footnote(state: LineNow, line: LineService) -> String {
        var parts = [station.isBus
            ? app.t("Pasos estimados con el intervalo de la franja; no es un horario oficial ni la posición del vehículo.",
                    "Times estimated from the interval for this time band; not an official timetable or vehicle position.")
            : app.t("Pasos estimados con el intervalo de la franja; no es un horario oficial ni la posición del tren.",
                    "Times estimated from the interval for this time band; not an official timetable or train position.")]
        if let note = state.headway?.note(app.lang) { parts.append(note) }
        if let src = app.service.source(line.hoursSource) {
            parts.append(app.t("Horario: \(src.title).", "Hours: \(src.title)."))
        }
        return parts.joined(separator: " ")
    }
}

/// "Hacia Centro de los Héroes · en 2 min · ~10:14 · ~10:17"
private struct PassesRow: View {
    let passes: EstimatedPasses
    let nowSeconds: Int
    var isBus = false
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(app.t("Hacia \(passes.towards.officialName)", "Towards \(passes.towards.officialName)"),
                  systemImage: "arrow.right.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.color(forLine: passes.towards.lineId))
            if let first = passes.times.first {
                let mins = max(0, Int((Double(first - nowSeconds) / 60).rounded(.up)))
                HStack(spacing: Space.s) {
                    Text(mins == 0 ? app.t("llegando", "arriving") : app.t("en ~\(mins) min", "in ~\(mins) min"))
                        .font(.title3.weight(.bold)).monospacedDigit()
                        .contentTransition(.numericText())
                    ForEach(passes.times.dropFirst(), id: \.self) { t in
                        Text("~" + Clock.display(DayClock.hhmm(minutes: t / 60)))
                            .font(.footnote).monospacedDigit().foregroundStyle(Brand.subtle)
                    }
                }
            } else {
                Text(isBus
                     ? app.t("Sin más autobuses hoy en esta dirección", "No more buses today this way")
                     : app.t("Sin más trenes hoy en esta dirección", "No more trains today this way"))
                    .font(.footnote).foregroundStyle(Brand.subtle)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Piloto de pago bancario sin contacto en esta estación
struct ContactlessCard: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        let c = app.service.contactless
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                ContactlessBadge()
                Spacer(minLength: 0)
                DataStatusTag(status: c.status)
            }
            Text(app.t("Visa o Mastercard sin contacto, Apple Pay o Google Pay en el carril de tarifa integrada.",
                       "Contactless Visa or Mastercard, Apple Pay or Google Pay at the integrated-fare lane."))
                .font(.subheadline)
            Text(app.t(c.noteEs, c.noteEn) + " " + app.t("Desde \(DataFreshness.display(c.since, lang: .es)).",
                                                       "Since \(DataFreshness.display(c.since, lang: .en))."))
                .font(.caption).foregroundStyle(Brand.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(tint: Color(hex: "#0F5C8C"))
        .accessibilityElement(children: .combine)
    }
}
