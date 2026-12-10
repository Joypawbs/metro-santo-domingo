import SwiftUI

/// Tarifas y ventana de 90 minutos: aclaración oficial con audio, temporizador, calculadora de
/// presupuesto, medios de pago, exenciones y avisos con resumen de IA.
struct TarifasView: View {
    enum TripMode: String, CaseIterable { case metroOnly, integrated }
    @EnvironmentObject private var app: AppState
    @StateObject private var speaker = Speaker()
    @State private var clarificationOpen = false
    @State private var tripsPerDay = 2.0
    @State private var daysPerMonth = 22.0
    @State private var mode: TripMode = .integrated
    @State private var needNewCard = false
    @State private var summaries: [String: String] = [:]
    @State private var summarizing: String?

    private var f: FareRules { app.red.fareRules }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            clarification
            timer
            calculator
            payments
            exemptions
            notices
        }
    }

    // MARK: Aclaración oficial

    private var clarification: some View {
        let text = app.t(f.uiClarificationBannerEs, f.uiClarificationBannerEn)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Button { Motion.run(Motion.snappy) { clarificationOpen.toggle() } } label: {
                    Label(app.t("Nota oficial · Tarifa \(Money.rd(f.integratedSit.amountDOP))", "Official note · \(Money.rd(f.integratedSit.amountDOP)) fare"),
                          systemImage: "info.circle.fill")
                        .font(.subheadline.bold())
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(clarificationOpen ? 180 : 0))
                }
                .buttonStyle(.plain)
                Button { Task { await speaker.toggle(text, lang: app.lang) } } label: {
                    Image(systemName: speaker.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                }
                .adaptiveGlassButton()
                .accessibilityLabel(speaker.isSpeaking ? app.t("Detener audio", "Stop audio") : app.t("Escuchar", "Listen"))
            }
            if clarificationOpen {
                Text(text).font(.footnote).foregroundStyle(Brand.subtle).transition(.opacity)
            }
        }
        .padding(Space.m)
        .surface(tint: .blue)
    }

    // MARK: Temporizador

    private var timer: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = app.windowStatus(at: ctx.date)
            let color: Color = switch s.urgency {
            case .critical5, .expired: Brand.danger
            case .warning15: Brand.warn
            case .normal: Brand.ok
            }
            VStack(spacing: Space.m) {
                SectionHeader(app.t("Ventana de transbordo", "Transfer window"),
                              subtitle: app.t("Tarifa integrada SIT · \(app.windowMinutes) min", "SIT integrated fare · \(app.windowMinutes) min"),
                              color: color)
                ZStack {
                    Circle().stroke(color.opacity(0.15), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: CGFloat(s.progressPercent) / 100)
                        .stroke(color.gradient, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(Motion.smooth, value: s.progressPercent)
                    VStack(spacing: 2) {
                        Text(s.remainingFormatted)
                            .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        Text(urgencyText(s)).font(.caption).foregroundStyle(Brand.subtle)
                    }
                }
                .frame(width: 190, height: 190)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                HStack(spacing: Space.s) {
                    if s.isActive || app.timerStartedAt != nil {
                        Button(app.t("Reiniciar", "Reset"), systemImage: "arrow.counterclockwise") { app.resetWindow() }
                            .adaptiveGlassButton()
                    }
                    Button(app.t("Iniciar 90 min", "Start 90 min"), systemImage: "timer") { app.startWindow() }
                        .adaptiveGlassButton(prominent: true)
                }
                .controlSize(.large)
                Text(app.t("Te avisamos a los 15 y a los 5 minutos del final.", "We'll alert you 15 and 5 minutes before the end."))
                    .font(.caption).foregroundStyle(Brand.subtle)
            }
            .padding(Space.m)
            .surface(Radius.panel)
        }
    }

    private func urgencyText(_ s: TransferWindowStatus) -> String {
        switch s.urgency {
        case .normal: s.isActive ? app.t("Transbordos cubiertos", "Transfers covered") : app.t("Sin iniciar", "Not started")
        case .warning15: app.t("Quedan menos de 15 min", "Under 15 min left")
        case .critical5: app.t("¡Quedan menos de 5 min!", "Under 5 min left!")
        case .expired: app.t("Ventana vencida", "Window expired")
        }
    }

    // MARK: Calculadora

    private var calculator: some View {
        let unit = mode == .metroOnly ? f.metroSingle.amountDOP : f.integratedSit.amountDOP
        // Sin tarifa integrada, Metro (RD$35) + autobús o teleférico aparte (RD$35) = RD$70, como en la web
        let unintegrated = 70
        let cardCost = needNewCard ? (app.red.paymentMethods.first { $0.id == "PAY_CARD_SIT_METRO" }?.issuanceCostDOP ?? 200) : 0
        let trips = Int(tripsPerDay), days = Int(daysPerMonth)
        let daily = trips * unit
        let monthly = daily * days + cardCost
        let savings = mode == .integrated ? trips * days * (unintegrated - unit) : 0
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader(app.t("Calculadora SIT", "SIT calculator"), subtitle: app.t("Presupuesto mensual con la tarifa oficial", "Monthly budget at the official fare"))
            Picker("", selection: $mode) {
                Text(app.t("Solo Metro", "Metro only")).tag(TripMode.metroOnly)
                Text(app.t("Metro + T2 + bus (90 min)", "Metro + T2 + bus (90 min)")).tag(TripMode.integrated)
            }
            .pickerStyle(.segmented)
            Stepper(value: $tripsPerDay, in: 1...8) {
                LabeledContent(app.t("Viajes por día", "Trips per day"), value: "\(trips)")
            }
            VStack(alignment: .leading) {
                LabeledContent(app.t("Días de viaje al mes", "Travel days per month"), value: "\(days)")
                Slider(value: $daysPerMonth, in: 1...31, step: 1)
            }
            Toggle(app.t("Necesito tarjeta nueva (\(Money.rd(cardCost == 0 ? 200 : cardCost)), por verificar)", "I need a new card (to verify)"), isOn: $needNewCard)
            Divider()
            HStack {
                stat(app.t("Por día", "Daily"), Money.rd(daily))
                stat(app.t("Al mes", "Monthly"), Money.rd(monthly))
                stat(app.t("Ahorro SIT", "SIT saved"), Money.rd(savings), color: Brand.ok)
            }
        }
        .padding(Space.m)
        .surface()
    }

    private func stat(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Brand.subtle)
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Medios de pago y exenciones

    private var payments: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Medios de pago", "Payment methods"))
            ForEach(app.red.paymentMethods) { p in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(app.t(p.nameEs, p.nameEn)).font(.subheadline.bold())
                        Spacer()
                        if let cost = p.issuanceCostDOP { Text(cost == 0 ? app.t("Sin costo", "Free") : Money.rd(cost)).font(.caption.bold()) }
                    }
                    Text(app.t(p.notesEs, p.notesEn)).font(.caption).foregroundStyle(Brand.subtle)
                    HStack {
                        if p.supportsIntegratedWindow {
                            Label(app.t("Ventana 90 min", "90-min window"), systemImage: "timer").font(.caption2).foregroundStyle(Brand.ok)
                        }
                        Spacer()
                        VerificationTag(status: p.verificationStatus)
                    }
                }
                .padding(Space.m)
                .surface(Radius.small)
            }
        }
    }

    private var exemptions: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Exenciones", "Exemptions"))
            ForEach(app.red.exemptions) { e in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(app.t(e.beneficiaryEs, e.beneficiaryEn)).font(.subheadline.bold())
                        Spacer()
                        Text("−\(e.discountPercent)%").font(.caption.bold()).foregroundStyle(Brand.ok)
                    }
                    Text(app.t(e.conditionEs, e.conditionEn)).font(.caption).foregroundStyle(Brand.subtle)
                    VerificationTag(status: e.verificationStatus)
                }
                .padding(Space.m)
                .surface(Radius.small)
            }
        }
    }

    // MARK: Avisos

    private var notices: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Avisos oficiales", "Official notices"),
                          subtitle: app.t("Publicados por OPRET y FITRAM. Sin telemetría simulada.", "Published by OPRET and FITRAM. No simulated telemetry."))
            ForEach(app.red.officialNotices) { n in
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        Text(n.sourceEntity).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.tint.opacity(0.15), in: Capsule())
                        Spacer()
                        Text(n.publishedDate).font(.caption).foregroundStyle(Brand.subtle)
                    }
                    Text(app.t(n.titleEs, n.titleEn)).font(.subheadline.bold())
                    Text(app.t(n.bodyEs, n.bodyEn)).font(.caption).foregroundStyle(Brand.subtle)
                    if let s = summaries[n.id] {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(app.t("Resumen IA", "AI summary"), systemImage: "sparkles").font(.caption.bold())
                            MarkdownText(text: s).font(.caption)
                        }
                        .padding(Space.s)
                        .surface(Radius.small, tint: .purple)
                    }
                    HStack {
                        if let url = URL(string: n.sourceUrl) {
                            Link(destination: url) { Label(url.host() ?? n.sourceUrl, systemImage: "link") }.font(.caption)
                        }
                        Spacer()
                        if summaries[n.id] == nil {
                            Button {
                                Task {
                                    summarizing = n.id
                                    summaries[n.id] = await Gemini.summarize(app.t(n.bodyEs, n.bodyEn), lang: app.lang)
                                    summarizing = nil
                                }
                            } label: {
                                if summarizing == n.id { ProgressView() } else { Label(app.t("Resumir", "Summarize"), systemImage: "sparkles") }
                            }
                            .adaptiveGlassButton()
                            .font(.caption)
                            .disabled(summarizing != nil)
                        }
                    }
                }
                .padding(Space.m)
                .surface(Radius.small)
            }
        }
    }
}
