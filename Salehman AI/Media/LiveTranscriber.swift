import Foundation
import ScreenCaptureKit
@preconcurrency import Speech
import AVFoundation
import CoreMedia
import CoreGraphics
import Combine
import AppKit
import QuartzCore

enum LiveLang: String, CaseIterable, Identifiable {
    case auto, english, arabic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Auto (EN + AR)"
        case .english: return "English"
        case .arabic: return "Arabic"
        }
    }
    var locales: [Locale] {
        switch self {
        case .auto:    return [Locale(identifier: "en-US"), Locale(identifier: "ar-SA")]
        case .english: return [Locale(identifier: "en-US")]
        case .arabic:  return [Locale(identifier: "ar-SA")]
        }
    }
}

struct TranscriptLine: Identifiable, Equatable {
    let id = UUID()
    var text: String
}

final class LiveTranscriber: NSObject, ObservableObject, SCStreamDelegate, SCStreamOutput, @unchecked Sendable {
    static let shared = LiveTranscriber()

    @Published var isRunning = false
    @Published var lines: [TranscriptLine] = []
    @Published var partialThem = ""
    @Published var status = "Idle"
    @Published var needsScreenPermission = false

    var language: LiveLang = .auto

    private var stream: SCStream?
    private let queue = DispatchQueue(label: "salehman.live.audio")

    private nonisolated(unsafe) var capturing = false

    private nonisolated final class LangRec: @unchecked Sendable {
        let recognizer: SFSpeechRecognizer
        var request: SFSpeechAudioBufferRecognitionRequest?
        var task: SFSpeechRecognitionTask?
        var partial = ""
        init(_ r: SFSpeechRecognizer) { recognizer = r }
    }
    private nonisolated(unsafe) var recs: [LangRec] = []
    private nonisolated(unsafe) var segment = 0
    private let maxLines = 1_500
    private nonisolated(unsafe) var lastPublishedPartial = ""
    private nonisolated(unsafe) var lastPublishAt: CFTimeInterval = 0

    func toggle() { (isRunning || starting) ? stop() : start() }

    var combinedText: String {
        var out = lines.map { $0.text }
        if !partialThem.isEmpty { out.append(partialThem) }
        return out.joined(separator: "\n")
    }

    @Published private(set) var starting = false
    private var startup: Task<Void, Never>?
    private nonisolated(unsafe) var audioSource: ObjectIdentifier?

    func start() {
        guard !starting, !isRunning else { return }
        starting = true
        status = "Preparing on-device transcription"
        startup = Task {
            defer {
                if !Task.isCancelled { starting = false; startup = nil }
            }
            guard !Task.isCancelled else { return }
            await begin()
        }
    }

    private func begin() async {
        let authorized = await requestSpeechAuth()
        guard !Task.isCancelled else { return }
        guard authorized else { setStatus("Enable Speech Recognition in System Settings → Privacy."); return }
        let local = language.locales.compactMap { locale -> LangRec? in
            guard let r = SFSpeechRecognizer(locale: locale), r.isAvailable,
                  r.supportsOnDeviceRecognition else { return nil }
            return LangRec(r)
        }
        guard !local.isEmpty else {
            setStatus("On-device recognition is unavailable for the selected language.")
            return
        }

        if !CGPreflightScreenCaptureAccess() {
            let granted = CGRequestScreenCaptureAccess()
            if !granted {
                await MainActor.run {
                    self.needsScreenPermission = true
                    self.status = "System audio transcription needs Screen Recording permission. You can enable it in System Settings and reopen the app."
                }
                return
            }
        }
        guard !Task.isCancelled else { return }
        needsScreenPermission = false
        lines = []
        partialThem = ""
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard !Task.isCancelled else { return }
            guard let display = content.displays.first else { setStatus("No display available."); return }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.sampleRate = 48_000
            config.channelCount = 1
            config.excludesCurrentProcessAudio = true

            config.width = 128; config.height = 72
            config.minimumFrameInterval = CMTime(value: 1, timescale: 2)
            config.queueDepth = 3

            let stream = SCStream(filter: filter, configuration: config, delegate: self)
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            self.stream = stream
            try await stream.startCapture()
            guard !Task.isCancelled, self.stream === stream else {
                try? await stream.stopCapture()
                return
            }
            let source = ObjectIdentifier(stream)
            queue.sync {
                audioSource = source
                capturing = true
                segment += 1
                recs = local
                startTasks()
            }
            isRunning = true
            status = "Listening on device · " + local.map { $0.recognizer.locale.identifier }.joined(separator: ", ")
        } catch {
            guard !Task.isCancelled else { return }
            stop()
            status = "Could not start system audio transcription. Check your permissions and try again."
        }
    }

    // MARK: - Recognition (queue-only)

    private nonisolated func startTasks() {
        for rec in recs { startTask(rec) }
    }

    private nonisolated func startTask(_ rec: LangRec) {
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true
        req.taskHint = .dictation
        if #available(macOS 13.0, *) { req.addsPunctuation = true }
        rec.request = req
        rec.partial = ""

        let segmentAtStart = segment
        rec.task = rec.recognizer.recognitionTask(with: req) { [weak self, weak rec] result, error in
            guard let self, let rec else { return }
            self.queue.async {
                guard self.capturing, self.segment == segmentAtStart else { return }
                if let result {
                    rec.partial = result.bestTranscription.formattedString
                    self.publishPartial()
                    if result.isFinal { self.commit() }
                } else if error != nil {
                    self.restart(rec, segmentAtStart: segmentAtStart)
                }
            }
        }
    }

    /// The winning hypothesis across recognizers = the LONGEST text (the stronger
    /// hypothesis wins; ties keep the first). Pure + static so it's unit-testable
    /// without a live recognition stream.
    nonisolated static func longestPartial(_ partials: [String]) -> String {
        partials.max(by: { $0.count < $1.count }) ?? ""
    }

    private nonisolated var bestPartial: String {
        Self.longestPartial(recs.map { $0.partial })
    }

    private nonisolated func commit() {
        let text = bestPartial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            DispatchQueue.main.async {
                guard self.isRunning else { return }
                self.lines.append(TranscriptLine(text: text))
                if self.lines.count > self.maxLines { self.lines.removeFirst(self.lines.count - self.maxLines) }
            }
        }
        DispatchQueue.main.async { self.partialThem = "" }

        segment += 1
        lastPublishedPartial = ""; lastPublishAt = 0
        guard capturing else { return }

        for rec in recs {
            rec.request?.endAudio(); rec.task?.cancel()
            rec.request = nil; rec.task = nil; rec.partial = ""
            startTask(rec)
        }
    }

    private nonisolated func restart(_ rec: LangRec, segmentAtStart: Int) {
        guard capturing, segment == segmentAtStart else { return }
        rec.task?.cancel(); rec.request?.endAudio()
        rec.task = nil; rec.request = nil; rec.partial = ""
        startTask(rec)
    }

    /// Coalesce partial updates: push to the main actor at most ~9 Hz and only
    /// when the text actually changed. Recognition callbacks fire far faster than
    /// that, and each push re-rendered the whole transcript — the old behavior was
    /// a big part of the lag. `commit()` flushes the final text via teardown.
    /// Throttle gate for partial updates: publish only when the text actually
    /// CHANGED and at least `minInterval` (0.11s ≈ 9 Hz) has elapsed since the last
    /// publish. Pure + static so it's unit-testable without a live stream.
    nonisolated static func shouldPublishPartial(text: String, lastPublished: String,
                                                 now: CFTimeInterval, lastPublishAt: CFTimeInterval,
                                                 minInterval: CFTimeInterval = 0.11) -> Bool {
        text != lastPublished && (now - lastPublishAt) >= minInterval
    }

    private nonisolated func publishPartial() {
        let text = bestPartial
        let now = CACurrentMediaTime()
        guard Self.shouldPublishPartial(text: text, lastPublished: lastPublishedPartial,
                                        now: now, lastPublishAt: lastPublishAt) else { return }
        lastPublishedPartial = text
        lastPublishAt = now
        DispatchQueue.main.async { if self.isRunning { self.partialThem = text } }
    }

    // MARK: - Audio delivery

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard capturing, audioSource == ObjectIdentifier(stream), type == .audio, CMSampleBufferDataIsReady(sampleBuffer),
              let pcm = Self.pcmBuffer(from: sampleBuffer) else { return }
        for rec in recs { rec.request?.append(pcm) }
    }

    private nonisolated static func pcmBuffer(from sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let fmtDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmtDesc),
              let format = AVAudioFormat(streamDescription: asbd) else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        pcm.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: pcm.mutableAudioBufferList)
        return status == noErr ? pcm : nil
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let source = ObjectIdentifier(stream)
        DispatchQueue.main.async {
            guard self.stream.map(ObjectIdentifier.init) == source else { return }
            self.stop()
            self.status = "System audio transcription stopped."
        }
    }

    func stop() {
        startup?.cancel()
        startup = nil
        starting = false
        let current = stream
        stream = nil
        isRunning = false
        queue.sync { teardownTasks() }
        if let current { Task { try? await current.stopCapture() } }
        status = "Idle"
    }

    func dismissSession() {
        stop()
        lines = []
        partialThem = ""
    }

    /// MUST run on `queue`.
    private nonisolated func teardownTasks() {
        capturing = false
        audioSource = nil
        segment += 1
        lastPublishedPartial = ""; lastPublishAt = 0

        for rec in recs {
            rec.request?.endAudio(); rec.task?.cancel()
            rec.request = nil; rec.task = nil
        }
        recs = []
    }

    private func requestSpeechAuth() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .authorized { return true }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
    }

    @MainActor private func setStatus(_ s: String) { status = s }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
