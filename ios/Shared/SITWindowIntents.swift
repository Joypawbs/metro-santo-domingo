import AppIntents
import Foundation
import UserNotifications
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Acciones compartidas para Widgets interactivos, Live Activity, Siri y Centro de Control.
/// Se compila en MetroSD y MetroSDWidgets sin depender de tipos propios de la app.
@MainActor
enum SITWindowActions {
    private static var isEnglish: Bool {
        (Bundle.main.preferredLocalizations.first ?? "es").hasPrefix("en")
    }

    private static func pick(_ es: String, _ en: String) -> String {
        isEnglish ? en : es
    }

    static func start(windowMinutes: Int = 90) async -> String {
        let now = Date()
        let window = SITWindowInfo(startedAt: now, windowMinutes: windowMinutes, transfersUsed: 0)
        SITWindowStore.save(window, at: now)
        syncSnapshot(window)
        await updateOrStartLiveActivity(window)
        await scheduleAlertsIfAuthorized(start: now, windowMinutes: windowMinutes)
        return pick("Ventana SIT de \(windowMinutes) minutos iniciada.",
                    "\(windowMinutes)-minute SIT window started.")
    }

    static func recordTransfer() async -> String {
        let now = Date()
        guard var current = SITWindowStore.load()?.window ?? WidgetSnapshot.load()?.window,
              current.isActive(at: now) else {
            return pick("No tienes una ventana SIT activa.", "You don't have an active SIT window.")
        }
        current.transfersUsed += 1
        SITWindowStore.save(current, at: now)
        syncSnapshot(current)
        await updateLiveActivities(current)
        let n = current.transfersUsed
        return n == 1
            ? pick("Transbordo gratuito anotado: 1 en esta ventana.", "Free transfer recorded: 1 in this window.")
            : pick("Transbordo gratuito anotado: \(n) en esta ventana.", "Free transfer recorded: \(n) in this window.")
    }

    static func reset() async -> String {
        let now = Date()
        SITWindowStore.save(nil, at: now)
        syncSnapshot(nil)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["ventana-15", "ventana-5"])
        await endLiveActivities()
        return pick("Ventana SIT reiniciada.", "SIT window reset.")
    }

    private static func syncSnapshot(_ window: SITWindowInfo?) {
        var snap = WidgetSnapshot.load() ?? WidgetSnapshot(
            lang: isEnglish ? "en" : "es", favorite: nil, window: nil, station: nil
        )
        snap.window = window
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func scheduleAlertsIfAuthorized(start: Date, windowMinutes: Int) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        center.removePendingNotificationRequests(withIdentifiers: ["ventana-15", "ventana-5"])
        for minutesLeft in [15, 5] {
            let fire = start.addingTimeInterval(Double((windowMinutes - minutesLeft) * 60))
            let wait = fire.timeIntervalSinceNow
            guard wait > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = pick("Ventana SIT", "SIT window")
            content.body = pick("Te quedan \(minutesLeft) minutos de tu tarifa integrada.",
                                "\(minutesLeft) minutes left on your integrated fare.")
            content.sound = .default
            let req = UNNotificationRequest(
                identifier: "ventana-\(minutesLeft)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
            )
            try? await center.add(req)
        }
    }

    private static func updateOrStartLiveActivity(_ window: SITWindowInfo) async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.1, *) else { return }
        if !Activity<SITWindowAttributes>.activities.isEmpty {
            await updateLiveActivities(window)
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = SITWindowAttributes.ContentState(window: window, stage: window.stage(at: .now))
        let attributes = SITWindowAttributes(lang: isEnglish ? "en" : "es")
        do {
            if #available(iOS 16.2, *) {
                _ = try Activity.request(attributes: attributes,
                                         content: ActivityContent(state: state, staleDate: window.endsAt),
                                         pushType: nil)
            } else {
                _ = try Activity.request(attributes: attributes, contentState: state, pushType: nil)
            }
        } catch {
            // La extensión de widgets no puede iniciar una Live Activity nueva; la app la sincroniza al abrirse
        }
        #endif
    }

    private static func updateLiveActivities(_ window: SITWindowInfo) async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.1, *) else { return }
        let state = SITWindowAttributes.ContentState(window: window, stage: window.stage(at: .now))
        for activity in Activity<SITWindowAttributes>.activities {
            if #available(iOS 16.2, *) {
                await activity.update(ActivityContent(state: state, staleDate: window.endsAt))
            } else {
                await activity.update(using: state)
            }
        }
        #endif
    }

    private static func endLiveActivities() async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.1, *) else { return }
        for activity in Activity<SITWindowAttributes>.activities {
            let current: SITWindowInfo
            if #available(iOS 16.2, *) { current = activity.content.state.window } else { current = activity.contentState.window }
            let state = SITWindowAttributes.ContentState(window: current, stage: .expired)
            if #available(iOS 16.2, *) {
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            } else {
                await activity.end(using: state, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}

// MARK: - AppIntents (Widgets, Siri y Atajos)

struct StartSITWindowIntent: AppIntent {
    static var title: LocalizedStringResource = "Iniciar ventana SIT"
    static var description = IntentDescription("Inicia el temporizador de 90 minutos de la tarifa integrada del SIT.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await SITWindowActions.start()
        return .result(value: text, dialog: "\(text)")
    }
}

struct RecordFreeTransferIntent: AppIntent {
    static var title: LocalizedStringResource = "Anotar transbordo gratuito"
    static var description = IntentDescription("Suma un transbordo gratuito a tu ventana SIT activa.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await SITWindowActions.recordTransfer()
        return .result(value: text, dialog: "\(text)")
    }
}

struct ResetSITWindowIntent: AppIntent {
    static var title: LocalizedStringResource = "Reiniciar ventana SIT"
    static var description = IntentDescription("Detiene el temporizador actual de la ventana SIT.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await SITWindowActions.reset()
        return .result(value: text, dialog: "\(text)")
    }
}

// MARK: - LiveActivityIntents (Live Activity en pantalla bloqueada y Centro de Control)

@available(iOS 17.0, *)
struct LiveStartSITIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Iniciar ventana SIT"
    static var description = IntentDescription("Inicia el temporizador de 90 minutos y la actividad en vivo de la ventana SIT.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = await SITWindowActions.start()
        return .result()
    }
}

@available(iOS 17.0, *)
struct LiveRecordTransferIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Anotar transbordo gratuito"
    static var description = IntentDescription("Suma un transbordo gratuito a la ventana SIT en curso.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = await SITWindowActions.recordTransfer()
        return .result()
    }
}

@available(iOS 17.0, *)
struct LiveResetSITIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Reiniciar ventana SIT"
    static var description = IntentDescription("Detiene la ventana SIT y cierra la actividad en vivo.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = await SITWindowActions.reset()
        return .result()
    }
}
