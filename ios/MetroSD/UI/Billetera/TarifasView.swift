import SwiftUI

/// Tarifas y ventana de 90 minutos: aclaración oficial con audio, temporizador, calculadora con
/// comparativa Multi 10 / Multi 20, medios de pago, exenciones y avisos con resumen de IA.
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
    private var sf: FareTable { app.service.fares }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DataFreshnessLabel()
            clarification
            howFaresWork
            timer
            calculator
            payments
            exemptions
            notices
        }
        .onDisappear { speaker.stop() }
    }

    // MARK: Aclaración oficial

    private var clarification: some View {
        let text = app.t(f.uiClarificationBannerEs, f.uiClarificationBannerEn)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Button { Motion.run(Motion.snappy) { clarificationOpen.toggle() } } label: {
                    Label(app.t("Nota oficial · Tarifa \(Money.rd(sf.integratedCapDOP))", "Official note · \(Money.rd(sf.integratedCapDOP)) fare"),
                          systemImage: "info.circle.fill")
                        .font(.subheadline.bold())
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(clarificationOpen ? 180 : 0))
                }
                .buttonStyle(.plain)
                Button { Task { await speaker.toggle(text, id: "clarification", lang: app.lang, allowCloud: app.aiCloudConsent) } } label: {
                    Image(systemName: speaker.speakingId == "clarification" ? "stop.fill" : "speaker.wave.2.fill")
                }
                .adaptiveGlassButton()
                .accessibilityLabel(speaker.speakingId == "clarification" ? app.t("Detener audio", "Stop audio") : app.t("Escuchar", "Listen"))
            }
            if clarificationOpen {
                Text(text).font(.footnote).foregroundStyle(Brand.subtle).transition(.opacity)
            }
        }
        .padding(Space.m)
        .surface(tint: .blue)
    }

    // MARK: Cómo se cobra (servicio.json, actualizable sin publicar la app)

    private var howFaresWork: some View {
        let t = sf
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Cómo se cobra", "How fares work"),
                          subtitle: app.t("Tarifas vigentes publicadas por OPRET / EMT", "Current fares published by OPRET / EMT"))
            fareRow(app.t("Solo Metro o Teleférico", "Metro or Cable Car only"), Money.rd(t.metroSingleDOP),
                    app.t("Por viaje. Transbordos L1↔L2 y L2↔T1 gratis sin salir.", "Per ride. L1↔L2 and L2↔T1 transfers free inside."))
            fareRow(app.t("Solo autobús OMSA estándar", "Standard OMSA bus only"), Money.rd(f.busSingle.amountDOP),
                    app.t("Corredores estándar (\(Money.rd(f.busSingle.amountDOP))). Corredores SIT, EBus Cultural, 27 de Febrero y enlaces con Metro/Teleférico aplican \(Money.rd(f.integratedSit.amountDOP)).",
                          "Standard corridors (\(Money.rd(f.busSingle.amountDOP))). SIT corridors, Cultural EBus, 27 de Febrero, and Metro/Cable Car transfers apply \(Money.rd(f.integratedSit.amountDOP))."))
            fareRow(app.t("Combinando con OMSA o corredores", "Combined with OMSA or corridors"),
                    app.t("tope \(Money.rd(t.integratedCapDOP))", "\(Money.rd(t.integratedCapDOP)) cap"),
                    app.t("Hasta \(t.integratedMaxEntries) entradas en \(t.integratedWindowMinutes) min con la misma tarjeta recargable: p. ej. \(Money.rd(t.metroSingleDOP)) + \(Money.rd(t.integratedCapDOP - t.metroSingleDOP)) + \(Money.rd(0)).",
                          "Up to \(t.integratedMaxEntries) entries in \(t.integratedWindowMinutes) min on the same reloadable card: e.g. \(Money.rd(t.metroSingleDOP)) + \(Money.rd(t.integratedCapDOP - t.metroSingleDOP)) + \(Money.rd(0))."))
            fareRow("Multi 10 · Multi 20", "\(Money.rd(t.multi10DOP)) · \(Money.rd(t.multi20DOP))",
                    app.t("Solo Metro; no aplican a la tarifa integrada.", "Metro only; not valid for the integrated fare."))
            fareRow(app.t("Tarjeta recargable", "Reloadable card"), Money.rd(t.cardDOP),
                    app.t("Cartón: 1 viaje \(Money.rd(t.cartonSingleDOP)) · ida y vuelta \(Money.rd(t.cartonRoundTripDOP)) · 24 h \(Money.rd(t.carton24hDOP)).",
                          "Paper card: 1 ride \(Money.rd(t.cartonSingleDOP)) · round trip \(Money.rd(t.cartonRoundTripDOP)) · 24 h \(Money.rd(t.carton24hDOP))."))
            Text(app.t(t.noteEs, t.noteEn)).font(.caption).foregroundStyle(Brand.subtle)
                .fixedSize(horizontal: false, vertical: true)
            let names = t.sources.compactMap { app.service.source($0)?.title }
            if !names.isEmpty {
                Text(app.t("Fuentes: ", "Sources: ") + names.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(Brand.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.m)
        .surface()
    }

    private func fareRow(_ title: String, _ amount: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: Space.s)
                Text(amount).font(.subheadline.weight(.bold)).monospacedDigit()
            }
            Text(detail).font(.caption).foregroundStyle(Brand.subtle).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Temporizador

    private var timer: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = app.windowStatus(at: app.now(ctx.date))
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
                    Button(app.t("Iniciar \(app.windowMinutes) min", "Start \(app.windowMinutes) min"), systemImage: "timer") { app.startWindow() }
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
        let unit = mode == .metroOnly ? sf.metroSingleDOP : sf.integratedCapDOP
        // Antes de la tarifa integrada (13 jul 2026) un viaje combinado costaba en promedio RD$55 (El Caribe), como en la web
        let unintegrated = 55
        let cardPrice = sf.cardDOP
        let cardCost = needNewCard ? cardPrice : 0
        let trips = Int(tripsPerDay), days = Int(daysPerMonth)
        let totalTrips = trips * days
        let daily = trips * unit
        let monthly = daily * days + cardCost
        let savings = mode == .integrated ? totalTrips * (unintegrated - unit) : 0
        let m10Monthly = Int((Double(totalTrips) * Double(sf.multi10DOP) / 10.0).rounded()) + cardCost
        let m20Monthly = Int((Double(totalTrips) * Double(sf.multi20DOP) / 20.0).rounded()) + cardCost
        let m10Saved = max(0, monthly - m10Monthly)
        let m20Saved = max(0, monthly - m20Monthly)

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
            Toggle(app.t("Necesito tarjeta nueva (plástico \(Money.rd(cardPrice)))",
                         "I need a new card (\(Money.rd(cardPrice)) card fee)"), isOn: $needNewCard)
            if needNewCard {
                Text(app.t("En boletería se vende con una recarga mínima de RD$40 para usar en tus viajes.",
                           "Sold at the booth with a RD$40 minimum initial balance for your rides."))
                    .font(.caption2).foregroundStyle(Brand.subtle)
            }
            Divider()
            HStack {
                stat(app.t("Por día", "Daily"), Money.rd(daily))
                stat(app.t("Al mes", "Monthly"), Money.rd(monthly))
                if mode == .integrated {
                    stat(app.t("Ahorro SIT", "SIT saved"), Money.rd(savings), color: Brand.ok)
                } else {
                    stat(app.t("Con Multi 20", "With Multi 20"), Money.rd(m20Monthly), color: Brand.ok)
                }
            }
            if mode == .metroOnly {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.t("Planes Metro (no aplican a tarifa integrada):", "Metro passes (not valid for integrated fare):"))
                        .font(.caption.weight(.semibold))
                    Text(app.t("Multi 10: \(Money.rd(m10Monthly))/mes (ahorras \(Money.rd(m10Saved))) · Multi 20: \(Money.rd(m20Monthly))/mes (ahorras \(Money.rd(m20Saved)))",
                               "Multi 10: \(Money.rd(m10Monthly))/mo (save \(Money.rd(m10Saved))) · Multi 20: \(Money.rd(m20Monthly))/mo (save \(Money.rd(m20Saved)))"))
                        .font(.caption).foregroundStyle(Brand.subtle)
                }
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
                    NoteText(raw: app.t(p.notesEs, p.notesEn))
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
                    NoteText(raw: app.t(e.conditionEs, e.conditionEn))
                    VerificationTag(status: e.verificationStatus)
                }
                .padding(Space.m)
                .surface(Radius.small)
            }
        }
    }

    // MARK: Avisos

    private var notices: some View {
        let remoteNotices = LiveService.activeNotices(app.service, at: app.now())
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Avisos oficiales", "Official notices"),
                          subtitle: app.t("Publicados por OPRET y FITRAM. Sin telemetría simulada.", "Published by OPRET and FITRAM. No simulated telemetry."))
            ForEach(remoteNotices) { n in
                let tint: Color = switch n.severity { case .closure: Brand.danger; case .warning: Brand.warn; case .info: .accentColor }
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        Text(n.lineIds.isEmpty ? app.t("Red SIT", "SIT Network") : n.lineIds.joined(separator: " · "))
                            .font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(tint.opacity(0.18), in: Capsule())
                        Spacer()
                    }
                    Text(app.t(n.titleEs, n.titleEn)).font(.subheadline.bold())
                    Text(app.t(n.bodyEs, n.bodyEn)).font(.caption).foregroundStyle(Brand.subtle)
                    if let urlString = n.sourceUrl, let url = URL(string: urlString) {
                        Link(destination: url) { Label(url.host() ?? urlString, systemImage: "link") }.font(.caption)
                    }
                }
                .padding(Space.m)
                .surface(Radius.small, tint: tint)
            }
            ForEach(app.red.officialNotices) { n in
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        Text(n.sourceEntity).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.tint.opacity(0.15), in: Capsule())
                        Spacer()
                        Text(n.publishedDate).font(.caption).foregroundStyle(Brand.subtle)
                    }
                    Text(app.t(n.titleEs, n.titleEn)).font(.subheadline.bold())
                    NoteText(raw: app.t(n.bodyEs, n.bodyEn))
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
                                    summaries[n.id] = await Gemini.summarize(app.t(n.bodyEs, n.bodyEn), lang: app.lang, allowCloud: app.aiCloudConsent)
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
