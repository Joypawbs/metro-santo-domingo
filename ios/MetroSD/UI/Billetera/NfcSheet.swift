import SwiftUI

/// Registro manual de pasaje: descuenta la tarifa oficial de la tarjeta anotada o activa
/// la ventana SIT de 90 minutos. No lee ni cobra tarjetas reales.
struct NfcSheet: View {
    enum Phase: Equatable { case ready, done(Double), failed(String) }
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var scenario: NfcScenario = .metro
    @State private var phase: Phase = .ready
    @State private var stationId = "L1_JUAN_PABLO_DUARTE"

    private var station: String { app.red.station(stationId)?.officialName ?? "—" }
    private var recorded: Bool {
        if case .done = phase { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content.padding(Space.m)
            }
            .navigationTitle(app.t("Registrar pasaje", "Log ride"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.t("Cerrar", "Close")) { dismiss() } } }
            .onChangeCompat(of: phase) { p in
                if case .done = p { Haptics.success() }
                if case .failed = p { Haptics.error() }
            }
        }
        .presentationDetents([.large])
    }

    private var content: some View {
        VStack(spacing: Space.l) {
            Label(app.t("Registro personal · no realiza cobros reales", "Personal log · does not charge real cards"), systemImage: "info.circle.fill")
                .font(.footnote.bold())
                .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                .adaptiveGlass(.regular, in: Capsule())

            if let card = app.selectedCard {
                CardFace(card: card).frame(minHeight: 190)
                statusCard
                if !recorded { entryOptions }
                if card.type == .bank {
                    Text(app.t("Tarjeta bancaria: anota tu paso y la ventana SIT sin llevar saldo bancario en la app.",
                               "Bank card: logs your ride and SIT window without tracking a bank balance in the app."))
                        .font(.caption).foregroundStyle(Brand.subtle).multilineTextAlignment(.center)
                }
                Button {
                    if recorded { dismiss() } else { logEntry() }
                } label: {
                    Label(recorded ? app.t("Listo", "Done") : app.t("Registrar entrada", "Log entry"),
                          systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton(prominent: true)
                .controlSize(.large)
                .disabled(!recorded && app.red.station(stationId) == nil)
            } else {
                EmptyStateView(app.t("Sin tarjetas", "No cards"), systemImage: "creditcard",
                                       description: Text(app.t("Agrega una tarjeta en la Billetera para llevar el control de tus pasajes y saldo.",
                                                               "Add a card in Wallet to track your rides and balance.")))
                Button(app.t("Ir a la Billetera", "Go to Wallet")) { app.tab = .billetera; dismiss() }
                    .adaptiveGlassButton(prominent: true)
            }
        }
    }

    private var entryOptions: some View {
        VStack(spacing: Space.s) {
            StationPicker(title: app.t("Estación o parada", "Station or stop"), selection: $stationId)
            Divider()
            Picker(app.t("Tarifa", "Fare"), selection: $scenario) {
                ForEach(NfcScenario.allCases, id: \.self) { s in
                    Text("\(s.title(app.lang)) · \(Money.rd(s.cost(fares: app.service.fares)))").tag(s)
                }
            }
            .pickerStyle(.menu)
        }
        .padding(Space.m)
        .surface()
        .onChangeCompat(of: stationId) { _ in phase = .ready }
        .onChangeCompat(of: scenario) { _ in phase = .ready }
    }

    private var statusCard: some View {
        let fare = scenario.cost(fares: app.service.fares)
        return HStack(spacing: Space.m) {
            Group {
                switch phase {
                case .ready:
                    Image(systemName: "ticket.fill").foregroundStyle(.tint)
                case .done:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.ok)
                case .failed:
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.danger)
                }
            }
            .font(.title2)
            .frame(width: 44, height: 44)
            .background(Color(.tertiarySystemFill), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                switch phase {
                case .ready:
                    Text(app.t("Listo para registrar · \(Money.rd(fare))", "Ready to log · \(Money.rd(fare))"))
                        .font(.subheadline.weight(.semibold))
                    Text(app.t("Anota tu entrada al pasar por \(station)", "Log your entry passing through \(station)"))
                        .font(.caption).foregroundStyle(Brand.subtle)
                case .done(let charged):
                    Text(app.t("Pasaje registrado · \(Money.rd(charged))", "Ride logged · \(Money.rd(charged))"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ok)
                    Text(app.t("Guardado en el historial de \(station)", "Saved to activity for \(station)"))
                        .font(.caption).foregroundStyle(Brand.subtle)
                case .failed(let msg):
                    Text(msg).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.danger)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.m)
        .surface(Radius.small)
    }

    private func logEntry() {
        guard !recorded, app.red.station(stationId) != nil else { return }
        guard let r = app.simulateTap(scenario, stationName: station) else {
            phase = .failed(app.t("Sin tarjeta", "No card"))
            return
        }
        phase = r.success ? .done(r.charged) : .failed(r.error ?? app.t("No se pudo registrar el pasaje.", "Couldn't log the ride."))
    }
}
