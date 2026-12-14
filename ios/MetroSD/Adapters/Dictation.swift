import Foundation
import Speech
import AVFoundation

/// Dictado por voz para el asistente (es-DO o en-US). Pide permiso de micrófono y de reconocimiento la
/// primera vez; si el iPhone lo permite, reconoce en el propio teléfono.
@MainActor
final class Dictation: ObservableObject {
    /// Permiso de micrófono: API nueva desde iOS 17, la de AVAudioSession antes
    private static func micPermission() async -> Bool {
        if #available(iOS 17, *) { return await AVAudioApplication.requestRecordPermission() }
        return await withCheckedContinuation { c in
            AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
        }
    }

    @Published private(set) var isRecording = false
    @Published private(set) var text = ""
    @Published private(set) var error: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private static func makeRecognizer(lang: Lang) -> SFSpeechRecognizer? {
        if lang == .en {
            return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
                ?? SFSpeechRecognizer(locale: Locale(identifier: "en-GB"))
        }
        return SFSpeechRecognizer(locale: Locale(identifier: "es-DO"))
            ?? SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))
    }

    func toggle(lang: Lang = .es) async {
        if isRecording { stop() } else { await start(lang: lang) }
    }

    func start(lang: Lang = .es) async {
        error = nil
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else {
            error = lang.pick("Activa el reconocimiento de voz en Ajustes para dictar.",
                              "Enable speech recognition in Settings to dictate.")
            return
        }
        guard await Self.micPermission() else {
            error = lang.pick("Activa el micrófono en Ajustes para dictar.",
                              "Enable microphone access in Settings to dictate.")
            return
        }
        guard let recognizer = Self.makeRecognizer(lang: lang), recognizer.isAvailable else {
            error = lang.pick("El dictado no está disponible ahora.", "Dictation isn't available right now.")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            request = req

            try Self.installTap(on: engine.inputNode, feeding: req)
            engine.prepare()
            try engine.start()
            text = ""
            isRecording = true

            task = Self.recognize(recognizer, req) { [weak self] t, done in
                guard let self else { return }
                if let t { self.text = t }
                if done { self.stop() }
            }
        } catch {
            self.error = lang.pick("No se pudo iniciar el dictado.", "Couldn't start dictation.")
            stop()
        }
    }

    /// Fuera del actor principal: el audio llega en otro hilo. Valida el formato para evitar excepciones si no hay entrada válida.
    nonisolated private static func installTap(on input: AVAudioInputNode, feeding req: SFSpeechAudioBufferRecognitionRequest) throws {
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "MetroSD.Dictation", code: -1)
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
    }

    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @MainActor (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: req) { result, err in
            let t = result?.bestTranscription.formattedString
            let done = err != nil || (result?.isFinal ?? false)
            Task { @MainActor in update(t, done) }
        }
    }

    func stop() {
        guard isRecording || task != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
