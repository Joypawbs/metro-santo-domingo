import SwiftUI

/// Pago NFC: SIMULACIÓN. Muestra cómo funciona el cobro en el torniquete y lo anota en tu
/// tarjeta de la app. No lee ni cobra tarjetas reales.
struct NfcSheet: View {
    enum Phase: Equatable { case ready, reading, done(Double), failed(String) }
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var scenario: NfcScenario = .metro
    @State private var phase: Phase = .ready
    @State private var station = "Juan Pablo Duarte"

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.l) {
                Label(app.t("Simulación: no se cobra nada real", "Simulation: nothing real is charged"), systemImage: "exclamationmark.shield")
                    .font(.footnote.bold())
                    .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                    .glassEffect(.regular.tint(.orange.opacity(0.35)), in: .capsule)

                if let card = app.selectedCard {
                    CardFace(card: card).frame(height: 190)
                    reader
                    Picker(app.t("Torniquete", "Gate"), selection: $scenario) {
                        ForEach(NfcScenario.allCases, id: \.self) { s in
                            Text("\(s.title(app.lang)) · \(Money.rd(s.cost))").tag(s)
                        }
                    }
                    .pickerStyle(.menu)
                    StationPickerMenu(selection: $station)
                    Button {
                        Task { await tap() }
                    } label: {
                        Label(app.t("Acercar al lector", "Tap the reader"), systemImage: "wave.3.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(phase == .reading)
                } else {
                    ContentUnavailableView(app.t("Sin tarjetas", "No cards"), systemImage: "creditcard",
                                           description: Text(app.t("Agrega una tarjeta en la Billetera para probar la simulación.",
                                                                   "Add a card in the Wallet to try the simulation.")))
                    Button(app.t("Ir a la Billetera", "Go to Wallet")) { app.tab = .billetera; dismiss() }
                        .buttonStyle(.glassProminent)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.m)
            .navigationTitle(app.t("Pagar con NFC", "Pay with NFC"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.t("Cerrar", "Close")) { dismiss() } } }
            .sensoryFeedback(.success, trigger: phase) { _, new in if case .done = new { return true } else { return false } }
            .sensoryFeedback(.error, trigger: phase) { _, new in if case .failed = new { return true } else { return false } }
        }
        .presentationDetents([.large])
    }

    private var reader: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(Color.accentColor.opacity(0.35 - Double(i) * 0.1), lineWidth: 2)
                    .frame(width: 70 + CGFloat(i) * 34, height: 70 + CGFloat(i) * 34)
                    .scaleEffect(phase == .reading ? 1.15 : 1)
                    .animation(phase == .reading ? .easeInOut(duration: 0.7).repeatForever().delay(Double(i) * 0.15) : .default, value: phase)
            }
            Group {
                switch phase {
                case .ready: Image(systemName: "wave.3.right").foregroundStyle(.tint)
                case .reading: ProgressView()
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.ok)
                case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.danger)
                }
            }
            .font(.system(size: 36))
            .frame(width: 70, height: 70)
            .glassEffect(.regular, in: .circle)
        }
        .frame(height: 150)
        .overlay(alignment: .bottom) {
            Group {
                switch phase {
                case .ready: Text(app.t("Listo para validar", "Ready to validate"))
                case .reading: Text(app.t("Leyendo…", "Reading…"))
                case .done(let charged): Text(app.t("Validado · \(Money.rd(charged))", "Validated · \(Money.rd(charged))")).bold()
                case .failed(let msg): Text(msg).foregroundStyle(Brand.danger)
                }
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
            .offset(y: 24)
        }
        .padding(.bottom, Space.l)
    }

    private func tap() async {
        phase = .reading
        try? await Task.sleep(for: .seconds(1.1))
        guard let r = app.simulateTap(scenario, stationName: station) else { phase = .failed(app.t("Sin tarjeta", "No card")); return }
        phase = r.success ? .done(r.charged) : .failed(r.error ?? app.t("No se pudo completar el pago NFC.", "NFC payment failed."))
    }
}

/// Estación del torniquete simulado (por nombre)
private struct StationPickerMenu: View {
    @Binding var selection: String
    @Environment(AppState.self) private var app

    var body: some View {
        Picker(app.t("Estación", "Station"), selection: $selection) {
            ForEach(app.red.stations) { Text($0.officialName).tag($0.officialName) }
        }
        .pickerStyle(.menu)
    }
}
