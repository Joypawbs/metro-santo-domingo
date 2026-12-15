import Foundation
import AVFoundation
import CoreLocation
import UserNotifications

/// Lectura en voz: Gemini TTS (voz "Kore") y, si no hay clave o falla, la voz del sistema.
@MainActor
final class Speaker: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    @Published private(set) var speakingId: String? = nil
    var isSpeaking: Bool { speakingId != nil }

    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var activeUtterance: AVSpeechUtterance?
    private var generation = 0

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Quita markdown y URLs crudas para que la voz no lea "https dos puntos..."
    nonisolated static func cleanForSpeech(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[([^\]]+)\]\(https?://[^\s)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"https?://[^\s)<>]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[*#_`]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func toggle(_ text: String, id: String = "default", lang: Lang, allowCloud: Bool = false) async {
        if speakingId == id { stop(); return }
        stop()
        generation += 1
        let token = generation
        speakingId = id

        let clean = Self.cleanForSpeech(text)
        guard !clean.isEmpty else {
            speakingId = nil
            return
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        if allowCloud,
           let wav = await Gemini.speech(clean, allowCloud: allowCloud),
           token == generation, speakingId == id,
           let p = try? AVAudioPlayer(data: wav) {
            player = p
            p.delegate = self
            p.play()
            return
        }
        guard token == generation, speakingId == id else { return }
        let u = AVSpeechUtterance(string: clean)
        u.voice = AVSpeechSynthesisVoice(language: lang == .es ? "es-MX" : "en-US")
        activeUtterance = u
        synth.speak(u)
    }

    func stop() {
        generation += 1
        player?.stop()
        player = nil
        activeUtterance = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        speakingId = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.player = nil
            self.speakingId = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            self.speakingId = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            self.speakingId = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Ubicación de una sola vez (estación más cercana, validar estación, ruta a pie)
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()
    private let manager = CLLocationManager()
    private var waiting: [(id: UUID, continuation: CheckedContinuation<CLLocation?, Never>)] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// nil si no hay permiso, no se pudo obtener o vence el tiempo límite
    func current(timeoutSeconds: Double = 8) async -> CLLocation? {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        if (status == .authorizedWhenInUse || status == .authorizedAlways),
           let last = manager.location,
           last.timestamp.timeIntervalSinceNow > -15,
           last.horizontalAccuracy >= 0,
           last.horizontalAccuracy <= 100 {
            return last
        }

        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                waiting.append((id: id, continuation: c))
                if manager.authorizationStatus == .notDetermined {
                    // En el primer permiso se espera a locationManagerDidChangeAuthorization antes de pedir la posición
                    manager.requestWhenInUseAuthorization()
                } else {
                    manager.requestLocation()
                }
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(1, timeoutSeconds) * 1_000_000_000))
                    self?.finish(id: id, with: nil)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(id: id, with: nil) }
        }
    }

    private func finish(id: UUID, with loc: CLLocation?) {
        guard let idx = waiting.firstIndex(where: { $0.id == id }) else { return }
        let entry = waiting.remove(at: idx)
        entry.continuation.resume(returning: loc)
    }

    private func finishAll(_ loc: CLLocation?) {
        let all = waiting
        waiting = []
        all.forEach { $0.continuation.resume(returning: loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finishAll(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status != .notDetermined { self.finishAll(nil) }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .denied || status == .restricted {
                self.finishAll(nil)
            } else if (status == .authorizedWhenInUse || status == .authorizedAlways), !self.waiting.isEmpty {
                self.manager.requestLocation()
            }
        }
    }
}

/// Avisos locales de la ventana de 90 minutos (a los 15 y a los 5 minutos del final)
enum WindowAlerts {
    static func schedule(start: Date, windowMinutes: Int, lang: Lang, requestPermission: Bool = true) async {
        let center = UNUserNotificationCenter.current()
        if requestPermission {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        } else {
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
        }
        cancel()
        for minutesLeft in [15, 5] {
            let fire = start.addingTimeInterval(Double((windowMinutes - minutesLeft) * 60))
            let wait = fire.timeIntervalSinceNow
            guard wait > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = lang.pick("Ventana SIT", "SIT window")
            content.body = lang.pick("Te quedan \(minutesLeft) minutos de tu tarifa integrada.",
                                     "\(minutesLeft) minutes left on your integrated fare.")
            content.sound = .default
            let req = UNNotificationRequest(identifier: "ventana-\(minutesLeft)", content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false))
            try? await center.add(req)
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["ventana-15", "ventana-5"])
    }
}

/// Guardado local (UserDefaults, JSON). Nada sale del teléfono.
enum LocalStore {
    private static let defaults = UserDefaults.standard

    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    static func remove(_ key: String) { defaults.removeObject(forKey: key) }
}
