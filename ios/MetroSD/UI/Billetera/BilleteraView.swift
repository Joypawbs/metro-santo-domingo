import SwiftUI

/// Billetera: tus tarjetas (sin datos inventados), edición, recargas libres y planes, pago NFC simulado,
/// monitor de último tren e historial. La otra mitad es Tarifas y ventana de 90 minutos.
struct BilleteraView: View {
    enum Part: String, CaseIterable { case cards, fares }
    @EnvironmentObject private var app: AppState
    @State private var section: Part = {
        #if DEBUG
        return LaunchArgs().has("-tarifas") ? .fares : .cards
        #else
        return .cards
        #endif
    }()
    @State private var showTopUp = false
    @State private var showAddCard = false
    @State private var editingCard: WalletCard?
    @State private var confirmDelete: WalletCard?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var cardHeight: CGFloat = 215

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.group) {
                Picker("", selection: $section) {
                    Text(app.t("Mis tarjetas", "My cards")).tag(Part.cards)
                    Text(app.t("Tarifas y 90 min", "Fares & 90 min")).tag(Part.fares)
                }
                .pickerStyle(.segmented)

                if section == .cards { cardsSection } else { TarifasView() }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.m)
        }
        .background(Color(.systemGroupedBackground))
        .tabBarClearance()
        .navigationTitle(app.t("Billetera", "Wallet"))
        .toolbar {
            if section == .cards && !app.cards.isEmpty {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAddCard = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(app.t("Agregar tarjeta", "Add card"))
                }
            }
            SettingsToolbarButton()
        }
        .sheet(isPresented: $showTopUp) { TopUpSheet() }
        .sheet(isPresented: $showAddCard) { AddCardSheet() }
        .sheet(item: $editingCard) { card in EditCardSheet(card: card) }
        .confirmationDialog(app.t("¿Quitar esta tarjeta de la app?", "Remove this card from the app?"),
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button(app.t("Quitar", "Remove"), role: .destructive) {
                if let c = confirmDelete { Motion.run { app.deleteCard(c.id) } }
            }
        } message: {
            Text(app.t("Solo se borra de este teléfono. Tu tarjeta real no cambia.", "It's only removed from this phone. Your real card doesn't change."))
        }
    }

    @ViewBuilder private var cardsSection: some View {
        if app.cards.isEmpty {
            EmptyStateView {
                Label(app.t("Agrega tu tarjeta", "Add your card"), systemImage: "creditcard")
            } description: {
                Text(app.t("Anota tu tarjeta Metro, SIT o bancaria con el saldo que tienes para llevar la cuenta de tus viajes. La app no lee ni cobra tarjetas reales.",
                           "Add your Metro, SIT or bank card with your current balance to keep track of your trips. The app doesn't read or charge real cards."))
            } actions: {
                Button(app.t("Agregar tarjeta", "Add card"), systemImage: "plus") { showAddCard = true }
                    .adaptiveGlassButton(prominent: true)
            }
        } else {
            VStack(spacing: Space.m) {
                deck
                cardActions
            }
        }
        LastTrainMonitor()
        history
    }

    private var deck: some View {
        TabView(selection: Binding(get: { app.selectedCard?.id ?? "" }, set: { app.selectedCardId = $0 })) {
            ForEach(app.cards) { card in
                CardFace(card: card)
                    .overlay(alignment: .topTrailing) {
                        Menu {
                            Button(app.t("Editar tarjeta", "Edit card"), systemImage: "pencil") { editingCard = card }
                            Button(app.t("Quitar tarjeta", "Remove card"), systemImage: "trash", role: .destructive) { confirmDelete = card }
                        } label: {
                            Image(systemName: "ellipsis.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(Space.m)
                        }
                        .accessibilityLabel(app.t("Opciones de tarjeta", "Card options"))
                    }
                    .padding(.horizontal, 2)
                    .tag(card.id)
                    .contextMenu {
                        Button(app.t("Editar tarjeta", "Edit card"), systemImage: "pencil") { editingCard = card }
                        Button(app.t("Quitar tarjeta", "Remove card"), systemImage: "trash", role: .destructive) { confirmDelete = card }
                    }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: app.cards.count > 1 ? .always : .never))
        .frame(height: max(215, cardHeight) + (app.cards.count > 1 ? Space.l : 0))
    }

    private var cardActions: some View {
        let layout = typeSize >= .xLarge
            ? AnyLayout(VStackLayout(spacing: Space.control))
            : AnyLayout(HStackLayout(spacing: Space.control))
        return GlassGroup(spacing: 8) {
            layout {
                Button { app.sheet = .nfc } label: {
                    Label(app.t("Pasaje", "Log ride"), systemImage: "ticket.fill").frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton(prominent: true)
                .accessibilityLabel(app.t("Registrar pasaje", "Log ride"))
                if app.selectedCard?.type != .bank {
                    Button { showTopUp = true } label: {
                        Label(app.t("Recarga", "Top-up"), systemImage: "plus.circle").frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton()
                    .accessibilityLabel(app.t("Anotar recarga", "Record top-up"))
                }
            }
            .multilineTextAlignment(.center)
            .controlSize(.large)
        }
    }

    @ViewBuilder private var history: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(app.t("Historial", "Activity"), subtitle: app.t("Anotado en este teléfono", "Recorded on this phone"))
            if app.activity.isEmpty {
                Text(app.t("Todavía no hay movimientos.", "No activity yet.")).font(.subheadline).foregroundStyle(Brand.subtle)
            }
            ForEach(app.activity) { a in
                HStack(spacing: Space.s) {
                    Image(systemName: icon(a.kind))
                        .frame(width: 36, height: 36)
                        .background((a.amountDOP >= 0 ? Brand.ok : Color.accentColor).opacity(0.15), in: Circle())
                        .foregroundStyle(a.amountDOP >= 0 ? Brand.ok : Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.title).font(.subheadline.weight(.semibold))
                        Text("\(a.cardTitle) · \(a.subtitle)").font(.caption).foregroundStyle(Brand.subtle).lineLimit(2)
                        Text(a.date, format: .relative(presentation: .named)).font(.caption2).foregroundStyle(Brand.subtle)
                    }
                    Spacer()
                    Text(a.amountDOP > 0 ? "+" + Money.rd(a.amountDOP) : Money.rd(a.amountDOP))
                        .font(.subheadline.bold()).monospacedDigit()
                        .foregroundStyle(a.amountDOP >= 0 ? Brand.ok : .primary)
                }
                .padding(Space.s)
                .surface(Radius.small)
            }
        }
    }

    private func icon(_ k: WalletActivity.Kind) -> String {
        switch k {
        case .tripMetro: "tram.fill"; case .tripSit: "bus.fill"; case .transferFree: "arrow.triangle.swap"; case .topUp: "plus.circle.fill"
        }
    }
}

/// Cara de la tarjeta con su degradado y un brillo especular
struct CardFace: View {
    let card: WalletCard
    @EnvironmentObject private var app: AppState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let c = card.theme.colors
        let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
        let single = max(1, app.service.fares.metroSingleDOP)
        let balance = WalletLogic.normalizedBalance(card.balanceDOP)
        let trips = Int(balance / Double(single))
        let tripsLabel = trips == 1 ? app.t("1 viaje", "1 trip") : app.t("\(trips) viajes", "\(trips) trips")
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                             : AnyLayout(HStackLayout(alignment: .lastTextBaseline))

        VStack(alignment: .leading) {
            HStack {
                Group {
                    if card.type == .bank { Image(systemName: "creditcard.fill").resizable().scaledToFit() }
                    else if card.type == .sit { Image(systemName: "arrow.triangle.branch").resizable().scaledToFit() }
                    else { Image(systemName: "tram.fill").resizable().scaledToFit() }
                }
                .frame(width: 28, height: 28)
                Spacer()
                Text(card.type.network).font(.caption.bold()).tracking(1.5)
                    .padding(.trailing, 28)
            }
            Spacer()
            Text(card.title).font(.headline).lineLimit(2)
            Text(card.type.subtitle(app.lang)).font(.caption).opacity(0.92)
            layout {
                if card.type == .bank {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(app.t("Sin saldo en app", "Balance not tracked")).font(.caption2).opacity(0.92)
                        Text(app.t("Pago sin contacto", "Contactless tap")).font(.title3.bold())
                    }
                    if !stacked { Spacer() }
                    VStack(alignment: stacked ? .leading : .trailing, spacing: 0) {
                        Text("Apple Pay / EMV").font(.caption.bold())
                        Text(card.maskedSerial).font(.caption.weight(.semibold)).monoCompat()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(app.t("Saldo anotado", "Recorded balance")).font(.caption2).opacity(0.92)
                        Text(Money.rd(balance)).font(.system(.title, design: .rounded).bold()).monospacedDigit().contentTransition(.numericText())
                    }
                    if !stacked { Spacer() }
                    VStack(alignment: stacked ? .leading : .trailing, spacing: 0) {
                        Text(tripsLabel).font(.caption.bold())
                        Text(card.maskedSerial).font(.caption.weight(.semibold)).monoCompat()
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(LinearGradient(colors: [Color(hex: c.from), Color(hex: c.to)], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(RadialGradient(colors: [Color(hex: c.accent).opacity(0.32), .clear], center: .topTrailing, startRadius: 0, endRadius: 240))
            CardTrackPattern()
                .stroke(.white.opacity(0.16), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .clipShape(shape)
                .accessibilityHidden(true)
        }
        .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Trazado decorativo de vías paralelas en la esquina de la tarjeta.
private struct CardTrackPattern: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for lane in 0..<5 {
            let x = rect.width * 0.46 + CGFloat(lane) * 12
            let y = rect.height * 0.58 - CGFloat(lane) * 9
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: y * 0.24))
            path.addCurve(to: CGPoint(x: x + 46, y: y * 0.24 + 46),
                          control1: CGPoint(x: x, y: y * 0.24 + 25),
                          control2: CGPoint(x: x + 21, y: y * 0.24 + 46))
            path.addLine(to: CGPoint(x: rect.width + 10, y: y + 12))
        }
        return path
    }
}

/// Monitor de últimas salidas (hora de Santo Domingo) alimentado desde servicio.json
struct LastTrainMonitor: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let now = app.now(ctx.date)
            let holidays = app.service.holidays ?? []
            let clock = Clock.display(DayClock.hhmm(minutes: DayClock.seconds(now) / 60))
            let metro = app.service.line("L1").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let t1 = app.service.line("T1").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let t2 = app.service.line("T2").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let sit = app.service.line("SIT_WC").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let omsa = app.service.line("OMSA_27").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let ebus = app.service.line("OMSA_EBUS").map { LiveService.status(of: $0, at: now, holidays: holidays) }
            let isHoliday = metro?.isHoliday ?? false
            let weather = Commuter.serviceStatus(now: now, lang: app.lang)

            VStack(alignment: .leading, spacing: Space.m) {
                SectionHeader(title: app.t("Últimas salidas", "Last departures"),
                              subtitle: isHoliday
                                  ? app.t("Hora de Santo Domingo · Feriado", "Santo Domingo time · Holiday")
                                  : app.t("Hora de Santo Domingo", "Santo Domingo time")) {
                    Text(clock).font(.title3.bold()).monospacedDigit()
                }
                Divider()
                if let metro { row(lineId: "L1", title: "Metro L1 / L2 / L2C", state: metro) }
                if let t1 { row(lineId: "T1", title: app.t("Teleférico T1 (Sabana Perdida)", "Cable Car T1 (Sabana Perdida)"), state: t1) }
                if let t2 { row(lineId: "T2", title: app.t("Teleférico T2 (Los Alcarrizos)", "Cable Car T2 (Los Alcarrizos)"), state: t2) }
                if let sit { row(lineId: "SIT_WC", title: app.t("Corredores SIT (Churchill / Núñez / Charles)", "SIT Corridors (Churchill / Núñez / Charles)"), state: sit) }
                if let omsa { row(lineId: "OMSA_27", title: app.t("OMSA Troncales (27 Feb / Kennedy / Luperón)", "OMSA Trunk Routes (27 Feb / Kennedy / Luperón)"), state: omsa) }
                if let ebus { row(lineId: "OMSA_EBUS", title: app.t("OMSA EBus Cultural (Zona Colonial)", "OMSA EBus Cultural (Colonial Zone)"), state: ebus) }
                Label(app.lang == .es ? weather.telefericoWeatherNoticeEs : weather.telefericoWeatherNoticeEn, systemImage: "cloud.bolt")
                    .font(.caption).foregroundStyle(Brand.subtle)
            }
            .padding(Space.l)
            .surface()
        }
    }

    private func row(lineId: String, title: String, state: LineNow) -> some View {
        let closeLabel = state.today.map { Clock.display($0.close) } ?? "—"
        let remaining: String = {
            if state.isOpen, let m = state.minutesToClose {
                return app.t("Cierra en ", "Closes in ") + Durations.short(m)
            }
            if let m = state.minutesToOpen {
                return app.t("Abre en ", "Opens in ") + Durations.short(m)
            }
            return app.t("Sin servicio", "No service")
        }()
        return HStack(spacing: Space.s) {
            LineGlyph(lineId: lineId, size: 17).foregroundStyle(app.color(forLine: lineId))
                .frame(width: 36, height: 36)
                .background(app.color(forLine: lineId).opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(app.t("Cierra \(closeLabel)", "Closes \(closeLabel)")).font(.caption).foregroundStyle(Brand.subtle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(state.isOpen ? app.t("Abierto", "Open") : app.t("Cerrado", "Closed"))
                    .font(.caption.bold()).foregroundStyle(state.isOpen ? Brand.ok : Brand.danger)
                Text(remaining).font(.caption).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct TopUpSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var customAmount: Double? = nil
    @FocusState private var amountFocused: Bool

    var body: some View {
        let options = TopUpOption.options(fares: app.service.fares, lang: app.lang)
        NavigationStack {
            List {
                Section(app.t("Planes y montos rápidos", "Quick amounts & passes")) {
                    ForEach(options) { o in
                        Button {
                            app.topUp(o)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(o.label).font(.headline)
                                    Text(o.badge).font(.caption).foregroundStyle(Brand.subtle)
                                }
                                Spacer()
                                Text("+" + Money.rd(o.creditedDOP)).bold().foregroundStyle(Brand.ok)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
                Section {
                    HStack(spacing: Space.s) {
                        ForEach([40.0, 60.0, 80.0], id: \.self) { amt in
                            Button(Money.rd(amt)) {
                                app.topUpCustom(amt)
                                dismiss()
                            }
                            .adaptiveGlassButton()
                            .font(.caption.weight(.semibold))
                        }
                    }
                    HStack {
                        LabeledContent(app.t("Otro monto", "Custom amount")) {
                            TextField("RD$20–7,000", value: $customAmount, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .focused($amountFocused)
                        }
                        Button(app.t("Anotar", "Record")) {
                            if let amt = customAmount, amt >= 20, amt <= 7000 {
                                app.topUpCustom(amt)
                                dismiss()
                            }
                        }
                        .adaptiveGlassButton(prominent: true)
                        .disabled((customAmount ?? 0) < 20 || (customAmount ?? 0) > 7000)
                    }
                } header: {
                    Text(app.t("Monto libre (RD$20 – RD$7,000)", "Custom amount (RD$20 – RD$7,000)"))
                } footer: {
                    Text(app.t("Anota aquí la recarga que hiciste en la boletería o el punto de recarga. La app no cobra ni recarga tarjetas reales.",
                               "Record the top-up you made at the booth or reload point. The app doesn't charge or reload real cards."))
                }
            }
            .navigationTitle(app.t("Anotar recarga", "Record top-up"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(app.t("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(app.t("Listo", "Done")) { amountFocused = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct AddCardSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var last4 = ""
    @State private var type: WalletCardType = .metro
    @State private var theme: CardTheme = .blue
    @State private var balance: Double = 0
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let preview = WalletLogic.newCard(title: title, last4: last4, type: type, theme: theme, balance: balance, lang: app.lang)
        NavigationStack {
            Form {
                Section { CardFace(card: preview).frame(minHeight: 200).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                Section {
                    TextField(app.t("Nombre (ej. Mi tarjeta Metro)", "Name (e.g. My Metro card)"), text: $title)
                    TextField(app.t("Últimos 4 dígitos", "Last 4 digits"), text: $last4)
                        .keyboardType(.numberPad)
                        .focused($fieldFocused)
                    Picker(app.t("Tipo", "Type"), selection: $type) {
                        ForEach(WalletCardType.allCases, id: \.self) { Text($0.label(app.lang)).tag($0) }
                    }
                    Picker(app.t("Color", "Color"), selection: $theme) {
                        ForEach(CardTheme.allCases, id: \.self) { t in
                            Label { Text(t.label(app.lang)) } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Color(hex: t.colors.from))
                            }.tag(t)
                        }
                    }
                    if type != .bank {
                        LabeledContent(app.t("Saldo actual", "Current balance")) {
                            TextField("RD$", value: $balance, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .focused($fieldFocused)
                        }
                        if !WalletLogic.validBalance(balance) {
                            Text(app.t("Revisa el saldo ingresado.", "Check the balance you entered.")).foregroundStyle(Brand.danger)
                        }
                    }
                } footer: {
                    Text(type == .bank
                         ? app.t("Las tarjetas bancarias sin contacto registran tus toques y la ventana SIT sin llevar saldo bancario en la app.",
                                   "Contactless bank cards track your taps and SIT window without storing a bank balance in the app.")
                         : app.t("Escribe el saldo que tiene tu tarjeta ahora. Se guarda solo en este teléfono; la app no se conecta con OPRET ni con tu banco.",
                                   "Enter your card's current balance. It's only stored on this phone; the app doesn't connect to OPRET or your bank."))
                }
            }
            .navigationTitle(app.t("Agregar tarjeta", "Add card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(app.t("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.t("Agregar", "Add")) {
                        app.addCard(WalletLogic.newCard(title: title, last4: last4, type: type, theme: theme, balance: balance, lang: app.lang))
                        dismiss()
                    }
                    .disabled(last4.filter(\.isNumber).isEmpty || (type != .bank && !WalletLogic.validBalance(balance)))
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(app.t("Listo", "Done")) { fieldFocused = false }
                }
            }
        }
    }
}

struct EditCardSheet: View {
    let card: WalletCard
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var last4: String
    @State private var type: WalletCardType
    @State private var theme: CardTheme
    @State private var balance: Double
    @FocusState private var fieldFocused: Bool

    init(card: WalletCard) {
        self.card = card
        _title = State(initialValue: card.title)
        _last4 = State(initialValue: card.last4)
        _type = State(initialValue: card.type)
        _theme = State(initialValue: card.theme)
        _balance = State(initialValue: card.balanceDOP)
    }

    var body: some View {
        let preview = WalletCard(
            id: card.id, type: type,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? app.t("Mi Tarjeta SIT", "My SIT Card") : title,
            last4: last4.filter(\.isNumber).isEmpty ? card.last4 : String(last4.filter(\.isNumber).suffix(4)),
            balanceDOP: type == .bank ? 0 : WalletLogic.normalizedBalance(balance),
            theme: theme
        )
        NavigationStack {
            Form {
                Section { CardFace(card: preview).frame(minHeight: 200).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                Section {
                    TextField(app.t("Nombre", "Name"), text: $title)
                    TextField(app.t("Últimos 4 dígitos", "Last 4 digits"), text: $last4)
                        .keyboardType(.numberPad)
                        .focused($fieldFocused)
                    Picker(app.t("Tipo", "Type"), selection: $type) {
                        ForEach(WalletCardType.allCases, id: \.self) { Text($0.label(app.lang)).tag($0) }
                    }
                    Picker(app.t("Color", "Color"), selection: $theme) {
                        ForEach(CardTheme.allCases, id: \.self) { t in
                            Label { Text(t.label(app.lang)) } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Color(hex: t.colors.from))
                            }.tag(t)
                        }
                    }
                    if type != .bank {
                        LabeledContent(app.t("Saldo anotado", "Recorded balance")) {
                            TextField("RD$", value: $balance, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .focused($fieldFocused)
                        }
                        if !WalletLogic.validBalance(balance) {
                            Text(app.t("Revisa el saldo ingresado.", "Check the balance you entered.")).foregroundStyle(Brand.danger)
                        }
                    }
                }
            }
            .navigationTitle(app.t("Editar tarjeta", "Edit card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(app.t("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.t("Guardar", "Save")) {
                        app.updateCard(card.id, title: title, last4: last4, type: type, theme: theme, balance: balance)
                        dismiss()
                    }
                    .disabled(last4.filter(\.isNumber).isEmpty || (type != .bank && !WalletLogic.validBalance(balance)))
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(app.t("Listo", "Done")) { fieldFocused = false }
                }
            }
        }
    }
}
