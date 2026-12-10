import SwiftUI

@main
struct MetroSDApp: App {
    @StateObject private var app: AppState

    init() {
        // Argumentos de arranque para las capturas del CI (simctl launch … -tab ruta)
        let args = LaunchArgs()
        if args.has("-reiniciar"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        let state = AppState()
        if let tab = args.value("-tab").flatMap(AppTab.init(rawValue:)) { state.tab = tab }
        if let lang = args.value("-idioma").flatMap(Lang.init(rawValue:)) { state.lang = lang }
        if let q = args.value("-pregunta") { state.pendingQuestion = q }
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
        state.launchSheet = args.value("-abrir")
        _app = StateObject(wrappedValue: state)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .preferredColorScheme(app.theme.scheme)
                // Rango, no tamaño fijo: el ajuste de la app es el mínimo y el texto del sistema puede ir más allá
                .dynamicTypeSize(app.textScale.dynamicType ... .accessibility3)
                .environment(\.locale, Locale(identifier: app.lang == .es ? "es_DO" : "en_US"))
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
