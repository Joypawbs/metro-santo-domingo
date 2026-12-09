import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab(app.t("Mapa", "Map"), systemImage: "map.fill", value: AppTab.mapa) { MapaView() }
            Tab(app.t("Ruta", "Route"), systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill", value: AppTab.ruta) {
                NavigationStack { RutaView() }
            }
            Tab(app.t("Billetera", "Wallet"), systemImage: "wallet.bifold.fill", value: AppTab.billetera) {
                NavigationStack { BilleteraView() }
            }
            Tab(app.t("Estaciones", "Stations"), systemImage: "list.bullet.rectangle.fill", value: AppTab.estaciones) {
                NavigationStack { EstacionesView() }
            }
            Tab(app.t("Asistente", "Assistant"), systemImage: "sparkles", value: AppTab.asistente) {
                NavigationStack { AsistenteView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // La ventana SIT de 90 minutos queda a mano en todas las pestañas mientras corre
        .modifier(WindowAccessoryModifier(active: app.timerStartedAt != nil))
        .sheet(item: $app.sheet) { sheet in
            switch sheet {
            case .settings: NavigationStack { AjustesView() }
            case .transparency: NavigationStack { TransparenciaView() }
            case .privacy: NavigationStack { PrivacidadView() }
            case .nfc: NfcSheet()
            case .station(let id):
                if let st = app.red.station(id) { StationSheet(station: st) }
            }
        }
        .overlay(alignment: .top) { ToastView() }
        .task {
            if let name = app.launchSheet {
                app.launchSheet = nil
                try? await Task.sleep(for: .milliseconds(400))
                app.sheet = AppSheet(launchName: name, station: app.selectedStationId)
            }
        }
    }
}

/// Accesorio de la barra de pestañas: cuenta regresiva de la tarifa integrada
struct WindowAccessory: View {
    @Environment(AppState.self) private var app
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = app.windowStatus(at: ctx.date)
            let color: Color = switch s.urgency {
            case .critical5, .expired: Brand.danger
            case .warning15: Brand.warn
            case .normal: Brand.ok
            }
            Button { app.tab = .billetera } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: s.isActive ? "timer" : "timer.circle")
                        .foregroundStyle(color)
                        .symbolEffect(.pulse, isActive: s.urgency == .critical5)
                    if placement == .inline {
                        Text(s.isActive ? s.remainingFormatted : app.t("Vencida", "Expired")).monospacedDigit().font(.subheadline.bold())
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(app.t("Ventana SIT", "SIT window")).font(.caption2).foregroundStyle(.secondary)
                            Text(s.isActive ? s.remainingFormatted : app.t("Vencida", "Expired"))
                                .font(.subheadline.bold()).monospacedDigit().contentTransition(.numericText(countsDown: true))
                        }
                        Spacer()
                        Gauge(value: Double(s.progressPercent), in: 0...100) { EmptyView() }
                            .gaugeStyle(.accessoryLinearCapacity)
                            .tint(color)
                            .frame(width: 70)
                    }
                }
                .padding(.horizontal, Space.m)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.t("Ventana SIT: quedan \(s.remainingFormatted)", "SIT window: \(s.remainingFormatted) left"))
        }
    }
}

struct ToastView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let msg = app.toast {
            Text(msg)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(msg)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Botón de ajustes de la barra de navegación (todas las pestañas)
struct SettingsToolbarButton: ToolbarContent {
    @Environment(AppState.self) private var app

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { app.sheet = .settings } label: { Image(systemName: "gearshape") }
                .accessibilityLabel(app.t("Ajustes", "Settings"))
        }
        // La barra ya pone el vidrio: aquí solo va la M en el color de acento
        ToolbarItem(placement: .topBarLeading) {
            Image("MetroM").resizable().renderingMode(.template).scaledToFit()
                .frame(width: 22, height: 22).foregroundStyle(.tint)
                .accessibilityLabel("Metro SD")
        }
    }
}

/// iOS 26.1 permite ocultar el accesorio con isEnabled; en 26.0 solo se agrega mientras corre
private struct WindowAccessoryModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: active) { WindowAccessory() }
        } else if active {
            content.tabViewBottomAccessory { WindowAccessory() }
        } else {
            content
        }
    }
}
