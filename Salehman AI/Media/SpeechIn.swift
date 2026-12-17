import Foundation
import AVFoundation
import Speech
import Combine

/// Dictation requires an installed on-device recognizer.
@MainActor
final class SpeechIn: ObservableObject {
    static let shared = SpeechIn()

    @Published var transcript = ""
    @Published var isListening = false
    @Published var unavailableReason: String?
    private var pendingStart: UUID?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private init() {}

    func toggle() { isListening ? stop() : start() }

    func start() {
        guard !isListening, pendingStart == nil else { return }
        guard recognizer?.supportsOnDeviceRecognition == true else {
            unavailableReason = "On-device dictation is unavailable for English."
            return
        }
        unavailableReason = nil
        let id = UUID()
        pendingStart = id
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self, self.pendingStart == id else { return }
                self.pendingStart = nil
                guard status == .authorized else {
                    self.unavailableReason = "Allow Speech Recognition in System Settings to use dictation."
                    return
                }
                self.begin()
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition, !isListening else {
            unavailableReason = "On-device dictation is unavailable."
            return
        }
        transcript = ""
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        request.requiresOnDeviceRecognition = true
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            unavailableReason = "Choose a microphone in System Settings."
            self.request = nil
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
            request?.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return }

        isListening = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result { self.transcript = result.bestTranscription.formattedString }
                if error != nil || (result?.isFinal ?? false) { self.stop() }
            }
        }
    }

    func stop() {
        pendingStart = nil
        guard isListening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
        isListening = false
    }

    isolated deinit {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
    }
}
