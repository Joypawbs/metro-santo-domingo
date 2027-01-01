import SwiftUI
import Combine

enum AppTab: String, CaseIterable, Codable, Hashable {
    case mapa, ruta, billetera, estaciones, asistente
}

enum ThemeChoice: String, CaseIterable, Codable {
    case system, light, dark
    var scheme: ColorScheme? { self == .light ? .light : (self == .dark ? .dark : nil) }
}

/// Tamaño de letra de la web (100 / 115 / 130 %) llevado a Dynamic Type
enum TextScale: Int, CaseIterable, Codable {
    case normal = 100, large = 115, xlarge = 130
    var dynamicType: DynamicTypeSize { self == .normal ? .large : (self == .large ? .xLarge : .xxLarge) }
}

enum AppSheet: Identifiable, Hashable {
    case settings, transparency, privacy, nfc, station(String)
    var id: String {
        switch self {
        case .settings: "settings"; case .transparency: "transparency"; case .privacy: "privacy"; case .nfc: "nfc"
        case .station(let s): "station-\(s)"
        }
    }

    init?(launchName: String, station: String?) {
        switch launchName {
        case "ajustes": self = .settings
        case "transparencia": self = .transparency
        case "privacidad": self = .privacy
        case "nfc": self = .nfc
        case "estacion": self = .station(station ?? "L1_JUAN_PABLO_DUARTE")
        default: return nil
        }
    }
}

struct SavedRoute: Codable, Hashable, Identifiable {
    var id = UUID()
    var label: String
    var originId: String
    var destinationId: String
    var stepFree: Bool
    var busCorridor: Bool
    var savedAt = Date()
}

/// Validación de una estación con el GPS del teléfono (se guarda solo aquí)
struct StationValidation: Codable, Hashable, Identifiable {
    var id = UUID()
    var stationId: String
    var distanceMeters: Int
    var notes: String
    var date = Date()
    /// Dentro de 150 m de la coordenada publicada
    var isConsistent: Bool { distanceMeters <= 150 }
}

struct ChatMessage: Codable, Hashable, Identifiable {
    var id = UUID()
    var fromUser: Bool
    var text: String
    var links: [GroundingLink] = []
    var routeStationIds: [String]? = nil
    var routeIncludeBusCorridor: Bool? = nil
    var routeRequireStepFree: Bool? = nil
    var source: String? = nil
    /// Por qué respondió el motor local (los chats guardados antes no lo traen: queda nil)
    var fallback: FallbackReason? = nil
    var date = Date()
}

/// Pedido de ruta a pie hacia una estación (el `id` distinto dispara aunque sea la misma estación)
struct WalkingRequest: Equatable {
    let id = UUID()
    let station: Station
    var from: Coordinates? = nil
}

/// Caminata calculada hasta la estación de origen ("Desde aquí") para estimar puerta a puerta
struct OriginWalk: Equatable {
    let stationId: String
    let distanceMeters: Int
    let walkingMinutes: Int
}

/// Seguimiento paso a paso de un viaje iniciado por el usuario
struct ActiveTrip: Equatable {
    let route: TransitRoute
    var currentIndex: Int = 0
    var startedAt: Date = .now

    var currentStation: Station {
        route.orderedStations[min(max(0, currentIndex), route.orderedStations.count - 1)]
    }

    var nextStation: Station? {
        currentIndex + 1 < route.orderedStations.count ? route.orderedStations[currentIndex + 1] : nil
    }

    var remainingStops: Int { max(0, route.orderedStations.count - 1 - currentIndex) }

    var remainingMinutes: Int {
        guard currentIndex < route.segments.count else { return 0 }
        let sum = route.segments[currentIndex...].reduce(0.0) { $0 + $1.minutes }
        return Int(sum.rounded(.up))
    }

    var nextTransferStopIndex: Int? {
        guard currentIndex < route.segments.count else { return nil }
        return (currentIndex..<route.segments.count).first { route.segments[$0].isTransfer }
    }

    var stopsUntilNextTransfer: Int? {
        nextTransferStopIndex.map { max(0, $0 - currentIndex) }
    }
}

@MainActor
final class AppState: ObservableObject {
    let red: TransitNetwork

    // Interfaz
    @Published var tab: AppTab = .mapa
    @Published var lang: Lang {
        didSet {
            LocalStore.save(lang, "lang")
            if oldValue != lang, let start = timerStartedAt, windowStatus(at: .now).isActive {
                Task { await WindowAlerts.schedule(start: start, windowMinutes: windowMinutes, lang: lang, requestPermission: false) }
            }
        }
    }
    @Published var theme: ThemeChoice { didSet { LocalStore.save(theme, "theme") } }
    @Published var textScale: TextScale {
        didSet {
            LocalStore.save(textScale, "textScale")
            if textScale != .xlarge && clearMode { clearMode = false }
        }
    }
    /// "Más grande y claro": texto al 130 % (o más si el sistema lo pide) y la ruta con lo esencial primero
    @Published var clearMode: Bool {
        didSet {
            LocalStore.save(clearMode, "clearMode")
            if clearMode { textScale = .xlarge } else if oldValue, textScale == .xlarge { textScale = .normal }
        }
    }
    @Published var toast: String?
    /// Hoja abierta sobre cualquier pestaña
    @Published var sheet: AppSheet?
    /// Hoja pedida por el argumento -abrir (se abre cuando la vista ya está en pantalla)
    @Published var launchSheet: String?

    // Datos de servicio (horarios, intervalos, tarifas, avisos): se actualizan desde el repositorio
    @Published var service: ServiceData
    @Published var serviceCheckedAt: Date?
    /// Se descargó una red más nueva: se usa en el próximo arranque
    @Published var networkUpdateReady = false
    /// Solo para las capturas del CI (-hora): reloj fijo para mostrar un momento concreto
    var clockOffset: TimeInterval = 0

    // Mapa y estaciones
    @Published var modeFilter: LineMode? = nil
    @Published var lineFilter: String? = nil
    /// Solo estaciones con pago bancario sin contacto (piloto)
    @Published var contactlessOnly = false
    @Published var servicePanelExpanded = false
    @Published var selectedStationId: String?
    @Published var walkingRequest: WalkingRequest?
    @Published var pinnedStationIds: [String] { didSet { LocalStore.save(pinnedStationIds, "pinnedStationIds") } }

    // Planificador y viaje activo
    @Published var originId: String { didSet { LocalStore.save(originId, "originId") } }
    @Published var destinationId: String { didSet { LocalStore.save(destinationId, "destinationId") } }
    @Published var requireStepFree: Bool { didSet { LocalStore.save(requireStepFree, "stepFree") } }
    @Published var includeBusCorridor: Bool { didSet { LocalStore.save(includeBusCorridor, "busCorridor") } }
    @Published var savedRoutes: [SavedRoute] { didSet { LocalStore.save(savedRoutes, "savedRoutes") } }
    @Published var shortcuts: [FrequentShortcut] { didSet { LocalStore.save(shortcuts, "shortcuts") } }
    @Published var originWalk: OriginWalk?
    @Published var activeTrip: ActiveTrip?
    /// Ruta que el mapa debe dibujar ("Ver en el mapa")
    @Published var mapRoute: TransitRoute?

    // Ventana SIT de 90 minutos
    @Published var timerStartedAt: Date? { didSet { LocalStore.save(timerStartedAt, "timerStartedAt") } }

    // Widgets: estación del último tren (nil = origen de la ruta favorita)
    @Published var widgetStationId: String? { didSet { LocalStore.save(widgetStationId, "widgetStationId") } }
    private var widgetSync: AnyCancellable?

    // Billetera
    @Published var cards: [WalletCard] { didSet { LocalStore.save(cards, "cards") } }
    @Published var selectedCardId: String? { didSet { LocalStore.save(selectedCardId, "selectedCardId") } }
    @Published var activity: [WalletActivity] { didSet { LocalStore.save(activity, "activity") } }

    // Comunidad (solo en este teléfono)
    @Published var reports: [String: CommunityReport] { didSet { LocalStore.save(reports, "reports") } }
    @Published var validations: [StationValidation] { didSet { LocalStore.save(validations, "validations") } }

    // Asistente
    @Published var chat: [ChatMessage] { didSet { LocalStore.save(Array(chat.suffix(20)), "chat") } }
    @Published var assistantMode: AssistantMode = .fast
    @Published var aiCloudConsent: Bool { didSet { LocalStore.save(aiCloudConsent, "aiCloudConsent") } }
    /// Pregunta que otra pantalla manda al asistente ("Explicar con IA", "Preguntar a la IA")
    @Published var pendingQuestion: String?

    init(red: TransitNetwork = .bundled, service: ServiceData = .bundled) {
        self.red = red
        self.service = service
        lang = LocalStore.load(Lang.self, "lang") ?? .es
        theme = LocalStore.load(ThemeChoice.self, "theme") ?? .system
        textScale = LocalStore.load(TextScale.self, "textScale") ?? .normal
        clearMode = LocalStore.load(Bool.self, "clearMode") ?? false
        originId = LocalStore.load(String.self, "originId") ?? "T2_LOS_ALCARRIZOS"
        destinationId = LocalStore.load(String.self, "destinationId") ?? "L1_AMIN_ABEL"
        requireStepFree = LocalStore.load(Bool.self, "stepFree") ?? false
        includeBusCorridor = LocalStore.load(Bool.self, "busCorridor") ?? false
        savedRoutes = LocalStore.load([SavedRoute].self, "savedRoutes") ?? []
        shortcuts = LocalStore.load([FrequentShortcut].self, "shortcuts") ?? FrequentShortcut.defaults
        pinnedStationIds = LocalStore.load([String].self, "pinnedStationIds") ?? []
        timerStartedAt = LocalStore.load(Date.self, "timerStartedAt")
        widgetStationId = LocalStore.load(String.self, "widgetStationId")
        cards = LocalStore.load([WalletCard].self, "cards") ?? []
        selectedCardId = LocalStore.load(String.self, "selectedCardId")
        activity = LocalStore.load([WalletActivity].self, "activity") ?? []
        reports = LocalStore.load([String: CommunityReport].self, "reports") ?? [:]
        validations = LocalStore.load([StationValidation].self, "validations") ?? []
        chat = LocalStore.load([ChatMessage].self, "chat") ?? []
        aiCloudConsent = LocalStore.load(Bool.self, "aiCloudConsent") ?? false
        // Una ruta guardada que ya no existe en la red no debe romper el planificador
        if red.station(originId) == nil { originId = "T2_LOS_ALCARRIZOS" }
        if red.station(destinationId) == nil { destinationId = "L1_AMIN_ABEL" }
        pinnedStationIds = pinnedStationIds.filter { red.station($0) != nil }
        widgetSync = startWidgetSync()
    }

    func t(_ es: String, _ en: String) -> String { lang.pick(es, en) }

    private var toastTask: Task<Void, Never>?

    func showToast(_ message: String) {
        toastTask?.cancel()
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func color(forLine id: String) -> Color { Color(hex: red.line(id)?.colorHex ?? "#64748B") }

    /// Hora "de ahora" para lo que depende del horario (con el desfase de las capturas del CI)
    func now(_ date: Date = .now) -> Date { date.addingTimeInterval(clockOffset) }

    func acceptsContactless(_ stationId: String) -> Bool { service.acceptsContactless(stationId) }

    func isPinned(_ stationId: String) -> Bool { pinnedStationIds.contains(stationId) }

    func togglePin(_ stationId: String) {
        if let i = pinnedStationIds.firstIndex(of: stationId) {
            pinnedStationIds.remove(at: i)
            showToast(t("Estación desfijada", "Station unpinned"))
        } else {
            pinnedStationIds.insert(stationId, at: 0)
            showToast(t("Estación fijada", "Station pinned"))
        }
    }

    /// Líneas con servicio que se muestran en el panel (las planificadas no)
    var servicedLines: [LineService] {
        service.lines.filter { red.line($0.lineId).map { $0.operationalStatus != .planned } ?? false }
    }

    var dataIsStale: Bool {
        DataFreshness.isStale(service.verifiedAt, now: now(), after: service.staleAfterDays)
    }

    var routeOptions: RouteOptions {
        RouteOptions(requireStepFree: requireStepFree, includeBusCorridor: includeBusCorridor)
    }

    var currentRoute: TransitRoute? {
        TransitEngine.route(from: originId, to: destinationId, options: routeOptions, in: red)
    }

    // MARK: Enlaces profundos (Widgets)

    func handleDeepLink(_ url: URL) {
        guard url.scheme == "movilizaterd" || url.scheme == "metrosd" else { return }
        switch url.host {
        case "ruta":
            tab = .ruta
        case "billetera":
            tab = .billetera
        case "mapa":
            tab = .mapa
        case "estacion":
            let id = url.pathComponents.dropFirst().first ?? ""
            if red.station(id) != nil {
                tab = .mapa
                sheet = .station(id)
            } else {
                tab = .estaciones
            }
        default:
            break
        }
    }

    // MARK: Ventana de 90 minutos

    var windowMinutes: Int { service.fares.integratedWindowMinutes }

    func startWindow() {
        let now = Date()
        timerStartedAt = now
        let window = sitWindow
        SITWindowStore.save(window, at: now)
        LocalStore.save(now, "timerUpdatedAt")
        showToast(t("Ventana SIT de \(windowMinutes) min iniciada", "\(windowMinutes)-min SIT window started"))
        Task { await WindowAlerts.schedule(start: now, windowMinutes: windowMinutes, lang: lang) }
        if let window { LiveWindow.start(window, lang: lang) }
        publishWidgets()
    }

    func resetWindow() {
        let now = Date()
        timerStartedAt = nil
        SITWindowStore.save(nil, at: now)
        LocalStore.save(now, "timerUpdatedAt")
        WindowAlerts.cancel()
        LiveWindow.end()
        publishWidgets()
    }

    func windowStatus(at now: Date) -> TransferWindowStatus {
        TransitEngine.transferWindow(startedAt: timerStartedAt, now: now, windowMinutes: windowMinutes)
    }

    // MARK: Billetera

    var selectedCard: WalletCard? { cards.first { $0.id == selectedCardId } ?? cards.first }

    func addCard(_ card: WalletCard) {
        cards.append(card)
        selectedCardId = card.id
        showToast(t("Tarjeta agregada", "Card added"))
    }

    func updateCard(_ id: String, title: String, last4: String, type: WalletCardType, theme: CardTheme, balance: Double) {
        cards = WalletLogic.updateCard(cards: cards, cardId: id, title: title, last4: last4,
                                       type: type, theme: theme, balance: balance, lang: lang)
        showToast(t("Tarjeta actualizada", "Card updated"))
    }

    func deleteCard(_ id: String) {
        cards.removeAll { $0.id == id }
        if selectedCardId == id { selectedCardId = cards.first?.id }
    }

    @discardableResult
    func simulateTap(_ scenario: NfcScenario, stationName: String) -> WalletLogic.TapResult? {
        guard let card = selectedCard else { return nil }
        let r = WalletLogic.tap(cards: cards, cardId: card.id, scenario: scenario,
                                stationName: stationName, fares: service.fares, lang: lang)
        if r.success {
            cards = r.cards
            if let a = r.activity { activity.insert(a, at: 0); activity = Array(activity.prefix(30)) }
            if r.startsTimer {
                startWindow()
            } else if let window = sitWindow, window.isActive(at: .now) {
                let now = Date()
                SITWindowStore.save(window, at: now)
                LocalStore.save(now, "timerUpdatedAt")
                LiveWindow.update(window)
                publishWidgets()
            }
        }
        return r
    }

    func topUp(_ option: TopUpOption) {
        guard let card = selectedCard else { return }
        let r = WalletLogic.topUp(cards: cards, cardId: card.id, option: option, lang: lang)
        guard let entry = r.activity else {
            showToast(t("No se pudo anotar la recarga", "Could not record the top-up"))
            return
        }
        cards = r.cards
        activity = Array(([entry] + activity).prefix(30))
        showToast(t("Recarga anotada: \(option.label)", "Top-up recorded: \(option.label)"))
    }

    func topUpCustom(_ amountDOP: Double) {
        guard let card = selectedCard else { return }
        let r = WalletLogic.topUpCustom(cards: cards, cardId: card.id, amountDOP: amountDOP, lang: lang)
        guard let entry = r.activity else {
            showToast(t("No se pudo anotar la recarga", "Could not record the top-up"))
            return
        }
        cards = r.cards
        activity = Array(([entry] + activity).prefix(30))
        let label = Money.rd(entry.amountDOP)
        showToast(t("Recarga anotada: \(label)", "Top-up recorded: \(label)"))
    }

    // MARK: Rutas y viaje en curso

    func saveCurrentRoute(label: String) {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = currentRoute, !r.segments.isEmpty else { return }
        savedRoutes.insert(SavedRoute(label: name.isEmpty ? "\(r.origin.officialName) → \(r.destination.officialName)" : name,
                                      originId: originId, destinationId: destinationId,
                                      stepFree: requireStepFree, busCorridor: includeBusCorridor), at: 0)
        showToast(t("Ruta guardada en este teléfono", "Route saved on this phone"))
    }

    func apply(_ saved: SavedRoute) {
        selectRoute(from: saved.originId, to: saved.destinationId,
                    stepFree: saved.stepFree, bus: saved.busCorridor)
    }

    func updateShortcut(_ shortcut: FrequentShortcut) {
        guard let i = shortcuts.firstIndex(where: { $0.id == shortcut.id }),
              let route = currentRoute, !route.segments.isEmpty else {
            showToast(t("Elige una ruta válida para guardar el atajo", "Choose a valid route to save the shortcut"))
            return
        }
        var updated = shortcuts[i]
        updated.originId = originId
        updated.destinationId = destinationId
        updated.stepFree = requireStepFree
        updated.busCorridor = includeBusCorridor
        shortcuts[i] = updated
        showToast(t("\(updated.labelEs) actualizado", "\(updated.labelEn) updated"))
    }

    func apply(_ shortcut: FrequentShortcut) {
        selectRoute(from: shortcut.originId, to: shortcut.destinationId,
                    stepFree: shortcut.stepFree ?? requireStepFree, bus: shortcut.busCorridor ?? false)
    }

    private func selectRoute(from: String, to: String, stepFree: Bool, bus: Bool) {
        guard red.station(from) != nil, red.station(to) != nil else {
            showToast(t("Una parada ya no está en la red. Actualiza la ruta.",
                        "A stop is no longer on the network. Update this route."))
            return
        }
        originWalk = nil
        originId = from
        destinationId = to
        requireStepFree = stepFree
        includeBusCorridor = bus
    }

    func showOnMap(_ route: TransitRoute) {
        modeFilter = nil
        lineFilter = nil
        contactlessOnly = false
        walkingRequest = nil
        mapRoute = route
        tab = .mapa
    }

    func startTrip(_ route: TransitRoute) {
        guard !route.segments.isEmpty, activeTrip?.route != route else { return }
        if walkingRequest?.station.id != route.origin.id { walkingRequest = nil }
        activeTrip = ActiveTrip(route: route, currentIndex: 0, startedAt: now())
        mapRoute = route
        showToast(t("Viaje iniciado: \(route.origin.officialName) → \(route.destination.officialName)",
                    "Trip started: \(route.origin.officialName) → \(route.destination.officialName)"))
    }

    func advanceTrip() {
        guard var trip = activeTrip else { return }
        if trip.currentIndex + 1 < trip.route.orderedStations.count {
            trip.currentIndex += 1
            activeTrip = trip
        } else {
            let dest = trip.route.destination.officialName
            activeTrip = nil
            showToast(t("Llegaste a \(dest)", "Arrived at \(dest)"))
        }
    }

    func endTrip() {
        activeTrip = nil
    }

    func ask(_ question: String) {
        pendingQuestion = question
        tab = .asistente
    }

    // MARK: Comunidad

    func report(_ stationId: String, crowd: CrowdLevel? = nil, elevatorIssue: Bool? = nil) {
        let current = now()
        var r = activeReport(stationId, now: current) ?? CommunityReport(crowdOverride: nil, elevatorIssue: false, reportedAt: current)
        if let crowd { r.crowdOverride = crowd }
        if let elevatorIssue { r.elevatorIssue = elevatorIssue }
        r.reportedAt = current
        reports[stationId] = r
        showToast(t("Reporte guardado en este teléfono", "Report saved on this phone"))
    }

    /// Privacidad: borra lo que la persona guardó (las preferencias de idioma y tema se quedan)
    func eraseAll() {
        originId = "T2_LOS_ALCARRIZOS"
        destinationId = "L1_AMIN_ABEL"
        cards = []
        selectedCardId = nil
        activity = []
        savedRoutes = []
        shortcuts = FrequentShortcut.defaults
        pinnedStationIds = []
        widgetStationId = nil
        mapRoute = nil
        activeTrip = nil
        originWalk = nil
        walkingRequest = nil
        reports = [:]
        validations = []
        chat = []
        pendingQuestion = nil
        aiCloudConsent = false
        resetWindow()
        showToast(t("Datos borrados", "Data erased"))
    }

    /// Los reportes valen 45 minutos (después vuelve la estimación por hora)
    func activeReport(_ stationId: String, now: Date = .now) -> CommunityReport? {
        guard let r = reports[stationId], now.timeIntervalSince(r.reportedAt) < 45 * 60 else { return nil }
        return r
    }
}
