import Foundation

// MARK: - StockSageScreenAnalysis

@MainActor
final class StockSageScreenAnalysis {
    static let shared = StockSageScreenAnalysis()
    private init() {}

    private var history: [String] = []
    private let maxHistory = 12

    func analyzeCurrentScreen(focus: String? = nil) async -> String {
        guard let url = ScreenshotGrabber.chooseImage(),
              let data = try? Data(contentsOf: url) else {
            return "Choose an image file to analyze."
        }
        let focusPrefix = focus.map { "Focus on \($0). " } ?? ""
        let question = focusPrefix
            + "Describe what's on this screen. If it contains a financial chart, "
            + "report only what is actually visible — trend direction, axis labels, "
            + "and any legible numbers. Do not speculate about future prices."

        guard let seen = await OllamaClient.vision(imageData: data, question: question) else {
            return "The on-device vision model (qwen2.5vl) isn't available. Start Ollama with qwen2.5vl pulled to analyze the screen."
        }
        remember("Screen: \(seen.prefix(400))")
        return seen
    }

    func followUp(_ userMessage: String) async -> String {
        guard !history.isEmpty else {
            return "No screen has been analyzed yet — run a screen analysis first."
        }
        if await LocalLLM.currentBrain() == .none {
            return "No model is reachable to answer a follow-up. Turn on a brain in Settings → Brain."
        }
        let context = history.suffix(maxHistory).joined(separator: "\n")
        let prompt = """
        You are answering a follow-up about a screen the user already showed you.
        Use ONLY the prior on-device analysis below — do not invent chart details
        or market predictions.

        Prior analysis:
        \(context)

        Follow-up question: \(userMessage)
        """
        remember("User: \(userMessage)")

        let rawReply = await LocalLLM.generateOnDevice(prompt, maxTokens: 400)
                ?? "The on-device model isn't available right now to write a follow-up. Start Ollama (an on-device model), then ask again."
        let reply = AgentPipeline.stripNarration(rawReply)
        remember("Assistant: \(reply.prefix(400))")
        return reply
    }

    func reset() { history.removeAll() }

    private func remember(_ line: String) {
        history.append(line)
        if history.count > maxHistory { history.removeFirst(history.count - maxHistory) }
    }
}
