import Foundation
import AVFoundation
import CoreLocation
import UserNotifications
import Observation

/// Lectura en voz: Gemini TTS (voz "Kore") y, si no hay clave o falla, la voz del sistema.
@MainActor
@Observable
final class Speaker: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(_ text: String, lang: Lang) async {
        if isSpeaking { stop(); return }
        isSpeaking = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let wav = await Gemini.speech(text), isSpeaking, let p = try? AVAudioPlayer(data: wav) {
            player = p
            p.delegate = self
            p.play()
            return
        }
        guard isSpeaking else { return }
        let clean = text.replacingOccurrences(of: #"[*#_`]"#, with: "", options: .regularExpression)
        let u = AVSpeechUtterance(string: clean)
        u.voice = AVSpeechSynthesisVoice(language: lang == .es ? "es-MX" : "en-US")
        synth.speak(u)
    }

    func stop() {
        player?.stop()
        player = nil
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}

/// Ubicación de una sola vez (estación más cercana, validar estación, ruta a pie)
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// nil si no hay permiso o no se pudo obtener
    func current() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted { return nil }
        return await withCheckedContinuation { c in
            waiting.append(c)
            manager.requestLocation()
        }
    }

    private func finish(_ loc: CLLocation?) {
        let w = waiting
        waiting = []
        w.forEach { $0.resume(returning: loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .denied || status == .restricted { self.finish(nil) }
            else if status != .notDetermined, !self.waiting.isEmpty { self.manager.requestLocation() }
        }
    }
}

/// Avisos locales de la ventana de 90 minutos (a los 15 y a los 5 minutos del final)
enum WindowAlerts {
    static func schedule(start: Date, windowMinutes: Int, lang: Lang) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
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
