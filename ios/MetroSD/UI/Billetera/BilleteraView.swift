import SwiftUI

/// Billetera: tus tarjetas (sin datos inventados), recargas anotadas, pago NFC simulado,
/// monitor de último tren e historial. La otra mitad es Tarifas y ventana de 90 minutos.
struct BilleteraView: View {
    enum Part: String, CaseIterable { case cards, fares }
    @EnvironmentObject private var app: AppState
    /// -tarifas abre la segunda mitad (capturas del CI)
    @State private var section: Part = LaunchArgs().has("-tarifas") ? .fares : .cards
    @State private var showTopUp = false
    @State private var showAddCard = false
    @State private var confirmDelete: WalletCard?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Picker("", selection: $section) {
                    Text(app.t("Mis tarjetas", "My cards")).tag(Part.cards)
                    Text(app.t("Tarifas y 90 min", "Fares & 90 min")).tag(Part.fares)
                }
                .pickerStyle(.segmented)

                if section == .cards { cardsSection } else { TarifasView() }
            }
            .padding(Space.m)
        }
        .tabBarClearance()
        .navigationTitle(app.t("Billetera", "Wallet"))
        .toolbar { SettingsToolbarButton() }
        .sheet(isPresented: $showTopUp) { TopUpSheet() }
        .sheet(isPresented: $showAddCard) { AddCardSheet() }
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
            // Agregar otra tarjeta queda aparte y con nombre: no se confunde con Recargar
            HStack {
                Text(app.t("\(app.cards.count) tarjeta(s) anotada(s)", "\(app.cards.count) card(s) recorded"))
                    .font(.footnote.weight(.medium)).foregroundStyle(Brand.subtle)
                Spacer()
                Button(app.t("Agregar tarjeta", "Add card"), systemImage: "plus.rectangle.on.rectangle") { showAddCard = true }
                    .font(.footnote.weight(.semibold))
            }
            deck
            cardActions
        }
        LastTrainMonitor()
        history
    }

    private var deck: some View {
        return TabView(selection: Binding(get: { app.selectedCard?.id ?? "" }, set: { app.selectedCardId = $0 })) {
            ForEach(app.cards) { card in
                CardFace(card: card)
                    .padding(.horizontal, 2)
                    .tag(card.id)
                    .contextMenu {
                        Button(app.t("Quitar tarjeta", "Remove card"), systemImage: "trash", role: .destructive) { confirmDelete = card }
                    }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: app.cards.count > 1 ? .always : .never))
        .frame(height: 215)
    }

    private var cardActions: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                Button { app.sheet = .nfc } label: {
                    Label(app.t("Pagar NFC", "Pay NFC"), systemImage: "wave.3.right").frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton(prominent: true)
                Button { showTopUp = true } label: {
                    Label(app.t("Anotar recarga", "Record top-up"), systemImage: "banknote").frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()
            }
            // Los dos botones a la misma altura: el texto se achica un poco antes de partirse
            .lineLimit(1)
            .minimumScaleFactor(0.8)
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

    var body: some View {
        let c = card.theme.colors
        let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
        VStack(alignment: .leading) {
            HStack {
                Group {
                    if card.type == .bank { Image(systemName: "creditcard.fill").resizable().scaledToFit() }
                    else { Image("MetroM").resizable().renderingMode(.template).scaledToFit() }
                }
                .frame(width: 30, height: 30)
                Spacer()
                Text(card.type.network).font(.caption.bold()).tracking(1.5)
            }
            Spacer()
            Text(card.title).font(.headline)
            Text(card.type.subtitle).font(.caption).opacity(0.92)
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.t("Saldo anotado", "Recorded balance")).font(.caption2).opacity(0.92)
                    Text(Money.rd(card.balanceDOP)).font(.title.bold()).monospacedDigit().contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(app.t("\(Int(card.balanceDOP / Double(app.red.fareRules.metroSingle.amountDOP))) viajes", "\(Int(card.balanceDOP / Double(app.red.fareRules.metroSingle.amountDOP))) trips")).font(.caption.bold())
                    Text(card.maskedSerial).font(.caption.weight(.semibold)).monoCompat()
                }
            }
        }
        .foregroundStyle(.white)
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(LinearGradient(colors: [Color(hex: c.from), Color(hex: c.to)], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(RadialGradient(colors: [Color(hex: c.accent).opacity(0.45), .clear], center: .topTrailing, startRadius: 0, endRadius: 240))
        }
        .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 1) }
        .shadow(color: Color(hex: c.from).opacity(0.35), radius: 12, y: 6)
        .accessibilityElement(children: .combine)
    }
}

/// Monitor de último tren (hora de Santo Domingo)
struct LastTrainMonitor: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let s = Commuter.serviceStatus(now: ctx.date, lang: app.lang)
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(title: app.t("Último tren", "Last train"), subtitle: app.t("Hora de Santo Domingo", "Santo Domingo time")) {
                    Text(Clock.display(s.astTimeFormatted)).font(.title3.bold()).monospacedDigit()
                }
                row(lineId: "L1", title: "Metro L1 / L2", open: s.metroOpen, closing: s.metroClosingLabel, remaining: s.metroRemainingText)
                row(lineId: "T1", title: "Teleférico T1 / T2", open: s.telefericoOpen, closing: s.telefericoClosingLabel, remaining: s.telefericoRemainingText)
                Label(app.lang == .es ? s.telefericoWeatherNoticeEs : s.telefericoWeatherNoticeEn, systemImage: "cloud.bolt")
                    .font(.caption).foregroundStyle(Brand.subtle)
            }
            .padding(Space.m)
            .surface()
        }
    }

    private func row(lineId: String, title: String, open: Bool, closing: String, remaining: String) -> some View {
        HStack {
            LineGlyph(lineId: lineId, size: 20).foregroundStyle(lineId.hasPrefix("T") ? Brand.telefericoRed : Brand.metro)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(app.t("Cierra \(Clock.display(closing))", "Closes \(Clock.display(closing))")).font(.caption).foregroundStyle(Brand.subtle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(open ? app.t("Abierto", "Open") : app.t("Cerrado", "Closed"))
                    .font(.caption.bold()).foregroundStyle(open ? Brand.ok : Brand.danger)
                Text(remaining).font(.caption).monospacedDigit()
            }
        }
    }
}

struct TopUpSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(TopUpOption.all) { o in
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
                } footer: {
                    Text(app.t("Anota aquí la recarga que hiciste en la boletería o el punto de recarga. La app no cobra ni recarga tarjetas reales.",
                               "Record the top-up you made at the booth or reload point. The app doesn't charge or reload real cards."))
                }
            }
            .navigationTitle(app.t("Anotar recarga", "Record top-up"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.t("Cancelar", "Cancel")) { dismiss() } } }
        }
        .presentationDetents([.medium])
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

    var body: some View {
        let preview = WalletLogic.newCard(title: title, last4: last4, type: type, theme: theme, balance: balance)
        NavigationStack {
            Form {
                Section { CardFace(card: preview).frame(height: 200).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                Section {
                    TextField(app.t("Nombre (ej. Mi tarjeta Metro)", "Name (e.g. My Metro card)"), text: $title)
                    TextField(app.t("Últimos 4 dígitos", "Last 4 digits"), text: $last4).keyboardType(.numberPad)
                    Picker(app.t("Tipo", "Type"), selection: $type) {
                        ForEach(WalletCardType.allCases, id: \.self) { Text($0.label(app.lang)).tag($0) }
                    }
                    Picker(app.t("Color", "Color"), selection: $theme) {
                        ForEach(CardTheme.allCases, id: \.self) { t in
                            Label { Text(t.rawValue.capitalized) } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Color(hex: t.colors.from))
                            }.tag(t)
                        }
                    }
                    LabeledContent(app.t("Saldo actual", "Current balance")) {
                        TextField("RD$", value: $balance, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text(app.t("Escribe el saldo que tiene tu tarjeta ahora. Se guarda solo en este teléfono; la app no se conecta con OPRET ni con tu banco.",
                               "Enter your card's current balance. It's only stored on this phone; the app doesn't connect to OPRET or your bank."))
                }
            }
            .navigationTitle(app.t("Agregar tarjeta", "Add card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(app.t("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.t("Agregar", "Add")) {
                        app.addCard(WalletLogic.newCard(title: title, last4: last4, type: type, theme: theme, balance: balance))
                        dismiss()
                    }
                    .disabled(last4.filter(\.isNumber).isEmpty)
                }
            }
        }
    }
}
