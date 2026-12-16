import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase

    /// wallet.bifold es de iOS 17
    private static var walletSymbol: String {
        if #available(iOS 17, *) { return "wallet.bifold.fill" }
        return "creditcard.fill"
    }

    var body: some View {
        // tabItem funciona de iOS 16 a 27 (Tab es de iOS 18); en iOS 26 la barra sale igual en vidrio
        TabView(selection: $app.tab) {
            MapaView()
                .tabItem { Label(app.t("Mapa", "Map"), systemImage: "map.fill") }.tag(AppTab.mapa)
            NavigationStack { RutaView() }
                .tabItem { Label(app.t("Ruta", "Route"), systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill") }.tag(AppTab.ruta)
            NavigationStack { BilleteraView() }
                .tabItem { Label(app.t("Billetera", "Wallet"), systemImage: Self.walletSymbol) }.tag(AppTab.billetera)
            NavigationStack { EstacionesView() }
                .tabItem { Label(app.t("Estaciones", "Stations"), systemImage: "list.bullet.rectangle.fill") }.tag(AppTab.estaciones)
            NavigationStack { AsistenteView() }
                .tabItem { Label(app.t("Asistente", "Assistant"), systemImage: "sparkles") }.tag(AppTab.asistente)
        }
        .tabBarMinimizeCompat()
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
        // Widgets y Live Activity al día al volver a la app (la ventana pudo vencer mientras tanto)
        .onChangeCompat(of: scenePhase) { if $0 == .active { app.refreshWidgetsAndLiveActivity() } }
        .task {
            app.refreshWidgetsAndLiveActivity()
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
    @EnvironmentObject private var app: AppState
    /// En línea (barra encogida) solo se ve el tiempo
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = app.windowStatus(at: app.now(ctx.date))
            let color: Color = switch s.urgency {
            case .critical5, .expired: Brand.danger
            case .warning15: Brand.warn
            case .normal: Brand.ok
            }
            HStack(spacing: Space.xs) {
            Button { app.tab = .billetera } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: s.isActive ? "timer" : "timer.circle")
                        .foregroundStyle(color)
                        .pulseCompat(s.urgency == .critical5)
                    if compact {
                        // En línea solo cabe una palabra: "SIT" deja claro qué cuenta el reloj
                        Text("SIT").font(.caption.weight(.semibold)).foregroundStyle(Brand.subtle)
                        Text(s.isActive ? s.remainingFormatted : app.t("Vencida", "Expired")).monospacedDigit().font(.subheadline.bold())
                    } else {
                        // Una sola línea (antes dos): la franja se lee de un vistazo y pesa menos sobre la lista
                        Text(app.t("Ventana SIT", "SIT window")).font(.footnote.weight(.medium)).foregroundStyle(Brand.subtle)
                        Text(s.isActive ? s.remainingFormatted : app.t("Vencida", "Expired"))
                            .font(.subheadline.bold()).monospacedDigit().contentTransition(.numericText(countsDown: true))
                        Spacer(minLength: Space.s)
                        Gauge(value: Double(s.progressPercent), in: 0...100) { EmptyView() }
                            .gaugeStyle(.accessoryLinearCapacity)
                            .tint(color)
                            .frame(width: 56)
                    }
                }
                .padding(.leading, Space.m)
                .padding(.trailing, s.isActive ? Space.m : 0)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(s.isActive
                                ? app.t("Ventana SIT: quedan \(s.remainingFormatted)", "SIT window: \(s.remainingFormatted) left")
                                : app.t("Ventana SIT vencida", "SIT window expired"))
                // Vencida ya no sirve de nada: se puede quitar sin ir a la billetera
                if !s.isActive {
                    Button { Motion.run { app.resetWindow() } } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Brand.subtle)
                            .frame(minWidth: 32, minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, Space.xs)
                    .accessibilityLabel(app.t("Quitar ventana vencida", "Dismiss expired window"))
                }
            }
        }
    }
}

struct ToastView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        if let msg = app.toast {
            Text(msg)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .adaptiveGlass(.regular, in: Capsule())
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(msg)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Botón de ajustes de la barra de navegación (todas las pestañas)
struct SettingsToolbarButton: ToolbarContent {
    @EnvironmentObject private var app: AppState

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button { app.sheet = .settings } label: { Image(systemName: "gearshape") }
                .accessibilityLabel(app.t("Ajustes", "Settings"))
        }
        // Emblema propio de Movilízate RD en la esquina izquierda
        ToolbarItem(placement: .navigationBarLeading) {
            Image("AppLogo").resizable().scaledToFill()
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityLabel("Movilízate RD")
        }
    }
}

/// Ventana SIT encima de la barra de pestañas:
/// - iOS 26.1 o más: accesorio de la barra, que se oculta con isEnabled sin reconstruir TabView
/// - antes de iOS 26.1 (incluido iOS 26.0): píldora flotante sobre la barra
private struct WindowAccessoryModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: active) { PlacedWindowAccessory() }
        } else {
            content.overlay(alignment: .bottom) {
                if active {
                    // Píldora compacta a la derecha (no a todo el ancho): tapa mucho menos la lista
                    WindowAccessory(compact: true)
                        .frame(height: 40)
                        .adaptiveGlass(in: Capsule())
                        .padding(.horizontal, Space.m)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        // Alto de la barra de pestañas clásica (49) más aire
                        .padding(.bottom, 58)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
}

/// Lee si el accesorio está en línea (barra encogida) o expandido; ese dato es de iOS 26
@available(iOS 26, *)
private struct PlacedWindowAccessory: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View { WindowAccessory(compact: placement == .inline) }
}
