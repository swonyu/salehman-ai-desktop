import Foundation
import AVFoundation
import Combine

/// Reads text aloud (free, on-device). Auto-picks an Arabic or English voice.
@MainActor
final class SpeechOut: ObservableObject {
    static let shared = SpeechOut()

    @Published private(set) var speakingID: UUID?
    private let synth = AVSpeechSynthesizer()
    // The synthesizer holds its delegate weakly. Own the callbacks for its lifetime.
    private let speechEvents = SpeechEvents()

    private init() {
        synth.delegate = speechEvents
    }

    func toggle(_ text: String, id: UUID) {
        if speakingID == id { stop() } else { speak(text, id: id) }
    }

    func speak(_ text: String, id: UUID) {
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let isArabic = text.range(of: "\\p{Arabic}", options: .regularExpression) != nil
        let lang = isArabic ? "ar-SA" : "en-US"

        let settings = AppSettings.shared

        if !settings.speechVoiceID.isEmpty,
           let chosen = AVSpeechSynthesisVoice(identifier: settings.speechVoiceID) {
            utterance.voice = chosen
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: lang)
        }

        let lo = AVSpeechUtteranceMinimumSpeechRate, hi = AVSpeechUtteranceMaximumSpeechRate
        utterance.rate = lo + Float(settings.speechRate) * (hi - lo)

        speakingID = id
        synth.speak(utterance)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        speakingID = nil
    }

    fileprivate func didFinish() { speakingID = nil }

    private final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate {
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            Task { @MainActor in SpeechOut.shared.didFinish() }
        }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            Task { @MainActor in SpeechOut.shared.didFinish() }
        }
    }
}
