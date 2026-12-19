import AppIntents
import SwiftUI
import WidgetKit

// Vistas de los widgets y de la Live Activity. Se compilan en la extensión y en la app: la app las
// usa en la galería de capturas del CI (-galeria), así la captura es el mismo código del widget.

extension Color {
    /// Igual que Color(hex:) de la app, con otro nombre para que no choquen al compilar juntas
    init(widgetHex hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x64748B
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: 1)
    }
}

extension SITStage {
    var color: Color {
        switch self {
        case .normal: .green
        case .warning15: .orange
        case .critical5: .red
        case .expired: .gray
        }
    }

    func message(_ t: (String, String) -> String) -> String {
        switch self {
        case .normal: t("Transbordos cubiertos", "Transfers covered")
        case .warning15: t("Quedan menos de 15 min", "Under 15 min left")
        case .critical5: t("¡Quedan menos de 5 min!", "Under 5 min left!")
        case .expired: t("Ventana vencida", "Window expired")
        }
    }
}

private func transfersText(_ n: Int, _ t: (String, String) -> String) -> String {
    n == 1 ? t("1 transbordo", "1 transfer") : t("\(n) transbordos", "\(n) transfers")
}

private func pick(_ lang: String) -> (String, String) -> String {
    { es, en in lang == "en" ? en : es }
}

private var defaultWidgetLang: String {
    (Bundle.main.preferredLocalizations.first ?? "es").hasPrefix("en") ? "en" : "es"
}

private func widgetLocale(_ lang: String) -> Locale {
    Locale(identifier: lang == "en" ? "en_US" : "es_DO")
}

// MARK: Piezas comunes

struct WidgetHeader: View {
    let title: String
    let symbol: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption2.weight(.bold)).foregroundStyle(tint)
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Image("BrandMark").resizable().renderingMode(.template).scaledToFit()
                .frame(width: 14, height: 14).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

struct LineChips: View {
    let ids: [String]
    let hexes: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(ids.enumerated()), id: \.offset) { i, id in
                Text(id)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color(widgetHex: i < hexes.count ? hexes[i] : "#64748B"), in: Capsule())
            }
        }
        .accessibilityLabel(ids.joined(separator: ", "))
    }
}

/// Sin datos de la app todavía (recién instalada o sin App Group)
struct WidgetEmptyState: View {
    let symbol: String
    let title: String
    let hint: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(title: title, symbol: symbol)
            Spacer(minLength: 0)
            Text(hint).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: Ruta favorita con tarifa

struct FavoriteRouteWidgetView: View {
    let snapshot: WidgetSnapshot?
    let family: WidgetFamily

    var body: some View {
        let lang = snapshot?.lang ?? defaultWidgetLang
        let t = pick(lang)
        Group {
            if let s = snapshot, let r = s.favorite {
                content(r, t: t)
            } else {
                switch family {
                case .accessoryInline: Label("Movilízate RD", systemImage: "star")
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text("Movilízate RD").font(.headline).widgetAccentable()
                        Text(t("Guarda una ruta en la app", "Save a route in the app")).font(.caption)
                    }
                default:
                    WidgetEmptyState(symbol: "star.fill", title: t("Ruta favorita", "Favorite route"),
                                     hint: t("Abre Movilízate RD y guarda una ruta para verla aquí con su tarifa.",
                                             "Open Movilízate RD and save a route to see it here with its fare."))
                }
            }
        }
        .environment(\.locale, widgetLocale(lang))
    }

    @ViewBuilder
    private func content(_ r: WidgetSnapshot.FavoriteRoute, t: (String, String) -> String) -> some View {
        let title = r.isSaved ? t("Ruta favorita", "Favorite route") : t("Tu ruta", "Your route")
        let fare = (r.partialFare == true ? "≥" : "") + "RD$\(r.fareDOP)"
        let fareKind = r.partialFare == true ? t("Importe parcial", "Partial fare") : r.integrated ? t("Tarifa integrada · 90 min", "Integrated fare · 90 min") : t("Tarifa Metro", "Metro fare")
        switch family {
        case .accessoryInline:
            Label("\(fare) · \(r.label)", systemImage: "star.fill")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(r.label).font(.headline).lineLimit(1).widgetAccentable()
                Text("\(fare) · ~\(r.minutes) min").font(.subheadline.weight(.semibold))
                Text("\(r.originName) → \(r.destinationName)").font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(title: title, symbol: "star.fill", tint: .yellow)
                    Text(r.label).font(.headline).lineLimit(1)
                    VStack(alignment: .leading, spacing: 3) {
                        stop(r.originName, symbol: "circle.circle.fill")
                        stop(r.destinationName, symbol: "mappin.circle.fill")
                    }
                    Spacer(minLength: 0)
                    LineChips(ids: r.lineIds, hexes: r.lineColorHexes)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Spacer(minLength: 0)
                    Text(fare).font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(fareKind).font(.caption2.weight(.semibold)).foregroundStyle(r.integrated ? .green : .secondary)
                        .multilineTextAlignment(.trailing)
                    Text("~\(r.minutes) min").font(.caption).foregroundStyle(.secondary)
                }
                .frame(width: 120, alignment: .trailing)
            }
        default:
            VStack(alignment: .leading, spacing: 5) {
                WidgetHeader(title: title, symbol: "star.fill", tint: .yellow)
                Text(r.label).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                Text("\(r.originName) → \(r.destinationName)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                LineChips(ids: r.lineIds, hexes: r.lineColorHexes)
                HStack(alignment: .lastTextBaseline) {
                    Text(fare).font(.system(size: 26, weight: .bold, design: .rounded))
                    Spacer(minLength: 0)
                    Text("~\(r.minutes) min").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func stop(_ name: String, symbol: String) -> some View {
        Label { Text(name).lineLimit(1) } icon: { Image(systemName: symbol).foregroundStyle(.secondary) }
            .font(.caption)
    }
}

// MARK: Ventana SIT

struct SITWindowWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily

    var body: some View {
        let lang = snapshot?.lang ?? defaultWidgetLang
        let t = pick(lang)
        Group {
            if let w = snapshot?.window, w.isActive(at: date) {
                active(w, stage: w.stage(at: date), t: t)
            } else {
                idle(expired: snapshot?.window != nil, t: t)
            }
        }
        .environment(\.locale, widgetLocale(lang))
    }

    @ViewBuilder
    private func active(_ w: SITWindowInfo, stage: SITStage, t: (String, String) -> String) -> some View {
        let range = w.startedAt...w.endsAt
        switch family {
        case .accessoryInline:
            Text("SIT ") + Text(timerInterval: range, countsDown: true)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: "timer").font(.caption.weight(.bold)).widgetAccentable()
                    Text(timerInterval: range, countsDown: true, showsHours: false)
                        .font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 4)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(t("Ventana SIT", "SIT window")).font(.headline).widgetAccentable()
                Text(timerInterval: range, countsDown: true)
                    .font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                Text(stage == .normal ? transfersText(w.transfersUsed, t) : stage.message(t))
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 5) {
                WidgetHeader(title: t("Ventana SIT", "SIT window"), symbol: "timer", tint: stage.color)
                Spacer(minLength: 0)
                Text(timerInterval: range, countsDown: true)
                    .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(stage == .normal ? Color.primary : stage.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ProgressView(timerInterval: range, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .tint(stage.color)
                HStack(spacing: 4) {
                    Label("\(w.transfersUsed) \(t(w.transfersUsed == 1 ? "cambio" : "cambios", w.transfersUsed == 1 ? "transfer" : "transfers"))",
                          systemImage: "arrow.triangle.swap")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    if #available(iOS 17.0, *) {
                        Button(intent: RecordFreeTransferIntent()) {
                            Text("+1").font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(stage.color.opacity(0.18), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t("Anotar transbordo gratuito", "Record free transfer"))
                    }
                }
                Text(stage.message(t)).font(.caption2.weight(.semibold))
                    .foregroundStyle(stage == .normal ? Color.secondary : stage.color)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func idle(expired: Bool, t: (String, String) -> String) -> some View {
        let state = expired ? t("Vencida", "Expired") : t("Sin iniciar", "Not started")
        switch family {
        case .accessoryInline:
            Text("SIT · \(state)")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "timer").font(.headline)
                    Text("SIT").font(.caption2.weight(.bold))
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(t("Ventana SIT", "SIT window")).font(.headline).widgetAccentable()
                Text(state).font(.subheadline.weight(.semibold))
                Text(t("Iníciala en la app", "Start it in the app")).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 5) {
                WidgetHeader(title: t("Ventana SIT", "SIT window"), symbol: "timer", tint: .secondary)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: expired ? "timer.circle" : "timer").font(.title3).foregroundStyle(.secondary)
                    Text(state).font(.headline)
                }
                if #available(iOS 17.0, *) {
                    Text(t("Tarifa integrada de 90 min al pasar el torniquete.",
                           "90-min integrated fare at the turnstile."))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    Button(intent: StartSITWindowIntent()) {
                        Label(t("Iniciar 90 min", "Start 90 min"), systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                } else {
                    Text(t("Tarifa integrada de 90 min: iníciala en Movilízate RD al pasar el torniquete.",
                           "90-min integrated fare: start it in Movilízate RD at the turnstile."))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
    }
}

// MARK: Último tren

struct LastTrainWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily

    var body: some View {
        let lang = snapshot?.lang ?? defaultWidgetLang
        let t = pick(lang)
        Group {
            if let s = snapshot, let st = s.station {
                content(st, lt: BuiltInHours.lastTrain(for: st, at: date), t: t)
            } else {
                switch family {
                case .accessoryInline: Label("Movilízate RD", systemImage: "tram.fill")
                case .accessoryCircular:
                    ZStack { AccessoryWidgetBackground(); Image(systemName: "tram.fill") }
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text(t("Último tren", "Last train")).font(.headline).widgetAccentable()
                        Text(t("Abre Movilízate RD", "Open Movilízate RD")).font(.caption)
                    }
                default:
                    WidgetEmptyState(symbol: "tram.fill", title: t("Último tren", "Last train"),
                                     hint: t("Abre Movilízate RD para elegir tu estación.", "Open Movilízate RD to pick your station."))
                }
            }
        }
        .environment(\.locale, widgetLocale(lang))
    }

    @ViewBuilder
    private func content(_ st: WidgetSnapshot.Station, lt: BuiltInHours.LastTrain, t: (String, String) -> String) -> some View {
        let symbol: String = switch st.mode {
        case .metro: "tram.fill"
        case .teleferico: "cablecar.fill"
        case .bus: "bus.fill"
        }
        let time = BuiltInHours.clock(lt.lastDeparture)
        let opens = lt.opensAt.map(BuiltInHours.clock) ?? ""
        switch family {
        case .accessoryInline:
            Label(lt.isOpen ? "\(time) · \(st.name)" : "\(t("Abre", "Opens")) \(opens) · \(st.name)", systemImage: symbol)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: lt.isOpen ? symbol : "moon.zzz.fill").font(.caption)
                    Text(String((lt.isOpen ? time : opens).split(separator: " ").first ?? ""))
                        .font(.system(size: 13, weight: .bold, design: .rounded)).minimumScaleFactor(0.7)
                }
            }
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("\(t("Último tren", "Last train")) · \(st.lineId)").font(.headline).widgetAccentable()
                Text(st.name).font(.caption).lineLimit(1)
                if lt.isOpen {
                    Text("\(time) · ") + Text(lt.lastDeparture, style: .relative)
                } else {
                    Text("\(t("Cerrado · abre", "Closed · opens")) \(opens)")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                WidgetHeader(title: t("Último tren", "Last train"), symbol: symbol, tint: Color(widgetHex: st.lineColorHex))
                Text(st.name).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                LineChips(ids: [st.lineId], hexes: [st.lineColorHex])
                Spacer(minLength: 0)
                if lt.isOpen {
                    Text(time).font(.system(size: 26, weight: .bold, design: .rounded))
                    (Text(t("Cierra en ", "Closes in ")) + Text(lt.lastDeparture, style: .relative))
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(t("Cerrado", "Closed")).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.red)
                    Text("\(t("Abre", "Opens")) \(opens)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(t("Hora de Santo Domingo", "Santo Domingo time")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Live Activity

/// Pantalla bloqueada (y aviso en iPhone sin Dynamic Island)
struct SITLiveActivityView: View {
    let window: SITWindowInfo
    let stage: SITStage
    let lang: String

    var body: some View {
        let t = pick(lang)
        let range = window.startedAt...window.endsAt
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image("BrandMark").resizable().renderingMode(.template).scaledToFit()
                    .frame(width: 18, height: 18).foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text(t("Ventana SIT · \(window.windowMinutes) min", "SIT window · \(window.windowMinutes) min"))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if #available(iOS 17.0, *), stage != .expired {
                    Button(intent: LiveRecordTransferIntent()) {
                        Label("+1", systemImage: "arrow.triangle.swap")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("Anotar transbordo gratuito", "Record free transfer"))
                    Button(intent: LiveResetSITIntent()) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .padding(6)
                            .background(.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("Reiniciar ventana SIT", "Reset SIT window"))
                } else {
                    Label(transfersText(window.transfersUsed, t), systemImage: "arrow.triangle.swap")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.white.opacity(0.15), in: Capsule())
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if stage == .expired {
                    Text(stage.message(t)).font(.title2.bold())
                } else {
                    Text(timerInterval: range, countsDown: true)
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(stage == .normal ? Color.white : stage.color)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(t("Vence", "Ends")).font(.caption2).foregroundStyle(.white.opacity(0.7))
                    Text(window.endsAt, style: .time).font(.headline)
                }
            }
            ProgressView(timerInterval: range, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .tint(stage.color)
            HStack(spacing: 6) {
                SITWarningMarks(window: window, stage: stage, lang: lang)
            }
        }
        .environment(\.locale, widgetLocale(lang))
        .foregroundStyle(.white)
        .padding(16)
    }
}

/// Avisos de 15 y 5 minutos con su hora; el que ya llegó se marca
struct SITWarningMarks: View {
    let window: SITWindowInfo
    let stage: SITStage
    let lang: String
    var showsMessage = true

    var body: some View {
        let t = pick(lang)
        HStack(spacing: 8) {
            mark(15, reached: stage == .warning15 || stage == .critical5 || stage == .expired, color: .orange)
            mark(5, reached: stage == .critical5 || stage == .expired, color: .red)
            Spacer(minLength: 0)
            if showsMessage {
                Text(stage.message(t)).font(.caption2.weight(.semibold))
                    .foregroundStyle(stage == .normal ? Color.white.opacity(0.7) : stage.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    private func mark(_ minutes: Int, reached: Bool, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: reached ? "bell.badge.fill" : "bell").foregroundStyle(reached ? color : .white.opacity(0.7))
            Text("\(minutes)m ·")
            Text(window.warningDate(minutesLeft: minutes), style: .time)
        }
        .font(.caption2.weight(.medium))
        .lineLimit(1)
        .fixedSize()
    }
}

/// Partes de la Dynamic Island
enum SITIsland {
    struct CompactLeading: View {
        let stage: SITStage
        var body: some View {
            HStack(spacing: 3) {
                Image(systemName: "timer").foregroundStyle(stage.color)
                Text("SIT").font(.caption2.weight(.heavy))
            }
        }
    }

    struct CompactTrailing: View {
        let window: SITWindowInfo
        let stage: SITStage
        var body: some View {
            Group {
                if stage == .expired {
                    Text("0:00")
                        .font(.callout.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(stage.color)
                } else {
                    Text(timerInterval: window.startedAt...window.endsAt, countsDown: true, showsHours: false)
                        .font(.callout.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(stage == .normal ? Color.white : stage.color)
                }
            }
            .multilineTextAlignment(.trailing)
            .frame(width: 52)
        }
    }

    struct Minimal: View {
        let window: SITWindowInfo
        let stage: SITStage
        var body: some View {
            Image(systemName: stage == .normal ? "timer" : "bell.badge.fill")
                .foregroundStyle(stage.color)
                .accessibilityLabel(Text(timerInterval: window.startedAt...window.endsAt, countsDown: true))
        }
    }

    struct ExpandedLeading: View {
        let window: SITWindowInfo
        let stage: SITStage
        let lang: String
        var body: some View {
            let t = pick(lang)
            VStack(alignment: .leading, spacing: 2) {
                Label(t("Ventana SIT", "SIT window"), systemImage: "timer")
                    .font(.caption.weight(.semibold)).foregroundStyle(stage.color)
                Label(transfersText(window.transfersUsed, t), systemImage: "arrow.triangle.swap")
                    .font(.caption2)
                Text(stage.message(t)).font(.caption2.weight(.semibold))
                    .foregroundStyle(stage == .normal ? Color.white.opacity(0.7) : stage.color)
                    .lineLimit(1)
            }
            .padding(.leading, 4)
        }
    }

    struct ExpandedTrailing: View {
        let window: SITWindowInfo
        let stage: SITStage
        var body: some View {
            Group {
                if stage == .expired {
                    Text("00:00")
                        .font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
                        .foregroundStyle(stage.color)
                } else {
                    Text(timerInterval: window.startedAt...window.endsAt, countsDown: true)
                        .font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
                        .foregroundStyle(stage == .normal ? Color.white : stage.color)
                }
            }
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 110, alignment: .trailing)
        }
    }

    struct ExpandedBottom: View {
        let window: SITWindowInfo
        let stage: SITStage
        let lang: String
        var body: some View {
            let t = pick(lang)
            VStack(spacing: 6) {
                ProgressView(timerInterval: window.startedAt...window.endsAt, countsDown: true,
                             label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .tint(stage.color)
                HStack(spacing: 6) {
                    SITWarningMarks(window: window, stage: stage, lang: lang, showsMessage: false)
                    if #available(iOS 17.0, *), stage != .expired {
                        Button(intent: LiveRecordTransferIntent()) {
                            Text("+1")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.white.opacity(0.18), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t("Anotar transbordo gratuito", "Record free transfer"))
                    }
                }
            }
            .foregroundStyle(.white)
        }
    }
}
