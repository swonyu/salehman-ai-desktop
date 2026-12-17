import SwiftUI
import Combine

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var isRunning: Bool = false
    private var runningTask: Task<Void, Never>?

    /// Clear the conversation and reset the orchestrator. (The view resets its own
    /// search UI alongside this.)
    func startNewChat() {
        stop()
        Task { await Orchestrator.reset() }
        withAnimation(DS.Motion.spring) { messages.removeAll() }
    }

    /// Cancel an in-flight response and return to a ready state.
    func stop() {
        runningTask?.cancel()
        runningTask = nil
        isRunning = false

        AppState.shared.aiIsRunning = false
        MissionProgress.shared.finish()
    }

    nonisolated static func togglingPin(in messages: [ChatMessage], id: UUID) -> [ChatMessage] {
        var out = messages
        if let i = out.firstIndex(where: { $0.id == id }) {
            out[i].pinned = (out[i].pinned == true) ? nil : true
        }
        return out
    }

    func togglePin(_ message: ChatMessage) {
        messages = Self.togglingPin(in: messages, id: message.id)
    }

    /// Rate an assistant reply thumbs-up (`up = true`) or thumbs-down (`up =
    /// false`). Clicking the same rating a second time un-rates (→ nil).
    /// Clicking the opposite rating switches. Only assistant messages are
    /// rated; the guard in the UI enforces this, but the pure helper is agnostic.
    nonisolated static func togglingRating(in messages: [ChatMessage],
                                           id: UUID, up: Bool) -> [ChatMessage] {
        var out = messages
        if let i = out.firstIndex(where: { $0.id == id }) {
            out[i].rating = (out[i].rating == up) ? nil : up
        }
        return out
    }

    func rate(_ message: ChatMessage, up: Bool) {
        messages = Self.togglingRating(in: messages, id: message.id, up: up)
    }

    /// Re-answer: drop this assistant reply (and anything after it) and re-run the
    /// user message that preceded it, without duplicating the user bubble.
    func regenerate(_ message: ChatMessage) {
        guard !isRunning, !message.isUser, let idx = messages.firstIndex(of: message) else { return }
        guard let priorUser = messages[..<idx].last(where: { $0.isUser }) else { return }
        let clean = priorUser.text
            .components(separatedBy: "\n")
            .filter { !$0.hasPrefix("📎") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        withAnimation(DS.Motion.fade) { messages.removeSubrange(idx...) }
        send(text: clean, attachment: nil, recordUser: false)
    }

    /// Edit-and-resend: pull this user message (and everything after it) out of
    /// the transcript and hand its text back so the view can load the composer.
    /// Mirrors `regenerate`'s attachment-line stripping. Returns nil when the
    /// turn isn't editable (mid-run, not a user message, or attachment-only).
    func extractForEdit(_ message: ChatMessage) -> String? {
        guard !isRunning, message.isUser, let idx = messages.firstIndex(of: message) else { return nil }
        let clean = message.text
            .components(separatedBy: "\n")
            .filter { !$0.hasPrefix("📎") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        withAnimation(DS.Motion.fade) { messages.removeSubrange(idx...) }
        return clean
    }

    func send(text: String, attachment att: Attachment?, recordUser: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isRunning else { return }
        guard !trimmed.isEmpty || att != nil else { return }

        if att == nil, let media = MediaTranscribe.detect(trimmed) {
            transcribeMedia(media, raw: trimmed)
            return
        }

        var displayed = trimmed
        if let att { displayed += (displayed.isEmpty ? "" : "\n\n") + "📎 \(att.name)" }

        let question = trimmed
        if recordUser {
            messages.append(ChatMessage(id: UUID(), text: displayed, isUser: true, timestamp: Date()))
        }

        AppSettings.shared.advanceRotation()
        isRunning = true
        AppState.shared.aiIsRunning = true

        runningTask = Task {

            var missionToSend = question.isEmpty
                ? "Please look at the attached \(att?.kind ?? "file")." : question
            if let att {
                var content = att.extractedText

                if att.isImage, AppSettings.shared.useVision, let fileURL = att.fileURL,
                   let data = try? Data(contentsOf: fileURL),
                   let seen = await OllamaClient.vision(imageData: data, question: question) {
                    content = "What the vision model sees:\n\(seen)"
                }
                missionToSend += "\n\n[Attached \(att.kind) \"\(att.name)\"]\n\(content)"
            }

            var turnPrompt = missionToSend
            var autoContinues = 0
            let maxAutoContinues = 4
            while true {
                let turnStart = Date()

                MediaCapture.shared.reset()
                let result = await Orchestrator.runAndReturnResult(mission: turnPrompt)
                if Task.isCancelled { return }
                let foundMedia = MediaCapture.shared.drain()
                let reply = ChatMessage(id: UUID(), text: result.output, isUser: false,
                                        timestamp: Date(),
                                        media: foundMedia.isEmpty ? nil : foundMedia,
                                        duration: Date().timeIntervalSince(turnStart))
                messages.append(reply)

                let turnQuestion = question, turnReply = result.output
                let mem = MemoryStore.shared
                Task.detached(priority: .background) {
                    mem.autoExtract(userMessage: turnQuestion, reply: turnReply)
                }
                if AppSettings.shared.autoSpeak {
                    SpeechOut.shared.speak(result.output, id: reply.id)
                }
                if AppSettings.autoContinueEnabled, autoContinues < maxAutoContinues,
                   AgentPipeline.looksIncomplete(result.output) {
                    autoContinues += 1
                    turnPrompt = "continue"
                    continue
                }
                break
            }

            guard !Task.isCancelled else { return }
            isRunning = false
            AppState.shared.aiIsRunning = false
            if AppState.shared.selectedTab != .chat { AppState.shared.chatHasUnread = true }

            await BrainStatus.shared.refresh()
        }
    }

    /// YouTube link / audio file → transcript + auto-summary. Called from `send`
    /// when the input is detected as media.
    func transcribeMedia(_ source: MediaTranscribe.Source, raw: String) {
        messages.append(ChatMessage(id: UUID(), text: raw, isUser: true, timestamp: Date()))
        isRunning = true
        AppState.shared.aiIsRunning = true

        runningTask = Task {
            let transcript = await MediaTranscribe.transcribe(source)
            if Task.isCancelled { return }

            messages.append(ChatMessage(id: UUID(), text: "📝 Transcript\n\n\(transcript)",
                                        isUser: false, timestamp: Date()))

            guard transcript.count > 40,
                  !transcript.hasPrefix("Couldn't"),
                  !transcript.contains("no captions") else {
                isRunning = false
                AppState.shared.aiIsRunning = false
                if AppState.shared.selectedTab != .chat { AppState.shared.chatHasUnread = true }
                return
            }

            let capped = transcript.count > 8000 ? String(transcript.prefix(8000)) + "…" : transcript
            let prompt = "Summarize this transcript and list the key points and any "
                       + "action items. Reply in the transcript's language:\n\n\(capped)"
            let result = await Orchestrator.runAndReturnResult(mission: prompt)
            if Task.isCancelled { return }
            let reply = ChatMessage(id: UUID(), text: result.output, isUser: false, timestamp: Date())
            messages.append(reply)
            isRunning = false
            AppState.shared.aiIsRunning = false
            if AppState.shared.selectedTab != .chat { AppState.shared.chatHasUnread = true }
            if AppSettings.shared.autoSpeak {
                SpeechOut.shared.speak(result.output, id: reply.id)
            }
        }
    }
}
