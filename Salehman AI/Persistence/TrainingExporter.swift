

import Foundation
import AppKit
import UniformTypeIdentifiers

enum TrainingExporter {

    struct Stats {
        let examples: Int
        let skipped: Int
        let bytes: Int
    }

    nonisolated static func jsonl(from messages: [ChatMessage],
                                   ratedOnly: Bool = false) -> (String, Stats) {
        let system = LocalLLM.cloudSystemPromptBase
        var lines: [String] = []
        var skipped = 0
        var i = 0
        while i < messages.count - 1 {
            let a = messages[i]
            let b = messages[i + 1]
            guard a.isUser, !b.isUser else { i += 1; continue }
            if ratedOnly, b.rating != true { i += 2; skipped += 1; continue }
            let userText = a.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let assistantText = b.text.trimmingCharacters(in: .whitespacesAndNewlines)

            guard userText.count >= 10, assistantText.count >= 10,
                  !assistantText.hasPrefix("["),
                  !assistantText.contains("request failed") else {
                skipped += 1; i += 2; continue
            }
            let example: [String: Any] = [
                "messages": [
                    ["role": "system",    "content": system],
                    ["role": "user",      "content": userText],
                    ["role": "assistant", "content": assistantText],
                ]
            ]
            if let data = try? JSONSerialization.data(withJSONObject: example),
               let line = String(data: data, encoding: .utf8) {
                lines.append(line)
            }
            i += 2
        }
        let jsonl = lines.joined(separator: "\n")
        return (jsonl, Stats(examples: lines.count, skipped: skipped, bytes: jsonl.utf8.count))
    }

    /// Show a save-panel and write the JSONL file. Must be called on the main actor.
    @MainActor static func savePanel(messages: [ChatMessage], ratedOnly: Bool = false) {
        let (content, stats) = jsonl(from: messages, ratedOnly: ratedOnly)
        guard stats.examples > 0 else {
            let alert = NSAlert()
            alert.messageText = ratedOnly ? "No rated examples" : "No training examples"
            alert.informativeText = ratedOnly
                ? "None of the thumbs-up rated replies meet the minimum length for training."
                : "The conversation doesn't have enough user/assistant pairs yet."
            alert.runModal()
            return
        }

        let panel = NSSavePanel()
        panel.title = ratedOnly ? "Export Best Replies" : "Export Training Data"
        panel.nameFieldStringValue = ratedOnly ? "salehman_best_replies.jsonl" : "salehman_training.jsonl"
        panel.allowedContentTypes = [.init(filenameExtension: "jsonl")!]
        panel.message = "\(stats.examples) examples · \(stats.skipped) skipped · \(stats.bytes / 1024) KB"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }
}

