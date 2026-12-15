import SwiftUI

@main
struct MetroSDApp: App {
    @StateObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    private let offline: Bool

    init() {
        #if DEBUG
        // Argumentos de arranque para las capturas del CI (simctl launch … -tab ruta)
        let args = LaunchArgs()
        if args.has("-reiniciar"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        // Las capturas usan los datos empaquetados de esta compilación (-sinRed)
        let isOffline = args.has("-sinRed")
        #else
        let isOffline = false
        #endif
        offline = isOffline

        let red = offline ? TransitNetwork.bundled : ServiceSync.initialNetwork()
        let state = AppState(red: red, service: offline ? .bundled : ServiceSync.initialService(for: red))

        #if DEBUG
        if let tab = args.value("-tab").flatMap(AppTab.init(rawValue:)) { state.tab = tab }
        if let lang = args.value("-idioma").flatMap(Lang.init(rawValue:)) { state.lang = lang }
        if let q = args.value("-pregunta") {
            state.pendingQuestion = q
            state.aiCloudConsent = true
        }
        if let st = args.value("-estacion") { state.selectedStationId = st }
        if args.has("-ventana") { state.timerStartedAt = Date().addingTimeInterval(-25 * 60) }
        if args.has("-tarjetaPrueba"), state.cards.isEmpty {
            // Solo para la captura del CI: una tarjeta con nombre que deja claro que es de prueba
            state.addCard(WalletLogic.newCard(title: "Tarjeta de prueba (CI)", last4: "0000", type: .metro,
                                              theme: .blue,
                                              balance: args.value("-saldo").flatMap(Double.init) ?? 105))
            state.toast = nil
        }
        // Capturas del CI: modo "Más grande y claro" y la ruta actual dibujada en el mapa
        if args.has("-claro") { state.clearMode = true }
        if args.has("-rutaEnMapa") { state.mapRoute = state.currentRoute; state.tab = .mapa }
        // Capturas del CI: un momento fijo (-hora 2026-12-14T08:15:00-04:00), panel de servicio abierto y filtro de pago bancario
        if let h = args.value("-hora"), let d = ISO8601DateFormatter().date(from: h) { state.clockOffset = d.timeIntervalSinceNow }
        if args.has("-servicio") { state.servicePanelExpanded = true }
        if args.has("-filtroTarjeta") { state.contactlessOnly = true }
        state.launchSheet = args.value("-abrir")
        #endif

        _app = StateObject(wrappedValue: state)
        // Frases de Siri con el nombre de cada estación ("¿Cómo llego a Mamá Tingó…?")
        MetroShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay { WidgetGalleryOverlay() }
                .environmentObject(app)
                .preferredColorScheme(app.theme.scheme)
                // Rango, no tamaño fijo: el ajuste de la app es el mínimo y el texto del sistema puede ir más allá
                .dynamicTypeSize(app.textScale.dynamicType ... .accessibility3)
                .environment(\.locale, Locale(identifier: app.lang == .es ? "es_DO" : "en_US"))
                .task { if !offline { await ServiceSync.refresh(app) } }
                .onChangeCompat(of: scenePhase) { phase in
                    if phase == .active, !offline { Task { await ServiceSync.refresh(app) } }
                }
                .onOpenURL { app.handleDeepLink($0) }
        }
    }
}

struct LaunchArgs {
    let all = ProcessInfo.processInfo.arguments
    func has(_ flag: String) -> Bool { all.contains(flag) }
    func value(_ flag: String) -> String? {
        guard let i = all.firstIndex(of: flag), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
}
