import AVFoundation
import Observation

/// Reads the current row aloud. Music gets quieter while it speaks.
@MainActor @Observable
final class RowReader: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = RowReader()
    private(set) var speaking = false
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private var current: ObjectIdentifier?

    private override init() {
        super.init()
        voice.delegate = self
    }

    func say(_ text: String?) {
        guard let text, !text.isEmpty else { return }
        let line = AVSpeechUtterance(string: text)
        // Patterns are read in English, in the accent the phone uses if it has one.
        let own = AVSpeechSynthesisVoice.currentLanguageCode()
        line.voice = AVSpeechSynthesisVoice(language: own.hasPrefix("en") ? own : "en-GB")
        line.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        // A new row replaces the last one.
        current = ObjectIdentifier(line)
        voice.stopSpeaking(at: .immediate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        speaking = true
        voice.speak(line)
    }
    func stop() {
        current = nil
        guard speaking else { return }
        voice.stopSpeaking(at: .immediate)
        finish()
    }
    private func finish() {
        speaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        ended(ObjectIdentifier(utterance))
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        ended(ObjectIdentifier(utterance))
    }
    private nonisolated func ended(_ line: ObjectIdentifier) {
        Task { @MainActor in
            // The row it was replaced by may still be speaking.
            guard line == current else { return }
            current = nil
            finish()
        }
    }
}
