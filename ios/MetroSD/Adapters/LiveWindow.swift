import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Live Activity y Dynamic Island de la ventana SIT. Desde iOS 16.1; antes no hace nada.
/// Sin servidor de push: la app actualiza la etapa (15 y 5 min) mientras está abierta y el reloj
/// de la actividad corre solo. Si la app no vuelve a abrirse, la actividad se marca vencida al final.
@MainActor
enum LiveWindow {
    static func start(_ window: SITWindowInfo, lang: Lang) {
        if #available(iOS 16.1, *) { LiveWindowController.start(window, lang: lang.rawValue) }
    }

    static func update(_ window: SITWindowInfo) {
        if #available(iOS 16.1, *) { LiveWindowController.update(window, alert: false) }
    }

    static func end() {
        if #available(iOS 16.1, *) { LiveWindowController.end(nil) }
    }

    /// Al abrir la app: inicia la actividad si falta, la pone al día o la termina si ya venció
    static func reconcile(_ window: SITWindowInfo?, lang: Lang, now: Date = .now) {
        if #available(iOS 16.1, *) { LiveWindowController.reconcile(window, lang: lang.rawValue, now: now) }
    }
}

@available(iOS 16.1, *)
@MainActor
private enum LiveWindowController {
    typealias Attributes = SITWindowAttributes
    private static var stageTask: Task<Void, Never>?

    private static var activities: [Activity<Attributes>] { Activity<Attributes>.activities }

    static func start(_ window: SITWindowInfo, lang: String) {
        if !activities.isEmpty {
            update(window, alert: false)
            return
        }
        // La línea LIVE_ACTIVITY la lee el CI (captura de la Dynamic Island)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("LIVE_ACTIVITY=desactivada")
            return
        }
        let state = Attributes.ContentState(window: window, stage: window.stage(at: .now))
        let attributes = Attributes(lang: lang)
        do {
            if #available(iOS 16.2, *) {
                _ = try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: window.endsAt),
                                         pushType: nil)
            } else {
                _ = try Activity.request(attributes: attributes, contentState: state, pushType: nil)
            }
            print("LIVE_ACTIVITY=iniciada")
        } catch {
            print("LIVE_ACTIVITY=error \(error)")
        }
        scheduleStageUpdates(window)
    }

    static func update(_ window: SITWindowInfo, alert: Bool) {
        let state = Attributes.ContentState(window: window, stage: window.stage(at: .now))
        for activity in activities {
            let lang = activity.attributes.lang
            let config = alert ? alertConfiguration(state.stage, lang: lang) : nil
            Task {
                if #available(iOS 16.2, *) {
                    await activity.update(ActivityContent(state: state, staleDate: window.endsAt), alertConfiguration: config)
                } else {
                    await activity.update(using: state, alertConfiguration: config)
                }
            }
        }
        scheduleStageUpdates(window)
    }

    /// Con ventana: termina mostrándola vencida un rato. Sin ventana (reiniciada): se quita ya.
    static func end(_ expired: SITWindowInfo?) {
        stageTask?.cancel()
        stageTask = nil
        for activity in activities {
            let current: SITWindowInfo
            if #available(iOS 16.2, *) { current = activity.content.state.window } else { current = activity.contentState.window }
            let state = Attributes.ContentState(window: expired ?? current, stage: .expired)
            let policy: ActivityUIDismissalPolicy = expired == nil ? .immediate : .after(Date().addingTimeInterval(15 * 60))
            Task {
                if #available(iOS 16.2, *) {
                    await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: policy)
                } else {
                    await activity.end(using: state, dismissalPolicy: policy)
                }
            }
        }
    }

    static func reconcile(_ window: SITWindowInfo?, lang: String, now: Date) {
        guard let window else { end(nil); return }
        guard window.isActive(at: now) else { end(window); return }
        if activities.isEmpty {
            start(window, lang: lang)
        } else {
            update(window, alert: false)
            print("LIVE_ACTIVITY=actualizada")
        }
    }

    /// Mientras la app sigue viva, cambia la etapa justo en los 15 y 5 minutos y termina al vencer
    private static func scheduleStageUpdates(_ window: SITWindowInfo) {
        stageTask?.cancel()
        stageTask = Task {
            for date in window.stageChanges(after: .now) {
                let wait = date.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                guard !Task.isCancelled else { return }
                if date >= window.endsAt {
                    end(window)
                } else {
                    let state = Attributes.ContentState(window: window, stage: window.stage(at: date))
                    for activity in activities {
                        let config = alertConfiguration(state.stage, lang: activity.attributes.lang)
                        if #available(iOS 16.2, *) {
                            await activity.update(ActivityContent(state: state, staleDate: window.endsAt), alertConfiguration: config)
                        } else {
                            await activity.update(using: state, alertConfiguration: config)
                        }
                    }
                }
            }
        }
    }

    private static func alertConfiguration(_ stage: SITStage, lang: String) -> AlertConfiguration? {
        let minutes: Int
        switch stage {
        case .warning15: minutes = 15
        case .critical5: minutes = 5
        default: return nil
        }
        let es = lang != "en"
        let title = es ? "Ventana SIT" : "SIT window"
        let body = es ? "Te quedan \(minutes) minutos de tu tarifa integrada." : "\(minutes) minutes left on your integrated fare."
        return AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default)
    }
}
